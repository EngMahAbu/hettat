import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;

import '../../domain/models/console_log_entry.dart';
import '../../domain/models/processing_result.dart';
import '../../domain/models/video_file.dart';

typedef LogCallback = void Function(LogLevel level, String message);
typedef ProgressCallback = void Function(double progress);

/// Exception thrown when a user cancels an active FFmpeg operation.
class OperationCancelledException implements Exception {
  const OperationCancelledException();

  @override
  String toString() => 'Operation cancelled by user.';
}

/// Exception thrown when FFmpeg/FFprobe fails.
class FfmpegException implements Exception {
  const FfmpegException(this.message, {this.exitCode});

  final String message;
  final int? exitCode;

  @override
  String toString() =>
      exitCode != null ? '$message (exit code $exitCode)' : message;
}

/// Stateless-style service wrapping local `ffmpeg` and `ffprobe` processes.
class FfmpegService {
  Process? _activeProcess;
  bool _isCancelled = false;

  String? _cachedFfmpegPath;
  String? _cachedFfprobePath;

  /// Returns Hettat's per-user managed `bin` directory where the in-app
  /// FFmpeg downloader installs `ffmpeg` and `ffprobe`.
  static Directory? managedBinDirectory({Map<String, String>? env}) {
    final environment = env ?? Platform.environment;
    if (Platform.isWindows) {
      final base = environment['APPDATA'] ?? environment['LOCALAPPDATA'];
      if (base == null || base.isEmpty) return null;
      return Directory(p.join(base, 'Hettat', 'bin'));
    }
    if (Platform.isMacOS) {
      final home = environment['HOME'];
      if (home == null || home.isEmpty) return null;
      return Directory(
        p.join(home, 'Library', 'Application Support', 'Hettat', 'bin'),
      );
    }
    final xdgData = environment['XDG_DATA_HOME'];
    if (xdgData != null && xdgData.isNotEmpty) {
      return Directory(p.join(xdgData, 'hettat', 'bin'));
    }
    final home = environment['HOME'];
    if (home == null || home.isEmpty) return null;
    return Directory(p.join(home, '.local', 'share', 'hettat', 'bin'));
  }

  /// Returns ordered candidate paths for [baseName] (`ffmpeg` or `ffprobe`):
  /// alongside the app executable / `.app` Resources first, then Hettat's
  /// managed `bin` folder, then common OS package-manager directories, and
  /// finally bare `exeName` for `PATH` lookup.
  List<String> resolveBinaryCandidates(String baseName) {
    final exeName = Platform.isWindows ? '$baseName.exe' : baseName;
    final candidates = <String>[];

    try {
      final appDir = p.dirname(Platform.resolvedExecutable);
      candidates.addAll([
        p.join(appDir, exeName),
        p.join(appDir, 'bin', exeName),
      ]);
      if (Platform.isMacOS) {
        candidates.addAll([
          p.normalize(p.join(appDir, '..', 'Resources', exeName)),
          p.normalize(p.join(appDir, '..', 'Resources', 'bin', exeName)),
        ]);
      }
    } catch (_) {
      // Ignore executable lookup errors.
    }

    final managedDir = managedBinDirectory();
    if (managedDir != null) {
      candidates.add(p.join(managedDir.path, exeName));
    }

    final env = Platform.environment;
    if (Platform.isWindows) {
      final localAppData = env['LOCALAPPDATA'];
      final userProfile = env['USERPROFILE'];
      if (localAppData != null && localAppData.isNotEmpty) {
        candidates.add(
          p.join(localAppData, 'Microsoft', 'WinGet', 'Links', exeName),
        );
      }
      if (userProfile != null && userProfile.isNotEmpty) {
        candidates.add(p.join(userProfile, 'scoop', 'shims', exeName));
      }
      candidates.addAll([
        p.join(r'C:\ProgramData\chocolatey\bin', exeName),
        p.join(r'C:\ffmpeg\bin', exeName),
      ]);
    } else if (Platform.isMacOS) {
      candidates.addAll([
        p.join('/opt/homebrew/bin', exeName),
        p.join('/usr/local/bin', exeName),
        p.join('/opt/local/bin', exeName),
      ]);
    }

    final existing = <String>[];
    final seen = <String>{};
    for (final candidate in candidates) {
      if (seen.add(candidate) && File(candidate).existsSync()) {
        existing.add(candidate);
      }
    }
    existing.add(exeName);
    return existing;
  }

