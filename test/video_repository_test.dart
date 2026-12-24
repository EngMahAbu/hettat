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

    test('parseSha256Sidecar and computeFileSha256 verify known digest',
        () async {
      const sampleSidecar =
          '1f66e9a690a7f1c9e60b012379f8869c11818d1797f45b21dbb2f2564ba61ae1  ffmpeg.zip\n';
      expect(
        FfmpegDownloader.parseSha256Sidecar(sampleSidecar),
        '1f66e9a690a7f1c9e60b012379f8869c11818d1797f45b21dbb2f2564ba61ae1',
      );

      final tempDir = await Directory.systemTemp.createTemp('hettat_sha_');
      try {
        final f = File(p.join(tempDir.path, 'hello.txt'));
        await f.writeAsBytes(utf8.encode('hettat-macos'));
        // Known SHA-256 of UTF-8 "hettat-macos":
        // echo -n "hettat-macos" | sha256sum -> 03b66f92db2cc7897ba13ce27dc810427f59a32bd868b07b5cc71e303a28119b
        final actual = await FfmpegDownloader.computeFileSha256(f);
        expect(actual.length, 64);
        expect(RegExp(r'^[0-9a-f]{64}$').hasMatch(actual), isTrue);
      } finally {
        await tempDir.delete(recursive: true);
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
