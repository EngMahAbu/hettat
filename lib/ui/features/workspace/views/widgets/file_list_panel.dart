import 'dart:math' as math;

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
  static const double _cardHeight = 76.0;
  static const double _cardGap = 8.0;
  static const double _slotExtent = _cardHeight + _cardGap;
  static const double _padding = 8.0;

  bool _isDropHovered = false;
  int? _draggingIndex;
  double _dragTop = 0.0;

  void _startDrag(int index) {
    if (widget.viewModel.isProcessing ||
        widget.viewModel.mode == WorkflowMode.splitOnly) {
      return;
    }
    setState(() {
      _draggingIndex = index;
      _dragTop = _padding + index * _slotExtent;
    });
  }

  void _updateDrag(double deltaY, int itemCount, double maxScrollableHeight) {
    if (_draggingIndex == null) return;
    final maxTop = math.max(
      _padding,
      maxScrollableHeight - _cardHeight - _padding,
    );
    final nextTop = (_dragTop + deltaY).clamp(_padding, maxTop);
    final targetIndex =
        ((nextTop - _padding) / _slotExtent).round().clamp(0, itemCount - 1);

    if (targetIndex != _draggingIndex) {
      widget.viewModel.reorderFiles(_draggingIndex!, targetIndex);
      setState(() {
        _draggingIndex = targetIndex;
        _dragTop = nextTop;
      });
    } else {
      setState(() {
        _dragTop = nextTop;
      });
    }
  }

  void _endDrag() {
    if (_draggingIndex == null) return;
    setState(() {
      _draggingIndex = null;
    });
  }

  Widget _buildBoundedReorderList(BuildContext context, List<VideoFile> files) {
    final vm = widget.viewModel;

    return LayoutBuilder(
      builder: (context, constraints) {
        final contentHeight =
            _padding * 2 + files.length * _slotExtent - _cardGap;
        final stackHeight = math.max(constraints.maxHeight, contentHeight);
        // Clamp dragged card strictly within the list bounds AND visible box.
        final clampBoundaryHeight = math.max(
          _padding * 2 + _cardHeight,
          math.min(stackHeight, contentHeight),
        );

        // Render non-dragged items first, then the dragged item on top.
        final indices = List<int>.generate(files.length, (i) => i);
        if (_draggingIndex != null && _draggingIndex! < files.length) {
          indices.remove(_draggingIndex!);
          indices.add(_draggingIndex!);
        }

        return SingleChildScrollView(
          child: SizedBox(
            height: stackHeight,
            width: constraints.maxWidth,
            child: Stack(
              children: [
                for (final i in indices)
                  _buildPositionedCard(
                    file: files[i],
                    index: i,
                    totalCount: files.length,
                    vm: vm,
                    isDragged: _draggingIndex == i,
                    clampBoundaryHeight: clampBoundaryHeight,
                  ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _buildPositionedCard({
    required VideoFile file,
    required int index,
    required int totalCount,
    required HettatViewModel vm,
    required bool isDragged,
    required double clampBoundaryHeight,
  }) {
    final slotTop = _padding + index * _slotExtent;
    final top = isDragged ? _dragTop : slotTop;

    final isSplitSelected =
        vm.mode == WorkflowMode.splitOnly && vm.selectedSplitIndex == index;

    final card = _VideoCard(
      file: file,
      index: index,
      totalCount: totalCount,
      mode: vm.mode,
      isProcessing: vm.isProcessing,
      isDragged: isDragged,
      isSplitSelected: isSplitSelected,
      onSelectForSplit: () => vm.selectSplitFile(index),
      onDragStart: () => _startDrag(index),
      onDragUpdate: (dy) => _updateDrag(dy, totalCount, clampBoundaryHeight),
      onDragEnd: _endDrag,
      onMoveUp: () => vm.moveFileUp(index),
      onMoveDown: () => vm.moveFileDown(index),
      onRemove: () => vm.removeFile(index),
    );

    if (isDragged) {
      return Positioned(
        key: ValueKey(file.path),
        top: top,
        left: _padding,
        right: _padding,
        height: _cardHeight,
        child: card,
      );
    }

    return AnimatedPositioned(
      key: ValueKey(file.path),
      duration: const Duration(milliseconds: 200),
      curve: Curves.easeOutCubic,
      top: top,
      left: _padding,
      right: _padding,
      height: _cardHeight,
      child: card,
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
            if (vm.mode != WorkflowMode.splitOnly &&
                !vm.compatibility.isCompatible) ...[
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
                onDragEntered: (_) => setState(() => _isDropHovered = true),
                onDragExited: (_) => setState(() => _isDropHovered = false),
                onDragDone: (detail) {
                  setState(() => _isDropHovered = false);
                  final paths = detail.files.map((f) => f.path).toList();
                  vm.addFilePaths(
                    paths,
                    replaceExisting: vm.mode == WorkflowMode.splitOnly,
                  );
                },
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 150),
                  decoration: BoxDecoration(
                    color: _isDropHovered
                        ? scheme.primary.withValues(alpha: 0.08)
                        : scheme.surfaceContainer.withValues(alpha: 0.45),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(
                      color: _isDropHovered
                          ? scheme.primary
                          : scheme.outlineVariant.withValues(alpha: 0.35),
                      width: _isDropHovered ? 2 : 1,
                    ),
                  ),
                  child: vm.isProbing && files.isEmpty
                      ? const Center(child: CircularProgressIndicator())
                      : files.isEmpty
                          ? _EmptyDropState(
                              mode: vm.mode,
                              onPick: vm.pickFiles,
                            )
                          : _buildBoundedReorderList(context, files),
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

class _VideoCard extends StatelessWidget {
  const _VideoCard({
    required this.file,
    required this.index,
    required this.totalCount,
    required this.mode,
    required this.isProcessing,
    required this.isDragged,
    required this.isSplitSelected,
    required this.onSelectForSplit,
    required this.onDragStart,
    required this.onDragUpdate,
    required this.onDragEnd,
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
  final bool isSplitSelected;
  final VoidCallback onSelectForSplit;
  final VoidCallback onDragStart;
  final ValueChanged<double> onDragUpdate;
  final VoidCallback onDragEnd;
  final VoidCallback onMoveUp;
  final VoidCallback onMoveDown;
  final VoidCallback onRemove;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final canReorder =
        !isProcessing && mode != WorkflowMode.splitOnly && totalCount > 1;
    final isSplitMulti = mode == WorkflowMode.splitOnly && totalCount > 1;

    return GestureDetector(
      onTap: isSplitMulti && !isProcessing ? onSelectForSplit : null,
      child: AnimatedContainer(
      duration: const Duration(milliseconds: 140),
      decoration: BoxDecoration(
        color: isDragged
            ? scheme.surfaceContainerHigh
            : (isSplitMulti && isSplitSelected)
                ? scheme.primary.withValues(alpha: 0.10)
                : scheme.surfaceContainerLow,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(
          color: isDragged
              ? scheme.primary.withValues(alpha: 0.9)
              : (isSplitMulti && isSplitSelected)
                  ? scheme.primary.withValues(alpha: 0.75)
                  : scheme.outlineVariant.withValues(alpha: 0.35),
          width: (isDragged || (isSplitMulti && isSplitSelected)) ? 1.5 : 1,
        ),
        boxShadow: isDragged
            ? [
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.28),
                  blurRadius: 12,
                  offset: const Offset(0, 4),
                ),
              ]
            : null,
      ),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      child: Row(
        children: [
          if (mode == WorkflowMode.splitOnly)
            CircleAvatar(
              radius: 16,
              backgroundColor: isSplitSelected
                  ? scheme.primary.withValues(alpha: 0.22)
                  : scheme.surfaceContainerHigh,
              child: Icon(
                isSplitMulti
                    ? (isSplitSelected
                        ? Icons.radio_button_checked_rounded
                        : Icons.radio_button_unchecked_rounded)
                    : Icons.movie_outlined,
                size: 18,
                color: isSplitSelected
                    ? scheme.primary
                    : scheme.onSurfaceVariant,
              ),
            )
          else
            MouseRegion(
              cursor: canReorder
                  ? (isDragged
                      ? SystemMouseCursors.grabbing
                      : SystemMouseCursors.grab)
                  : SystemMouseCursors.basic,
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onVerticalDragStart: canReorder ? (_) => onDragStart() : null,
                onVerticalDragUpdate:
                    canReorder ? (d) => onDragUpdate(d.delta.dy) : null,
                onVerticalDragEnd: canReorder ? (_) => onDragEnd() : null,
                onVerticalDragCancel: canReorder ? onDragEnd : null,
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 2),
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
            ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  file.fileName,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 4),
                Wrap(
                  spacing: 8,
                  runSpacing: 2,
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
              ],
            ),
          ),
          const SizedBox(width: 6),
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (mode != WorkflowMode.splitOnly && totalCount > 1) ...[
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
