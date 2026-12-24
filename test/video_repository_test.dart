import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hettat/core/platform/url_opener.dart';
import 'package:hettat/core/telemetry/sentry_config.dart';
import 'package:hettat/data/repositories/video_repository.dart';
import 'package:hettat/data/services/ffmpeg_downloader.dart';
import 'package:hettat/data/services/ffmpeg_service.dart';
import 'package:hettat/domain/models/console_log_entry.dart';
import 'package:hettat/domain/models/processing_result.dart';
import 'package:hettat/domain/models/video_file.dart';
import 'package:hettat/domain/models/workflow_mode.dart';
import 'package:path/path.dart' as p;

void main() {
  group('SentryConfig privacy scrubber', () {
    test('redacts Linux, macOS, and Windows usernames from paths', () {
      expect(
        SentryConfig.scrubPersonalPaths(
          'Failed reading /home/mahabu/Documents/Zoom/lecture.mp4',
        ),
        'Failed reading /home/<redacted>/Documents/Zoom/lecture.mp4',
      );
      expect(
        SentryConfig.scrubPersonalPaths(
          'Failed reading /Users/mentor/Movies/Zoom/lecture.mp4',
        ),
        'Failed reading /Users/<redacted>/Movies/Zoom/lecture.mp4',
      );
      expect(
        SentryConfig.scrubPersonalPaths(
          r'Failed reading C:\Users\Mentor\Videos\part1.mp4',
        ),
        r'Failed reading C:\Users\<redacted>\Videos\part1.mp4',
      );
    });
  });

  group('FfmpegService error & log parsing', () {
    test('does not misclassify FFmpeg build configuration -Werror as error', () {
      const configLine =
          'configuration: --prefix=/usr --optflags="-Wall -Werror=format-security"';
      expect(FfmpegService.classifyStderrLine(configLine), LogLevel.output);
    });

    test('extractFriendlyError detects disk space error even before stats lines',
        () {
      const stderrLines = [
        '[vost#0:0/copy] Error submitting a packet to the muxer: No space left on device',
        '[out#0/segment] Task finished with error code: -28 (No space left on device)',
        '[out#0/segment] Error writing trailer: No space left on device',
        '[out#0/segment] video:27849KiB audio:6008KiB muxing overhead: unknown',
        'frame=15176 fps=5156 q=-1.0 Lsize=N/A time=00:10:07.12',
        'Conversion failed!',
      ];

      final friendly = FfmpegService.extractFriendlyError(stderrLines, 228);
      expect(friendly, contains('Not enough free disk space'));
      expect(friendly, contains('No space left on device'));
    });
  });

  group('FfmpegService.buildConcatListContent', () {
    test('handles spaces, Arabic paths, and single quotes safely', () {
      final content = FfmpegService.buildConcatListContent([
        "/home/mahabu/Zoom/محاضرة رقم 1.mp4",
        "/home/mahabu/Zoom/Mentor's Session 2.mp4",
      ]);

      expect(
        content,
        "file '/home/mahabu/Zoom/محاضرة رقم 1.mp4'\n"
        "file '/home/mahabu/Zoom/Mentor'\\''s Session 2.mp4'\n",
      );
    });

    test('normalizes Windows backslashes to forward slashes', () {
      final content = FfmpegService.buildConcatListContent(
        [r"C:\Users\Mentor\Zoom\Part 1.mp4"],
        isWindows: true,
      );

      expect(content, "file 'C:/Users/Mentor/Zoom/Part 1.mp4'\n");
    });
  });

  group('POSIX df parsing, macOS 2-file FFmpeg cache, SHA-256 & URLs', () {
    test('parseDfAvailableBytes handles standard and space-containing mounts',
        () {
      const macStandard = '''
Filesystem   1024-blocks      Used Available Capacity Mounted on
/dev/disk3s5   482797652 210345000 250000000    46%   /System/Volumes/Data
''';
      expect(
        FfmpegService.parseDfAvailableBytes(macStandard, blockSize: 1024),
        250000000 * 1024,
      );

      const macSpacesInSourceAndMount = '''
Filesystem                        1024-blocks      Used Available Capacity Mounted on
//mentor@nas.local/Zoom Archive     976762584 512345678 464416906    53%   /Volumes/Zoom Archive
''';
      expect(
        FfmpegService.parseDfAvailableBytes(
          macSpacesInSourceAndMount,
          blockSize: 1024,
        ),
        464416906 * 1024,
      );

      const macAutoHome = '''
Filesystem    1024-blocks Used Available Capacity Mounted on
map auto_home           0    0         0   100%   /System/Volumes/Data/home
''';
      expect(
        FfmpegService.parseDfAvailableBytes(macAutoHome, blockSize: 1024),
        0,
      );

      expect(FfmpegService.parseDfAvailableBytes('', blockSize: 1), isNull);
    });

    test(
        'inspectPendingDownload scales 2-file macOS progress smoothly without jumping backward',
        () async {
      final tempBin = await Directory.systemTemp.createTemp('hettat_dl_test_');
      try {
        final cacheDir = Directory(p.join(tempBin.path, '.download_cache'));
        await cacheDir.create(recursive: true);

        final downloader = FfmpegDownloader();
        final ffmpegZip = File(p.join(cacheDir.path, 'ffmpeg-macos.zip'));
        final ffprobeZip = File(p.join(cacheDir.path, 'ffprobe-macos.zip'));

        // 1. Halfway through file 1 (500 / 1000 bytes) -> 20%, totalBytes unknown yet
        await ffmpegZip.writeAsBytes(List<int>.filled(500, 1));
        await File('${ffmpegZip.path}.total').writeAsString('1000');

        final step1 = downloader.inspectPendingDownload(
          targetBinDir: tempBin,
          isWindowsOverride: false,
          isMacOSOverride: true,
        );
        expect(step1, isNotNull);
        expect(step1!.downloadedBytes, 500);
        expect(step1.totalBytes, isNull);
        expect(step1.progress, closeTo(0.20, 0.001));

        // 2. File 1 finished (1000 / 1000 bytes + .done), file 2 not started -> 40%
        await ffmpegZip.writeAsBytes(List<int>.filled(1000, 1));
        await File('${ffmpegZip.path}.done').writeAsString('ok');

        final step2 = downloader.inspectPendingDownload(
          targetBinDir: tempBin,
          isWindowsOverride: false,
          isMacOSOverride: true,
        );
        expect(step2, isNotNull);
        expect(step2!.downloadedBytes, 1000);
        expect(step2.totalBytes, isNull);
        expect(step2.progress, closeTo(0.40, 0.001));

        // 3. Halfway through file 2 (500 / 1000 bytes) -> 60%, combined total 2000 known
        await ffprobeZip.writeAsBytes(List<int>.filled(500, 2));
        await File('${ffprobeZip.path}.total').writeAsString('1000');

        final step3 = downloader.inspectPendingDownload(
          targetBinDir: tempBin,
          isWindowsOverride: false,
          isMacOSOverride: true,
        );
        expect(step3, isNotNull);
        expect(step3!.downloadedBytes, 1500);
        expect(step3.totalBytes, 2000);
        expect(step3.progress, closeTo(0.60, 0.001));
      } finally {
        await tempBin.delete(recursive: true);
      }
    });

    test('parseSha256Sidecar, buildSha256SidecarUri, and computeFileSha256 verify exact digest',
        () async {
      const sampleSidecar =
          '1f66e9a690a7f1c9e60b012379f8869c11818d1797f45b21dbb2f2564ba61ae1  ffmpeg.zip\n';
      expect(
        FfmpegDownloader.parseSha256Sidecar(sampleSidecar),
        '1f66e9a690a7f1c9e60b012379f8869c11818d1797f45b21dbb2f2564ba61ae1',
      );

      expect(
        FfmpegDownloader.buildSha256SidecarUri(
          'https://ffmpeg.martin-riedl.de/download/macos/arm64/123/ffmpeg.zip?mirror=eu',
        ).toString(),
        'https://ffmpeg.martin-riedl.de/download/macos/arm64/123/ffmpeg.zip.sha256?mirror=eu',
      );

      final tempDir = await Directory.systemTemp.createTemp('hettat_sha_');
      try {
        final f = File(p.join(tempDir.path, 'hello.txt'));
        await f.writeAsBytes(utf8.encode('hettat-macos'));
        // Exact SHA-256 of UTF-8 "hettat-macos" (`printf 'hettat-macos' | sha256sum`):
        const expectedDigest =
            '5df41027f59fc293af9e48e80f61a94b16543b1cf48f9962ce95f71c2b292dbd';
        final actual = await FfmpegDownloader.computeFileSha256(f);
        expect(actual, expectedDigest);
      } finally {
        await tempDir.delete(recursive: true);
      }
    });

    test(
        'transient .sha256 HTTP 503 preserves cached zips while SHA-256 mismatch wipes cache',
        () async {
      final tempBin = await Directory.systemTemp.createTemp('hettat_sha_http_');
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      try {
        final ffmpegBytes = utf8.encode('fake-ffmpeg-archive-bytes');
        final ffprobeBytes = utf8.encode('fake-ffprobe-archive-bytes');

        final tmpA = File(p.join(tempBin.path, 'ref_a'));
        final tmpB = File(p.join(tempBin.path, 'ref_b'));
        await tmpA.writeAsBytes(ffmpegBytes);
        await tmpB.writeAsBytes(ffprobeBytes);
        final ffmpegSha = await FfmpegDownloader.computeFileSha256(tmpA);
        final ffprobeSha = await FfmpegDownloader.computeFileSha256(tmpB);
        await tmpA.delete();
        await tmpB.delete();

        var archiveFetches = 0;
        var shaMode = '503'; // '503' -> 'valid' -> 'mismatch'

        server.listen((req) async {
          final path = req.uri.path;
          if (path == '/v1/ffmpeg.zip') {
            archiveFetches++;
            req.response.statusCode = HttpStatus.ok;
            req.response.contentLength = ffmpegBytes.length;
            req.response.add(ffmpegBytes);
          } else if (path == '/v1/ffprobe.zip') {
            archiveFetches++;
            req.response.statusCode = HttpStatus.ok;
            req.response.contentLength = ffprobeBytes.length;
            req.response.add(ffprobeBytes);
          } else if (path.endsWith('.sha256')) {
            if (shaMode == '503') {
              req.response.statusCode = HttpStatus.serviceUnavailable;
              req.response.write('temporary outage');
            } else if (shaMode == 'mismatch') {
              req.response.statusCode = HttpStatus.ok;
              req.response.write('${'0' * 64}  archive.zip\n');
            } else {
              req.response.statusCode = HttpStatus.ok;
              final sha =
                  path.contains('ffmpeg.zip') ? ffmpegSha : ffprobeSha;
              req.response.write('$sha  archive.zip\n');
            }
          } else {
            req.response.statusCode = HttpStatus.notFound;
          }
          await req.response.close();
        });

        final base = 'http://${server.address.address}:${server.port}';
        final downloader = FfmpegDownloader();
        final cacheDir = Directory(p.join(tempBin.path, '.download_cache'));

        // 1. Transient 503 on `.sha256` fails WITHOUT wiping the downloaded zips
        await expectLater(
          downloader.downloadAndVerifyMacOSArchivesForTesting(
            targetBinDir: tempBin,
            ffmpegUrl: '$base/v1/ffmpeg.zip',
            ffprobeUrl: '$base/v1/ffprobe.zip',
            onProgress: (_, _) {},
          ),
          throwsA(isA<FfmpegException>()),
        );
        expect(archiveFetches, 2);
        expect(
          await File(p.join(cacheDir.path, 'ffmpeg-macos.zip.done')).exists(),
          isTrue,
        );
        expect(
          await File(p.join(cacheDir.path, 'ffprobe-macos.zip.done')).exists(),
          isTrue,
        );

        // 2. Retrying once `.sha256` recovers reuses cached zips (0 extra archive downloads!)
        shaMode = 'valid';
        await downloader.downloadAndVerifyMacOSArchivesForTesting(
          targetBinDir: tempBin,
          ffmpegUrl: '$base/v1/ffmpeg.zip',
          ffprobeUrl: '$base/v1/ffprobe.zip',
          onProgress: (_, _) {},
        );
        expect(archiveFetches, 2);

        // 3. Actual SHA-256 mismatch wipes `.download_cache` so bad `.done` files cannot stick
        shaMode = 'mismatch';
        await expectLater(
          downloader.downloadAndVerifyMacOSArchivesForTesting(
            targetBinDir: tempBin,
            ffmpegUrl: '$base/v1/ffmpeg.zip',
            ffprobeUrl: '$base/v1/ffprobe.zip',
            onProgress: (_, _) {},
          ),
          throwsA(isA<FfmpegException>()),
        );
        expect(await cacheDir.exists(), isFalse);
      } finally {
        await server.close(force: true);
        if (await tempBin.exists()) {
          await tempBin.delete(recursive: true);
        }
      }
    });

    test(
        'cross-release redirect change aborts stale 206 stream and restarts cleanly from byte 0',
        () async {
      final tempBin = await Directory.systemTemp.createTemp('hettat_redir_');
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      try {
        final v2Ffmpeg = utf8.encode('NEW-RELEASE-V2-FFMPEG-CLEAN-ARCHIVE');
        final v2Ffprobe = utf8.encode('NEW-RELEASE-V2-FFPROBE-CLEAN-ARCHIVE');

        final tmpA = File(p.join(tempBin.path, 'v2_a'));
        final tmpB = File(p.join(tempBin.path, 'v2_b'));
        await tmpA.writeAsBytes(v2Ffmpeg);
        await tmpB.writeAsBytes(v2Ffprobe);
        final v2FfmpegSha = await FfmpegDownloader.computeFileSha256(tmpA);
        final v2FfprobeSha = await FfmpegDownloader.computeFileSha256(tmpB);
        await tmpA.delete();
        await tmpB.delete();

        final base = 'http://${server.address.address}:${server.port}';

        // Seed partial cache from an older `/v1/ffmpeg.zip` session ("OLD-V1-PARTIAL")
        final cacheDir = Directory(p.join(tempBin.path, '.download_cache'));
        await cacheDir.create(recursive: true);
        final partialFfmpeg = File(p.join(cacheDir.path, 'ffmpeg-macos.zip'));
        await partialFfmpeg.writeAsBytes(utf8.encode('OLD-V1-PARTIAL'));
        await File('${partialFfmpeg.path}.url')
            .writeAsString('$base/v1/ffmpeg.zip');
        await File('${partialFfmpeg.path}.total').writeAsString('100');

        var chunksSentOnStale206 = 0;
        var cleanFullGets = 0;

        server.listen((req) async {
          final path = req.uri.path;
          if (path == '/latest/ffmpeg.zip') {
            req.response.statusCode = HttpStatus.temporaryRedirect;
            req.response.headers.set(HttpHeaders.locationHeader, '/v2/ffmpeg.zip');
            await req.response.close();
            return;
          }
          if (path == '/latest/ffprobe.zip') {
            req.response.statusCode = HttpStatus.temporaryRedirect;
            req.response.headers
                .set(HttpHeaders.locationHeader, '/v2/ffprobe.zip');
            await req.response.close();
            return;
          }
          if (path == '/v2/ffmpeg.zip') {
            final range = req.headers.value(HttpHeaders.rangeHeader);
            if (range != null) {
              // Simulate upstream honoring Range on the new release URL with a slow body:
              // client must abort immediately instead of waiting to drain all 64 chunks!
              req.response.statusCode = HttpStatus.partialContent;
              req.response.bufferOutput = false;
              req.response.headers.set(
                HttpHeaders.contentRangeHeader,
                'bytes 14-1048575/1048576',
              );
              try {
                for (var i = 0; i < 64; i++) {
                  chunksSentOnStale206++;
                  req.response.add(List<int>.filled(16384, 0x41));
                  await req.response.flush();
                  await Future<void>.delayed(const Duration(milliseconds: 25));
                }
                await req.response.close();
              } catch (_) {}
              return;
            }
            cleanFullGets++;
            req.response.statusCode = HttpStatus.ok;
            req.response.contentLength = v2Ffmpeg.length;
            req.response.add(v2Ffmpeg);
            await req.response.close();
            return;
          }
          if (path == '/v2/ffprobe.zip') {
            req.response.statusCode = HttpStatus.ok;
            req.response.contentLength = v2Ffprobe.length;
            req.response.add(v2Ffprobe);
            await req.response.close();
            return;
          }
          if (path == '/v2/ffmpeg.zip.sha256') {
            req.response.statusCode = HttpStatus.ok;
            req.response.write('$v2FfmpegSha  ffmpeg.zip\n');
            await req.response.close();
            return;
          }
          if (path == '/v2/ffprobe.zip.sha256') {
            req.response.statusCode = HttpStatus.ok;
            req.response.write('$v2FfprobeSha  ffprobe.zip\n');
            await req.response.close();
            return;
          }
          req.response.statusCode = HttpStatus.notFound;
          await req.response.close();
        });

        final downloader = FfmpegDownloader();
        await downloader.downloadAndVerifyMacOSArchivesForTesting(
          targetBinDir: tempBin,
          ffmpegUrl: '$base/latest/ffmpeg.zip',
          ffprobeUrl: '$base/latest/ffprobe.zip',
          onProgress: (_, _) {},
        );
        expect(cleanFullGets, 1);
        expect(chunksSentOnStale206, lessThan(10));
      } finally {
        await server.close(force: true);
        if (await tempBin.exists()) {
          await tempBin.delete(recursive: true);
        }
      }
    });

    test('UrlOpener.buildGitHubIssueUrl uses Cmd+V on macOS and Ctrl+V elsewhere',
        () {
      final longBody = 'x' * 4000;
      final macUrl = UrlOpener.buildGitHubIssueUrl(
        title: 'Bug',
        body: longBody,
        isMacOSOverride: true,
      );
      final linuxUrl = UrlOpener.buildGitHubIssueUrl(
        title: 'Bug',
        body: longBody,
        isMacOSOverride: false,
      );

      expect(Uri.decodeQueryComponent(macUrl), contains('Cmd+V'));
      expect(Uri.decodeQueryComponent(linuxUrl), contains('Ctrl+V'));
    });
  });

  group('VideoRepository logic', () {
    late VideoRepository repo;

    setUp(() {
      repo = VideoRepository(ffmpegService: FfmpegService());
    });

    test('checkCompatibility passes for matching Zoom streams', () {
      final report = repo.checkCompatibility(const [
        VideoFile(
          path: '/tmp/a.mp4',
          fileSizeBytes: 1000,
          duration: Duration(minutes: 60),
          videoCodec: 'h264',
          audioCodec: 'aac',
          width: 1920,
          height: 1080,
          audioSampleRate: 48000,
        ),
        VideoFile(
          path: '/tmp/b.mp4',
          fileSizeBytes: 1000,
          duration: Duration(minutes: 60),
          videoCodec: 'h264',
          audioCodec: 'aac',
          width: 1920,
          height: 1080,
          audioSampleRate: 48000,
        ),
      ]);

      expect(report.isCompatible, isTrue);
      expect(report.warnings, isEmpty);
    });

    test('checkCompatibility warns on resolution and sample rate mismatch', () {
      final report = repo.checkCompatibility(const [
        VideoFile(
          path: '/tmp/a.mp4',
          fileSizeBytes: 1000,
          duration: Duration(minutes: 60),
          videoCodec: 'h264',
          audioCodec: 'aac',
          width: 1920,
          height: 1080,
          audioSampleRate: 48000,
        ),
        VideoFile(
          path: '/tmp/b.mp4',
          fileSizeBytes: 1000,
          duration: Duration(minutes: 60),
          videoCodec: 'h264',
          audioCodec: 'aac',
          width: 1280,
          height: 720,
          audioSampleRate: 44100,
        ),
      ]);

      expect(report.isCompatible, isFalse);
      expect(report.warnings.length, 2);
    });

    test('calculateSplitPlan recommends balanced count when exceeding 30m', () {
      final plan = repo.calculateSplitPlan(
        totalDuration: const Duration(hours: 3, minutes: 15), // 195m
        strategy: SplitStrategy.byPartCount,
        partCount: 6,
        maxDurationMinutes: 30,
      );

      expect(plan.estimatedPartCount, 6);
      expect(plan.exceedsSoftLimit, isTrue);
      expect(plan.recommendedBalancedCount, 7);
      expect(plan.recommendedBalancedDuration!.inMinutes, lessThanOrEqualTo(28));
    });

    test('calculateSplitPlan balancedMaxDuration produces equal parts under max',
        () {
      final plan = repo.calculateSplitPlan(
        totalDuration: const Duration(hours: 2, minutes: 15), // 135m
        strategy: SplitStrategy.balancedMaxDuration,
        partCount: 6,
        maxDurationMinutes: 30,
      );

      expect(plan.estimatedPartCount, 5);
      expect(plan.segmentDuration, const Duration(minutes: 27));
      expect(plan.exceedsSoftLimit, isFalse);
    });

    test('isTinyTailPart detects short trailing keyframe fragment', () {
      final parts = [
        for (var i = 1; i <= 6; i++)
          OutputPart(
            path: '/tmp/lecture_part_0$i.mp4',
            duration: const Duration(minutes: 30),
            fileSizeBytes: 100000,
          ),
        const OutputPart(
          path: '/tmp/lecture_part_07.mp4',
          duration: Duration(seconds: 25),
          fileSizeBytes: 5000,
        ),
      ];

      expect(
        VideoRepository.isTinyTailPart(
          parts: parts,
          targetSegmentDuration: const Duration(minutes: 30),
          requestedPartCount: 6,
        ),
        isTrue,
      );
    });
  });

  group('End-to-end FFmpeg lossless merge & split', () {
    test('merges two Arabic-named MP4s and splits them losslessly', () async {
      final service = FfmpegService();
      final tools = await service.checkAvailability();
      if (!tools.isReady) {
        return;
      }

      final repo = VideoRepository(ffmpegService: service);
      final tempDir = await Directory.systemTemp.createTemp('hettat_e2e_');

      try {
        final fileA = p.join(tempDir.path, 'محاضرة جزء 1.mp4');
        final fileB = p.join(tempDir.path, 'محاضرة جزء 2.mp4');
        final outDir = p.join(tempDir.path, 'output');

        // Generate two 4-second synthetic H.264 + AAC clips with 1s keyframes.
        for (final target in [fileA, fileB]) {
          final res = await Process.run('ffmpeg', [
            '-y',
            '-f',
            'lavfi',
            '-i',
            'color=c=blue:s=320x240:d=4',
            '-f',
            'lavfi',
            '-i',
            'anullsrc=r=48000:cl=stereo',
            '-t',
            '4',
            '-c:v',
            'libx264',
            '-g',
            '25',
            '-c:a',
            'aac',
            target,
          ]);
          expect(res.exitCode, 0, reason: 'Synthetic clip generation failed');
        }

        final probedA = await repo.probeVideo(fileA);
        final probedB = await repo.probeVideo(fileB);

        final result = await repo.executeWorkflow(
          mode: WorkflowMode.mergeAndSplit,
          inputFiles: [probedA, probedB],
          outputDirectory: outDir,
          outputPrefix: 'workshop',
          splitStrategy: SplitStrategy.byPartCount,
          partCount: 2,
          maxDurationMinutes: 30,
          keepMergedFile: true,
          autoMergeTinyTail: true,
          onLog: (_, _) {},
          onProgress: (_, _) {},
        );

        expect(result.mergedFile, isNotNull);
        expect(result.mergedFile!.duration.inSeconds, inInclusiveRange(7, 9));
        expect(result.outputParts.length, greaterThanOrEqualTo(2));
        for (final part in result.outputParts) {
          expect(await File(part.path).exists(), isTrue);
          expect(part.fileSizeBytes, greaterThan(0));
        }
      } finally {
        await tempDir.delete(recursive: true);
      }
    });
  });
}
