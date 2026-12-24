import 'dart:async';
import 'dart:io';
import 'dart:ui';

import 'package:flutter/material.dart';
import 'package:hettat/core/platform/native_file_picker.dart';
import 'package:hettat/core/platform/window_theme_sync.dart';
import 'package:hettat/core/telemetry/sentry_config.dart';
import 'package:hettat/core/utils/diagnostic_report.dart';
import 'package:hettat/core/utils/formatters.dart';
import 'package:hettat/data/repositories/video_repository.dart';
import 'package:hettat/data/services/ffmpeg_downloader.dart';
import 'package:hettat/data/services/ffmpeg_service.dart';
import 'package:hettat/data/services/preferences_service.dart';
import 'package:hettat/domain/models/console_log_entry.dart';
import 'package:hettat/domain/models/processing_result.dart';
import 'package:hettat/domain/models/user_preferences.dart';
import 'package:hettat/domain/models/video_file.dart';
import 'package:hettat/domain/models/workflow_mode.dart';
import 'package:path/path.dart' as p;

/// Main ViewModel managing Hettat's workflow state, settings, execution, and console logs.
class HettatViewModel extends ChangeNotifier {
  HettatViewModel({
    required this._repository,
    this._preferencesService,
  });

  final VideoRepository _repository;
  final PreferencesService? _preferencesService;
  bool _preferencesLoaded = false;

  // Tool status & in-app FFmpeg download state
  ToolAvailability? _toolAvailability;
  ToolAvailability? get toolAvailability => _toolAvailability;

  bool _isDownloadingFfmpeg = false;
  bool get isDownloadingFfmpeg => _isDownloadingFfmpeg;

  bool _isFfmpegDownloadPaused = false;
  bool get isFfmpegDownloadPaused => _isFfmpegDownloadPaused;

  double _ffmpegDownloadProgress = 0.0;
  double get ffmpegDownloadProgress => _ffmpegDownloadProgress;

  String _ffmpegDownloadStatus = '';
  String get ffmpegDownloadStatus => _ffmpegDownloadStatus;

  String? _ffmpegDownloadError;
  String? get ffmpegDownloadError => _ffmpegDownloadError;

  // Mode & inputs
  WorkflowMode _mode = WorkflowMode.mergeAndSplit;
  WorkflowMode get mode => _mode;

  final List<VideoFile> _inputFiles = [];
  List<VideoFile> get inputFiles => List.unmodifiable(_inputFiles);

  int _selectedSplitIndex = 0;
  int get selectedSplitIndex => _inputFiles.isEmpty
      ? 0
      : _selectedSplitIndex.clamp(0, _inputFiles.length - 1);

  List<VideoFile> get activeFiles {
    if (_inputFiles.isEmpty) return const [];
    if (_mode == WorkflowMode.splitOnly) {
      return [_inputFiles[selectedSplitIndex]];
    }
    return List.unmodifiable(_inputFiles);
  }

  bool _isProbing = false;
  bool get isProbing => _isProbing;

  CompatibilityReport _compatibility = CompatibilityReport.compatible;
  CompatibilityReport get compatibility => _compatibility;

  // Split & output settings
  SplitStrategy _splitStrategy = SplitStrategy.byPartCount;
  SplitStrategy get splitStrategy => _splitStrategy;

  int _partCount = 6;
  int get partCount => _partCount;

  int _maxDurationMinutes = 30;
  int get maxDurationMinutes => _maxDurationMinutes;

  String _outputPrefix = 'lecture';
  String get outputPrefix => _outputPrefix;

  String? _outputDirectory;
  String? get outputDirectory => _outputDirectory;

  bool _keepMergedFile = false;
  bool get keepMergedFile => _keepMergedFile;

  bool _autoMergeTinyTail = true;
  bool get autoMergeTinyTail => _autoMergeTinyTail;

  bool get crashReportingEnabled => SentryConfig.crashReportingEnabled;

  // Execution state
  bool _isProcessing = false;
  bool get isProcessing => _isProcessing;

  double _progress = 0.0;
  double get progress => _progress;

  String _statusText = '';
  String get statusText => _statusText;

  String? _errorMessage;
  String? get errorMessage => _errorMessage;

  ProcessingResult? _lastResult;
  ProcessingResult? get lastResult => _lastResult;

