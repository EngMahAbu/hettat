/// High-level workflow modes supported by Hettat.
enum WorkflowMode {
  mergeAndSplit(
    label: 'Merge & Split',
    description: 'Combine recordings, then split into student-ready parts',
  ),
  mergeOnly(
    label: 'Merge Only',
    description: 'Combine multiple recordings into one lossless MP4',
  ),
  splitOnly(
    label: 'Split Only',
    description: 'Split a single recording into lossless parts',
  );

  const WorkflowMode({required this.label, required this.description});

  final String label;
  final String description;
}

/// How the recording should be divided into parts.
enum SplitStrategy {
  byPartCount(
    label: 'By Part Count',
    subtitle: 'Divide evenly into N parts',
  ),
  balancedMaxDuration(
    label: 'Balanced (≤ Max)',
    subtitle: 'Equal parts, each under your max duration',
  ),
  fixedDuration(
    label: 'Fixed Length',
    subtitle: 'Strict chunks of X minutes + remainder',
  );

  const SplitStrategy({required this.label, required this.subtitle});

  final String label;
  final String subtitle;
}

/// Computed preview of how a split operation will divide the total duration.
class SplitPlan {
  const SplitPlan({
    required this.strategy,
    required this.estimatedPartCount,
    required this.segmentDuration,
    required this.totalDuration,
    required this.softLimitMinutes,
    required this.exceedsSoftLimit,
    this.recommendedBalancedCount,
    this.recommendedBalancedDuration,
  });

  final SplitStrategy strategy;
  final int estimatedPartCount;
  final Duration segmentDuration;
  final Duration totalDuration;
  final int softLimitMinutes;
  final bool exceedsSoftLimit;
  final int? recommendedBalancedCount;
  final Duration? recommendedBalancedDuration;
}
