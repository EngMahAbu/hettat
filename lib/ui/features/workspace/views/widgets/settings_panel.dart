import 'package:flutter/material.dart';
import 'package:hettat/core/utils/formatters.dart';
import 'package:hettat/domain/models/workflow_mode.dart';
import 'package:hettat/ui/features/workspace/view_models/hettat_view_model.dart';

class SettingsPanel extends StatefulWidget {
  const SettingsPanel({super.key, required this.viewModel});

  final HettatViewModel viewModel;

  @override
  State<SettingsPanel> createState() => _SettingsPanelState();
}

class _SettingsPanelState extends State<SettingsPanel> {
  late final TextEditingController _prefixController;

  @override
  void initState() {
    super.initState();
    _prefixController = TextEditingController(
      text: widget.viewModel.outputPrefix,
    );
  }

  @override
  void dispose() {
    _prefixController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final vm = widget.viewModel;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final showSplitOptions = vm.mode != WorkflowMode.mergeOnly;
    final plan = vm.splitPlan;

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              children: [
                Icon(Icons.tune_rounded, size: 20, color: scheme.primary),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'Settings & Export',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                  decoration: BoxDecoration(
                    color: scheme.primary.withValues(alpha: 0.14),
                    borderRadius: BorderRadius.circular(20),
                  ),
                  child: Text(
                    'Lossless',
                    style: theme.textTheme.labelSmall?.copyWith(
                      color: scheme.primary,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 14),

            // Split options
            if (showSplitOptions) ...[
              Text(
                'Split Method',
                style: theme.textTheme.labelMedium?.copyWith(
                  color: scheme.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: SplitStrategy.values.map((strategy) {
                  final selected = vm.splitStrategy == strategy;
                  return ChoiceChip(
                    label: Text(strategy.label),
                    tooltip: strategy.subtitle,
                    selected: selected,
                    onSelected: vm.isProcessing
                        ? null
                        : (_) => vm.setSplitStrategy(strategy),
                  );
                }).toList(),
              ),
              const SizedBox(height: 12),

              if (vm.splitStrategy == SplitStrategy.byPartCount)
                _NumberStepperRow(
                  label: 'Number of parts',
                  valueText: '${vm.partCount} parts',
                  enabled: !vm.isProcessing,
                  onDecrement: vm.partCount > 1
                      ? () => vm.setPartCount(vm.partCount - 1)
                      : null,
                  onIncrement: vm.partCount < 99
                      ? () => vm.setPartCount(vm.partCount + 1)
                      : null,
                  quickPresets: const [2, 3, 4, 5, 6, 8],
                  selectedPreset: vm.partCount,
                  onPresetSelected: vm.setPartCount,
                  presetSuffix: '',
                )
              else
                _NumberStepperRow(
                  label: vm.splitStrategy == SplitStrategy.balancedMaxDuration
                      ? 'Max duration per part'
                      : 'Fixed chunk length',
                  valueText: '${vm.maxDurationMinutes} min',
                  enabled: !vm.isProcessing,
                  onDecrement: vm.maxDurationMinutes > 5
                      ? () => vm.setMaxDurationMinutes(vm.maxDurationMinutes - 5)
                      : null,
                  onIncrement: vm.maxDurationMinutes < 240
                      ? () => vm.setMaxDurationMinutes(vm.maxDurationMinutes + 5)
                      : null,
                  quickPresets: const [15, 20, 25, 30, 45],
                  selectedPreset: vm.maxDurationMinutes,
                  onPresetSelected: vm.setMaxDurationMinutes,
                  presetSuffix: 'm',
                ),

              const SizedBox(height: 12),

              // Live Split Preview
              if (vm.inputFiles.isNotEmpty) ...[
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: scheme.surfaceContainer.withValues(alpha: 0.7),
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
                            Icons.auto_awesome_rounded,
                            size: 16,
                            color: scheme.primary,
                          ),
                          const SizedBox(width: 6),
                          Expanded(
                            child: Text(
                              'Estimate: ~${plan.estimatedPartCount} ${plan.estimatedPartCount == 1 ? 'part' : 'parts'} × ~${Formatters.durationHuman(plan.segmentDuration)} each',
                              style: theme.textTheme.bodyMedium?.copyWith(
                                fontWeight: FontWeight.w600,
                                fontFeatures: const [FontFeature.tabularFigures()],
                              ),
                            ),
                          ),
                        ],
                      ),
                      if (plan.exceedsSoftLimit &&
                          plan.recommendedBalancedCount != null &&
                          plan.recommendedBalancedDuration != null) ...[
                        const SizedBox(height: 8),
                        Row(
                          children: [
                            Icon(
                              Icons.lightbulb_outline_rounded,
                              size: 15,
                              color: Colors.amber.shade400,
                            ),
                            const SizedBox(width: 6),
                            Expanded(
                              child: Text(
                                'Over your 30m guideline. ${plan.recommendedBalancedCount} parts keeps each ~${Formatters.durationHuman(plan.recommendedBalancedDuration!)}.',
                                style: theme.textTheme.bodySmall?.copyWith(
                                  color: scheme.onSurfaceVariant,
                                ),
                              ),
                            ),
                            const SizedBox(width: 8),
                            TextButton(
                              onPressed: vm.isProcessing
                                  ? null
                                  : vm.applyRecommendedPartCount,
                              style: TextButton.styleFrom(
                                visualDensity: VisualDensity.compact,
                              ),
                              child: Text('Use ${plan.recommendedBalancedCount}'),
                            ),
                          ],
                        ),
                      ],
                    ],
                  ),
                ),
                const SizedBox(height: 12),
              ],
            ],

            // Output Prefix
            Text(
              'Output Name Prefix',
              style: theme.textTheme.labelMedium?.copyWith(
                color: scheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 6),
            TextField(
              controller: _prefixController,
              enabled: !vm.isProcessing,
              onChanged: vm.setOutputPrefix,
              decoration: InputDecoration(
                hintText: 'lecture',
                helperText: vm.mode == WorkflowMode.mergeOnly
                    ? 'Saves as: ${_previewPrefix}_full.mp4'
                    : 'Saves as: ${_previewPrefix}_part_01.mp4, ${_previewPrefix}_part_02.mp4, ...',
              ),
            ),
            const SizedBox(height: 12),

            // Output Folder
            Text(
              'Output Folder',
              style: theme.textTheme.labelMedium?.copyWith(
                color: scheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 6),
            Row(
              children: [
                Expanded(
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 10,
                    ),
                    decoration: BoxDecoration(
                      color: scheme.surfaceContainer,
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(
                        color: scheme.outlineVariant.withValues(alpha: 0.35),
                      ),
                    ),
                    child: Text(
                      vm.outputDirectory ?? 'Auto (same folder as input)',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: vm.outputDirectory == null
                            ? scheme.onSurfaceVariant
                            : scheme.onSurface,
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                OutlinedButton.icon(
                  onPressed: vm.isProcessing ? null : vm.pickOutputDirectory,
                  icon: const Icon(Icons.folder_open_rounded, size: 18),
                  label: const Text('Browse'),
                ),
              ],
            ),

            // Optional toggles (clean rows without full-row hover highlight)
            if (vm.mode == WorkflowMode.mergeAndSplit &&
                vm.inputFiles.length > 1) ...[
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Keep merged full video',
                          style: theme.textTheme.bodyMedium?.copyWith(
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                        Text(
                          'Also save ${_previewPrefix}_full.mp4',
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: scheme.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  Switch.adaptive(
                    value: vm.keepMergedFile,
                    onChanged: vm.isProcessing ? null : vm.setKeepMergedFile,
                  ),
                ],
              ),
            ],
            if (showSplitOptions) ...[
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Flexible(
                              child: Text(
                                'Auto-merge tiny trailing part',
                                style: theme.textTheme.bodyMedium?.copyWith(
                                  fontWeight: FontWeight.w500,
                                ),
                              ),
                            ),
                            const SizedBox(width: 6),
                            Tooltip(
                              message:
                                  'Lossless splitting cuts on keyframes, which can occasionally leave a short few-second file at the end.\nWhen enabled, Hettat merges that leftover automatically into the last part.',
                              child: Icon(
                                Icons.help_outline_rounded,
                                size: 15,
                                color: scheme.onSurfaceVariant,
                              ),
                            ),
                          ],
                        ),
                        Text(
                          'Keyframe cuts can leave a short few-second leftover clip; merges it into the last part',
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: scheme.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  Switch.adaptive(
                    value: vm.autoMergeTinyTail,
                    onChanged: vm.isProcessing ? null : vm.setAutoMergeTinyTail,
                  ),
                ],
              ),
            ],

            const SizedBox(height: 14),

            // Progress & CTA
            if (vm.isProcessing) ...[
              Row(
                children: [
                  Expanded(
                    child: Text(
                      vm.statusText,
                      style: theme.textTheme.bodySmall?.copyWith(
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  Text(
                    '${(vm.progress * 100).round()}%',
                    style: theme.textTheme.labelMedium?.copyWith(
                      color: scheme.primary,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              ClipRRect(
                borderRadius: BorderRadius.circular(6),
                child: LinearProgressIndicator(
                  value: vm.progress > 0 ? vm.progress : null,
                  minHeight: 8,
                ),
              ),
              const SizedBox(height: 12),
              OutlinedButton.icon(
                onPressed: vm.cancelWorkflow,
                icon: const Icon(Icons.stop_circle_outlined, size: 18),
                label: const Text('Cancel'),
                style: OutlinedButton.styleFrom(
                  foregroundColor: scheme.error,
                  side: BorderSide(color: scheme.error.withValues(alpha: 0.6)),
                ),
              ),
            ] else ...[
              FilledButton.icon(
                onPressed: vm.canRun ? vm.runWorkflow : null,
                icon: Icon(_runIcon(vm.mode), size: 20),
                label: Text(_runLabel(vm.mode)),
              ),
              if (!vm.canRun && vm.runBlockedReason != null) ...[
                const SizedBox(height: 6),
                Text(
                  vm.runBlockedReason!,
                  textAlign: TextAlign.center,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: scheme.onSurfaceVariant,
                  ),
                ),
              ],
            ],
          ],
        ),
      ),
    );
  }

  String get _previewPrefix {
    final trimmed = widget.viewModel.outputPrefix.trim();
    return trimmed.isEmpty ? 'lecture' : trimmed.replaceAll(RegExp(r'\s+'), '_');
  }

  IconData _runIcon(WorkflowMode mode) {
    switch (mode) {
      case WorkflowMode.mergeAndSplit:
        return Icons.play_arrow_rounded;
      case WorkflowMode.mergeOnly:
        return Icons.merge_rounded;
      case WorkflowMode.splitOnly:
        return Icons.content_cut_rounded;
    }
  }

  String _runLabel(WorkflowMode mode) {
    switch (mode) {
      case WorkflowMode.mergeAndSplit:
        return 'Merge & Split Now';
      case WorkflowMode.mergeOnly:
        return 'Merge Videos';
      case WorkflowMode.splitOnly:
        return 'Split Video';
    }
  }
}

