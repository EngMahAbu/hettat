import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hettat/core/telemetry/sentry_config.dart';
import 'package:hettat/data/repositories/video_repository.dart';
import 'package:hettat/data/services/ffmpeg_service.dart';
import 'package:hettat/data/services/preferences_service.dart';
import 'package:hettat/domain/models/user_preferences.dart';
import 'package:hettat/domain/models/workflow_mode.dart';
import 'package:hettat/ui/features/workspace/view_models/hettat_view_model.dart';
import 'package:path/path.dart' as p;

void main() {
  group('UserPreferences', () {
    test('serializes and deserializes all fields cleanly', () {
      const prefs = UserPreferences(
        themeMode: ThemeMode.dark,
        splitStrategy: SplitStrategy.balancedMaxDuration,
        partCount: 8,
        maxDurationMinutes: 45,
        autoMergeTinyTail: false,
        keepMergedFile: true,
        crashReportingEnabled: false,
        consoleWordWrap: true,
        lastOutputDirectory: '/tmp/hettat-out',
      );

      final roundTripped = UserPreferences.fromJson(prefs.toJson());
      expect(roundTripped.themeMode, ThemeMode.dark);
      expect(roundTripped.splitStrategy, SplitStrategy.balancedMaxDuration);
      expect(roundTripped.partCount, 8);
      expect(roundTripped.maxDurationMinutes, 45);
      expect(roundTripped.autoMergeTinyTail, isFalse);
      expect(roundTripped.keepMergedFile, isTrue);
      expect(roundTripped.crashReportingEnabled, isFalse);
      expect(roundTripped.consoleWordWrap, isTrue);
      expect(roundTripped.lastOutputDirectory, '/tmp/hettat-out');
    });

    test('falls back to defaults and clamps invalid values', () {
      final prefs = UserPreferences.fromJson({
        'themeMode': 'invalid_mode',
        'splitStrategy': 'unknown',
        'partCount': 999,
        'maxDurationMinutes': 0,
        'autoMergeTinyTail': 'yes',
        'lastOutputDirectory': '   ',
      });

      expect(prefs.themeMode, ThemeMode.system);
      expect(prefs.splitStrategy, SplitStrategy.byPartCount);
      expect(prefs.partCount, 99);
      expect(prefs.maxDurationMinutes, 1);
      expect(prefs.autoMergeTinyTail, isTrue);
      expect(prefs.keepMergedFile, isFalse);
      expect(prefs.crashReportingEnabled, isTrue);
      expect(prefs.consoleWordWrap, isFalse);
      expect(prefs.lastOutputDirectory, isNull);
    });
  });

  group('PreferencesService', () {
    late Directory tempDir;
    late String prefsPath;

    setUp(() async {
      tempDir = await Directory.systemTemp.createTemp('hettat_prefs_test_');
      prefsPath = p.join(tempDir.path, 'nested', 'preferences.json');
    });

    tearDown(() async {
      SentryConfig.crashReportingEnabled = true;
      if (await tempDir.exists()) {
        await tempDir.delete(recursive: true);
      }
    });

    test('returns defaults when file does not exist', () async {
      final service = PreferencesService(filePath: prefsPath);
      final prefs = await service.load();

      expect(prefs.themeMode, ThemeMode.system);
      expect(prefs.partCount, 6);
      expect(prefs.maxDurationMinutes, 30);
      expect(prefs.autoMergeTinyTail, isTrue);
      expect(prefs.crashReportingEnabled, isTrue);
    });

    test('saves atomically and reloads values', () async {
      final service = PreferencesService(filePath: prefsPath);
      await service.save(
        const UserPreferences(
          themeMode: ThemeMode.light,
          splitStrategy: SplitStrategy.fixedDuration,
          partCount: 4,
          maxDurationMinutes: 20,
          autoMergeTinyTail: false,
          keepMergedFile: true,
          crashReportingEnabled: false,
          consoleWordWrap: true,
        ),
      );

      final loaded = await service.load();
      expect(loaded.themeMode, ThemeMode.light);
      expect(loaded.splitStrategy, SplitStrategy.fixedDuration);
      expect(loaded.partCount, 4);
      expect(loaded.maxDurationMinutes, 20);
      expect(loaded.autoMergeTinyTail, isFalse);
      expect(loaded.keepMergedFile, isTrue);
      expect(loaded.crashReportingEnabled, isFalse);
      expect(loaded.consoleWordWrap, isTrue);
      expect(await File('$prefsPath.tmp').exists(), isFalse);
    });

    test('falls back to defaults on corrupted JSON', () async {
      final file = File(prefsPath);
      await file.parent.create(recursive: true);
      await file.writeAsString('{ not valid json');

      final service = PreferencesService(filePath: prefsPath);
      final prefs = await service.load();
      expect(prefs.themeMode, ThemeMode.system);
      expect(prefs.partCount, 6);
    });

    test('HettatViewModel restores saved preferences on loadPreferences',
        () async {
      final service = PreferencesService(filePath: prefsPath);
      await service.save(
        UserPreferences(
          themeMode: ThemeMode.dark,
          splitStrategy: SplitStrategy.balancedMaxDuration,
          partCount: 5,
          maxDurationMinutes: 25,
          autoMergeTinyTail: false,
          keepMergedFile: true,
          crashReportingEnabled: false,
          consoleWordWrap: true,
          lastOutputDirectory: tempDir.path,
        ),
      );

      final vm = HettatViewModel(
        repository: VideoRepository(ffmpegService: FfmpegService()),
        preferencesService: service,
      );
      await vm.loadPreferences();

      expect(vm.themeMode, ThemeMode.dark);
      expect(vm.splitStrategy, SplitStrategy.balancedMaxDuration);
      expect(vm.partCount, 5);
      expect(vm.maxDurationMinutes, 25);
      expect(vm.autoMergeTinyTail, isFalse);
      expect(vm.keepMergedFile, isTrue);
      expect(vm.crashReportingEnabled, isFalse);
      expect(vm.consoleWordWrap, isTrue);
      expect(vm.outputDirectory, tempDir.path);
    });

    test('HettatViewModel ignores non-existent lastOutputDirectory', () async {
      final service = PreferencesService(filePath: prefsPath);
      final missingDir = p.join(tempDir.path, 'does_not_exist');
      await service.save(
        UserPreferences(lastOutputDirectory: missingDir),
      );

      final vm = HettatViewModel(
        repository: VideoRepository(ffmpegService: FfmpegService()),
        preferencesService: service,
      );
      await vm.loadPreferences();

      expect(vm.outputDirectory, isNull);
    });

    test('HettatViewModel setters persist rapid updates cleanly', () async {
      final service = PreferencesService(filePath: prefsPath);
      final vm = HettatViewModel(
        repository: VideoRepository(ffmpegService: FfmpegService()),
        preferencesService: service,
      );
      await vm.loadPreferences();

      vm.setSplitStrategy(SplitStrategy.fixedDuration);
      vm.setPartCount(3);
      vm.setPartCount(7);
      vm.setMaxDurationMinutes(15);
      vm.setAutoMergeTinyTail(false);
      vm.setKeepMergedFile(true);
      vm.setCrashReportingEnabled(false);
      vm.toggleConsoleWordWrap();

      // Allow queued unawaited saves from the setters to flush.
      await Future<void>.delayed(const Duration(milliseconds: 100));

      final reloadedVm = HettatViewModel(
        repository: VideoRepository(ffmpegService: FfmpegService()),
        preferencesService: service,
      );
      await reloadedVm.loadPreferences();

      expect(reloadedVm.splitStrategy, SplitStrategy.fixedDuration);
      expect(reloadedVm.partCount, 7);
      expect(reloadedVm.maxDurationMinutes, 15);
      expect(reloadedVm.autoMergeTinyTail, isFalse);
      expect(reloadedVm.keepMergedFile, isTrue);
      expect(reloadedVm.crashReportingEnabled, isFalse);
      expect(reloadedVm.consoleWordWrap, isTrue);
      expect(await File('$prefsPath.tmp').exists(), isFalse);
    });

    test('PreferencesService serializes concurrent saves in order', () async {
      final service = PreferencesService(filePath: prefsPath);
      await Future.wait([
        for (var i = 1; i <= 10; i++)
          service.save(UserPreferences(partCount: i)),
      ]);

      final loaded = await service.load();
      expect(loaded.partCount, 10);
      expect(await File('$prefsPath.tmp').exists(), isFalse);
    });
  });
}
