import 'package:desktop_drop/desktop_drop.dart';
import 'package:flutter/material.dart';
import 'package:hettat/core/utils/formatters.dart';
import 'package:hettat/domain/models/video_file.dart';
import 'package:hettat/domain/models/workflow_mode.dart';
import 'package:hettat/ui/features/workspace/view_models/hettat_view_model.dart';

class FileListPanel extends StatefulWidget {
  const FileListPanel({super.key, required this.viewModel});

  final HettatViewModel viewModel;

  @override
  State<FileListPanel> createState() => _FileListPanelState();
}

class _FileListPanelState extends State<FileListPanel> {
  bool _isDragging = false;

  // Tracks smooth swap animation when reordering via Up/Down arrows.
  int _swapToken = 0;
  final Map<String, double> _swapStartOffsets = {};

  void _animateSwap(int indexA, int indexB, VoidCallback performMove) {
    final files = widget.viewModel.inputFiles;
    if (indexA < 0 ||
        indexB < 0 ||
        indexA >= files.length ||
        indexB >= files.length) {
      return;
    }
    final pathA = files[indexA].path;
    final pathB = files[indexB].path;
    final direction = indexB > indexA ? 1.0 : -1.0;

    setState(() {
      _swapToken++;
      _swapStartOffsets
        ..clear()
        ..[pathA] = -direction * 0.85
        ..[pathB] = direction * 0.85;
    });
    performMove();
  }

