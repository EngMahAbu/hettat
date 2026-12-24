import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:hettat/core/platform/url_opener.dart';
import 'package:hettat/core/utils/formatters.dart';
import 'package:hettat/ui/features/workspace/view_models/hettat_view_model.dart';

class ResultsPanel extends StatelessWidget {
  const ResultsPanel({super.key, required this.viewModel});

  final HettatViewModel viewModel;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final error = viewModel.errorMessage;
    final result = viewModel.lastResult;

    if (error == null && result == null) {
      return const SizedBox.shrink();
    }

    if (error != null && result == null) {
      return Card(
        color: scheme.errorContainer.withValues(alpha: 0.25),
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(Icons.error_outline_rounded, color: scheme.error),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Something went wrong',
                      style: theme.textTheme.titleSmall?.copyWith(
                        color: scheme.error,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(error, style: theme.textTheme.bodySmall),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 8,
                      runSpacing: 6,
                      children: [
                        TextButton.icon(
                          onPressed: viewModel.openConsole,
                          icon: const Icon(Icons.terminal_rounded, size: 16),
                          label: const Text('Inspect Console Log'),
                          style: TextButton.styleFrom(
                            visualDensity: VisualDensity.compact,
                          ),
                        ),
                        TextButton.icon(
                          onPressed: () async {
                            final report = viewModel.buildDiagnosticReport();
                            await Clipboard.setData(
                              ClipboardData(text: report),
                            );
                            final url = UrlOpener.buildGitHubIssueUrl(
                              title: 'Bug: ${error.split('\n').first}',
                              body: report,
                            );
                            await UrlOpener.openUrl(url);
                            if (!context.mounted) return;
                            ScaffoldMessenger.of(context).showSnackBar(
                              const SnackBar(
                                content: Text(
                                  'Opened GitHub Issues (full report copied to clipboard)',
                                ),
                                duration: Duration(seconds: 3),
                              ),
                            );
                          },
                          icon: const Icon(Icons.bug_report_outlined, size: 16),
                          label: const Text('Report on GitHub'),
                          style: TextButton.styleFrom(
                            visualDensity: VisualDensity.compact,
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      );
    }

    final res = result!;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              children: [
                const Icon(
                  Icons.check_circle_rounded,
                  color: Colors.greenAccent,
                  size: 20,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'Ready to Upload',
                    style: theme.textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                FilledButton.tonalIcon(
                  onPressed: viewModel.openOutputFolder,
                  icon: const Icon(Icons.folder_open_rounded, size: 18),
                  label: Text(
                    Platform.isMacOS ? 'Open in Finder' : 'Open Folder',
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Text(
              'Output: ${Formatters.duration(res.totalOutputDuration)}  •  ${Formatters.fileSize(res.totalOutputSizeBytes)}  (Input: ${Formatters.duration(res.totalInputDuration)})',
              style: theme.textTheme.bodySmall?.copyWith(
                color: scheme.onSurfaceVariant,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),

            if (res.hasTinyTail) ...[
              const SizedBox(height: 12),
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: Colors.amber.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: Colors.amber.withValues(alpha: 0.5)),
                ),
                child: Row(
                  children: [
                    const Icon(Icons.warning_amber_rounded,
                        color: Colors.amber, size: 20),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        'Last part (${res.outputParts.last.fileName}) is only ${Formatters.duration(res.outputParts.last.duration)} due to keyframe alignment.',
                        style: theme.textTheme.bodySmall,
                      ),
                    ),
                    const SizedBox(width: 8),
                    FilledButton.tonal(
                      onPressed:
                          viewModel.isProcessing ? null : viewModel.mergeTinyTail,
                      style: FilledButton.styleFrom(
                        visualDensity: VisualDensity.compact,
                      ),
                      child: const Text('Merge into previous'),
                    ),
                  ],
                ),
              ),
            ],

            const SizedBox(height: 12),

            if (res.mergedFile != null) ...[
              _OutputRow(
                icon: Icons.movie_creation_outlined,
                fileName: res.mergedFile!.fileName,
                duration: Formatters.duration(res.mergedFile!.duration),
                size: Formatters.fileSize(res.mergedFile!.fileSizeBytes),
                badge: 'Merged',
              ),
              if (res.outputParts.isNotEmpty) const Divider(height: 16),
            ],

            ...res.outputParts.map(
              (part) => Padding(
                padding: const EdgeInsets.only(bottom: 6),
                child: _OutputRow(
                  icon: Icons.video_file_outlined,
                  fileName: part.fileName,
                  duration: Formatters.duration(part.duration),
                  size: Formatters.fileSize(part.fileSizeBytes),
                  badge: part.isTinyTail ? 'Short tail' : null,
                  isWarning: part.isTinyTail,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _OutputRow extends StatelessWidget {
  const _OutputRow({
    required this.icon,
    required this.fileName,
    required this.duration,
    required this.size,
    this.badge,
    this.isWarning = false,
  });

  final IconData icon;
  final String fileName;
  final String duration;
  final String size;
  final String? badge;
  final bool isWarning;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      decoration: BoxDecoration(
        color: scheme.surfaceContainer.withValues(alpha: 0.55),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Row(
        children: [
          Icon(
            icon,
            size: 16,
            color: isWarning ? Colors.amber : scheme.primary,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              fileName,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.bodySmall?.copyWith(
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          if (badge != null) ...[
            Container(
              margin: const EdgeInsets.only(right: 8),
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
              decoration: BoxDecoration(
                color: (isWarning ? Colors.amber : scheme.primary)
                    .withValues(alpha: 0.18),
                borderRadius: BorderRadius.circular(6),
              ),
              child: Text(
                badge!,
                style: theme.textTheme.labelSmall?.copyWith(
                  color: isWarning ? Colors.amber : scheme.primary,
                ),
              ),
            ),
          ],
          Text(
            duration,
            style: theme.textTheme.labelSmall?.copyWith(
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
          const SizedBox(width: 10),
          SizedBox(
            width: 64,
            child: Text(
              size,
              textAlign: TextAlign.end,
              style: theme.textTheme.labelSmall?.copyWith(
                color: scheme.onSurfaceVariant,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
