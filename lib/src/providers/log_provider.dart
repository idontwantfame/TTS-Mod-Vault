import 'package:hooks_riverpod/hooks_riverpod.dart' show StateNotifier;
import 'package:tts_mod_vault/src/models/log_entry.dart'
    show LogEntry, LogLevel;
import 'package:tts_mod_vault/src/providers/log_file.dart' show LogFile;
import 'package:tts_mod_vault/src/state/delete_assets/delete_files.dart'
    show DeleteFilesResult;

class LogNotifier extends StateNotifier<List<LogEntry>> {
  static const int maxEntries = 10000;

  LogFile? _file;

  LogNotifier() : super([]);

  /// Also writes the log to a file in [folder], including the entries so far.
  void startFile(String folder) {
    if (_file != null) return;

    final file = LogFile(folder, onError: (error) {
      addWarning('The log can\'t be saved to a file: $error');
    });
    _file = file;
    file.write('--- Started ${DateTime.now()} ---');
    for (final entry in state) {
      file.write(entry.fileLogLine);
    }
    addDebug('This log is also saved to ${file.file.path}');
  }

  /// Completes when all entries are in the file.
  Future<void> flushFile() async => await _file?.flush();

  /// Add an info-level log entry
  void addInfo(String message) {
    _addEntry(LogEntry(message: message, level: LogLevel.info));
  }

  /// Add a success-level log entry
  void addSuccess(String message) {
    _addEntry(LogEntry(message: message, level: LogLevel.success));
  }

  /// Add a warning-level log entry
  void addWarning(String message) {
    _addEntry(LogEntry(message: message, level: LogLevel.warning));
  }

  /// Add an error-level log entry
  void addError(String message) {
    _addEntry(LogEntry(message: message, level: LogLevel.error));
  }

  /// Add a debug-level log entry
  void addDebug(String message) {
    _addEntry(LogEntry(message: message, level: LogLevel.debug));
  }

  /// Log which files were deleted and which could not be
  void addDeletedFiles(DeleteFilesResult result) {
    if (result.deleted.isNotEmpty) {
      addInfo('Deleted ${result.deleted.length} file(s):\n'
          '${result.deleted.join('\n')}');
    }
    if (result.failed.isNotEmpty) {
      final details =
          result.failed.entries.map((e) => '${e.key}: ${e.value}').join('\n');
      addError('Could not delete ${result.failed.length} file(s):\n$details');
    }
  }

  /// Add a log entry to the list, maintaining max entry limit
  void _addEntry(LogEntry entry) {
    _file?.write(entry.fileLogLine);
    final newState = [...state, entry];

    // Remove oldest entries if we exceed the limit
    if (newState.length > maxEntries) {
      state = newState.sublist(newState.length - maxEntries);
    } else {
      state = newState;
    }
  }

  /// Clear all log entries
  void clear() {
    state = [];
  }
}
