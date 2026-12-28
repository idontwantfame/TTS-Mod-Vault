import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

enum LogLevel {
  info,
  success,
  warning,
  error,
  debug,
}

final _lineBreak = RegExp(r'\r\n|\r|\n');
final _controlCharacter = RegExp(r'[\x00-\x08\x0B-\x1F\x7F]');

class LogEntry {
  final String message;
  final LogLevel level;
  final DateTime timestamp;

  LogEntry({
    required this.message,
    required this.level,
    DateTime? timestamp,
  }) : timestamp = timestamp ?? DateTime.now();

  /// Get the color associated with this log level
  Color get color {
    switch (level) {
      case LogLevel.info:
        return const Color(0xFFe2e0e8);
      case LogLevel.success:
        return Colors.green;
      case LogLevel.warning:
        return Colors.yellow.shade700;
      case LogLevel.error:
        return Colors.red;
      case LogLevel.debug:
        return Colors.grey;
    }
  }

  /// Format the timestamp in human-readable format (HH:mm:ss)
  String get formattedTimestamp {
    final formatter = DateFormat('HH:mm:ss');
    return formatter.format(timestamp);
  }

  String get levelLabel {
    switch (level) {
      case LogLevel.info:
        return 'INFO';
      case LogLevel.success:
        return 'OK';
      case LogLevel.warning:
        return 'WARN';
      case LogLevel.error:
        return 'ERR';
      case LogLevel.debug:
        return 'DBG';
    }
  }

  /// Like [fullLogLine], but with the date
  String get fileLogLine {
    final date = DateFormat('yyyy-MM-dd').format(timestamp);
    return '$date $fullLogLine';
  }

  /// Full log line including level prefix, suitable for copy/export.
  ///
  /// Further lines are indented, so that a file name with a line break can't
  /// look like another entry.
  String get fullLogLine {
    final text = message
        .replaceAll(_lineBreak, '\n    ')
        .replaceAll(_controlCharacter, ' ');
    return '[$formattedTimestamp] [$levelLabel] $text';
  }
}
