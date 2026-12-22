import 'package:path/path.dart' as p;

/// Metadata for a probed video file.
class VideoFile {
  const VideoFile({
    required this.path,
    required this.fileSizeBytes,
    required this.duration,
    this.videoCodec,
    this.audioCodec,
    this.width,
    this.height,
    this.frameRate,
    this.audioSampleRate,
    this.audioChannels,
  });

  final String path;
  final int fileSizeBytes;
  final Duration duration;
  final String? videoCodec;
  final String? audioCodec;
  final int? width;
  final int? height;
  final double? frameRate;
  final int? audioSampleRate;
  final int? audioChannels;

  String get fileName => p.basename(path);

  String get resolutionLabel {
    if (width != null && height != null) {
      return '$width×$height';
    }
    return 'Unknown resolution';
  }

  String get codecSummary {
    final parts = <String>[];
    if (videoCodec != null && videoCodec!.isNotEmpty) {
      parts.add(videoCodec!.toUpperCase());
    }
    if (width != null && height != null) {
      parts.add('${width}x$height');
    }
    if (audioCodec != null && audioCodec!.isNotEmpty) {
      final audio = audioSampleRate != null
          ? '${audioCodec!.toUpperCase()} ${(audioSampleRate! / 1000).toStringAsFixed(0)}kHz'
          : audioCodec!.toUpperCase();
      parts.add(audio);
    }
    return parts.isEmpty ? 'MP4' : parts.join(' • ');
  }
}