  Completer<void>? _activeOperationDone;
  Completer<void>? _activeDownloadDone;

  // Console state (hidden by default)
  final List<ConsoleLogEntry> _logs = [];
  List<ConsoleLogEntry> get logs => List.unmodifiable(_logs);

  bool _isConsoleOpen = false;
  bool get isConsoleOpen => _isConsoleOpen;

  bool _consoleWordWrap = false;
  bool get consoleWordWrap => _consoleWordWrap;

  int _unreadIssuesCount = 0;
  int get unreadIssuesCount => _unreadIssuesCount;

  // Theme (defaults to System to match OS)
  ThemeMode _themeMode = ThemeMode.system;
  ThemeMode get themeMode => _themeMode;

  bool _systemIsDark = true;
  bool get effectiveIsDark {
    switch (_themeMode) {
      case ThemeMode.dark:
        return true;
      case ThemeMode.light:
        return false;
      case ThemeMode.system:
        return _systemIsDark;
    }
  }

  Duration get totalInputDuration =>
      activeFiles.fold(Duration.zero, (sum, f) => sum + f.duration);

  int get totalInputSizeBytes =>
      activeFiles.fold(0, (sum, f) => sum + f.fileSizeBytes);

  SplitPlan get splitPlan => _repository.calculateSplitPlan(
        totalDuration: totalInputDuration,
        strategy: _splitStrategy,
        partCount: _partCount,
        maxDurationMinutes: _maxDurationMinutes,
      );

  bool get canRun {
    if (_isProcessing || _isProbing) return false;
    if (_toolAvailability == null || !_toolAvailability!.isReady) return false;
    if (_outputDirectory == null || _outputDirectory!.isEmpty) return false;

    switch (_mode) {
      case WorkflowMode.mergeOnly:
        return _inputFiles.length >= 2;
      case WorkflowMode.splitOnly:
        return _inputFiles.isNotEmpty;
      case WorkflowMode.mergeAndSplit:
        return _inputFiles.isNotEmpty;
    }
  }

  String? get runBlockedReason {
    if (_toolAvailability != null && !_toolAvailability!.isReady) {
      return 'Install ffmpeg and ffprobe to continue';
    }
    if (_inputFiles.isEmpty) {
      return 'Add at least one MP4 recording';
    }
    if (_mode == WorkflowMode.mergeOnly && _inputFiles.length < 2) {
      return 'Merge Only requires at least 2 videos';
    }
    if (_outputDirectory == null || _outputDirectory!.isEmpty) {
      return 'Choose an output folder';
    }
    return null;
  }

  /// Loads persisted user preferences once and applies them to runtime state.
  Future<void> loadPreferences() async {
    final service = _preferencesService;
    if (service == null || _preferencesLoaded) return;
    _preferencesLoaded = true;

    final prefs = await service.load();
    _themeMode = prefs.themeMode;
    _splitStrategy = prefs.splitStrategy;
    _partCount = prefs.partCount;
    _maxDurationMinutes = prefs.maxDurationMinutes;
    _autoMergeTinyTail = prefs.autoMergeTinyTail;
    _keepMergedFile = prefs.keepMergedFile;
    _consoleWordWrap = prefs.consoleWordWrap;
    SentryConfig.crashReportingEnabled = prefs.crashReportingEnabled;

    if (prefs.lastOutputDirectory != null &&
        await Directory(prefs.lastOutputDirectory!).exists()) {
      _outputDirectory = prefs.lastOutputDirectory;
    }
    notifyListeners();
  }

  Future<void> _persistPreferences() async {
    final service = _preferencesService;
    if (service == null) return;
    await service.save(
      UserPreferences(
        themeMode: _themeMode,
        splitStrategy: _splitStrategy,
        partCount: _partCount,
        maxDurationMinutes: _maxDurationMinutes,
        autoMergeTinyTail: _autoMergeTinyTail,
        keepMergedFile: _keepMergedFile,
        crashReportingEnabled: SentryConfig.crashReportingEnabled,
        consoleWordWrap: _consoleWordWrap,
        lastOutputDirectory: _outputDirectory,
      ),
    );
  }

