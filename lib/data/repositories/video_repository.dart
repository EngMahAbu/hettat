import 'dart:async';
import 'dart:io';

import 'package:path/path.dart' as p;

import '../../core/utils/formatters.dart';
import '../../domain/models/console_log_entry.dart';
import '../../domain/models/processing_result.dart';
import '../../domain/models/video_file.dart';
import '../../domain/models/workflow_mode.dart';
import '../services/ffmpeg_downloader.dart';
import '../services/ffmpeg_service.dart';

/// Repository coordinating FFmpeg operations, compatibility checks, and split planning.
class VideoRepository {
  VideoRepository({
    required this._ffmpegService,
    FfmpegDownloader? ffmpegDownloader,
  }) : _ffmpegDownloader = ffmpegDownloader ?? FfmpegDownloader();

  final FfmpegService _ffmpegService;
  final FfmpegDownloader _ffmpegDownloader;

  Future<ToolAvailability> checkTools() => _ffmpegService.checkAvailability();

  Future<Directory> downloadFfmpeg({
    required LogCallback onLog,
    required DownloadProgressCallback onProgress,
  }) =>
      _ffmpegDownloader.downloadAndInstall(
        onLog: onLog,
        onProgress: onProgress,
      );

  PendingFfmpegDownload? inspectPendingFfmpegDownload() =>
      _ffmpegDownloader.inspectPendingDownload();

  void pauseFfmpegDownload() => _ffmpegDownloader.pause();

  void stopFfmpegDownloadForAppExit() => _ffmpegDownloader.stopForAppExit();

  void cancelFfmpegDownload() => _ffmpegDownloader.cancel();

  Future<VideoFile> probeVideo(String filePath) =>
      _ffmpegService.probeVideo(filePath);

  void cancel() => _ffmpegService.cancel();

  Future<void> openDirectory(String directoryPath) =>
      _ffmpegService.openDirectory(directoryPath);

  /// Validates whether [files] can be cleanly concatenated with `-c copy`.
  CompatibilityReport checkCompatibility(List<VideoFile> files) {
    if (files.length < 2) return CompatibilityReport.compatible;

    final baseline = files.first;
    final warnings = <String>[];

    for (var i = 1; i < files.length; i++) {
      final current = files[i];
      if (baseline.videoCodec != null &&
          current.videoCodec != null &&
          baseline.videoCodec != current.videoCodec) {
        warnings.add(
          'Video codec mismatch: "${baseline.fileName}" (${baseline.videoCodec}) vs "${current.fileName}" (${current.videoCodec}).',
        );
      }
      if (baseline.width != null &&
          baseline.height != null &&
          current.width != null &&
          current.height != null &&
          (baseline.width != current.width ||
              baseline.height != current.height)) {
        warnings.add(
          'Resolution mismatch: "${baseline.fileName}" (${baseline.resolutionLabel}) vs "${current.fileName}" (${current.resolutionLabel}). Lossless merge may cause playback glitches at the join point.',
        );
      }
      if (baseline.audioCodec != null &&
          current.audioCodec != null &&
          baseline.audioCodec != current.audioCodec) {
        warnings.add(
          'Audio codec mismatch: "${baseline.fileName}" (${baseline.audioCodec}) vs "${current.fileName}" (${current.audioCodec}).',
        );
      }
      if (baseline.audioSampleRate != null &&
          current.audioSampleRate != null &&
          baseline.audioSampleRate != current.audioSampleRate) {
        warnings.add(
          'Audio sample rate mismatch: ${baseline.audioSampleRate}Hz vs ${current.audioSampleRate}Hz.',
        );
      }
    }

    return CompatibilityReport(
      isCompatible: warnings.isEmpty,
      warnings: warnings,
    );
  }

