import 'dart:io';

import 'package:hettat/core/utils/formatters.dart';
import 'package:hettat/domain/models/console_log_entry.dart';
import 'package:hettat/domain/models/processing_result.dart';
import 'package:hettat/domain/models/video_file.dart';
import 'package:hettat/domain/models/workflow_mode.dart';
import 'package:path/path.dart' as p;

/// Generates and exports structured Markdown bug reports with system info and logs.
class DiagnosticReport {
  DiagnosticReport._();

  static String buildMarkdown({
    required ToolAvailability? toolAvailability,
    required WorkflowMode mode,
    required SplitStrategy splitStrategy,
    required int partCount,
    required int maxDurationMinutes,
    required List<VideoFile> inputFiles,
    required String? errorMessage,
    required List<ConsoleLogEntry> logs,
  }) {
    final buf = StringBuffer()
      ..writeln('# Hettat Bug Report')
      ..writeln()
      ..writeln('## Environment')
      ..writeln('- **App Version:** 1.1.0')
      ..writeln(
        '- **OS:** ${Platform.operatingSystem} (${Platform.operatingSystemVersion})',
      )
      ..writeln(
        '- **FFmpeg:** ${toolAvailability?.ffmpegVersion ?? 'Not detected'}',
      )
      ..writeln('- **Timestamp:** ${DateTime.now().toIso8601String()}')
      ..writeln()
      ..writeln('## Session State')
      ..writeln('- **Mode:** ${mode.label}')
      ..writeln('- **Split Strategy:** ${splitStrategy.label}')
      ..writeln(
        '- **Part Count / Max Minutes:** $partCount parts / $maxDurationMinutes min',
      )
      ..writeln('- **Input Files (${inputFiles.length}):**');

    for (var i = 0; i < inputFiles.length; i++) {
      final f = inputFiles[i];
      buf.writeln(
        '  ${i + 1}. `${f.fileName}` — ${Formatters.duration(f.duration)}, ${Formatters.fileSize(f.fileSizeBytes)} (${f.codecSummary})',
      );
    }

    if (errorMessage != null && errorMessage.isNotEmpty) {
      buf
        ..writeln()
        ..writeln('## Error Message')
        ..writeln('```')
        ..writeln(errorMessage)
        ..writeln('```');
    }

    buf
      ..writeln()
      ..writeln('## Console Logs (${logs.length} lines)')
      ..writeln('```text');

    for (final entry in logs) {
      buf.writeln(
        '${Formatters.timestamp(entry.timestamp)} [${entry.level.name.toUpperCase()}] ${entry.message}',
      );
    }
    buf.writeln('```');
    return buf.toString();
  }

  static Future<String> saveToFile(
    String content, {
    String? preferredDirectory,
  }) async {
    final dirPath = preferredDirectory != null &&
            await Directory(preferredDirectory).exists()
        ? preferredDirectory
        : Directory.systemTemp.path;
    final stamp = DateTime.now()
        .toIso8601String()
        .replaceAll(':', '-')
        .split('.')
        .first;
    final filePath = p.join(dirPath, 'hettat_bug_report_$stamp.md');
    await File(filePath).writeAsString(content);
    return filePath;
  }
}
