import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:hettat/core/platform/url_opener.dart';
import 'package:hettat/ui/features/workspace/view_models/hettat_view_model.dart';

class SettingsDialog extends StatelessWidget {
  const SettingsDialog({super.key, required this.viewModel});

  final HettatViewModel viewModel;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: viewModel,
      builder: (context, _) {
        final theme = Theme.of(context);
        final scheme = theme.colorScheme;
        final tools = viewModel.toolAvailability;
        final isReady = tools?.isReady ?? false;

        return AlertDialog(
          title: Row(
            children: [
              Icon(Icons.settings_outlined, color: scheme.primary, size: 22),
              const SizedBox(width: 10),
              const Text('Settings'),
            ],
          ),
          content: SizedBox(
            width: 500,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  // FFmpeg Engine Section
                  Text(
                    'FFmpeg Engine',
                    style: theme.textTheme.labelLarge?.copyWith(
                      color: scheme.primary,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: scheme.surfaceContainer.withValues(alpha: 0.65),
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(
                        color: scheme.outlineVariant.withValues(alpha: 0.35),
                      ),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Icon(
                              isReady
                                  ? Icons.check_circle_rounded
                                  : Icons.error_rounded,
                              size: 18,
                              color: isReady
                                  ? Colors.greenAccent
                                  : scheme.error,
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                isReady
                                    ? 'FFmpeg & FFprobe Ready'
                                    : 'FFmpeg or FFprobe Missing',
                                style: theme.textTheme.bodyMedium?.copyWith(
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                            TextButton.icon(
                              onPressed: viewModel.isDownloadingFfmpeg
                                  ? null
                                  : viewModel.recheckTools,
                              icon: const Icon(Icons.refresh_rounded, size: 16),
                              label: const Text('Re-check'),
                              style: TextButton.styleFrom(
                                visualDensity: VisualDensity.compact,
                              ),
                            ),
                          ],
                        ),
                        if (tools?.ffmpegVersion != null) ...[
                          const SizedBox(height: 6),
                          Text(
                            tools!.ffmpegVersion!,
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: scheme.onSurfaceVariant,
                            ),
                          ),
                        ],
                        if (tools?.ffmpegPath != null) ...[
                          const SizedBox(height: 4),
                          Text(
                            'ffmpeg: ${tools!.ffmpegPath}',
                            style: theme.textTheme.labelSmall?.copyWith(
                              fontFamily: 'monospace',
                              fontFamilyFallback: const [
                                'SF Mono',
                                'Menlo',
                                'Consolas',
                                'Liberation Mono',
                                'Courier New',
                              ],
                              color: scheme.onSurfaceVariant,
                            ),
                          ),
                        ],
                        if (tools?.ffprobePath != null) ...[
                          const SizedBox(height: 2),
                          Text(
                            'ffprobe: ${tools!.ffprobePath}',
                            style: theme.textTheme.labelSmall?.copyWith(
                              fontFamily: 'monospace',
                              fontFamilyFallback: const [
                                'SF Mono',
                                'Menlo',
                                'Consolas',
                                'Liberation Mono',
                                'Courier New',
                              ],
                              color: scheme.onSurfaceVariant,
                            ),
                          ),
                        ],
                        if (!isReady) ...[
                          if (viewModel.isDownloadingFfmpeg ||
                              viewModel.isFfmpegDownloadPaused) ...[
                            const SizedBox(height: 10),
                            Row(
                              children: [
                                Expanded(
                                  child: Text(
                                    viewModel.ffmpegDownloadStatus,
                                    style: theme.textTheme.bodySmall?.copyWith(
                                      fontWeight: FontWeight.w500,
                                    ),
                                  ),
                                ),
                                Text(
                                  '${(viewModel.ffmpegDownloadProgress * 100).round()}%',
                                  style: theme.textTheme.labelSmall?.copyWith(
                                    color: scheme.primary,
                                    fontFeatures: const [
                                      FontFeature.tabularFigures(),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 6),
                            ClipRRect(
                              borderRadius: BorderRadius.circular(4),
                              child: LinearProgressIndicator(
                                value: (viewModel.ffmpegDownloadProgress > 0 ||
                                        viewModel.isFfmpegDownloadPaused)
                                    ? viewModel.ffmpegDownloadProgress
                                    : null,
                                minHeight: 6,
                              ),
                            ),
                            const SizedBox(height: 8),
                            Row(
                              mainAxisAlignment: MainAxisAlignment.end,
                              children: [
                                if (viewModel.isFfmpegDownloadPaused)
                                  FilledButton.tonalIcon(
                                    onPressed: viewModel.downloadFfmpeg,
                                    icon: const Icon(
                                      Icons.play_arrow_rounded,
                                      size: 16,
                                    ),
                                    label: const Text('Resume'),
                                    style: FilledButton.styleFrom(
                                      visualDensity: VisualDensity.compact,
                                    ),
                                  )
                                else if (viewModel.ffmpegDownloadProgress < 0.80)
                                  OutlinedButton.icon(
                                    onPressed: viewModel.pauseFfmpegDownload,
                                    icon: const Icon(
                                      Icons.pause_rounded,
                                      size: 16,
                                    ),
                                    label: const Text('Pause'),
                                    style: OutlinedButton.styleFrom(
                                      visualDensity: VisualDensity.compact,
                                    ),
                                  ),
                                const SizedBox(width: 8),
                                TextButton.icon(
                                  onPressed: viewModel.cancelFfmpegDownload,
                                  icon: const Icon(
                                    Icons.close_rounded,
                                    size: 16,
                                  ),
                                  label: const Text('Cancel'),
                                  style: TextButton.styleFrom(
                                    foregroundColor: scheme.error,
                                    visualDensity: VisualDensity.compact,
                                  ),
                                ),
                              ],
                            ),
                          ] else ...[
                            const SizedBox(height: 8),
                            Text(
                              'Hettat needs FFmpeg and FFprobe to merge and split videos losslessly. Click below to download and set them up automatically — no restart required.',
                              style: theme.textTheme.bodySmall?.copyWith(
                                color: scheme.onSurfaceVariant,
                              ),
                            ),
                            if (viewModel.ffmpegDownloadError != null) ...[
                              const SizedBox(height: 6),
                              Text(
                                viewModel.ffmpegDownloadError!,
                                style: theme.textTheme.bodySmall?.copyWith(
                                  color: scheme.error,
                                ),
                              ),
                            ],
                            const SizedBox(height: 10),
                            FilledButton.icon(
                              onPressed: viewModel.downloadFfmpeg,
                              icon: const Icon(
                                Icons.download_rounded,
                                size: 18,
                              ),
                              label: const Text('Download FFmpeg'),
                            ),
                          ],
                        ],
                      ],
                    ),
                  ),

                  const SizedBox(height: 18),

                  // Appearance Section (System / Light / Dark)
                  Text(
                    'Appearance',
                    style: theme.textTheme.labelLarge?.copyWith(
                      color: scheme.primary,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 8),
                  SegmentedButton<ThemeMode>(
                    segments: const [
                      ButtonSegment<ThemeMode>(
                        value: ThemeMode.system,
                        label: Text('System'),
                        icon: Icon(Icons.brightness_auto_outlined, size: 17),
                      ),
                      ButtonSegment<ThemeMode>(
                        value: ThemeMode.light,
                        label: Text('Light'),
                        icon: Icon(Icons.light_mode_outlined, size: 17),
                      ),
                      ButtonSegment<ThemeMode>(
                        value: ThemeMode.dark,
                        label: Text('Dark'),
                        icon: Icon(Icons.dark_mode_outlined, size: 17),
                      ),
                    ],
                    selected: {viewModel.themeMode},
                    onSelectionChanged: (set) =>
                        viewModel.setThemeMode(set.first),
                    showSelectedIcon: false,
                  ),

                  const SizedBox(height: 18),

                  // Splitting Defaults Section (clean row without hover highlight)
                  Text(
                    'Splitting Defaults',
                    style: theme.textTheme.labelLarge?.copyWith(
                      color: scheme.primary,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.center,
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Auto-merge tiny trailing part',
                              style: theme.textTheme.bodyMedium?.copyWith(
                                fontWeight: FontWeight.w500,
                              ),
                            ),
                            const SizedBox(height: 3),
                            Text(
                              'Lossless splitting cuts on keyframes, which can occasionally leave a short few-second file at the end. Keep this on to merge it back into the last part automatically.',
                              style: theme.textTheme.bodySmall?.copyWith(
                                color: scheme.onSurfaceVariant,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 12),
                      Switch.adaptive(
                        value: viewModel.autoMergeTinyTail,
                        onChanged: viewModel.isProcessing
                            ? null
                            : viewModel.setAutoMergeTinyTail,
                      ),
                    ],
                  ),

                  const SizedBox(height: 18),

                  // Bug Report & Diagnostics Section
                  Text(
                    'Troubleshooting',
                    style: theme.textTheme.labelLarge?.copyWith(
                      color: scheme.primary,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.center,
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Automatic crash reporting (Sentry)',
                              style: theme.textTheme.bodyMedium?.copyWith(
                                fontWeight: FontWeight.w500,
                              ),
                            ),
                            const SizedBox(height: 3),
                            Text(
                              'Sends anonymous crash traces with local usernames redacted to help fix bugs faster.',
                              style: theme.textTheme.bodySmall?.copyWith(
                                color: scheme.onSurfaceVariant,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 12),
                      Switch.adaptive(
                        value: viewModel.crashReportingEnabled,
                        onChanged: viewModel.setCrashReportingEnabled,
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Text(
                    'Export a Markdown bug report with your OS info, FFmpeg version, active settings, and console logs.',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                  const SizedBox(height: 10),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      FilledButton.tonalIcon(
                        onPressed: () async {
                          final report = viewModel.buildDiagnosticReport();
                          await Clipboard.setData(ClipboardData(text: report));
                          final url = UrlOpener.buildGitHubIssueUrl(
                            title: viewModel.errorMessage != null
                                ? 'Bug: ${viewModel.errorMessage!.split('\n').first}'
                                : 'Bug report',
                            body: report,
                          );
                          await UrlOpener.openUrl(url);
                          if (!context.mounted) return;
                          ScaffoldMessenger.of(context).showSnackBar(
                            const SnackBar(
                              content: Text(
                                'Opened GitHub Issues (full report also copied to clipboard)',
                              ),
                              duration: Duration(seconds: 3),
                            ),
                          );
                        },
                        icon: const Icon(Icons.open_in_new_rounded, size: 17),
                        label: const Text('Report on GitHub'),
                      ),
                      OutlinedButton.icon(
                        onPressed: () {
                          final report = viewModel.buildDiagnosticReport();
                          Clipboard.setData(ClipboardData(text: report));
                          ScaffoldMessenger.of(context).showSnackBar(
                            const SnackBar(
                              content: Text('Bug report copied to clipboard'),
                              duration: Duration(seconds: 2),
                            ),
                          );
                        },
                        icon: const Icon(Icons.bug_report_outlined, size: 17),
                        label: const Text('Copy Report'),
                      ),
                      OutlinedButton.icon(
                        onPressed: () async {
                          final path = await viewModel.saveDiagnosticReport();
                          if (!context.mounted) return;
                          ScaffoldMessenger.of(context).showSnackBar(
                            SnackBar(
                              content: Text('Saved bug report to $path'),
                              duration: const Duration(seconds: 3),
                            ),
                          );
                        },
                        icon: const Icon(Icons.save_alt_rounded, size: 17),
                        label: const Text('Save (.md)'),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
          actions: [
            FilledButton(
              onPressed: () => Navigator.of(context).pop(),
              child: const Text('Close'),
            ),
          ],
        );
      },
    );
  }
}