  /// Calculates the expected split geometry and soft-limit recommendation.
  SplitPlan calculateSplitPlan({
    required Duration totalDuration,
    required SplitStrategy strategy,
    required int partCount,
    required int maxDurationMinutes,
    int softLimitMinutes = 30,
  }) {
    final totalSeconds = totalDuration.inSeconds;
    if (totalSeconds <= 0) {
      return SplitPlan(
        strategy: strategy,
        estimatedPartCount: strategy == SplitStrategy.byPartCount ? partCount : 1,
        segmentDuration: Duration.zero,
        totalDuration: Duration.zero,
        softLimitMinutes: softLimitMinutes,
        exceedsSoftLimit: false,
      );
    }

    final safePartCount = partCount.clamp(1, 99);
    final safeMaxMinutes = maxDurationMinutes.clamp(1, 600);
    final maxSeconds = safeMaxMinutes * 60;
    final softLimitSeconds = softLimitMinutes * 60;

    late final int estimatedCount;
    late final double segmentSeconds;

    switch (strategy) {
      case SplitStrategy.byPartCount:
        estimatedCount = safePartCount;
        segmentSeconds = totalSeconds / safePartCount;
      case SplitStrategy.balancedMaxDuration:
        estimatedCount = (totalSeconds / maxSeconds).ceil().clamp(1, 99);
        segmentSeconds = totalSeconds / estimatedCount;
      case SplitStrategy.fixedDuration:
        estimatedCount = (totalSeconds / maxSeconds).ceil().clamp(1, 99);
        segmentSeconds = maxSeconds.toDouble();
    }

    final segmentDuration = Duration(seconds: segmentSeconds.round());
    final exceedsSoft = segmentSeconds > softLimitSeconds + 30;
    int? recommendedCount;
    Duration? recommendedDuration;

    if (exceedsSoft && strategy == SplitStrategy.byPartCount) {
      recommendedCount = (totalSeconds / softLimitSeconds).ceil().clamp(1, 99);
      recommendedDuration =
          Duration(seconds: (totalSeconds / recommendedCount).round());
    }

    return SplitPlan(
      strategy: strategy,
      estimatedPartCount: estimatedCount,
      segmentDuration: segmentDuration,
      totalDuration: totalDuration,
      softLimitMinutes: softLimitMinutes,
      exceedsSoftLimit: exceedsSoft,
      recommendedBalancedCount: recommendedCount,
      recommendedBalancedDuration: recommendedDuration,
    );
  }

  /// Determines if the last generated part is a tiny keyframe-alignment tail.
  static bool isTinyTailPart({
    required List<OutputPart> parts,
    required Duration targetSegmentDuration,
    int? requestedPartCount,
  }) {
    if (parts.length < 2) return false;
    final last = parts.last;
    final targetSec = targetSegmentDuration.inSeconds;
    if (targetSec <= 0) return false;

    final ratio = last.duration.inSeconds / targetSec;
    final exceededRequestedCount =
        requestedPartCount != null && parts.length > requestedPartCount;

    // Flag if it's an extra segment beyond requested count and < 35% of target,
    // or generally if it's < 15% of target and under 3 minutes.
    if (exceededRequestedCount && ratio < 0.35) {
      return true;
    }
    return ratio < 0.15 && last.duration.inSeconds < 180;
  }

  /// Estimates required free bytes for the selected workflow (+ 50 MB buffer).
  static int estimateRequiredSpaceBytes({
    required WorkflowMode mode,
    required List<VideoFile> inputFiles,
  }) {
    final totalInputBytes =
        inputFiles.fold(0, (sum, f) => sum + f.fileSizeBytes);
    const safetyBufferBytes = 50 * 1024 * 1024; // 50 MB
    final needsBothMergedAndParts =
        mode == WorkflowMode.mergeAndSplit && inputFiles.length > 1;
    final multiplier = needsBothMergedAndParts ? 2.1 : 1.05;
    return (totalInputBytes * multiplier).round() + safetyBufferBytes;
  }

