import 'dart:async';
import 'dart:io';

import 'package:path/path.dart' as p;

import '../../core/utils/formatters.dart';
import '../../domain/models/console_log_entry.dart';
import 'ffmpeg_service.dart';

typedef DownloadProgressCallback = void Function(double progress, String status);

/// Describes an incomplete FFmpeg download saved on disk from a prior session.
class PendingFfmpegDownload {
  const PendingFfmpegDownload({
    required this.downloadedBytes,
    this.totalBytes,
  });

  final int downloadedBytes;
  final int? totalBytes;

  double get progress {
    if (totalBytes != null && totalBytes! > 0) {
      return ((downloadedBytes / totalBytes!) * 0.80).clamp(0.01, 0.80);
    }
    return 0.0;
  }
}

/// Thrown when the user pauses an active FFmpeg download (partial file kept).
class DownloadPausedException implements Exception {
  const DownloadPausedException();

  @override
  String toString() => 'Download paused.';
}

/// Downloads and installs static `ffmpeg` and `ffprobe` binaries into Hettat's
/// per-user managed bin directory with no admin rights, terminal, or PATH edits.
/// Supports HTTP Range pause/resume and clean cancellation.
class FfmpegDownloader {
  static const _win64Url =
      'https://github.com/BtbN/FFmpeg-Builds/releases/download/latest/ffmpeg-master-latest-win64-gpl.zip';
  static const _linux64Url =
      'https://github.com/BtbN/FFmpeg-Builds/releases/download/latest/ffmpeg-master-latest-linux64-gpl.tar.xz';
  static const _linuxArm64Url =
      'https://github.com/BtbN/FFmpeg-Builds/releases/download/latest/ffmpeg-master-latest-linuxarm64-gpl.tar.xz';
  static const _macosArm64FfmpegUrl =
      'https://ffmpeg.martin-riedl.de/redirect/latest/macos/arm64/release/ffmpeg.zip';
  static const _macosArm64FfprobeUrl =
      'https://ffmpeg.martin-riedl.de/redirect/latest/macos/arm64/release/ffprobe.zip';
  static const _macosAmd64FfmpegUrl =
      'https://ffmpeg.martin-riedl.de/redirect/latest/macos/amd64/release/ffmpeg.zip';
  static const _macosAmd64FfprobeUrl =
      'https://ffmpeg.martin-riedl.de/redirect/latest/macos/amd64/release/ffprobe.zip';

  HttpClient? _activeClient;
  Process? _activeProcess;
  bool _isCancelled = false;
  bool _isPaused = false;
  Directory? _activeCacheDir;

  /// Checks whether a partial FFmpeg download exists on disk from a previous
  /// paused or interrupted session so the UI can immediately offer Resume.
  PendingFfmpegDownload? inspectPendingDownload({
    Directory? targetBinDir,
  }) {
    final binDir = targetBinDir ?? FfmpegService.managedBinDirectory();
    if (binDir == null) return null;
    final cacheDir = Directory(p.join(binDir.path, '.download_cache'));
    if (!cacheDir.existsSync()) return null;

    final fileNames = Platform.isWindows
        ? const ['ffmpeg-win64.zip']
        : Platform.isMacOS
            ? const ['ffmpeg-macos.zip', 'ffprobe-macos.zip']
            : const ['ffmpeg-linux.tar.xz'];

    var downloaded = 0;
    var total = 0;
    var hasTotal = false;

    for (final name in fileNames) {
      final file = File(p.join(cacheDir.path, name));
      if (file.existsSync()) {
        downloaded += file.lengthSync();
      }
      final metaFile = File('${file.path}.total');
      if (metaFile.existsSync()) {
        try {
          final parsed = int.tryParse(metaFile.readAsStringSync().trim());
          if (parsed != null && parsed > 0) {
            total += parsed;
            hasTotal = true;
          }
        } catch (_) {}
      }
    }

    if (downloaded <= 0) return null;
    return PendingFfmpegDownload(
      downloadedBytes: downloaded,
      totalBytes: hasTotal && total >= downloaded ? total : null,
    );
  }