  Future<void> init() async {
    await loadPreferences();

    void handleSystemDarkChange(bool isDark) {
      if (_systemIsDark == isDark) return;
      _systemIsDark = isDark;
      if (_themeMode == ThemeMode.system) {
        WindowThemeSync.setDarkTheme(
          effectiveIsDark,
          isSystemMode: true,
        );
        notifyListeners();
      }
    }

    WindowThemeSync.listenSystemThemeChanges(handleSystemDarkChange);

    final prevBrightnessCallback =
        PlatformDispatcher.instance.onPlatformBrightnessChanged;
    PlatformDispatcher.instance.onPlatformBrightnessChanged = () {
      prevBrightnessCallback?.call();
      // On macOS, pinning NSWindow.appearance in explicit Light/Dark mode
      // reports the pinned brightness on FlutterViewController rather than the
      // OS brightness; native KVO on NSApp.effectiveAppearance tracks live OS
      // changes accurately while pinned.
      if (Platform.isMacOS && _themeMode != ThemeMode.system) {
        return;
      }
      handleSystemDarkChange(
        PlatformDispatcher.instance.platformBrightness == Brightness.dark,
      );
    };

    final sysDark = await WindowThemeSync.getSystemDarkMode();
    if (sysDark != null) {
      _systemIsDark = sysDark;
    } else {
      _systemIsDark =
          PlatformDispatcher.instance.platformBrightness == Brightness.dark;
    }
    await WindowThemeSync.setDarkTheme(
      effectiveIsDark,
      isSystemMode: _themeMode == ThemeMode.system,
    );
    notifyListeners();

    await recheckTools();
  }

  Future<void> recheckTools() async {
    _addLog(LogLevel.info, 'Checking local ffmpeg & ffprobe availability...');
    _toolAvailability = await _repository.checkTools();
    if (_toolAvailability!.isReady) {
      _ffmpegDownloadError = null;
      _isFfmpegDownloadPaused = false;
      _addLog(
        LogLevel.success,
        'Ready: ${_toolAvailability!.ffmpegVersion ?? 'ffmpeg found'}',
      );
    } else {
      if (!_isDownloadingFfmpeg) {
        final pending = _repository.inspectPendingFfmpegDownload();
        if (pending != null) {
          _isFfmpegDownloadPaused = true;
          _ffmpegDownloadProgress = pending.progress;
          _ffmpegDownloadStatus = pending.totalBytes != null
              ? 'Paused — ${Formatters.fileSize(pending.downloadedBytes)} / ${Formatters.fileSize(pending.totalBytes!)}'
              : 'Paused — ${Formatters.fileSize(pending.downloadedBytes)} downloaded';
        }
      }
      _addLog(
        LogLevel.error,
        _toolAvailability!.errorMessage ?? 'ffmpeg / ffprobe not found.',
      );
    }
    notifyListeners();
  }

  Future<void> downloadFfmpeg() async {
    if (_isDownloadingFfmpeg || _isProcessing) return;
    final dlDone = Completer<void>();
    _activeDownloadDone = dlDone;
    final resuming = _isFfmpegDownloadPaused;
    _isDownloadingFfmpeg = true;
    _isFfmpegDownloadPaused = false;
    if (!resuming) {
      _ffmpegDownloadProgress = 0.0;
    }
    _ffmpegDownloadStatus =
        resuming ? 'Resuming download...' : 'Starting download...';
    _ffmpegDownloadError = null;
    notifyListeners();

    try {
      await _repository.downloadFfmpeg(
        onLog: _addLog,
        onProgress: (progress, status) {
          _ffmpegDownloadProgress = progress;
          _ffmpegDownloadStatus = status;
          notifyListeners();
        },
      );
      _ffmpegDownloadStatus = 'Verifying FFmpeg...';
      notifyListeners();
      await recheckTools();
    } on DownloadPausedException {
      _isFfmpegDownloadPaused = true;
      _ffmpegDownloadStatus =
          'Paused (${(_ffmpegDownloadProgress * 100).round()}%)';
      _addLog(LogLevel.info, 'FFmpeg download paused.');
    } on OperationCancelledException {
      _isFfmpegDownloadPaused = false;
      _ffmpegDownloadProgress = 0.0;
      _ffmpegDownloadError = 'Download cancelled.';
      _addLog(LogLevel.warning, 'FFmpeg download cancelled by user.');
    } catch (e) {
      _ffmpegDownloadError = e.toString();
      _addLog(LogLevel.error, 'FFmpeg download failed: $e');
    } finally {
      _isDownloadingFfmpeg = false;
      if (!dlDone.isCompleted) dlDone.complete();
      if (identical(_activeDownloadDone, dlDone)) {
        _activeDownloadDone = null;
      }
      notifyListeners();
    }
  }

