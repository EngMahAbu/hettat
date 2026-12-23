import 'dart:convert';
import 'dart:io';

import 'package:hettat/domain/models/user_preferences.dart';
import 'package:path/path.dart' as p;

/// Lightweight cross-platform JSON persistence for Hettat user preferences.
///
/// Stores settings in the OS standard user config directory:
/// - Linux: `$XDG_CONFIG_HOME/hettat/preferences.json` (or `~/.config/hettat/preferences.json`)
/// - Windows: `%APPDATA%\Hettat\preferences.json`
/// - macOS: `~/Library/Application Support/Hettat/preferences.json`
class PreferencesService {
  PreferencesService({String? filePath})
      : _filePath = filePath ?? defaultFilePath();

  final String _filePath;
  String get filePath => _filePath;
  Future<void> _pendingSave = Future.value();

  static const _encoder = JsonEncoder.withIndent('  ');

  static String defaultFilePath() {
    final env = Platform.environment;

    if (Platform.isWindows) {
      final appData = env['APPDATA'];
      if (appData != null && appData.isNotEmpty) {
        return p.join(appData, 'Hettat', 'preferences.json');
      }
      final userProfile = env['USERPROFILE'];
      if (userProfile != null && userProfile.isNotEmpty) {
        return p.join(userProfile, '.config', 'hettat', 'preferences.json');
      }
    } else if (Platform.isMacOS) {
      final home = env['HOME'];
      if (home != null && home.isNotEmpty) {
        return p.join(
          home,
          'Library',
          'Application Support',
          'Hettat',
          'preferences.json',
        );
      }
    } else {
      final xdg = env['XDG_CONFIG_HOME'];
      if (xdg != null && xdg.isNotEmpty) {
        return p.join(xdg, 'hettat', 'preferences.json');
      }
      final home = env['HOME'];
      if (home != null && home.isNotEmpty) {
        return p.join(home, '.config', 'hettat', 'preferences.json');
      }
    }

    return p.join(Directory.systemTemp.path, 'hettat_preferences.json');
  }

  /// Loads preferences from disk, falling back safely to defaults on any error.
  Future<UserPreferences> load() async {
    try {
      final file = File(_filePath);
      if (!await file.exists()) {
        return const UserPreferences();
      }
      final raw = await file.readAsString();
      if (raw.trim().isEmpty) {
        return const UserPreferences();
      }
      final decoded = jsonDecode(raw);
      if (decoded is! Map<String, dynamic>) {
        return const UserPreferences();
      }
      return UserPreferences.fromJson(decoded);
    } catch (_) {
      return const UserPreferences();
    }
  }

  /// Waits for all queued save operations to finish flushing to disk.
  Future<void> flush() => _pendingSave;

  /// Writes preferences atomically to disk, serialized so concurrent saves cannot collide.
  Future<void> save(UserPreferences preferences) {
    final next = _pendingSave.then((_) async {
      try {
        final file = File(_filePath);
        await file.parent.create(recursive: true);

        final tmpFile = File('$_filePath.tmp');
        await tmpFile.writeAsString(_encoder.convert(preferences.toJson()));
        await tmpFile.rename(_filePath);
      } catch (_) {
        // Persistence failures should never crash the desktop app.
      }
    });
    _pendingSave = next;
    return next;
  }
}