  /// Pauses the active download, preserving partial bytes on disk for resume.
  void pause() {
    _isPaused = true;
    _activeClient?.close(force: true);
    _activeClient = null;
  }

  /// Cancels the active or paused download and deletes any cached partial files.
  void cancel({Directory? targetBinDir}) {
    _isCancelled = true;
    _isPaused = false;
    _activeClient?.close(force: true);
    _activeClient = null;
    _activeProcess?.kill(ProcessSignal.sigterm);
    _activeProcess = null;
    final cacheDir = _activeCacheDir ??
        (() {
          final binDir = targetBinDir ?? FfmpegService.managedBinDirectory();
          return binDir == null
              ? null
              : Directory(p.join(binDir.path, '.download_cache'));
        })();
    if (cacheDir != null) {
      unawaited(_safeDeleteDir(cacheDir));
      _activeCacheDir = null;
    }
  }

  /// Downloads and installs `ffmpeg` and `ffprobe` into [targetBinDir]
  /// (defaults to [FfmpegService.managedBinDirectory]).
  /// Automatically resumes if a partial download exists from a previous pause.
  Future<Directory> downloadAndInstall({
    Directory? targetBinDir,
    required LogCallback onLog,
    required DownloadProgressCallback onProgress,
  }) async {
    _isCancelled = false;
    _isPaused = false;
    final binDir = targetBinDir ?? FfmpegService.managedBinDirectory();
    if (binDir == null) {
      throw const FfmpegException(
        'Could not determine a writable application folder for FFmpeg.',
      );
    }

    await binDir.create(recursive: true);
    final cacheDir = Directory(p.join(binDir.path, '.download_cache'));
    await cacheDir.create(recursive: true);
    _activeCacheDir = cacheDir;

    var shouldCleanCache = false;
    try {
      if (Platform.isWindows) {
        await _installWindows(
          cacheDir: cacheDir,
          binDir: binDir,
          onLog: onLog,
          onProgress: onProgress,
        );
      } else if (Platform.isLinux) {
        await _installLinux(
          cacheDir: cacheDir,
          binDir: binDir,
          onLog: onLog,
          onProgress: onProgress,
        );
      } else if (Platform.isMacOS) {
        await _installMacOS(
          cacheDir: cacheDir,
          binDir: binDir,
          onLog: onLog,
          onProgress: onProgress,
        );
      } else {
        throw const FfmpegException(
          'Automatic FFmpeg download is not supported on this platform.',
        );
      }

      shouldCleanCache = true;
      onProgress(1.0, 'FFmpeg installed');
      onLog(LogLevel.success, 'Installed FFmpeg & FFprobe to ${binDir.path}');
      return binDir;
    } on DownloadPausedException {
      // Keep partial files in cacheDir so Resume continues where it left off.
      rethrow;
    } catch (_) {
      if (_isCancelled) {
        shouldCleanCache = true;
      }
      rethrow;
    } finally {
      _activeClient?.close(force: true);
      _activeClient = null;
      _activeProcess = null;
      if (shouldCleanCache) {
        await _safeDeleteDir(cacheDir);
        if (identical(_activeCacheDir, cacheDir)) {
          _activeCacheDir = null;
        }
      }
    }
  }