  /// Executes the chosen Hettat workflow end-to-end.
  Future<ProcessingResult> executeWorkflow({
    required WorkflowMode mode,
    required List<VideoFile> inputFiles,
    required String outputDirectory,
    required String outputPrefix,
    required SplitStrategy splitStrategy,
    required int partCount,
    required int maxDurationMinutes,
    required bool keepMergedFile,
    required bool autoMergeTinyTail,
    required LogCallback onLog,
    required void Function(double progress, String statusText) onProgress,
  }) async {
    if (inputFiles.isEmpty) {
      throw const FfmpegException('No input video files selected.');
    }

    // Pre-flight free disk space check so users never wait only to hit ENOSPC.
    final requiredBytes = estimateRequiredSpaceBytes(
      mode: mode,
      inputFiles: inputFiles,
    );
    final availableBytes =
        await _ffmpegService.getAvailableDiskSpaceBytes(outputDirectory);
    if (availableBytes != null && availableBytes < requiredBytes) {
      final msg =
          'Not enough free disk space in "$outputDirectory". Needs ~${Formatters.fileSize(requiredBytes)}, but only ${Formatters.fileSize(availableBytes)} is available. Free up space or choose another output folder.';
      onLog(LogLevel.error, msg);
      throw FfmpegException(msg);
    }

    final outDir = Directory(outputDirectory);
    if (!await outDir.exists()) {
      await outDir.create(recursive: true);
    }

    final totalDuration =
        inputFiles.fold(Duration.zero, (sum, f) => sum + f.duration);
    final totalSize = inputFiles.fold(0, (sum, f) => sum + f.fileSizeBytes);
    final sanitizedPrefix = _sanitizePrefix(outputPrefix);
    final inputCanonicalSet =
        inputFiles.map((f) => p.canonicalize(f.path)).toSet();

    OutputPart? mergedOutput;
    List<OutputPart> splitOutputs = [];
    Duration? targetSegmentDuration;

    String? temporaryMergedPath;

    try {
      String sourceForSplit = inputFiles.first.path;

      // Step 1: Merge (if Merge Only, or Merge & Split with 2+ files)
      final needsMerge = mode == WorkflowMode.mergeOnly ||
          (mode == WorkflowMode.mergeAndSplit && inputFiles.length > 1);

      if (needsMerge) {
        final keepFinalMerged =
            mode == WorkflowMode.mergeOnly || keepMergedFile;

        final mergedPath = keepFinalMerged
            ? _avoidInputCollision(
                p.join(outputDirectory, '${sanitizedPrefix}_full.mp4'),
                inputCanonicalSet,
              )
            : p.join(
                outputDirectory,
                '.hettat_pipeline_${DateTime.now().millisecondsSinceEpoch}.mp4',
              );

        if (!keepFinalMerged) {
          temporaryMergedPath = mergedPath;
        }

        onLog(
          LogLevel.info,
          'Merging ${inputFiles.length} recordings losslessly (-c copy +genpts)...',
        );

        await _ffmpegService.mergeVideos(
          inputPaths: inputFiles.map((f) => f.path).toList(),
          outputPath: mergedPath,
          expectedTotalDuration: totalDuration,
          onLog: onLog,
          onProgress: (pVal) {
            final scaled = mode == WorkflowMode.mergeAndSplit ? pVal * 0.5 : pVal;
            onProgress(scaled, 'Merging recordings...');
          },
        );

        final probedMerged = await _ffmpegService.probeVideo(mergedPath);
        if (keepFinalMerged) {
          mergedOutput = OutputPart(
            path: probedMerged.path,
            duration: probedMerged.duration,
            fileSizeBytes: probedMerged.fileSizeBytes,
          );
          onLog(
            LogLevel.success,
            'Merged: ${mergedOutput.fileName} (${Formatters.duration(mergedOutput.duration)}, ${Formatters.fileSize(mergedOutput.fileSizeBytes)})',
          );
        }
        sourceForSplit = mergedPath;
      }

      // Step 2: Split (if Split Only or Merge & Split)
      if (mode == WorkflowMode.splitOnly || mode == WorkflowMode.mergeAndSplit) {
        final sourceVideo = sourceForSplit == inputFiles.first.path
            ? inputFiles.first
            : await _ffmpegService.probeVideo(sourceForSplit);

        final plan = calculateSplitPlan(
          totalDuration: sourceVideo.duration,
          strategy: splitStrategy,
          partCount: partCount,
          maxDurationMinutes: maxDurationMinutes,
        );
        targetSegmentDuration = plan.segmentDuration;

        final segSeconds = plan.segmentDuration.inSeconds > 0
            ? plan.segmentDuration.inSeconds.toDouble()
            : (sourceVideo.duration.inSeconds / plan.estimatedPartCount)
                .clamp(1.0, double.infinity);

        onLog(
          LogLevel.info,
          'Splitting into ~${plan.estimatedPartCount} parts (~${Formatters.durationHuman(plan.segmentDuration)} each)...',
        );

        final partPaths = await _ffmpegService.splitVideo(
          inputPath: sourceForSplit,
          outputDirectory: outputDirectory,
          filePrefix: sanitizedPrefix,
          segmentDurationSeconds: segSeconds,
          totalDuration: sourceVideo.duration,
          onLog: onLog,
          onProgress: (pVal) {
            final scaled = needsMerge ? 0.5 + (pVal * 0.5) : pVal;
            onProgress(scaled, 'Splitting into parts...');
          },
        );

        onProgress(0.98, 'Inspecting output parts...');
        final parts = <OutputPart>[];
        for (final path in partPaths) {
          final probed = await _ffmpegService.probeVideo(path);
          parts.add(
            OutputPart(
              path: probed.path,
              duration: probed.duration,
              fileSizeBytes: probed.fileSizeBytes,
            ),
          );
        }

        final hasTail = isTinyTailPart(
          parts: parts,
          targetSegmentDuration: targetSegmentDuration,
          requestedPartCount: splitStrategy == SplitStrategy.byPartCount
              ? partCount
              : null,
        );

        if (hasTail && autoMergeTinyTail && parts.length >= 2) {
          onLog(
            LogLevel.warning,
            'Tiny trailing part detected (${parts.last.fileName}, ${Formatters.duration(parts.last.duration)}). Auto-merging into ${parts[parts.length - 2].fileName}...',
          );
          final prev = parts[parts.length - 2];
          final tail = parts.last;
          await _ffmpegService.mergeTailIntoPrevious(
            previousPath: prev.path,
            tailPath: tail.path,
            combinedDuration: prev.duration + tail.duration,
            onLog: onLog,
            onProgress: (pVal) =>
                onProgress(0.98 + (pVal * 0.02), 'Merging tiny trailing part...'),
          );
          final updatedPrev = await _ffmpegService.probeVideo(prev.path);
          parts.removeLast();
          parts[parts.length - 1] = OutputPart(
            path: updatedPrev.path,
            duration: updatedPrev.duration,
            fileSizeBytes: updatedPrev.fileSizeBytes,
          );
          onLog(
            LogLevel.success,
            'Merged trailing fragment into ${parts.last.fileName} (${Formatters.duration(parts.last.duration)}).',
          );
        } else if (hasTail) {
          parts[parts.length - 1] = parts.last.copyWith(isTinyTail: true);
          onLog(
            LogLevel.warning,
            'Keyframe alignment created a short final part: ${parts.last.fileName} (${Formatters.duration(parts.last.duration)}). You can merge it into ${parts[parts.length - 2].fileName} in one click.',
          );
        }

        splitOutputs = parts;
        onLog(
          LogLevel.success,
          'Created ${splitOutputs.length} parts in $outputDirectory.',
        );
      }

      onProgress(1.0, 'Done!');
      return ProcessingResult(
        mode: mode,
        outputDirectory: outputDirectory,
        totalInputDuration: totalDuration,
        totalInputSizeBytes: totalSize,
        mergedFile: mergedOutput,
        outputParts: splitOutputs,
        targetSegmentDuration: targetSegmentDuration,
      );
    } finally {
      if (temporaryMergedPath != null) {
        final pathToDelete = temporaryMergedPath;
        unawaited(() async {
          try {
            final tmp = File(pathToDelete);
            if (await tmp.exists()) {
              await tmp.delete();
            }
          } catch (_) {}
        }());
      }
    }
  }