  /// Resolves the highest-priority existing binary path, falling back to `PATH`.
  String resolveBinary(String baseName) =>
      resolveBinaryCandidates(baseName).first;

  /// On Windows, queries the live User + Machine PATH from the Registry so
  /// newly installed tools (e.g. via `winget install ffmpeg`) are detected
  /// immediately without restarting Hettat.
  Future<String?> _findInLiveWindowsPath(String exeName) async {
    if (!Platform.isWindows) return null;
    try {
      final res = await Process.run(
        'powershell',
        [
          '-NoProfile',
          '-NonInteractive',
          '-Command',
          r"$p = [Environment]::GetEnvironmentVariable('Path','User') + ';' + "
              r"[Environment]::GetEnvironmentVariable('Path','Machine'); "
              r"[Environment]::ExpandEnvironmentVariables($p)",
        ],
      );
      if (res.exitCode != 0) return null;
      final rawPath = res.stdout.toString().trim();
      if (rawPath.isEmpty) return null;
      for (final entry in rawPath.split(';')) {
        final dir = entry.trim().replaceAll('"', '');
        if (dir.isEmpty) continue;
        final candidate = p.join(dir, exeName);
        if (File(candidate).existsSync()) {
          return candidate;
        }
      }
    } catch (_) {
      return null;
    }
    return null;
  }

  /// Checks whether both `ffmpeg` and `ffprobe` are runnable, falling through
  /// candidate paths if an earlier binary fails to execute.
  Future<ToolAvailability> checkAvailability() async {
    _cachedFfmpegPath = null;
    _cachedFfprobePath = null;
    final ffmpegCandidates = resolveBinaryCandidates('ffmpeg');
    final ffprobeCandidates = resolveBinaryCandidates('ffprobe');
    var ffmpegBin = ffmpegCandidates.first;
    var ffprobeBin = ffprobeCandidates.first;

    bool ffmpegOk = false;
    bool ffprobeOk = false;
    String? versionLine;
    final errors = <String>[];

    Future<bool> probeFfmpeg(String bin) async {
      final res = await Process.run(bin, ['-version']);
      if (res.exitCode == 0) {
        ffmpegBin = bin;
        _cachedFfmpegPath = bin;
        final lines = LineSplitter.split(res.stdout.toString()).toList();
        if (lines.isNotEmpty) {
          versionLine = lines.first.trim();
        }
        return true;
      }
      return false;
    }

    Future<bool> probeFfprobe(String bin) async {
      final res = await Process.run(bin, ['-version']);
      if (res.exitCode == 0) {
        ffprobeBin = bin;
        _cachedFfprobePath = bin;
        return true;
      }
      return false;
    }

    Object? lastFfmpegErr;
    for (final candidate in ffmpegCandidates) {
      try {
        if (await probeFfmpeg(candidate)) {
          ffmpegOk = true;
          break;
        }
        lastFfmpegErr = 'exited with non-zero status at $candidate';
      } catch (e) {
        lastFfmpegErr = e;
      }
    }
    if (!ffmpegOk) {
      final livePath = await _findInLiveWindowsPath('ffmpeg.exe');
      if (livePath != null) {
        try {
          ffmpegOk = await probeFfmpeg(livePath);
        } catch (e2) {
          lastFfmpegErr = e2;
        }
      }
    }
    if (!ffmpegOk) {
      errors.add('ffmpeg not found or not runnable ($lastFfmpegErr)');
    }

    Object? lastFfprobeErr;
    for (final candidate in ffprobeCandidates) {
      try {
        if (await probeFfprobe(candidate)) {
          ffprobeOk = true;
          break;
        }
        lastFfprobeErr = 'exited with non-zero status at $candidate';
      } catch (e) {
        lastFfprobeErr = e;
      }
    }
    if (!ffprobeOk) {
      final livePath = await _findInLiveWindowsPath('ffprobe.exe');
      if (livePath != null) {
        try {
          ffprobeOk = await probeFfprobe(livePath);
        } catch (e2) {
          lastFfprobeErr = e2;
        }
      }
    }
    if (!ffprobeOk) {
      errors.add('ffprobe not found or not runnable ($lastFfprobeErr)');
    }

    return ToolAvailability(
      ffmpegAvailable: ffmpegOk,
      ffprobeAvailable: ffprobeOk,
      ffmpegPath: ffmpegOk ? ffmpegBin : null,
      ffprobePath: ffprobeOk ? ffprobeBin : null,
      ffmpegVersion: versionLine,
      errorMessage: errors.isEmpty ? null : errors.join('\n'),
    );
  }