  Widget _buildReorderableList(BuildContext context) {
    final vm = widget.viewModel;
    final files = vm.inputFiles;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;

    return ReorderableListView.builder(
      padding: const EdgeInsets.all(8),
      buildDefaultDragHandles: false,
      itemCount: files.length,
      onReorderItem: (oldIndex, newIndex) {
        _swapStartOffsets.clear();
        vm.reorderFiles(oldIndex, newIndex);
      },
      proxyDecorator: (child, index, animation) {
        return AnimatedBuilder(
          animation: animation,
          builder: (context, _) {
            final t = Curves.easeInOut.transform(animation.value);
            return Material(
              color: Colors.transparent,
              child: Transform.scale(
                scale: 1.0 + (0.015 * t),
                child: Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(10),
                      boxShadow: [
                        BoxShadow(
                          color: Colors.black.withValues(alpha: 0.35 * t),
                          blurRadius: 14 * t,
                          offset: Offset(0, 6 * t),
                        ),
                      ],
                    ),
                    child: _VideoCard(
                      file: files[index],
                      index: index,
                      totalCount: files.length,
                      mode: vm.mode,
                      isProcessing: vm.isProcessing,
                      isDragged: true,
                      onMoveUp: () {},
                      onMoveDown: () {},
                      onRemove: () {},
                    ),
                  ),
                ),
              ),
            );
          },
        );
      },
      itemBuilder: (context, index) {
        final file = files[index];
        final startOffsetY = _swapStartOffsets[file.path] ?? 0.0;

        Widget card = Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: _VideoCard(
            file: file,
            index: index,
            totalCount: files.length,
            mode: vm.mode,
            isProcessing: vm.isProcessing,
            isDragged: false,
            onMoveUp: () => _animateSwap(
              index,
              index - 1,
              () => vm.moveFileUp(index),
            ),
            onMoveDown: () => _animateSwap(
              index,
              index + 1,
              () => vm.moveFileDown(index),
            ),
            onRemove: () => vm.removeFile(index),
          ),
        );

        if (startOffsetY != 0.0) {
          card = TweenAnimationBuilder<double>(
            key: ValueKey('${file.path}_$_swapToken'),
            tween: Tween<double>(begin: startOffsetY, end: 0.0),
            duration: const Duration(milliseconds: 220),
            curve: Curves.easeOutCubic,
            builder: (context, dy, child) => FractionalTranslation(
              translation: Offset(0, dy),
              child: child,
            ),
            child: card,
          );
        }

        return KeyedSubtree(
          key: ValueKey(file.path),
          child: Theme(
            data: theme.copyWith(colorScheme: scheme),
            child: card,
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final vm = widget.viewModel;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final files = vm.inputFiles;

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Icon(Icons.video_library_rounded,
                    size: 20, color: scheme.primary),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    vm.mode == WorkflowMode.splitOnly
                        ? 'Input Recording'
                        : 'Input Recordings',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                if (files.isNotEmpty)
                  TextButton.icon(
                    onPressed: vm.isProcessing ? null : vm.clearFiles,
                    icon: const Icon(Icons.delete_sweep_outlined, size: 18),
                    label: const Text('Clear'),
                  ),
                const SizedBox(width: 6),
                FilledButton.tonalIcon(
                  onPressed: vm.isProcessing ? null : vm.pickFiles,
                  icon: const Icon(Icons.add_rounded, size: 18),
                  label: Text(
                    vm.mode == WorkflowMode.splitOnly
                        ? 'Select Video'
                        : 'Add Videos',
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            if (!vm.compatibility.isCompatible) ...[
              Container(
                padding: const EdgeInsets.all(12),
                margin: const EdgeInsets.only(bottom: 12),
                decoration: BoxDecoration(
                  color: Colors.amber.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: Colors.amber.withValues(alpha: 0.5)),
                ),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Icon(Icons.warning_amber_rounded,
                        color: Colors.amber, size: 20),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Stream compatibility warning',
                            style: theme.textTheme.labelLarge?.copyWith(
                              color: Colors.amber,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          const SizedBox(height: 4),
                          ...vm.compatibility.warnings.map(
                            (w) => Padding(
                              padding: const EdgeInsets.only(bottom: 2),
                              child: Text(w, style: theme.textTheme.bodySmall),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ],
            Expanded(
              child: DropTarget(
                onDragEntered: (_) => setState(() => _isDragging = true),
                onDragExited: (_) => setState(() => _isDragging = false),
                onDragDone: (detail) {
                  setState(() => _isDragging = false);
                  final paths = detail.files.map((f) => f.path).toList();
                  vm.addFilePaths(
                    paths,
                    replaceExisting: vm.mode == WorkflowMode.splitOnly,
                  );
                },
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 150),
                  decoration: BoxDecoration(
                    color: _isDragging
                        ? scheme.primary.withValues(alpha: 0.08)
                        : scheme.surfaceContainer.withValues(alpha: 0.45),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(
                      color: _isDragging
                          ? scheme.primary
                          : scheme.outlineVariant.withValues(alpha: 0.35),
                      width: _isDragging ? 2 : 1,
                    ),
                  ),
                  child: vm.isProbing && files.isEmpty
                      ? const Center(child: CircularProgressIndicator())
                      : files.isEmpty
                          ? _EmptyDropState(
                              mode: vm.mode,
                              onPick: vm.pickFiles,
                            )
                          : ClipRRect(
                              borderRadius: BorderRadius.circular(11),
                              child: _LocalOverlayHost(
                                listenable: vm,
                                builder: _buildReorderableList,
                              ),
                            ),
                ),
              ),
            ),
            if (files.isNotEmpty) ...[
              const SizedBox(height: 12),
              Row(
                children: [
                  Text(
                    '${files.length} ${files.length == 1 ? 'file' : 'files'}',
                    style: theme.textTheme.labelLarge,
                  ),
                  const Spacer(),
                  Text(
                    'Total: ${Formatters.duration(vm.totalInputDuration)}  •  ${Formatters.fileSize(vm.totalInputSizeBytes)}',
                    style: theme.textTheme.labelLarge?.copyWith(
                      color: scheme.primary,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _LocalOverlayHost extends StatefulWidget {
  const _LocalOverlayHost({
    required this.listenable,
    required this.builder,
  });

  final Listenable listenable;
  final WidgetBuilder builder;

  @override
  State<_LocalOverlayHost> createState() => _LocalOverlayHostState();
}

class _LocalOverlayHostState extends State<_LocalOverlayHost> {
  late final OverlayEntry _entry;

  @override
  void initState() {
    super.initState();
    _entry = OverlayEntry(
      builder: (context) => ListenableBuilder(
        listenable: widget.listenable,
        builder: (context, _) => widget.builder(context),
      ),
    );
  }

  @override
  void didUpdateWidget(covariant _LocalOverlayHost oldWidget) {
    super.didUpdateWidget(oldWidget);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        _entry.markNeedsBuild();
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    return Overlay(initialEntries: [_entry]);
  }
}

class _VideoCard extends StatelessWidget {
  const _VideoCard({
    required this.file,
    required this.index,
    required this.totalCount,
    required this.mode,
    required this.isProcessing,
    required this.isDragged,
    required this.onMoveUp,
    required this.onMoveDown,
    required this.onRemove,
  });

  final VideoFile file;
  final int index;
  final int totalCount;
  final WorkflowMode mode;
  final bool isProcessing;
  final bool isDragged;
  final VoidCallback onMoveUp;
  final VoidCallback onMoveDown;
  final VoidCallback onRemove;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;

    return Container(
      decoration: BoxDecoration(
        color: isDragged
            ? scheme.surfaceContainerHigh
            : scheme.surfaceContainerLow,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(
          color: isDragged
              ? scheme.primary.withValues(alpha: 0.85)
              : scheme.outlineVariant.withValues(alpha: 0.35),
          width: isDragged ? 1.5 : 1,
        ),
      ),
      child: ListTile(
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 12,
          vertical: 4,
        ),
        leading: mode == WorkflowMode.splitOnly
            ? CircleAvatar(
                radius: 16,
                backgroundColor: scheme.primary.withValues(alpha: 0.15),
                child: Icon(
                  Icons.movie_outlined,
                  size: 18,
                  color: scheme.primary,
                ),
              )
            : ReorderableDragStartListener(
                index: index,
                enabled: !isProcessing,
                child: MouseRegion(
                  cursor: isDragged
                      ? SystemMouseCursors.grabbing
                      : SystemMouseCursors.grab,
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        Icons.drag_indicator_rounded,
                        size: 18,
                        color: scheme.onSurfaceVariant,
                      ),
                      const SizedBox(width: 4),
                      CircleAvatar(
                        radius: 13,
                        backgroundColor: scheme.primary.withValues(alpha: 0.16),
                        child: Text(
                          '${index + 1}',
                          style: theme.textTheme.labelMedium?.copyWith(
                            color: scheme.primary,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
        title: Text(
          file.fileName,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: theme.textTheme.bodyMedium?.copyWith(
            fontWeight: FontWeight.w600,
          ),
        ),
        subtitle: Padding(
          padding: const EdgeInsets.only(top: 4),
          child: Wrap(
            spacing: 8,
            runSpacing: 4,
            children: [
              _MetaBadge(
                icon: Icons.schedule_rounded,
                label: Formatters.duration(file.duration),
              ),
              _MetaBadge(
                icon: Icons.sd_storage_outlined,
                label: Formatters.fileSize(file.fileSizeBytes),
              ),
              _MetaBadge(
                icon: Icons.info_outline_rounded,
                label: file.codecSummary,
              ),
            ],
          ),
        ),
        trailing: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (totalCount > 1) ...[
              IconButton(
                tooltip: 'Move up',
                icon: const Icon(Icons.arrow_upward_rounded, size: 18),
                onPressed: isProcessing || index == 0 ? null : onMoveUp,
              ),
              IconButton(
                tooltip: 'Move down',
                icon: const Icon(Icons.arrow_downward_rounded, size: 18),
                onPressed:
                    isProcessing || index == totalCount - 1 ? null : onMoveDown,
              ),
            ],
            IconButton(
              tooltip: 'Remove',
              icon: const Icon(Icons.close_rounded, size: 18),
              onPressed: isProcessing ? null : onRemove,
            ),
          ],
        ),
      ),
    );
  }
}

class _EmptyDropState extends StatelessWidget {
  const _EmptyDropState({required this.mode, required this.onPick});

  final WorkflowMode mode;
  final VoidCallback onPick;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return InkWell(
      onTap: onPick,
      borderRadius: BorderRadius.circular(12),
      child: Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                Icons.file_upload_outlined,
                size: 42,
                color: scheme.primary.withValues(alpha: 0.8),
              ),
              const SizedBox(height: 12),
              Text(
                mode == WorkflowMode.splitOnly
                    ? 'Drop an MP4 recording here'
                    : 'Drop Zoom MP4 recordings here',
                style: theme.textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.w600,
                ),
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 6),
              Text(
                'or click to browse • supports spaces & Arabic paths',
                style: theme.textTheme.bodySmall?.copyWith(
                  color: scheme.onSurfaceVariant,
                ),
                textAlign: TextAlign.center,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _MetaBadge extends StatelessWidget {
  const _MetaBadge({required this.icon, required this.label});

  final IconData icon;
  final String label;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: 13, color: scheme.onSurfaceVariant),
        const SizedBox(width: 4),
        Text(
          label,
          style: theme.textTheme.labelSmall?.copyWith(
            color: scheme.onSurfaceVariant,
            fontFeatures: const [FontFeature.tabularFigures()],
          ),
        ),
      ],
    );
  }
}
