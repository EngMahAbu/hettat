enum LogLevel {
  info,
  command,
  output,
  warning,
  error,
  success,
}

/// Single entry in the collapsible under-the-hood console log.
class ConsoleLogEntry {
  const ConsoleLogEntry({
    required this.timestamp,
    required this.level,
    required this.message,
  });

  final DateTime timestamp;
  final LogLevel level;
  final String message;
}
