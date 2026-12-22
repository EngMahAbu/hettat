import 'dart:io';

import 'package:flutter/services.dart';

/// Syncs the native Linux GTK3 header bar dark/light preference with Flutter's theme
/// and listens for live GNOME system color-scheme changes.
class WindowThemeSync {
  WindowThemeSync._();

  static const _channel = MethodChannel('hettat/window_theme');

  static void listenSystemThemeChanges(void Function(bool isDark) onChanged) {
    if (!Platform.isLinux) return;
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'onSystemThemeChanged' && call.arguments is bool) {
        onChanged(call.arguments as bool);
      }
    });
  }

  static Future<void> setDarkTheme(bool isDark) async {
    if (!Platform.isLinux) return;
    try {
      await _channel.invokeMethod<void>('setDarkTheme', isDark);
    } on MissingPluginException {
      // Ignored in unit/widget tests where native runner isn't attached.
    } catch (_) {
      // Non-fatal cosmetic sync.
    }
  }

  static Future<bool?> getSystemDarkMode() async {
    if (!Platform.isLinux) return null;
    try {
      return await _channel.invokeMethod<bool>('getSystemDarkMode');
    } on MissingPluginException {
      return null;
    } catch (_) {
      return null;
    }
  }
}
