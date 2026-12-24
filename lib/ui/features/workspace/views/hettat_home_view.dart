import 'dart:io';
import 'dart:ui';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:hettat/core/platform/window_theme_sync.dart';
import 'package:hettat/ui/features/workspace/view_models/hettat_view_model.dart';
import 'widgets/console_drawer.dart';
import 'widgets/file_list_panel.dart';
import 'widgets/mode_selector.dart';
import 'widgets/results_panel.dart';
import 'widgets/settings_dialog.dart';
import 'widgets/settings_panel.dart';

class HettatHomeView extends StatefulWidget {
  const HettatHomeView({super.key, required this.viewModel});

  final HettatViewModel viewModel;

  @override
  State<HettatHomeView> createState() => _HettatHomeViewState();
}

class _HettatHomeViewState extends State<HettatHomeView> {
  late final AppLifecycleListener _lifecycleListener;
  bool _isSettingsOpen = false;

  @override
  void initState() {
    super.initState();
    WindowThemeSync.listenOpenSettings(_openSettings);
    _lifecycleListener = AppLifecycleListener(
      onExitRequested: () async {
        await widget.viewModel.prepareForAppExit();
        return AppExitResponse.exit;
      },
    );
  }

  @override
  void dispose() {
    WindowThemeSync.listenOpenSettings(null);
    _lifecycleListener.dispose();
    super.dispose();
  }

  Future<void> _openSettings() async {
    if (!mounted || _isSettingsOpen) return;
    _isSettingsOpen = true;
    try {
      await showDialog<void>(
        context: context,
        builder: (_) => SettingsDialog(viewModel: widget.viewModel),
      );
    } finally {
      _isSettingsOpen = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final viewModel = widget.viewModel;
    final settingsShortcut = Platform.isMacOS
        ? const SingleActivator(LogicalKeyboardKey.comma, meta: true)
        : const SingleActivator(LogicalKeyboardKey.comma, control: true);

    return CallbackShortcuts(
      bindings: <ShortcutActivator, VoidCallback>{
        settingsShortcut: _openSettings,
      },
      child: Focus(
        autofocus: true,
        child: ListenableBuilder(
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
                    padding: const EdgeInsets.symmetric(
                      horizontal: 20,
                      vertical: 12,
                    ),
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
                            message:
                                'FFmpeg not found — click to open Settings and install',
                            child: Material(
                              color: Colors.transparent,
                              child: InkWell(
                                borderRadius: BorderRadius.circular(20),
                                onTap: _openSettings,
                                child: Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 10,
                                    vertical: 6,
                                  ),
                                  decoration: BoxDecoration(
                                    color: scheme.error.withValues(alpha: 0.14),
                                    borderRadius: BorderRadius.circular(20),
                                    border: Border.all(
                                      color:
                                          scheme.error.withValues(alpha: 0.35),
                                    ),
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
                                        style:
                                            theme.textTheme.labelSmall?.copyWith(
                                          fontWeight: FontWeight.w600,
                                          color: scheme.error,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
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
                              color: viewModel.isConsoleOpen
                                  ? scheme.primary
                                  : null,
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
                          tooltip: 'Settings',
                          onPressed: _openSettings,
                          icon: const Icon(Icons.settings_outlined),
                        ),
                      ],
                    ),
                  ),

                  // Main responsive workspace
                  Expanded(
                    child: LayoutBuilder(
                      builder: (context, constraints) {
                        final isWide = constraints.maxWidth >= 900;
                        final hasResults = viewModel.lastResult != null ||
                            viewModel.errorMessage != null;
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
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.stretch,
                                    children: [
                                      Expanded(
                                        child: SettingsPanel(
                                          viewModel: viewModel,
                                          fillHeight: true,
                                        ),
                                      ),
                                      if (hasResults) ...[
                                        const SizedBox(height: 12),
                                        ConstrainedBox(
                                          constraints: BoxConstraints(
                                            maxHeight:
                                                (constraints.maxHeight - 40) *
                                                    0.42,
                                          ),
                                          child: SingleChildScrollView(
                                            child: ResultsPanel(
                                              viewModel: viewModel,
                                            ),
                                          ),
                                        ),
                                      ],
                                    ],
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
        ),
      ),
    );
  }
}
