import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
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
    this.progressOverride,
  });

  final int downloadedBytes;
  final int? totalBytes;
  final double? progressOverride;

  double get progress {
    final override = progressOverride;
    if (override != null && override > 0) {
      return override.clamp(0.01, 0.80);
    }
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
/// Supports HTTP Range pause/resume, cross-release redirect/ETag validation,
/// macOS SHA-256 checksum verification, and clean cancellation.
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
  bool _invalidateCacheOnFailure = false;
  Directory? _activeCacheDir;

  /// Checks whether a partial FFmpeg download exists on disk from a previous
  /// paused or interrupted session so the UI can immediately offer Resume.
  ///
  /// Handles multi-archive downloads (macOS `ffmpeg` + `ffprobe`) accurately by
  /// weighting each expected archive across the `0.00..0.80` download window so
  /// paused progress never jumps backward upon resume.
  PendingFfmpegDownload? inspectPendingDownload({
    Directory? targetBinDir,
    bool? isWindowsOverride,
    bool? isMacOSOverride,
  }) {
    final binDir = targetBinDir ?? FfmpegService.managedBinDirectory();
    if (binDir == null) return null;
    final cacheDir = Directory(p.join(binDir.path, '.download_cache'));
    if (!cacheDir.existsSync()) return null;

    final isWin = isWindowsOverride ?? Platform.isWindows;
    final isMac = !isWin && (isMacOSOverride ?? Platform.isMacOS);

    final fileNames = isWin
        ? const ['ffmpeg-win64.zip']
        : isMac
            ? const ['ffmpeg-macos.zip', 'ffprobe-macos.zip']
            : const ['ffmpeg-linux.tar.xz'];

    final sliceWeight = 0.80 / fileNames.length;
    var downloaded = 0;
    var total = 0;
    var knownTotalsCount = 0;
    var weightedProgress = 0.0;
    var hasProgressEstimate = false;

    for (final name in fileNames) {
      final file = File(p.join(cacheDir.path, name));
      final doneFile = File('${file.path}.done');
      final metaFile = File('${file.path}.total');

      final isDone = doneFile.existsSync() && file.existsSync();
      final fileBytes = file.existsSync() ? file.lengthSync() : 0;
      downloaded += fileBytes;

      int? fileTotal;
      if (metaFile.existsSync()) {
        try {
          final parsed = int.tryParse(metaFile.readAsStringSync().trim());
          if (parsed != null && parsed > 0) {
            fileTotal = parsed;
          }
        } catch (_) {}
      }
      if (fileTotal == null && isDone && fileBytes > 0) {
        fileTotal = fileBytes;
      }

      if (fileTotal != null && fileTotal > 0) {
        total += fileTotal;
        knownTotalsCount++;
        final frac = isDone ? 1.0 : (fileBytes / fileTotal).clamp(0.0, 1.0);
        weightedProgress += frac * sliceWeight;
        if (fileBytes > 0) {
          hasProgressEstimate = true;
        }
      } else if (isDone && fileBytes > 0) {
        weightedProgress += sliceWeight;
        hasProgressEstimate = true;
      }
    }

    if (downloaded <= 0) return null;
    final allTotalsKnown =
        knownTotalsCount == fileNames.length && total >= downloaded;

    return PendingFfmpegDownload(
      downloadedBytes: downloaded,
      totalBytes: allTotalsKnown ? total : null,
      progressOverride: hasProgressEstimate ? weightedProgress : null,
    );
  }

  /// Pauses the active download, preserving partial bytes on disk for resume.
  void pause() {
    _isPaused = true;
    _activeClient?.close(force: true);
    _activeClient = null;
  }

  /// Stops any active network stream or archive extraction subprocess when the
  /// application is exiting, preserving cached partial bytes for next launch.
  void stopForAppExit() {
    _isPaused = true;
    _activeClient?.close(force: true);
    _activeClient = null;
    _activeProcess?.kill(ProcessSignal.sigterm);
    _activeProcess = null;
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
    _invalidateCacheOnFailure = false;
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
      // Wipe cache on explicit cancel OR if checksum/extraction failed on a
      // completed archive so retries never get stuck on stale `.done` files.
      if (_isCancelled || _invalidateCacheOnFailure) {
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
    _invalidateCacheOnFailure = true;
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
    final isArm64 = await _detectIsArm64();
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
    _invalidateCacheOnFailure = true;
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
      await _markExecutable(file);
    }
  }

  Future<void> _installMacOS({
    required Directory cacheDir,
    required Directory binDir,
    required LogCallback onLog,
    required DownloadProgressCallback onProgress,
  }) async {
    final isArm64 = await _detectIsArm64();
    final ffmpegUrl = isArm64 ? _macosArm64FfmpegUrl : _macosAmd64FfmpegUrl;
    final ffprobeUrl = isArm64 ? _macosArm64FfprobeUrl : _macosAmd64FfprobeUrl;

    final ffmpegZip = File(p.join(cacheDir.path, 'ffmpeg-macos.zip'));
    final ffprobeZip = File(p.join(cacheDir.path, 'ffprobe-macos.zip'));
    final extractDir = Directory(p.join(cacheDir.path, 'extract'));

    onLog(
      LogLevel.info,
      'Downloading static FFmpeg for macOS (${isArm64 ? 'arm64' : 'x64'})...',
    );
    final resolvedFfmpegUrl = await _downloadFile(
      url: ffmpegUrl,
      destination: ffmpegZip,
      progressStart: 0.0,
      progressEnd: 0.40,
      label: 'Downloading ffmpeg',
      onProgress: onProgress,
    );

    _checkStopState();
    final resolvedFfprobeUrl = await _downloadFile(
      url: ffprobeUrl,
      destination: ffprobeZip,
      progressStart: 0.40,
      progressEnd: 0.80,
      label: 'Downloading ffprobe',
      onProgress: onProgress,
    );

    _checkStopState();
    onProgress(0.83, 'Verifying SHA-256 checksums...');
    onLog(LogLevel.info, 'Verifying FFmpeg archive SHA-256 checksums...');
    await _verifyRemoteSha256(
      resolvedUrl: resolvedFfmpegUrl,
      file: ffmpegZip,
    );
    await _verifyRemoteSha256(
      resolvedUrl: resolvedFfprobeUrl,
      file: ffprobeZip,
    );

    _checkStopState();
    _invalidateCacheOnFailure = true;
    await _safeDeleteDir(extractDir);
    await extractDir.create(recursive: true);
    onProgress(0.88, 'Extracting ffmpeg & ffprobe...');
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
      await _markExecutable(file);
      try {
        await Process.run('xattr', ['-d', 'com.apple.quarantine', file.path]);
      } catch (_) {}
    }
  }

  Future<bool> _detectIsArm64() async {
    try {
      final archRes = await Process.run('uname', ['-m']);
      if (archRes.exitCode == 0) {
        final arch = archRes.stdout.toString().trim().toLowerCase();
        if (arch.isNotEmpty) {
          return arch == 'arm64' || arch == 'aarch64';
        }
      }
    } catch (_) {}
    return Platform.version.toLowerCase().contains('arm64');
  }

  Future<void> _markExecutable(File file) async {
    final res = await Process.run('chmod', ['+x', file.path]);
    if (res.exitCode != 0) {
      throw FfmpegException(
        'Failed to mark ${p.basename(file.path)} as executable: ${res.stderr.toString().trim()}',
        exitCode: res.exitCode,
      );
    }
  }

  /// Resolves the final URI reached after following HTTP redirects.
  static Uri resolveFinalUri(Uri initialUri, List<RedirectInfo> redirects) {
    var current = initialUri;
    for (final redirect in redirects) {
      current = current.resolveUri(redirect.location);
    }
    return current;
  }

  /// Extracts a 64-character hex SHA-256 digest from a `.sha256` sidecar file
  /// (e.g. `<digest>  ffmpeg.zip`).
  static String? parseSha256Sidecar(String content) {
    final match = RegExp(r'\b([a-fA-F0-9]{64})\b').firstMatch(content);
    return match?.group(1)?.toLowerCase();
  }

  /// Computes the SHA-256 hex digest of [file] using the OS built-in utility
  /// (`shasum -a 256` on macOS, `sha256sum` on Linux, `certutil` on Windows).
  static Future<String> computeFileSha256(File file) async {
    ProcessResult res;
    if (Platform.isMacOS) {
      res = await Process.run('/usr/bin/shasum', ['-a', '256', file.path]);
    } else if (Platform.isWindows) {
      res = await Process.run('certutil', ['-hashfile', file.path, 'SHA256']);
    } else {
      res = await Process.run('sha256sum', [file.path]);
      if (res.exitCode != 0) {
        res = await Process.run('shasum', ['-a', '256', file.path]);
      }
    }

    if (res.exitCode != 0) {
      throw FfmpegException(
        'Failed to compute SHA-256 for ${p.basename(file.path)}: ${res.stderr.toString().trim()}',
        exitCode: res.exitCode,
      );
    }
    final digest = parseSha256Sidecar(res.stdout.toString());
    if (digest == null) {
      throw FfmpegException(
        'Unexpected SHA-256 tool output for ${p.basename(file.path)}.',
      );
    }
    return digest;
  }

  /// Builds the `.sha256` sidecar URI for [resolvedUrl], preserving any query
  /// parameters if a mirror or CDN attaches them.
  static Uri buildSha256SidecarUri(String resolvedUrl) {
    final parsed = Uri.parse(resolvedUrl);
    return parsed.replace(path: '${parsed.path}.sha256');
  }

  Future<void> _verifyRemoteSha256({
    required String resolvedUrl,
    required File file,
  }) async {
    _checkStopState();
    if (!resolvedUrl.startsWith('http://') &&
        !resolvedUrl.startsWith('https://')) {
      throw FfmpegException(
        'Cannot verify SHA-256 checksum for ${p.basename(file.path)} (missing resolved download URL).',
      );
    }

    final shaUri = buildSha256SidecarUri(resolvedUrl);
    final client = HttpClient()
      ..userAgent = 'Hettat/1.1'
      ..connectionTimeout = const Duration(seconds: 15);
    _activeClient = client;

    String sidecarBody;
    try {
      final req = await client.getUrl(shaUri);
      req.followRedirects = true;
      req.maxRedirects = 8;
      final resp = await req.close();
      if (resp.statusCode != HttpStatus.ok) {
        await resp.drain<void>();
        throw FfmpegException(
          'Failed to fetch SHA-256 checksum for ${p.basename(file.path)} (HTTP ${resp.statusCode}).',
        );
      }
      sidecarBody = await resp.transform(utf8.decoder).join();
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
      throw FfmpegException(
        'Failed to fetch SHA-256 checksum for ${p.basename(file.path)}: $e',
      );
    } finally {
      client.close(force: true);
      if (identical(_activeClient, client)) {
        _activeClient = null;
      }
    }

    final expected = parseSha256Sidecar(sidecarBody);
    if (expected == null) {
      throw FfmpegException(
        'Invalid SHA-256 checksum response for ${p.basename(file.path)}.',
      );
    }

    final actual = await computeFileSha256(file);
    if (actual != expected) {
      // Actual archive corruption: mark cache invalid so retry downloads fresh.
      _invalidateCacheOnFailure = true;
      throw FfmpegException(
        'SHA-256 checksum mismatch for ${p.basename(file.path)}. Please retry the download.',
      );
    }
  }

  /// Downloads [url] to [destination] with HTTP Range resume, ETag/`If-Range`
  /// and resolved-redirect validation, returning the final resolved download URL.
  Future<String> _downloadFile({
    required String url,
    required File destination,
    required double progressStart,
    required double progressEnd,
    required String label,
    required DownloadProgressCallback onProgress,
  }) async {
    _checkStopState();
    final doneMarker = File('${destination.path}.done');
    final totalMarker = File('${destination.path}.total');
    final urlMarker = File('${destination.path}.url');
    final etagMarker = File('${destination.path}.etag');

    if (await doneMarker.exists() && await destination.exists()) {
      String? savedUrl;
      if (await urlMarker.exists()) {
        try {
          final raw = (await urlMarker.readAsString()).trim();
          if (raw.isNotEmpty) savedUrl = raw;
        } catch (_) {}
      }
      if (savedUrl != null) {
        onProgress(progressEnd, '$label complete');
        return savedUrl;
      }
      // Missing resolved URL metadata from an older cache; re-fetch cleanly.
      await _safeDeleteFile(doneMarker);
    }

    var existingBytes = 0;
    if (await destination.exists()) {
      existingBytes = await destination.length();
    }

    String? savedUrl;
    String? savedValidator;
    if (existingBytes > 0) {
      if (await urlMarker.exists()) {
        try {
          final raw = (await urlMarker.readAsString()).trim();
          if (raw.isNotEmpty) savedUrl = raw;
        } catch (_) {}
      }
      if (await etagMarker.exists()) {
        try {
          final raw = (await etagMarker.readAsString()).trim();
          if (raw.isNotEmpty) savedValidator = raw;
        } catch (_) {}
      }
      // Legacy partial cache without `.url` metadata: restart cleanly so `.url`
      // is recorded for cross-release checks and `.sha256` verification.
      if (savedUrl == null) {
        existingBytes = 0;
        await _safeDeleteFile(totalMarker);
        await _safeDeleteFile(etagMarker);
      }
    }

    var client = HttpClient()..userAgent = 'Hettat/1.1';
    _activeClient = client;

    try {
      final initialUri = Uri.parse(url);
      var request = await client.getUrl(initialUri);
      request.followRedirects = true;
      request.maxRedirects = 8;
      if (existingBytes > 0) {
        request.headers.set(HttpHeaders.rangeHeader, 'bytes=$existingBytes-');
        if (savedValidator != null && savedValidator.isNotEmpty) {
          request.headers.set(HttpHeaders.ifRangeHeader, savedValidator);
        }
      }
      var response = await request.close();
      var finalUrl = resolveFinalUri(initialUri, response.redirects).toString();

      final isUnsatisfiable =
          response.statusCode == HttpStatus.requestedRangeNotSatisfiable &&
              existingBytes > 0;
      final redirectTargetChanged = existingBytes > 0 &&
          response.statusCode == HttpStatus.partialContent &&
          savedUrl != null &&
          savedUrl != finalUrl;

      // Restart from byte 0 if Range is unsatisfiable OR if a floating `latest`
      // redirect now points to a newer upstream release archive.
      if (isUnsatisfiable || redirectTargetChanged) {
        if (isUnsatisfiable) {
          await response.drain<void>();
        } else {
          // Abort immediately without downloading the huge stale `206` body.
          client.close(force: true);
          client = HttpClient()..userAgent = 'Hettat/1.1';
          _activeClient = client;
        }
        existingBytes = 0;
        await _safeDeleteFile(totalMarker);
        await _safeDeleteFile(urlMarker);
        await _safeDeleteFile(etagMarker);

        request = await client.getUrl(initialUri);
        request.followRedirects = true;
        request.maxRedirects = 8;
        response = await request.close();
        finalUrl = resolveFinalUri(initialUri, response.redirects).toString();
      }

      if (response.statusCode != HttpStatus.ok &&
          response.statusCode != HttpStatus.partialContent) {
        throw FfmpegException(
          'Download failed (HTTP ${response.statusCode}). Check your internet connection and try again.',
        );
      }

      final isResumed =
          response.statusCode == HttpStatus.partialContent && existingBytes > 0;
      var receivedBytes = isResumed ? existingBytes : 0;

      if (!isResumed) {
        try {
          await urlMarker.writeAsString(finalUrl);
        } catch (_) {}
        final validator = response.headers.value(HttpHeaders.etagHeader) ??
            response.headers.value(HttpHeaders.lastModifiedHeader);
        if (validator != null && validator.trim().isNotEmpty) {
          try {
            await etagMarker.writeAsString(validator.trim());
          } catch (_) {}
        } else {
          await _safeDeleteFile(etagMarker);
        }
      }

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
          await totalMarker.writeAsString('$totalBytes');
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
      return finalUrl;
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

    if (_isPaused) {
      throw const DownloadPausedException();
    }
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

  /// Test-only entrypoint running the macOS 2-archive download + `.sha256`
  /// verification + cache-invalidation pipeline against custom local URLs.
  @visibleForTesting
  Future<void> downloadAndVerifyMacOSArchivesForTesting({
    required Directory targetBinDir,
    required String ffmpegUrl,
    required String ffprobeUrl,
    required DownloadProgressCallback onProgress,
  }) async {
    _isCancelled = false;
    _isPaused = false;
    _invalidateCacheOnFailure = false;
    await targetBinDir.create(recursive: true);
    final cacheDir = Directory(p.join(targetBinDir.path, '.download_cache'));
    await cacheDir.create(recursive: true);
    _activeCacheDir = cacheDir;

    var shouldCleanCache = false;
    try {
      final ffmpegZip = File(p.join(cacheDir.path, 'ffmpeg-macos.zip'));
      final ffprobeZip = File(p.join(cacheDir.path, 'ffprobe-macos.zip'));

      final resolvedFfmpeg = await _downloadFile(
        url: ffmpegUrl,
        destination: ffmpegZip,
        progressStart: 0.0,
        progressEnd: 0.40,
        label: 'Downloading ffmpeg',
        onProgress: onProgress,
      );
      _checkStopState();
      final resolvedFfprobe = await _downloadFile(
        url: ffprobeUrl,
        destination: ffprobeZip,
        progressStart: 0.40,
        progressEnd: 0.80,
        label: 'Downloading ffprobe',
        onProgress: onProgress,
      );
      _checkStopState();
      await _verifyRemoteSha256(resolvedUrl: resolvedFfmpeg, file: ffmpegZip);
      await _verifyRemoteSha256(resolvedUrl: resolvedFfprobe, file: ffprobeZip);
      shouldCleanCache = true;
    } on DownloadPausedException {
      rethrow;
    } catch (_) {
      if (_isCancelled || _invalidateCacheOnFailure) {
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

  static Future<void> _safeDeleteFile(File file) async {
    try {
      if (await file.exists()) {
        await file.delete();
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