  /// Probes a video file using `ffprobe` and extracts duration, size, and streams.
  Future<VideoFile> probeVideo(String filePath) async {
    final file = File(filePath);
    if (!await file.exists()) {
      throw FfmpegException('File not found: $filePath');
    }

    final ffprobeBin = _cachedFfprobePath ?? resolveBinary('ffprobe');
    final result = await Process.run(
      ffprobeBin,
      [
        '-v',
        'quiet',
        '-print_format',
        'json',
        '-show_format',
        '-show_streams',
        filePath,
      ],
      stdoutEncoding: utf8,
      stderrEncoding: utf8,
    );

    if (result.exitCode != 0) {
      throw FfmpegException(
        'Failed to inspect "${p.basename(filePath)}": ${result.stderr}',
        exitCode: result.exitCode,
      );
    }

    final decoded = jsonDecode(result.stdout as String) as Map<String, dynamic>;
    final format = decoded['format'] as Map<String, dynamic>? ?? {};
    final streams = (decoded['streams'] as List<dynamic>? ?? [])
        .cast<Map<String, dynamic>>();

    final durationSeconds =
        double.tryParse(format['duration']?.toString() ?? '') ?? 0.0;
    final fileSize =
        int.tryParse(format['size']?.toString() ?? '') ?? await file.length();

    String? videoCodec;
    String? audioCodec;
    int? width;
    int? height;
    double? frameRate;
    int? audioSampleRate;
    int? audioChannels;

    for (final stream in streams) {
      final codecType = stream['codec_type'] as String?;
      if (codecType == 'video' && videoCodec == null) {
        videoCodec = stream['codec_name'] as String?;
        width = (stream['width'] as num?)?.toInt();
        height = (stream['height'] as num?)?.toInt();
        frameRate = _parseFrameRate(
          stream['avg_frame_rate'] as String? ??
              stream['r_frame_rate'] as String?,
        );
      } else if (codecType == 'audio' && audioCodec == null) {
        audioCodec = stream['codec_name'] as String?;
        audioSampleRate = int.tryParse(stream['sample_rate']?.toString() ?? '');
        audioChannels = (stream['channels'] as num?)?.toInt();
      }
    }

    return VideoFile(
      path: filePath,
      fileSizeBytes: fileSize,
      duration: Duration(microseconds: (durationSeconds * 1000000).round()),
      videoCodec: videoCodec,
      audioCodec: audioCodec,
      width: width,
      height: height,
      frameRate: frameRate,
      audioSampleRate: audioSampleRate,
      audioChannels: audioChannels,
    );
  }