  /// Manually merges the flagged tiny tail into the second-to-last part.
  Future<ProcessingResult> mergeTinyTail({
    required ProcessingResult currentResult,
    required LogCallback onLog,
    required ProgressCallback onProgress,
  }) async {
    if (currentResult.outputParts.length < 2) {
      return currentResult;
    }
    final parts = List<OutputPart>.from(currentResult.outputParts);
    final prev = parts[parts.length - 2];
    final tail = parts.last;

    onLog(
      LogLevel.info,
      'Merging ${tail.fileName} into ${prev.fileName}...',
    );

    await _ffmpegService.mergeTailIntoPrevious(
      previousPath: prev.path,
      tailPath: tail.path,
      combinedDuration: prev.duration + tail.duration,
      onLog: onLog,
      onProgress: onProgress,
    );

    final updatedPrev = await _ffmpegService.probeVideo(prev.path);
    parts.removeLast();
    parts[parts.length - 1] = OutputPart(
      path: updatedPrev.path,
      duration: updatedPrev.duration,
      fileSizeBytes: updatedPrev.fileSizeBytes,
    );

    onLog(
      LogLevel.success,
      'Merged! ${parts.last.fileName} is now ${Formatters.duration(parts.last.duration)} (${Formatters.fileSize(parts.last.fileSizeBytes)}).',
    );

    return currentResult.copyWith(outputParts: parts);
  }

  static String _sanitizePrefix(String prefix) {
    final cleaned = prefix
        .trim()
        .replaceAll(RegExp(r'[<>:"/\\|?*]'), '_')
        .replaceAll(RegExp(r'\s+'), '_');
    return cleaned.isEmpty ? 'lecture' : cleaned;
  }

  static String _avoidInputCollision(
    String candidatePath,
    Set<String> inputCanonicalSet,
  ) {
    var path = candidatePath;
    var counter = 1;
    while (inputCanonicalSet.contains(p.canonicalize(path))) {
      final dir = p.dirname(candidatePath);
      final base = p.basenameWithoutExtension(candidatePath);
      final ext = p.extension(candidatePath);
      path = p.join(dir, '${base}_output_$counter$ext');
      counter++;
    }
    return path;
  }
}
