import 'package:flutter/material.dart';
import 'package:hettat/domain/models/workflow_mode.dart';

/// Persisted user preferences restored across app launches.
class UserPreferences {
  const UserPreferences({
    this.themeMode = ThemeMode.system,
    this.splitStrategy = SplitStrategy.byPartCount,
    this.partCount = 6,
    this.maxDurationMinutes = 30,
    this.autoMergeTinyTail = true,
    this.keepMergedFile = false,
    this.crashReportingEnabled = true,
    this.consoleWordWrap = false,
    this.lastOutputDirectory,
  });

  final ThemeMode themeMode;
  final SplitStrategy splitStrategy;
  final int partCount;
  final int maxDurationMinutes;
  final bool autoMergeTinyTail;
  final bool keepMergedFile;
  final bool crashReportingEnabled;
  final bool consoleWordWrap;
  final String? lastOutputDirectory;

  UserPreferences copyWith({
    ThemeMode? themeMode,
    SplitStrategy? splitStrategy,
    int? partCount,
    int? maxDurationMinutes,
    bool? autoMergeTinyTail,
    bool? keepMergedFile,
    bool? crashReportingEnabled,
    bool? consoleWordWrap,
    String? lastOutputDirectory,
    bool clearLastOutputDirectory = false,
  }) {
    return UserPreferences(
      themeMode: themeMode ?? this.themeMode,
      splitStrategy: splitStrategy ?? this.splitStrategy,
      partCount: partCount ?? this.partCount,
      maxDurationMinutes: maxDurationMinutes ?? this.maxDurationMinutes,
      autoMergeTinyTail: autoMergeTinyTail ?? this.autoMergeTinyTail,
      keepMergedFile: keepMergedFile ?? this.keepMergedFile,
      crashReportingEnabled:
          crashReportingEnabled ?? this.crashReportingEnabled,
      consoleWordWrap: consoleWordWrap ?? this.consoleWordWrap,
      lastOutputDirectory: clearLastOutputDirectory
          ? null
          : (lastOutputDirectory ?? this.lastOutputDirectory),
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'themeMode': themeMode.name,
      'splitStrategy': splitStrategy.name,
      'partCount': partCount,
      'maxDurationMinutes': maxDurationMinutes,
      'autoMergeTinyTail': autoMergeTinyTail,
      'keepMergedFile': keepMergedFile,
      'crashReportingEnabled': crashReportingEnabled,
      'consoleWordWrap': consoleWordWrap,
      if (lastOutputDirectory != null && lastOutputDirectory!.isNotEmpty)
        'lastOutputDirectory': lastOutputDirectory,
    };
  }

  factory UserPreferences.fromJson(Map<String, dynamic> json) {
    final themeName = json['themeMode'];
    final themeMode = ThemeMode.values.firstWhere(
      (m) => m.name == themeName,
      orElse: () => ThemeMode.system,
    );

    final strategyName = json['splitStrategy'];
    final splitStrategy = SplitStrategy.values.firstWhere(
      (s) => s.name == strategyName,
      orElse: () => SplitStrategy.byPartCount,
    );

    final rawPartCount = json['partCount'];
    final partCount =
        rawPartCount is int ? rawPartCount.clamp(1, 99) : 6;

    final rawMaxMinutes = json['maxDurationMinutes'];
    final maxDurationMinutes =
        rawMaxMinutes is int ? rawMaxMinutes.clamp(1, 600) : 30;

    final rawLastDir = json['lastOutputDirectory'];
    final lastOutputDirectory =
        rawLastDir is String && rawLastDir.trim().isNotEmpty
            ? rawLastDir
            : null;

    return UserPreferences(
      themeMode: themeMode,
      splitStrategy: splitStrategy,
      partCount: partCount,
      maxDurationMinutes: maxDurationMinutes,
      autoMergeTinyTail: json['autoMergeTinyTail'] is bool
          ? json['autoMergeTinyTail'] as bool
          : true,
      keepMergedFile: json['keepMergedFile'] is bool
          ? json['keepMergedFile'] as bool
          : false,
      crashReportingEnabled: json['crashReportingEnabled'] is bool
          ? json['crashReportingEnabled'] as bool
          : true,
      consoleWordWrap: json['consoleWordWrap'] is bool
          ? json['consoleWordWrap'] as bool
          : false,
      lastOutputDirectory: lastOutputDirectory,
    );
  }
}
