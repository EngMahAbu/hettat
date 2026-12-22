import 'package:file_selector/file_selector.dart';
import 'package:flutter/material.dart';
import 'package:hettat/core/platform/window_theme_sync.dart';
import 'package:hettat/core/utils/formatters.dart';
import 'package:hettat/data/repositories/video_repository.dart';
import 'package:hettat/data/services/ffmpeg_service.dart';
import 'package:hettat/domain/models/console_log_entry.dart';
import 'package:hettat/domain/models/processing_result.dart';
import 'package:hettat/domain/models/video_file.dart';
import 'package:hettat/domain/models/workflow_mode.dart';
import 'package:path/path.dart' as p;

/// Main ViewModel managing Hettat's workflow state, settings, execution, and console logs.
class HettatViewModel extends ChangeNotifier {
  HettatViewModel({required this._repository});

  final VideoRepository _repository;

  // Tool status
  ToolAvailability? _toolAvailability;
  ToolAvailability? get toolAvailability => _toolAvailability;

  // Mode & inputs
  WorkflowMode _mode = WorkflowMode.mergeAndSplit;
  WorkflowMode get mode => _mode;

  final List<VideoFile> _inputFiles = [];
  List<VideoFile> get inputFiles => List.unmodifiable(_inputFiles);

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

  bool _autoMergeTinyTail = false;
  bool get autoMergeTinyTail => _autoMergeTinyTail;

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

  // Console state (hidden by default)
  final List<ConsoleLogEntry> _logs = [];
  List<ConsoleLogEntry> get logs => List.unmodifiable(_logs);

  bool _isConsoleOpen = false;
  bool get isConsoleOpen => _isConsoleOpen;

  int _unreadIssuesCount = 0;
  int get unreadIssuesCount => _unreadIssuesCount;

  // Theme
  ThemeMode _themeMode = ThemeMode.dark;
  ThemeMode get themeMode => _themeMode;

  Duration get totalInputDuration =>
      _inputFiles.fold(Duration.zero, (sum, f) => sum + f.duration);

  int get totalInputSizeBytes =>
      _inputFiles.fold(0, (sum, f) => sum + f.fileSizeBytes);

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
        return _inputFiles.length == 1;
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
    if (_mode == WorkflowMode.splitOnly && _inputFiles.length > 1) {
      return 'Split Only works on 1 video (switch to Merge & Split for multiple)';
    }
    if (_outputDirectory == null || _outputDirectory!.isEmpty) {
      return 'Choose an output folder';
    }
    return null;
  }

  Future<void> init() async {
    WindowThemeSync.setDarkTheme(_themeMode == ThemeMode.dark);
    _addLog(LogLevel.info, 'Checking local ffmpeg & ffprobe availability...');
    _toolAvailability = await _repository.checkTools();
    if (_toolAvailability!.isReady) {
      _addLog(
        LogLevel.success,
        'Ready: ${_toolAvailability!.ffmpegVersion ?? 'ffmpeg found'}',
      );
    } else {
      _addLog(
        LogLevel.error,
        _toolAvailability!.errorMessage ?? 'ffmpeg / ffprobe not found.',
      );
    }
    notifyListeners();
  }

  void toggleTheme() {
    _themeMode =
        _themeMode == ThemeMode.dark ? ThemeMode.light : ThemeMode.dark;
    WindowThemeSync.setDarkTheme(_themeMode == ThemeMode.dark);
    notifyListeners();
  }

  void toggleConsole() {
    _isConsoleOpen = !_isConsoleOpen;
    if (_isConsoleOpen) {
      _unreadIssuesCount = 0;
    }
    notifyListeners();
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
    if (_mode == WorkflowMode.splitOnly && _inputFiles.length > 1) {
      _inputFiles.removeRange(1, _inputFiles.length);
      _recheckCompatibility();
    }
    notifyListeners();
  }

  Future<void> pickFiles() async {
    if (_isProcessing) return;
    const typeGroup = XTypeGroup(
      label: 'Videos',
      extensions: ['mp4', 'mkv', 'mov', 'm4v'],
    );

    if (_mode == WorkflowMode.splitOnly) {
      final file = await openFile(acceptedTypeGroups: [typeGroup]);
      if (file != null) {
        await addFilePaths([file.path], replaceExisting: true);
      }
    } else {
      final files = await openFiles(acceptedTypeGroups: [typeGroup]);
      if (files.isNotEmpty) {
        await addFilePaths(files.map((f) => f.path).toList());
      }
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
    _recheckCompatibility();
    notifyListeners();
  }

  void clearFiles() {
    if (_isProcessing) return;
    _inputFiles.clear();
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
    notifyListeners();
  }

  void setPartCount(int count) {
    if (_isProcessing) return;
    _partCount = count.clamp(1, 99);
    notifyListeners();
  }

  void setMaxDurationMinutes(int minutes) {
    if (_isProcessing) return;
    _maxDurationMinutes = minutes.clamp(1, 600);
    notifyListeners();
  }

  void applyRecommendedPartCount() {
    final rec = splitPlan.recommendedBalancedCount;
    if (rec != null) {
      _partCount = rec;
      notifyListeners();
    }
  }

  void setOutputPrefix(String value) {
    _outputPrefix = value;
    notifyListeners();
  }

  Future<void> pickOutputDirectory() async {
    if (_isProcessing) return;
    final dir = await getDirectoryPath(
      initialDirectory: _outputDirectory,
      confirmButtonText: 'Select Output Folder',
    );
    if (dir != null && dir.isNotEmpty) {
      _outputDirectory = dir;
      notifyListeners();
    }
  }

  void setKeepMergedFile(bool value) {
    if (_isProcessing) return;
    _keepMergedFile = value;
    notifyListeners();
  }

  void setAutoMergeTinyTail(bool value) {
    if (_isProcessing) return;
    _autoMergeTinyTail = value;
    notifyListeners();
  }

  Future<void> runWorkflow() async {
    if (!canRun) return;

    _isProcessing = true;
    _progress = 0.0;
    _statusText = 'Starting...';
    _errorMessage = null;
    _lastResult = null;
    notifyListeners();

    try {
      final result = await _repository.executeWorkflow(
        mode: _mode,
        inputFiles: List.unmodifiable(_inputFiles),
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
      notifyListeners();
    }
  }

  void cancelWorkflow() {
    if (!_isProcessing) return;
    _statusText = 'Cancelling...';
    _repository.cancel();
    notifyListeners();
  }

  Future<void> mergeTinyTail() async {
    if (_isProcessing || _lastResult == null || !_lastResult!.hasTinyTail) {
      return;
    }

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
