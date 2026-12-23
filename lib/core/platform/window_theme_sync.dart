import 'dart:io';

import 'package:flutter/services.dart';

/// Syncs the native desktop window chrome (Linux GTK3 header bar, Windows DWM
/// title bar, macOS NSWindow appearance) with Flutter's theme and listens for
/// live OS color-scheme changes.
class WindowThemeSync {
  WindowThemeSync._();

  static const _channel = MethodChannel('hettat/window_theme');

  static bool get _isSupported =>
      Platform.isLinux || Platform.isWindows || Platform.isMacOS;

  static void listenSystemThemeChanges(void Function(bool isDark) onChanged) {
    if (!_isSupported) return;
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'onSystemThemeChanged' && call.arguments is bool) {
        onChanged(call.arguments as bool);
      }
    });
  }

  static Future<void> setDarkTheme(bool isDark) async {
    if (!_isSupported) return;
    try {
      await _channel.invokeMethod<void>('setDarkTheme', isDark);
    } on MissingPluginException {
      // Ignored in unit/widget tests where native runner isn't attached.
    } catch (_) {
      // Non-fatal cosmetic sync.
    }
  }

  static Future<bool?> getSystemDarkMode() async {
    if (!_isSupported) return null;
    try {
      return await _channel.invokeMethod<bool>('getSystemDarkMode');
    } on MissingPluginException {
      return null;
    } catch (_) {
      return null;
    }
  }
}
