import 'package:flutter/material.dart';
import 'package:hettat/ui/features/workspace/view_models/hettat_view_model.dart';
import 'widgets/console_drawer.dart';
import 'widgets/file_list_panel.dart';
import 'widgets/mode_selector.dart';
import 'widgets/results_panel.dart';
import 'widgets/settings_dialog.dart';
import 'widgets/settings_panel.dart';

class HettatHomeView extends StatelessWidget {
  const HettatHomeView({super.key, required this.viewModel});

  final HettatViewModel viewModel;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: viewModel,
      builder: (context, _) {
        final theme = Theme.of(context);
        final scheme = theme.colorScheme;
        final tools = viewModel.toolAvailability;

        return Scaffold(
          body: Column(
            children: [
              // Top header bar
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
                decoration: BoxDecoration(
                  color: scheme.surfaceContainerLow,
                  border: Border(
                    bottom: BorderSide(
                      color: scheme.outlineVariant.withValues(alpha: 0.35),
                    ),
                  ),
                ),
                child: Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.all(8),
                      decoration: BoxDecoration(
                        color: scheme.primary.withValues(alpha: 0.16),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Icon(
                        Icons.content_cut_rounded,
                        color: scheme.primary,
                        size: 20,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Hettat',
                          style: theme.textTheme.titleLarge?.copyWith(
                            fontWeight: FontWeight.w700,
                            letterSpacing: -0.3,
                          ),
                        ),
                        Text(
                          'Lossless Lecture Merger & Splitter',
                          style: theme.textTheme.labelSmall?.copyWith(
                            color: scheme.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(width: 24),
                    Expanded(
                      child: Center(
                        child: ModeSelector(
                          selectedMode: viewModel.mode,
                          onSelected: viewModel.setMode,
                          enabled: !viewModel.isProcessing,
                        ),
                      ),
                    ),
                    const SizedBox(width: 12),
                    if (tools != null && !tools.isReady) ...[
                      Tooltip(
                        message: tools.errorMessage ?? 'FFmpeg missing',
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 6,
                          ),
                          decoration: BoxDecoration(
                            color: scheme.error.withValues(alpha: 0.14),
                            borderRadius: BorderRadius.circular(20),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                Icons.error_rounded,
                                size: 14,
                                color: scheme.error,
                              ),
                              const SizedBox(width: 6),
                              Text(
                                'FFmpeg Missing',
                                style: theme.textTheme.labelSmall?.copyWith(
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                    ],
                    Badge(
                      isLabelVisible: viewModel.unreadIssuesCount > 0,
                      label: Text('${viewModel.unreadIssuesCount}'),
                      child: OutlinedButton.icon(
                        onPressed: viewModel.toggleConsole,
                        icon: Icon(
                          Icons.terminal_rounded,
                          size: 16,
                          color: viewModel.isConsoleOpen ? scheme.primary : null,
                        ),
                        label: const Text('Console'),
                        style: OutlinedButton.styleFrom(
                          visualDensity: VisualDensity.compact,
                          side: viewModel.isConsoleOpen
                              ? BorderSide(color: scheme.primary)
                              : null,
                        ),
                      ),
                    ),
                    const SizedBox(width: 6),
                    IconButton(
                      tooltip: viewModel.themeMode == ThemeMode.dark
                          ? 'Switch to light theme'
                          : 'Switch to dark theme',
                      onPressed: viewModel.toggleTheme,
                      icon: Icon(
                        viewModel.themeMode == ThemeMode.dark
                            ? Icons.light_mode_outlined
                            : Icons.dark_mode_outlined,
                      ),
                    ),
                    IconButton(
                      tooltip: 'Settings',
                      onPressed: () {
                        showDialog<void>(
                          context: context,
                          builder: (_) => SettingsDialog(viewModel: viewModel),
                        );
                      },
                      icon: const Icon(Icons.settings_outlined),
                    ),
                  ],
                ),
              ),

              // Missing FFmpeg banner
              if (tools != null && !tools.isReady)
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 20,
                    vertical: 10,
                  ),
                  color: scheme.errorContainer,
                  child: Row(
                    children: [
                      Icon(Icons.warning_rounded,
                          color: scheme.onErrorContainer),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          'ffmpeg / ffprobe were not found. Install FFmpeg and restart Hettat.',
                          style: TextStyle(color: scheme.onErrorContainer),
                        ),
                      ),
                      TextButton(
                        onPressed: viewModel.init,
                        child: const Text('Retry'),
                      ),
                    ],
                  ),
                ),

              // Main responsive workspace
              Expanded(
                child: LayoutBuilder(
                  builder: (context, constraints) {
                    final isWide = constraints.maxWidth >= 900;
                    if (isWide) {
                      return Padding(
                        padding: const EdgeInsets.all(20),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Expanded(
                              flex: 11,
                              child: FileListPanel(viewModel: viewModel),
                            ),
                            const SizedBox(width: 20),
                            Expanded(
                              flex: 9,
                              child: SingleChildScrollView(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.stretch,
                                  children: [
                                    SettingsPanel(viewModel: viewModel),
                                    if (viewModel.lastResult != null ||
                                        viewModel.errorMessage != null) ...[
                                      const SizedBox(height: 16),
                                      ResultsPanel(viewModel: viewModel),
                                    ],
                                  ],
                                ),
                              ),
                            ),
                          ],
                        ),
                      );
                    }

                    return SingleChildScrollView(
                      padding: const EdgeInsets.all(16),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          SizedBox(
                            height: 320,
                            child: FileListPanel(viewModel: viewModel),
                          ),
                          const SizedBox(height: 16),
                          SettingsPanel(viewModel: viewModel),
                          if (viewModel.lastResult != null ||
                              viewModel.errorMessage != null) ...[
                            const SizedBox(height: 16),
                            ResultsPanel(viewModel: viewModel),
                          ],
                        ],
                      ),
                    );
                  },
                ),
              ),

              // Collapsible Console Drawer (hidden by default)
              ConsoleDrawer(viewModel: viewModel),
            ],
          ),
        );
      },
    );
  }
}