  void pauseFfmpegDownload() {
    if (!_isDownloadingFfmpeg) return;
    _ffmpegDownloadStatus = 'Pausing...';
    _repository.pauseFfmpegDownload();
    notifyListeners();
  }

  void cancelFfmpegDownload() {
    if (!_isDownloadingFfmpeg && !_isFfmpegDownloadPaused) return;
    _isFfmpegDownloadPaused = false;
    _ffmpegDownloadProgress = 0.0;
    _ffmpegDownloadStatus = 'Cancelling...';
    _repository.cancelFfmpegDownload();
    notifyListeners();
  }

  Future<void> setThemeMode(ThemeMode mode) async {
    if (_themeMode == mode) return;
    _themeMode = mode;
    if (mode == ThemeMode.system) {
      final sysDark = await WindowThemeSync.getSystemDarkMode();
      _systemIsDark = sysDark ??
          (PlatformDispatcher.instance.platformBrightness == Brightness.dark);
    }
    await WindowThemeSync.setDarkTheme(
      effectiveIsDark,
      isSystemMode: mode == ThemeMode.system,
    );
    unawaited(_persistPreferences());
    notifyListeners();
  }

  void toggleConsole() {
    _isConsoleOpen = !_isConsoleOpen;
    if (_isConsoleOpen) {
      _unreadIssuesCount = 0;
    }
    notifyListeners();
  }

  void closeConsole() {
    if (!_isConsoleOpen) return;
    _isConsoleOpen = false;
    notifyListeners();
  }

  void toggleConsoleWordWrap() {
    _consoleWordWrap = !_consoleWordWrap;
    unawaited(_persistPreferences());
    notifyListeners();
  }

  String buildDiagnosticReport() {
    return DiagnosticReport.buildMarkdown(
      toolAvailability: _toolAvailability,
      mode: _mode,
      splitStrategy: _splitStrategy,
      partCount: _partCount,
      maxDurationMinutes: _maxDurationMinutes,
      inputFiles: _inputFiles,
      errorMessage: _errorMessage,
      logs: _logs,
    );
  }

  Future<String> saveDiagnosticReport() async {
    final report = buildDiagnosticReport();
    final savedPath = await DiagnosticReport.saveToFile(
      report,
      preferredDirectory: _outputDirectory,
    );
    _addLog(LogLevel.info, 'Saved diagnostic report to $savedPath');
    return savedPath;
  }

  void openConsole() {
    _isConsoleOpen = true;
    _unreadIssuesCount = 0;
    notifyListeners();
  }

  void clearLogs() {
    _logs.clear();
    _unreadIssuesCount = 0;
    notifyListeners();
  }

  void setMode(WorkflowMode newMode) {
    if (_mode == newMode || _isProcessing) return;
    _mode = newMode;
    _errorMessage = null;
    notifyListeners();
  }

  void selectSplitFile(int index) {
    if (_isProcessing || index < 0 || index >= _inputFiles.length) return;
    _selectedSplitIndex = index;
    notifyListeners();
  }

  Future<void> pickFiles() async {
    if (_isProcessing) return;
    final multiple = _mode != WorkflowMode.splitOnly;
    final paths = await NativeFilePicker.pickVideoFiles(multiple: multiple);
    if (paths.isNotEmpty) {
      await addFilePaths(paths, replaceExisting: !multiple);
    }
  }