  Future<void> _installWindows({
    required Directory cacheDir,
    required Directory binDir,
    required LogCallback onLog,
    required DownloadProgressCallback onProgress,
  }) async {
    final zipFile = File(p.join(cacheDir.path, 'ffmpeg-win64.zip'));
    final extractDir = Directory(p.join(cacheDir.path, 'extract'));

    onLog(LogLevel.info, 'Downloading FFmpeg for Windows (x64)...');
    await _downloadFile(
      url: _win64Url,
      destination: zipFile,
      progressStart: 0.0,
      progressEnd: 0.80,
      label: 'Downloading FFmpeg',
      onProgress: onProgress,
    );

    _checkStopState();
    await _safeDeleteDir(extractDir);
    await extractDir.create(recursive: true);
    onProgress(0.84, 'Extracting ffmpeg.exe & ffprobe.exe...');
    onLog(LogLevel.info, 'Extracting FFmpeg archive...');

    await _runExtractCommand(
      'powershell',
      [
        '-NoProfile',
        '-NonInteractive',
        '-Command',
        "Expand-Archive -LiteralPath '${zipFile.path.replaceAll("'", "''")}' "
            "-DestinationPath '${extractDir.path.replaceAll("'", "''")}' -Force",
      ],
    );

    _checkStopState();
    onProgress(0.94, 'Installing binaries...');
    await _copyExtractedBinaries(
      searchRoot: extractDir,
      binDir: binDir,
      names: const ['ffmpeg.exe', 'ffprobe.exe'],
    );
  }

  Future<void> _installLinux({
    required Directory cacheDir,
    required Directory binDir,
    required LogCallback onLog,
    required DownloadProgressCallback onProgress,
  }) async {
    final archRes = await Process.run('uname', ['-m']);
    final arch = archRes.stdout.toString().trim().toLowerCase();
    final isArm64 = arch == 'aarch64' || arch == 'arm64';
    final url = isArm64 ? _linuxArm64Url : _linux64Url;

    final archiveFile = File(p.join(cacheDir.path, 'ffmpeg-linux.tar.xz'));
    final extractDir = Directory(p.join(cacheDir.path, 'extract'));

    onLog(
      LogLevel.info,
      'Downloading static FFmpeg for Linux (${isArm64 ? 'arm64' : 'x64'})...',
    );
    await _downloadFile(
      url: url,
      destination: archiveFile,
      progressStart: 0.0,
      progressEnd: 0.80,
      label: 'Downloading FFmpeg',
      onProgress: onProgress,
    );

    _checkStopState();
    await _safeDeleteDir(extractDir);
    await extractDir.create(recursive: true);
    onProgress(0.84, 'Extracting ffmpeg & ffprobe...');
    onLog(LogLevel.info, 'Extracting FFmpeg archive...');

    await _runExtractCommand(
      'tar',
      ['-xJf', archiveFile.path, '-C', extractDir.path],
    );

    _checkStopState();
    onProgress(0.94, 'Installing binaries...');
    final copied = await _copyExtractedBinaries(
      searchRoot: extractDir,
      binDir: binDir,
      names: const ['ffmpeg', 'ffprobe'],
    );
    for (final file in copied) {
      await Process.run('chmod', ['+x', file.path]);
    }
  }

