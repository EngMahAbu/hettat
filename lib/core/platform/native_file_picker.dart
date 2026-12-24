import 'dart:io';

import 'package:file_selector/file_selector.dart';
import 'package:flutter/services.dart';

/// Uses GTK's `GtkFileChooserNative` (XDG Desktop Portal / native GNOME Files)
/// on Linux, and `file_selector` on Windows and other platforms.
class NativeFilePicker {
  NativeFilePicker._();

  static const _channel = MethodChannel('hettat/file_picker');

  static const _videoTypeGroup = XTypeGroup(
    label: 'Videos',
    extensions: ['mp4', 'mkv', 'mov', 'm4v'],
  );

  static Future<List<String>> pickVideoFiles({required bool multiple}) async {
    if (Platform.isLinux) {
      try {
        final result = await _channel.invokeListMethod<String>(
          'pickFiles',
          {
            'multiple': multiple,
            'title': multiple ? 'Select Video Recordings' : 'Select Video Recording',
          },
        );
        return result ?? const [];
      } on MissingPluginException {
        // Fallback to file_selector in tests or if channel unavailable.
      }
    }

    if (multiple) {
      final files = await openFiles(acceptedTypeGroups: [_videoTypeGroup]);
      return files.map((f) => f.path).toList();
    } else {
      final file = await openFile(acceptedTypeGroups: [_videoTypeGroup]);
      return file != null ? [file.path] : const [];
    }
  }

  static Future<String?> pickDirectory({String? initialDirectory}) async {
    if (Platform.isLinux) {
      try {
        return await _channel.invokeMethod<String>(
          'pickDirectory',
          {
            'title': 'Select Output Folder',
            'initialDirectory': initialDirectory,
          },
        );
      } on MissingPluginException {
        // Fallback to file_selector.
      }
    }

    return getDirectoryPath(
      initialDirectory: initialDirectory,
      confirmButtonText: 'Select Output Folder',
      canCreateDirectories: true,
    );
  }
}