  Future<void> addFilePaths(
    List<String> paths, {
    bool replaceExisting = false,
  }) async {
    if (_isProcessing || paths.isEmpty) return;

    _isProbing = true;
    _errorMessage = null;
    notifyListeners();

    if (replaceExisting) {
      _inputFiles.clear();
    }

    final existingPaths = _inputFiles.map((f) => p.canonicalize(f.path)).toSet();

    for (final rawPath in paths) {
      if (_mode == WorkflowMode.splitOnly && _inputFiles.isNotEmpty) {
        _inputFiles.clear();
        existingPaths.clear();
      }
      final canonical = p.canonicalize(rawPath);
      if (existingPaths.contains(canonical)) continue;

      try {
        final probed = await _repository.probeVideo(rawPath);
        _inputFiles.add(probed);
        existingPaths.add(canonical);
        _addLog(
          LogLevel.info,
          'Loaded "${probed.fileName}" (${Formatters.duration(probed.duration)}, ${Formatters.fileSize(probed.fileSizeBytes)}, ${probed.codecSummary})',
        );

        _outputDirectory ??= p.dirname(probed.path);
      } catch (e) {
        _errorMessage = 'Could not read "${p.basename(rawPath)}": $e';
        _addLog(LogLevel.error, _errorMessage!);
      }
    }

    _recheckCompatibility();
    _isProbing = false;
    notifyListeners();
  }

  void removeFile(int index) {
    if (_isProcessing || index < 0 || index >= _inputFiles.length) return;
    _inputFiles.removeAt(index);
    if (_selectedSplitIndex >= _inputFiles.length) {
      _selectedSplitIndex = _inputFiles.isEmpty ? 0 : _inputFiles.length - 1;
    }
    _recheckCompatibility();
    notifyListeners();
  }

  void clearFiles() {
    if (_isProcessing) return;
    _inputFiles.clear();
    _selectedSplitIndex = 0;
    _compatibility = CompatibilityReport.compatible;
    _lastResult = null;
    _errorMessage = null;
    notifyListeners();
  }

  void moveFileUp(int index) {
    if (_isProcessing || index <= 0 || index >= _inputFiles.length) return;
    final item = _inputFiles.removeAt(index);
    _inputFiles.insert(index - 1, item);
    _recheckCompatibility();
    notifyListeners();
  }

  void moveFileDown(int index) {
    if (_isProcessing || index < 0 || index >= _inputFiles.length - 1) return;
    final item = _inputFiles.removeAt(index);
    _inputFiles.insert(index + 1, item);
    _recheckCompatibility();
    notifyListeners();
  }

  void reorderFiles(int oldIndex, int newIndex) {
    if (_isProcessing) return;
    final item = _inputFiles.removeAt(oldIndex);
    _inputFiles.insert(newIndex, item);
    _recheckCompatibility();
    notifyListeners();
  }

  void setSplitStrategy(SplitStrategy strategy) {
    if (_isProcessing) return;
    _splitStrategy = strategy;
    unawaited(_persistPreferences());
    notifyListeners();
  }

  void setPartCount(int count) {
    if (_isProcessing) return;
    _partCount = count.clamp(1, 99);
    unawaited(_persistPreferences());
    notifyListeners();
  }

  void setMaxDurationMinutes(int minutes) {
    if (_isProcessing) return;
    _maxDurationMinutes = minutes.clamp(1, 600);
    unawaited(_persistPreferences());
    notifyListeners();
  }

  void applyRecommendedPartCount() {
    final rec = splitPlan.recommendedBalancedCount;
    if (rec != null) {
      _partCount = rec;
      unawaited(_persistPreferences());
      notifyListeners();
    }
  }

  void setOutputPrefix(String value) {
    _outputPrefix = value;
    notifyListeners();
  }

  Future<void> pickOutputDirectory() async {
    if (_isProcessing) return;
    final dir = await NativeFilePicker.pickDirectory(
      initialDirectory: _outputDirectory,
    );
    if (dir != null && dir.isNotEmpty) {
      _outputDirectory = dir;
      unawaited(_persistPreferences());
      notifyListeners();
    }
  }

  void setKeepMergedFile(bool value) {
    if (_isProcessing) return;
    _keepMergedFile = value;
    unawaited(_persistPreferences());
    notifyListeners();
  }

  void setAutoMergeTinyTail(bool value) {
    if (_isProcessing) return;
    _autoMergeTinyTail = value;
    unawaited(_persistPreferences());
    notifyListeners();
  }

  void setCrashReportingEnabled(bool value) {
    SentryConfig.crashReportingEnabled = value;
    unawaited(_persistPreferences());
    notifyListeners();
  }