  Future<void> _installMacOS({
    required Directory cacheDir,
    required Directory binDir,
    required LogCallback onLog,
    required DownloadProgressCallback onProgress,
  }) async {
    final archRes = await Process.run('uname', ['-m']);
    final arch = archRes.stdout.toString().trim().toLowerCase();
    final isArm64 = arch == 'arm64' || arch == 'aarch64';
    final ffmpegUrl = isArm64 ? _macosArm64FfmpegUrl : _macosAmd64FfmpegUrl;
    final ffprobeUrl = isArm64 ? _macosArm64FfprobeUrl : _macosAmd64FfprobeUrl;

    final ffmpegZip = File(p.join(cacheDir.path, 'ffmpeg-macos.zip'));
    final ffprobeZip = File(p.join(cacheDir.path, 'ffprobe-macos.zip'));
    final extractDir = Directory(p.join(cacheDir.path, 'extract'));

    onLog(
      LogLevel.info,
      'Downloading static FFmpeg for macOS (${isArm64 ? 'arm64' : 'x64'})...',
    );
    await _downloadFile(
      url: ffmpegUrl,
      destination: ffmpegZip,
      progressStart: 0.0,
      progressEnd: 0.45,
      label: 'Downloading ffmpeg',
      onProgress: onProgress,
    );

    _checkStopState();
    await _downloadFile(
      url: ffprobeUrl,
      destination: ffprobeZip,
      progressStart: 0.45,
      progressEnd: 0.82,
      label: 'Downloading ffprobe',
      onProgress: onProgress,
    );

    _checkStopState();
    await _safeDeleteDir(extractDir);
    await extractDir.create(recursive: true);
    onProgress(0.86, 'Extracting ffmpeg & ffprobe...');
    onLog(LogLevel.info, 'Extracting FFmpeg archives...');

    await _runExtractCommand(
      'unzip',
      ['-o', '-q', ffmpegZip.path, '-d', extractDir.path],
    );
    await _runExtractCommand(
      'unzip',
      ['-o', '-q', ffprobeZip.path, '-d', extractDir.path],
    );

    _checkStopState();
    onProgress(0.95, 'Installing binaries...');
    final copied = await _copyExtractedBinaries(
      searchRoot: extractDir,
      binDir: binDir,
      names: const ['ffmpeg', 'ffprobe'],
    );
    for (final file in copied) {
      await Process.run('chmod', ['+x', file.path]);
      try {
        await Process.run('xattr', ['-d', 'com.apple.quarantine', file.path]);
      } catch (_) {}
    }
  }

  Future<void> _downloadFile({
    required String url,
    required File destination,
    required double progressStart,
    required double progressEnd,
    required String label,
    required DownloadProgressCallback onProgress,
  }) async {
    _checkStopState();
    final doneMarker = File('${destination.path}.done');
    if (await doneMarker.exists() && await destination.exists()) {
      onProgress(progressEnd, '$label complete');
      return;
    }

    var existingBytes = 0;
    if (await destination.exists()) {
      existingBytes = await destination.length();
    }

    final client = HttpClient()..userAgent = 'Hettat/1.0';
    _activeClient = client;

    try {
      var request = await client.getUrl(Uri.parse(url));
      request.followRedirects = true;
      request.maxRedirects = 8;
      if (existingBytes > 0) {
        request.headers.set(HttpHeaders.rangeHeader, 'bytes=$existingBytes-');
      }
      var response = await request.close();

      // If Range is not satisfiable (e.g. file changed on server), restart cleanly.
      if (response.statusCode == HttpStatus.requestedRangeNotSatisfiable &&
          existingBytes > 0) {
        await response.drain<void>();
        existingBytes = 0;
        request = await client.getUrl(Uri.parse(url));
        request.followRedirects = true;
        request.maxRedirects = 8;
        response = await request.close();
      }

      if (response.statusCode != HttpStatus.ok &&
          response.statusCode != HttpStatus.partialContent) {
        throw FfmpegException(
          'Download failed (HTTP ${response.statusCode}). Check your internet connection and try again.',
        );
      }

      final isResumed = response.statusCode == HttpStatus.partialContent &&
          existingBytes > 0;
      var receivedBytes = isResumed ? existingBytes : 0;

      int totalBytes = -1;
      if (isResumed) {
        totalBytes = _parseContentRangeTotal(
              response.headers.value(HttpHeaders.contentRangeHeader),
            ) ??
            (response.contentLength > 0
                ? existingBytes + response.contentLength
                : -1);
      } else if (response.contentLength > 0) {
        totalBytes = response.contentLength;
      }

      if (totalBytes > 0) {
        try {
          await File('${destination.path}.total')
              .writeAsString('$totalBytes');
        } catch (_) {}
      }

      var lastEmit = DateTime.fromMillisecondsSinceEpoch(0);
      final sink = destination.openWrite(
        mode: isResumed ? FileMode.append : FileMode.write,
      );

      try {
        await for (final chunk in response) {
          _checkStopState();
          sink.add(chunk);
          receivedBytes += chunk.length;

          final now = DateTime.now();
          if (now.difference(lastEmit).inMilliseconds >= 120) {
            lastEmit = now;
            if (totalBytes > 0) {
              final frac = (receivedBytes / totalBytes).clamp(0.0, 1.0);
              final scaled =
                  progressStart + (progressEnd - progressStart) * frac;
              onProgress(
                scaled,
                '$label... ${Formatters.fileSize(receivedBytes)} / ${Formatters.fileSize(totalBytes)}',
              );
            } else {
              onProgress(
                progressStart,
                '$label... ${Formatters.fileSize(receivedBytes)}',
              );
            }
          }
        }
        await sink.flush();
      } finally {
        await sink.close();
      }

      await doneMarker.writeAsString('ok');
      onProgress(progressEnd, '$label complete');
    } on DownloadPausedException {
      rethrow;
    } on OperationCancelledException {
      rethrow;
    } catch (e) {
      if (_isPaused) {
        throw const DownloadPausedException();
      }
      if (_isCancelled) {
        throw const OperationCancelledException();
      }
      if (e is FfmpegException) rethrow;
      throw FfmpegException('Failed to download FFmpeg: $e');
    } finally {
      client.close(force: true);
      if (identical(_activeClient, client)) {
        _activeClient = null;
      }
    }
  }

