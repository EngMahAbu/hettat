import 'package:desktop_drop/desktop_drop.dart';
import 'package:flutter/material.dart';
import 'package:hettat/core/utils/formatters.dart';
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
                Icon(Icons.video_library_rounded, size: 20, color: scheme.primary),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    vm.mode == WorkflowMode.splitOnly
                        ? 'Input Recording'
                        : 'Input Recordings (in order)',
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
                    vm.mode == WorkflowMode.splitOnly ? 'Select Video' : 'Add Videos',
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
                          : ReorderableListView.builder(
                              padding: const EdgeInsets.all(8),
                              buildDefaultDragHandles: false,
                              itemCount: files.length,
                              onReorderItem: vm.reorderFiles,
                              itemBuilder: (context, index) {
                                final file = files[index];
                                return Container(
                                  key: ValueKey(file.path),
                                  margin: const EdgeInsets.only(bottom: 8),
                                  decoration: BoxDecoration(
                                    color: scheme.surfaceContainerLow,
                                    borderRadius: BorderRadius.circular(10),
                                    border: Border.all(
                                      color: scheme.outlineVariant
                                          .withValues(alpha: 0.35),
                                    ),
                                  ),
                                  child: ListTile(
                                    contentPadding: const EdgeInsets.symmetric(
                                      horizontal: 12,
                                      vertical: 4,
                                    ),
                                    leading: vm.mode == WorkflowMode.splitOnly
                                        ? CircleAvatar(
                                            radius: 16,
                                            backgroundColor: scheme.primary
                                                .withValues(alpha: 0.15),
                                            child: Icon(
                                              Icons.movie_outlined,
                                              size: 18,
                                              color: scheme.primary,
                                            ),
                                          )
                                        : ReorderableDragStartListener(
                                            index: index,
                                            enabled: !vm.isProcessing,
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
                                                  backgroundColor: scheme.primary
                                                      .withValues(alpha: 0.16),
                                                  child: Text(
                                                    '${index + 1}',
                                                    style: theme
                                                        .textTheme.labelMedium
                                                        ?.copyWith(
                                                      color: scheme.primary,
                                                      fontWeight: FontWeight.bold,
                                                    ),
                                                  ),
                                                ),
                                              ],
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
                                            label: Formatters.fileSize(
                                                file.fileSizeBytes),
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
                                        if (files.length > 1) ...[
                                          IconButton(
                                            tooltip: 'Move up',
                                            icon: const Icon(
                                                Icons.arrow_upward_rounded,
                                                size: 18),
                                            onPressed: vm.isProcessing || index == 0
                                                ? null
                                                : () => vm.moveFileUp(index),
                                          ),
                                          IconButton(
                                            tooltip: 'Move down',
                                            icon: const Icon(
                                                Icons.arrow_downward_rounded,
                                                size: 18),
                                            onPressed: vm.isProcessing ||
                                                    index == files.length - 1
                                                ? null
                                                : () => vm.moveFileDown(index),
                                          ),
                                        ],
                                        IconButton(
                                          tooltip: 'Remove',
                                          icon: const Icon(Icons.close_rounded,
                                              size: 18),
                                          onPressed: vm.isProcessing
                                              ? null
                                              : () => vm.removeFile(index),
                                        ),
                                      ],
                                    ),
                                  ),
                                );
                              },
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
