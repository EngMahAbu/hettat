import 'package:flutter/material.dart';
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
            width: 480,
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
                            color: isReady ? Colors.greenAccent : scheme.error,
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
                            onPressed: viewModel.init,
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
                            color: scheme.onSurfaceVariant,
                          ),
                        ),
                      ],
                      if (!isReady && tools?.errorMessage != null) ...[
                        const SizedBox(height: 6),
                        Text(
                          tools!.errorMessage!,
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: scheme.error,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),

                const SizedBox(height: 18),

                // Appearance Section
                Text(
                  'Appearance',
                  style: theme.textTheme.labelLarge?.copyWith(
                    color: scheme.primary,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 6),
                SwitchListTile.adaptive(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Dark Mode'),
                  subtitle: const Text(
                    'Syncs app theme and native Linux window title bar',
                  ),
                  value: viewModel.themeMode == ThemeMode.dark,
                  onChanged: (_) => viewModel.toggleTheme(),
                ),

                const SizedBox(height: 12),

                // Splitting Defaults Section
                Text(
                  'Splitting Defaults',
                  style: theme.textTheme.labelLarge?.copyWith(
                    color: scheme.primary,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 6),
                SwitchListTile.adaptive(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Auto-merge tiny trailing part'),
                  subtitle: const Text(
                    'Lossless splitting cuts on keyframes, which can occasionally leave a short few-second file at the end. Keep this on to merge it back into the last part automatically.',
                  ),
                  value: viewModel.autoMergeTinyTail,
                  onChanged: viewModel.isProcessing
                      ? null
                      : viewModel.setAutoMergeTinyTail,
                ),
              ],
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
