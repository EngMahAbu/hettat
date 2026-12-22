import 'package:path/path.dart' as p;

import 'workflow_mode.dart';

/// Result of checking whether ffmpeg and ffprobe are available.
class ToolAvailability {
  const ToolAvailability({
    required this.ffmpegAvailable,
    required this.ffprobeAvailable,
    this.ffmpegPath,
    this.ffprobePath,
    this.ffmpegVersion,
    this.errorMessage,
  });

  final bool ffmpegAvailable;
  final bool ffprobeAvailable;
  final String? ffmpegPath;
  final String? ffprobePath;
  final String? ffmpegVersion;
  final String? errorMessage;

  bool get isReady => ffmpegAvailable && ffprobeAvailable;
}

/// Compatibility report for lossless concatenation of multiple videos.
class CompatibilityReport {
  const CompatibilityReport({
    required this.isCompatible,
    required this.warnings,
  });

  final bool isCompatible;
  final List<String> warnings;

  static const compatible = CompatibilityReport(
    isCompatible: true,
    warnings: [],
  );
}

/// A single generated output video file.
class OutputPart {
  const OutputPart({
    required this.path,
    required this.duration,
    required this.fileSizeBytes,
    this.isTinyTail = false,
  });

  final String path;
  final Duration duration;
  final int fileSizeBytes;
  final bool isTinyTail;

  String get fileName => p.basename(path);

  OutputPart copyWith({
    String? path,
    Duration? duration,
    int? fileSizeBytes,
    bool? isTinyTail,
  }) {
    return OutputPart(
      path: path ?? this.path,
      duration: duration ?? this.duration,
      fileSizeBytes: fileSizeBytes ?? this.fileSizeBytes,
      isTinyTail: isTinyTail ?? this.isTinyTail,
    );
  }
}

/// Summary of a completed Hettat run.
class ProcessingResult {
  const ProcessingResult({
    required this.mode,
    required this.outputDirectory,
    required this.totalInputDuration,
    required this.totalInputSizeBytes,
    this.mergedFile,
    this.outputParts = const [],
    this.targetSegmentDuration,
  });

  final WorkflowMode mode;
  final String outputDirectory;
  final Duration totalInputDuration;
  final int totalInputSizeBytes;
  final OutputPart? mergedFile;
  final List<OutputPart> outputParts;
  final Duration? targetSegmentDuration;

  bool get hasTinyTail =>
      outputParts.length >= 2 && outputParts.last.isTinyTail;

  Duration get totalOutputDuration {
    if (outputParts.isNotEmpty) {
      return outputParts.fold(Duration.zero, (sum, part) => sum + part.duration);
    }
    return mergedFile?.duration ?? Duration.zero;
  }

  int get totalOutputSizeBytes {
    if (outputParts.isNotEmpty) {
      return outputParts.fold(0, (sum, part) => sum + part.fileSizeBytes);
    }
    return mergedFile?.fileSizeBytes ?? 0;
  }

  ProcessingResult copyWith({
    OutputPart? mergedFile,
    List<OutputPart>? outputParts,
  }) {
    return ProcessingResult(
      mode: mode,
      outputDirectory: outputDirectory,
      totalInputDuration: totalInputDuration,
      totalInputSizeBytes: totalInputSizeBytes,
      mergedFile: mergedFile ?? this.mergedFile,
      outputParts: outputParts ?? this.outputParts,
      targetSegmentDuration: targetSegmentDuration,
    );
  }
}
