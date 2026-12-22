import 'dart:io';

import 'package:flutter/services.dart';

/// Syncs the native Linux GTK3 header bar dark/light preference with Flutter's theme.
class WindowThemeSync {
  WindowThemeSync._();

  static const _channel = MethodChannel('hettat/window_theme');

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
}