  Future<void> runWorkflow() async {
    if (!canRun) return;

    final opDone = Completer<void>();
    _activeOperationDone = opDone;
    _isProcessing = true;
    _progress = 0.0;
    _statusText = 'Starting...';
    _errorMessage = null;
    _lastResult = null;
    notifyListeners();

    try {
      final result = await _repository.executeWorkflow(
        mode: _mode,
        inputFiles: activeFiles,
        outputDirectory: _outputDirectory!,
        outputPrefix: _outputPrefix.trim().isEmpty ? 'lecture' : _outputPrefix,
        splitStrategy: _splitStrategy,
        partCount: _partCount,
        maxDurationMinutes: _maxDurationMinutes,
        keepMergedFile: _keepMergedFile,
        autoMergeTinyTail: _autoMergeTinyTail,
        onLog: _addLog,
        onProgress: (pVal, status) {
          _progress = pVal;
          _statusText = status;
          notifyListeners();
        },
      );

      _lastResult = result;
      _statusText = 'Completed successfully';
    } on OperationCancelledException {
      _errorMessage = 'Operation cancelled.';
      _addLog(LogLevel.warning, 'Operation cancelled by user.');
    } catch (e) {
      _errorMessage = e.toString();
      _addLog(LogLevel.error, 'Failed: $e');
    } finally {
      _isProcessing = false;
      if (!opDone.isCompleted) opDone.complete();
      if (identical(_activeOperationDone, opDone)) {
        _activeOperationDone = null;
      }
      notifyListeners();
    }
  }

  void cancelWorkflow() {
    if (!_isProcessing) return;
    _statusText = 'Cancelling...';
    _repository.cancel();
    notifyListeners();
  }

  /// Terminates any active child `ffmpeg` or extraction processes and flushes
  /// preferences cleanly before the OS closes the application (`Cmd+Q`).
  Future<void> prepareForAppExit() async {
    if (_isProcessing) {
      _repository.cancel();
      final pendingOp = _activeOperationDone;
      if (pendingOp != null) {
        await pendingOp.future.timeout(
          const Duration(milliseconds: 800),
          onTimeout: () {},
        );
      }
    }
    if (_isDownloadingFfmpeg) {
      _repository.stopFfmpegDownloadForAppExit();
      final pendingDl = _activeDownloadDone;
      if (pendingDl != null) {
        await pendingDl.future.timeout(
          const Duration(milliseconds: 500),
          onTimeout: () {},
        );
      }
    }
    await _preferencesService?.flush();
  }

  Future<void> mergeTinyTail() async {
    if (_isProcessing || _lastResult == null || !_lastResult!.hasTinyTail) {
      return;
    }

    final opDone = Completer<void>();
    _activeOperationDone = opDone;
    _isProcessing = true;
    _progress = 0.0;
    _statusText = 'Merging tiny trailing part...';
    _errorMessage = null;
    notifyListeners();

    try {
      _lastResult = await _repository.mergeTinyTail(
        currentResult: _lastResult!,
        onLog: _addLog,
        onProgress: (pVal) {
          _progress = pVal;
          notifyListeners();
        },
      );
      _statusText = 'Merged trailing part successfully';
    } catch (e) {
      _errorMessage = 'Failed to merge trailing part: $e';
      _addLog(LogLevel.error, _errorMessage!);
    } finally {
      _isProcessing = false;
      if (!opDone.isCompleted) opDone.complete();
      if (identical(_activeOperationDone, opDone)) {
        _activeOperationDone = null;
      }
      notifyListeners();
    }
  }

  Future<void> openOutputFolder() async {
    final dir = _lastResult?.outputDirectory ?? _outputDirectory;
    if (dir != null && dir.isNotEmpty) {
      await _repository.openDirectory(dir);
    }
  }

  void _recheckCompatibility() {
    _compatibility = _repository.checkCompatibility(_inputFiles);
    if (!_compatibility.isCompatible) {
      for (final warning in _compatibility.warnings) {
        _addLog(LogLevel.warning, warning);
      }
    }
  }

  void _addLog(LogLevel level, String message) {
    _logs.add(
      ConsoleLogEntry(
        timestamp: DateTime.now(),
        level: level,
        message: message,
      ),
    );
    if (_logs.length > 1000) {
      _logs.removeRange(0, _logs.length - 1000);
    }
    if (!_isConsoleOpen &&
        (level == LogLevel.error || level == LogLevel.warning)) {
      _unreadIssuesCount++;
    }
    notifyListeners();
  }
}
