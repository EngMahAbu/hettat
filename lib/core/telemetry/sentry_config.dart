import 'dart:async';

import 'package:sentry_flutter/sentry_flutter.dart';

/// Central configuration and privacy scrubber for Sentry crash reporting.
class SentryConfig {
  SentryConfig._();

  static const dsn = String.fromEnvironment(
    'SENTRY_DSN',
    defaultValue:
        'https://b52e5c70ba0fc42a0e29c9b074d9f6bd@o4512647778729984.ingest.de.sentry.io/4512647788888144',
  );

  /// User-controllable switch from Settings (enabled by default).
  static bool crashReportingEnabled = true;

  static final _linuxHomeRegex = RegExp(r'/home/[^/\s]+');
  static final _macUsersRegex = RegExp(r'/Users/[^/\s]+');
  static final _winUsersRegex = RegExp(r'[A-Za-z]:\\Users\\[^\\\s]+');

  /// Redacts local OS usernames from paths before telemetry leaves the machine.
  static String scrubPersonalPaths(String input) {
    return input
        .replaceAll(_linuxHomeRegex, '/home/<redacted>')
        .replaceAll(_macUsersRegex, '/Users/<redacted>')
        .replaceAll(_winUsersRegex, r'C:\Users\<redacted>');
  }

  static FutureOr<SentryEvent?> beforeSend(
    SentryEvent event,
    Hint hint,
  ) {
    if (!crashReportingEnabled) {
      return null;
    }

    if (event.exceptions != null) {
      for (final ex in event.exceptions!) {
        if (ex.value != null) {
          ex.value = scrubPersonalPaths(ex.value!);
        }
      }
    }

    if (event.breadcrumbs != null) {
      for (final b in event.breadcrumbs!) {
        if (b.message != null) {
          b.message = scrubPersonalPaths(b.message!);
        }
      }
    }

    if (event.message != null) {
      event.message = SentryMessage(
        scrubPersonalPaths(event.message!.formatted),
      );
    }

    return event;
  }
}