  static int? _parseContentRangeTotal(String? header) {
    if (header == null) return null;
    final slash = header.lastIndexOf('/');
    if (slash == -1 || slash + 1 >= header.length) return null;
    return int.tryParse(header.substring(slash + 1).trim());
  }

  Future<void> _runExtractCommand(String executable, List<String> args) async {
    _checkStopState();
    final process = await Process.start(executable, args);
    _activeProcess = process;
    final stderrText =
        await process.stderr.transform(const SystemEncoding().decoder).join();
    final exitCode = await process.exitCode;
    _activeProcess = null;

    if (_isCancelled) {
      throw const OperationCancelledException();
    }
    if (exitCode != 0) {
      throw FfmpegException(
        'Failed to extract FFmpeg archive: ${stderrText.trim()}',
        exitCode: exitCode,
      );
    }
  }

  Future<List<File>> _copyExtractedBinaries({
    required Directory searchRoot,
    required Directory binDir,
    required List<String> names,
  }) async {
    final lowerTargets = names.map((n) => n.toLowerCase()).toSet();
    final found = <String, File>{};

    await for (final entity
        in searchRoot.list(recursive: true, followLinks: false)) {
      if (entity is File) {
        final base = p.basename(entity.path).toLowerCase();
        if (lowerTargets.contains(base) && !found.containsKey(base)) {
          found[base] = entity;
        }
      }
    }

    final missing =
        names.where((n) => !found.containsKey(n.toLowerCase())).toList();
    if (missing.isNotEmpty) {
      throw FfmpegException(
        'Downloaded archive did not contain ${missing.join(', ')}.',
      );
    }

    final installed = <File>[];
    for (final name in names) {
      final src = found[name.toLowerCase()]!;
      final destPath = p.join(binDir.path, name);
      final tmpDest = File('$destPath.tmp');
      await src.copy(tmpDest.path);
      final destFile = File(destPath);
      if (await destFile.exists()) {
        await destFile.delete();
      }
      await tmpDest.rename(destPath);
      installed.add(destFile);
    }
    return installed;
  }

  void _checkStopState() {
    if (_isPaused) {
      throw const DownloadPausedException();
    }
    if (_isCancelled) {
      throw const OperationCancelledException();
    }
  }

  static Future<void> _safeDeleteDir(Directory dir) async {
    try {
      if (await dir.exists()) {
        await dir.delete(recursive: true);
      }
    } catch (_) {}
  }
}
