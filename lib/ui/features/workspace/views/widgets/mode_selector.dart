import 'package:flutter/material.dart';
import 'package:hettat/domain/models/workflow_mode.dart';

class ModeSelector extends StatelessWidget {
  const ModeSelector({
    super.key,
    required this.selectedMode,
    required this.onSelected,
    required this.enabled,
  });

  final WorkflowMode selectedMode;
  final ValueChanged<WorkflowMode> onSelected;
  final bool enabled;

  IconData _iconFor(WorkflowMode mode) {
    switch (mode) {
      case WorkflowMode.mergeAndSplit:
        return Icons.auto_fix_high_rounded;
      case WorkflowMode.mergeOnly:
        return Icons.merge_rounded;
      case WorkflowMode.splitOnly:
        return Icons.content_cut_rounded;
    }
  }

  @override
  Widget build(BuildContext context) {
    return SegmentedButton<WorkflowMode>(
      segments: WorkflowMode.values
          .map(
            (m) => ButtonSegment<WorkflowMode>(
              value: m,
              label: Text(m.label),
              icon: Icon(_iconFor(m), size: 18),
            ),
          )
          .toList(),
      selected: {selectedMode},
      onSelectionChanged: enabled ? (set) => onSelected(set.first) : null,
      showSelectedIcon: false,
      style: ButtonStyle(
        visualDensity: VisualDensity.comfortable,
        shape: WidgetStatePropertyAll(
          RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
        ),
      ),
    );
  }
}
