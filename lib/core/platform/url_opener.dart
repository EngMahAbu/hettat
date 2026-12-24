import 'dart:io';

/// Opens external HTTP(S) URLs in the user's default browser without extra plugins.
class UrlOpener {
  UrlOpener._();

  static const githubNewIssueUrl =
      'https://github.com/EngMahAbu/hettat/issues/new';

  static Future<void> openUrl(String url) async {
    if (Platform.isLinux) {
      await Process.start('xdg-open', [url]);
    } else if (Platform.isWindows) {
      await Process.start('cmd', ['/c', 'start', '', url]);
    } else if (Platform.isMacOS) {
      await Process.start('open', [url]);
    }
  }

  /// Builds a GitHub New Issue URL pre-filled with a title and body.
  /// Keeps the URL safely under browser length limits by truncating long bodies
  /// (full report is always copied to clipboard by the caller).
  static String buildGitHubIssueUrl({
    required String title,
    required String body,
  }) {
    const maxBodyChars = 3500;
    final pasteShortcut = Platform.isMacOS ? 'Cmd+V' : 'Ctrl+V';
    final trimmedBody = body.length > maxBodyChars
        ? '${body.substring(0, maxBodyChars)}\n\n... *(truncated — full diagnostic report was copied to your clipboard; paste here with $pasteShortcut)*'
        : body;

    final uri = Uri.parse(githubNewIssueUrl).replace(
      queryParameters: {
        'title': title,
        'body': trimmedBody,
      },
    );
    return uri.toString();
  }
}
