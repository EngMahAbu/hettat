import 'dart:io';

import 'package:flutter/services.dart';

/// Syncs the native desktop window chrome (Linux GTK3 header bar, Windows DWM
/// title bar, macOS NSWindow appearance) with Flutter's theme, listens for live
/// OS color-scheme changes, and receives native macOS menu commands (`⌘,`).
class WindowThemeSync {
  WindowThemeSync._();

  static const _channel = MethodChannel('hettat/window_theme');

  static bool get _isSupported =>
      Platform.isLinux || Platform.isWindows || Platform.isMacOS;

  static bool _handlerAttached = false;
  static void Function(bool isDark)? _onSystemThemeChanged;
  static void Function()? _onOpenSettings;

  static void _ensureHandlerAttached() {
    if (!_isSupported || _handlerAttached) return;
    _handlerAttached = true;
    _channel.setMethodCallHandler((call) async {
      switch (call.method) {
        case 'onSystemThemeChanged':
          if (call.arguments is bool) {
            _onSystemThemeChanged?.call(call.arguments as bool);
          }
        case 'openSettings':
          _onOpenSettings?.call();
      }
    });
  }

  static void listenSystemThemeChanges(void Function(bool isDark) onChanged) {
    _onSystemThemeChanged = onChanged;
    _ensureHandlerAttached();
  }

  static void listenOpenSettings(void Function()? onOpenSettings) {
    _onOpenSettings = onOpenSettings;
    if (onOpenSettings != null) {
      _ensureHandlerAttached();
    }
  }

  static Future<void> setDarkTheme(
    bool effectiveIsDark, {
    bool isSystemMode = false,
  }) async {
    if (!_isSupported) return;
    // On macOS, passing `null` in System mode clears `NSWindow.appearance` so
    // the window, sheets, and FlutterViewController inherit live AppKit changes.
    final Object? argument =
        (Platform.isMacOS && isSystemMode) ? null : effectiveIsDark;
    try {
      await _channel.invokeMethod<void>('setDarkTheme', argument);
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