class _NumberStepperRow extends StatelessWidget {
  const _NumberStepperRow({
    required this.label,
    required this.valueText,
    required this.enabled,
    required this.onDecrement,
    required this.onIncrement,
    required this.quickPresets,
    required this.selectedPreset,
    required this.onPresetSelected,
    required this.presetSuffix,
  });

  final String label;
  final String valueText;
  final bool enabled;
  final VoidCallback? onDecrement;
  final VoidCallback? onIncrement;
  final List<int> quickPresets;
  final int selectedPreset;
  final ValueChanged<int> onPresetSelected;
  final String presetSuffix;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Text(
              label,
              style: theme.textTheme.bodyMedium?.copyWith(
                fontWeight: FontWeight.w500,
              ),
            ),
            const Spacer(),
            IconButton.outlined(
              onPressed: enabled ? onDecrement : null,
              icon: const Icon(Icons.remove_rounded, size: 18),
              visualDensity: VisualDensity.compact,
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12),
              child: Text(
                valueText,
                style: theme.textTheme.titleSmall?.copyWith(
                  fontWeight: FontWeight.bold,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            ),
            IconButton.outlined(
              onPressed: enabled ? onIncrement : null,
              icon: const Icon(Icons.add_rounded, size: 18),
              visualDensity: VisualDensity.compact,
            ),
          ],
        ),
        const SizedBox(height: 6),
        Wrap(
          spacing: 6,
          runSpacing: 6,
          children: quickPresets.map((preset) {
            final isSelected = preset == selectedPreset;
            return ActionChip(
              label: Text('$preset$presetSuffix'),
              visualDensity: VisualDensity.compact,
              backgroundColor:
                  isSelected ? scheme.primary.withValues(alpha: 0.18) : null,
              side: isSelected
                  ? BorderSide(color: scheme.primary)
                  : BorderSide(
                      color: scheme.outlineVariant.withValues(alpha: 0.35),
                    ),
              onPressed: enabled ? () => onPresetSelected(preset) : null,
            );
          }).toList(),
        ),
      ],
    );
  }
}