  /// Builds UTF-8 FFmpeg concat demuxer content with proper single-quote escaping.
  static String buildConcatListContent(
    List<String> filePaths, {
    bool isWindows = false,
  }) {
    final buffer = StringBuffer();
    for (final rawPath in filePaths) {
      final normalized = isWindows ? rawPath.replaceAll(r'\', '/') : rawPath;
      final escaped = normalized.replaceAll("'", r"'\''");
      buffer.writeln("file '$escaped'");
    }
    return buffer.toString();
  }

  /// Formats a command for human-readable logging in the console drawer.
  static String formatCommandForLog(String binary, List<String> args) {
    final quoted = args.map((arg) {
      if (arg.contains(' ') || arg.contains("'") || arg.contains('"')) {
        return '"${arg.replaceAll('"', r'\"')}"';
      }
      return arg;
    }).join(' ');
    return '$binary $quoted';
  }

  /// Losslessly merges [inputPaths] into [outputPath] using FFmpeg concat demuxer
  /// with timestamp regeneration (`-fflags +genpts`) and `+faststart`.
  Future<void> mergeVideos({
    required List<String> inputPaths,
    required String outputPath,
    required Duration expectedTotalDuration,
    required LogCallback onLog,
    required ProgressCallback onProgress,
  }) async {
    _isCancelled = false;
    final ffmpegBin = _cachedFfmpegPath ?? resolveBinary('ffmpeg');
    final tempDir = await Directory.systemTemp.createTemp('hettat_merge_');
    final listFile = File(p.join(tempDir.path, 'concat_list.txt'));

    final outDir = p.dirname(outputPath);
    final tempOutputPath = p.join(
      outDir,
      '.hettat_tmp_merge_${DateTime.now().millisecondsSinceEpoch}.mp4',
    );

    try {
      final listContent = buildConcatListContent(
        inputPaths,
        isWindows: Platform.isWindows,
      );
      await listFile.writeAsString(listContent, encoding: utf8);

      final args = [
        '-hide_banner',
        '-y',
        '-f',
        'concat',
        '-safe',
        '0',
        '-i',
        listFile.path,
        '-c',
        'copy',
        '-fflags',
        '+genpts',
        '-movflags',
        '+faststart',
        '-progress',
        'pipe:1',
        '-nostats',
        tempOutputPath,
      ];

      onLog(LogLevel.command, formatCommandForLog(ffmpegBin, args));

      await _runFfmpegWithProgress(
        binary: ffmpegBin,
        args: args,
        totalDuration: expectedTotalDuration,
        onLog: onLog,
        onProgress: onProgress,
      );

      final targetFile = File(outputPath);
      if (await targetFile.exists()) {
        await targetFile.delete();
      }
      await File(tempOutputPath).rename(outputPath);
      onProgress(1.0);
    } catch (e) {
      await _safeDeleteFile(tempOutputPath);
      rethrow;
    } finally {
      await _safeDeleteDir(tempDir);
    }
  }

  /// Losslessly splits [inputPath] into segments of [segmentDurationSeconds].
  /// Returns the list of generated file paths sorted in playback order.
  Future<List<String>> splitVideo({
    required String inputPath,
    required String outputDirectory,
    required String filePrefix,
    required double segmentDurationSeconds,
    required Duration totalDuration,
    required LogCallback onLog,
    required ProgressCallback onProgress,
  }) async {
    _isCancelled = false;
    final ffmpegBin = _cachedFfmpegPath ?? resolveBinary('ffmpeg');
    final stagingDir = Directory(
      p.join(
        outputDirectory,
        '.hettat_split_${DateTime.now().millisecondsSinceEpoch}',
      ),
    );
    await stagingDir.create(recursive: true);

    try {
      final sanitizedPrefix = _sanitizePrefix(filePrefix);
      final pattern = p.join(stagingDir.path, '${sanitizedPrefix}_part_%02d.mp4');
      final segTimeStr = segmentDurationSeconds.toStringAsFixed(3);

      final args = [
        '-hide_banner',
        '-y',
        '-i',
        inputPath,
        '-c',
        'copy',
        '-map',
        '0',
        '-f',
        'segment',
        '-segment_time',
        segTimeStr,
        '-segment_start_number',
        '1',
        '-reset_timestamps',
        '1',
        '-movflags',
        '+faststart',
        '-progress',
        'pipe:1',
        '-nostats',
        pattern,
      ];

      onLog(LogLevel.command, formatCommandForLog(ffmpegBin, args));

      await _runFfmpegWithProgress(
        binary: ffmpegBin,
        args: args,
        totalDuration: totalDuration,
        onLog: onLog,
        onProgress: onProgress,
      );

      final stagedFiles = await stagingDir
          .list()
          .where((e) => e is File && e.path.toLowerCase().endsWith('.mp4'))
          .cast<File>()
          .toList();
      stagedFiles.sort((a, b) => p.basename(a.path).compareTo(p.basename(b.path)));

      if (stagedFiles.isEmpty) {
        throw const FfmpegException('FFmpeg produced no split output files.');
      }

      final finalPaths = <String>[];
      for (final staged in stagedFiles) {
        final destPath = p.join(outputDirectory, p.basename(staged.path));
        final destFile = File(destPath);
        if (await destFile.exists()) {
          await destFile.delete();
        }
        await staged.rename(destPath);
        finalPaths.add(destPath);
      }

      onProgress(1.0);
      return finalPaths;
    } finally {
      await _safeDeleteDir(stagingDir);
    }
  }

  /// Merges a tiny trailing segment [tailPath] into [previousPath] losslessly,
  /// replacing [previousPath] and deleting [tailPath].
  Future<void> mergeTailIntoPrevious({
    required String previousPath,
    required String tailPath,
    required Duration combinedDuration,
    required LogCallback onLog,
    required ProgressCallback onProgress,
  }) async {
    final dir = p.dirname(previousPath);
    final tempMerged = p.join(
      dir,
      '.hettat_tail_merge_${DateTime.now().millisecondsSinceEpoch}.mp4',
    );

    try {
      await mergeVideos(
        inputPaths: [previousPath, tailPath],
        outputPath: tempMerged,
        expectedTotalDuration: combinedDuration,
        onLog: onLog,
        onProgress: onProgress,
      );

      await _safeDeleteFile(previousPath);
      await File(tempMerged).rename(previousPath);
      await _safeDeleteFile(tailPath);
    } catch (e) {
      await _safeDeleteFile(tempMerged);
      rethrow;
    }
  }

  /// Cancels any currently running FFmpeg process.
  void cancel() {
    _isCancelled = true;
    _activeProcess?.kill(ProcessSignal.sigterm);
  }

  /// Parses available bytes from POSIX `df -P` stdout (`-B1` on Linux with
  /// [blockSize] = 1, or `-k` on macOS with [blockSize] = 1024).
  ///
  /// Anchors on the `<N>%` capacity token so filesystem identifiers or mount
  /// paths containing spaces (e.g. `map auto_home` or SMB shares) never shift
  /// column indices.
  static int? parseDfAvailableBytes(
    String stdoutText, {
    required int blockSize,
  }) {
    final lines = LineSplitter.split(stdoutText)
        .map((l) => l.trim())
        .where((l) => l.isNotEmpty)
        .toList();
    if (lines.length < 2) return null;
    final tokens = lines[1].split(RegExp(r'\s+'));
    final capacityIdx =
        tokens.indexWhere((t) => RegExp(r'^\d+%$').hasMatch(t));
    if (capacityIdx >= 2) {
      final availBlocks = int.tryParse(tokens[capacityIdx - 1]);
      if (availBlocks != null && availBlocks >= 0) {
        return availBlocks * blockSize;
      }
    }
    return null;
  }

  /// Returns available free bytes on the filesystem containing [directoryPath],
  /// or `null` if it cannot be determined.
  Future<int?> getAvailableDiskSpaceBytes(String directoryPath) async {
    try {
      var target = Directory(directoryPath);
      while (!await target.exists()) {
        final parent = target.parent;
        if (parent.path == target.path) break;
        target = parent;
      }

      if (Platform.isLinux) {
        final res = await Process.run('df', ['-B1', '-P', target.path]);
        if (res.exitCode != 0) return null;
        return parseDfAvailableBytes(res.stdout.toString(), blockSize: 1);
      } else if (Platform.isMacOS) {
        final res = await Process.run('df', ['-k', '-P', target.path]);
        if (res.exitCode != 0) return null;
        return parseDfAvailableBytes(res.stdout.toString(), blockSize: 1024);
      } else if (Platform.isWindows) {
        final root = p.rootPrefix(target.path);
        final drive = root.isNotEmpty ? root[0] : 'C';
        final res = await Process.run(
          'powershell',
          ['-NoProfile', '-Command', "(Get-PSDrive -Name '$drive').Free"],
        );
        if (res.exitCode == 0) {
          return int.tryParse(res.stdout.toString().trim());
        }
      }
    } catch (_) {
      return null;
    }
    return null;
  }

  /// Opens [directoryPath] in the OS file manager.
  Future<void> openDirectory(String directoryPath) async {
    if (Platform.isLinux) {
      await Process.start(
        'xdg-open',
        [directoryPath],
        mode: ProcessStartMode.detached,
      );
    } else if (Platform.isWindows) {
      await Process.start(
        'explorer',
        [directoryPath],
        mode: ProcessStartMode.detached,
      );
    } else if (Platform.isMacOS) {
      await Process.start(
        'open',
        [directoryPath],
        mode: ProcessStartMode.detached,
      );
    }
  }

  Future<void> _runFfmpegWithProgress({
    required String binary,
    required List<String> args,
    required Duration totalDuration,
    required LogCallback onLog,
    required ProgressCallback onProgress,
  }) async {
    final process = await Process.start(binary, args);
    _activeProcess = process;

    final totalUs = totalDuration.inMicroseconds;
    final stderrLines = <String>[];

    final stdoutDone = process.stdout
        .transform(utf8.decoder)
        .transform(const LineSplitter())
        .listen((line) {
      if (totalUs > 0 && line.startsWith('out_time_us=')) {
        final raw = line.substring('out_time_us='.length).trim();
        final us = int.tryParse(raw);
        if (us != null && us >= 0) {
          onProgress((us / totalUs).clamp(0.0, 0.99));
        }
      }
    }).asFuture<void>();

    final stderrDone = process.stderr
        .transform(utf8.decoder)
        .transform(const LineSplitter())
        .listen((line) {
      final trimmed = line.trim();
      if (trimmed.isEmpty) return;
      stderrLines.add(trimmed);
      final level = classifyStderrLine(trimmed);
      onLog(level, trimmed);
    }).asFuture<void>();

    final exitCode = await process.exitCode;
    await Future.wait([stdoutDone, stderrDone]);
    _activeProcess = null;

    if (_isCancelled) {
      throw const OperationCancelledException();
    }

    if (exitCode != 0) {
      final friendly = extractFriendlyError(stderrLines, exitCode);
      throw FfmpegException(friendly, exitCode: exitCode);
    }
  }

  /// Classifies an FFmpeg stderr line without false-positives on compiler flags.
  static LogLevel classifyStderrLine(String line) {
    final trimmed = line.trim();
    final lower = trimmed.toLowerCase();

    // Ignore FFmpeg build/banner lines (which can contain "-Werror=...").
    if (lower.startsWith('configuration:') ||
        lower.startsWith('built with ') ||
        lower.startsWith('ffmpeg version ')) {
      return LogLevel.output;
    }

    if (lower.contains('no space left on device') ||
        lower.contains('permission denied') ||
        lower.contains('invalid data found') ||
        lower.contains('conversion failed') ||
        lower.contains('error opening') ||
        lower.contains('error writing') ||
        lower.contains('error muxing') ||
        lower.contains('error submitting') ||
        lower.contains('error code:') ||
        lower.contains('failed:') ||
        RegExp(r'\berror\b').hasMatch(lower)) {
      return LogLevel.error;
    }

    if (lower.contains('warning') || lower.contains('non-monotonous')) {
      return LogLevel.warning;
    }

    return LogLevel.output;
  }

  /// Extracts a human-friendly root cause from FFmpeg stderr lines.
  static String extractFriendlyError(List<String> stderrLines, int exitCode) {
    final joinedLower = stderrLines.join('\n').toLowerCase();

    if (joinedLower.contains('no space left on device') ||
        joinedLower.contains('error code: -28')) {
      return 'Not enough free disk space in the output folder (No space left on device). Free up space or choose a different output folder.';
    }
    if (joinedLower.contains('permission denied')) {
      return 'Permission denied while writing to the output folder. Choose a writable folder and try again.';
    }
    if (joinedLower.contains('read-only file system')) {
      return 'The selected output folder is on a read-only drive. Choose a different output folder.';
    }
    if (joinedLower.contains('no such file or directory')) {
      return 'An input file or output folder could not be found. Check that the files were not moved or renamed.';
    }
    if (joinedLower.contains('moov atom not found') ||
        joinedLower.contains('invalid data found')) {
      return 'One of the input video files appears corrupted or incomplete (invalid MP4 data).';
    }

    // Otherwise, pick meaningful error lines instead of trailing stats/summary.
    final errorLines = stderrLines.where((line) {
      final lower = line.toLowerCase();
      if (lower == 'conversion failed!' ||
          lower.startsWith('frame=') ||
          lower.contains('muxing overhead:')) {
        return false;
      }
      return classifyStderrLine(line) == LogLevel.error;
    }).toList();

    if (errorLines.isNotEmpty) {
      return errorLines.reversed.take(2).toList().reversed.join(' • ');
    }

    if (stderrLines.isNotEmpty) {
      return stderrLines.last;
    }

    return 'FFmpeg failed unexpectedly.';
  }

  static double? _parseFrameRate(String? raw) {
    if (raw == null || raw.isEmpty || raw == '0/0') return null;
    if (raw.contains('/')) {
      final parts = raw.split('/');
      if (parts.length == 2) {
        final num = double.tryParse(parts[0]);
        final den = double.tryParse(parts[1]);
        if (num != null && den != null && den != 0) {
          return num / den;
        }
      }
      return null;
    }
    return double.tryParse(raw);
  }

  static String _sanitizePrefix(String prefix) {
    final cleaned = prefix
        .trim()
        .replaceAll(RegExp(r'[<>:"/\\|?*]'), '_')
        .replaceAll(RegExp(r'\s+'), '_');
    return cleaned.isEmpty ? 'lecture' : cleaned;
  }

  static Future<void> _safeDeleteFile(String path) async {
    try {
      final f = File(path);
      if (await f.exists()) {
        await f.delete();
      }
    } catch (_) {}
  }

  static Future<void> _safeDeleteDir(Directory dir) async {
    try {
      if (await dir.exists()) {
        await dir.delete(recursive: true);
      }
    } catch (_) {}
  }
}
