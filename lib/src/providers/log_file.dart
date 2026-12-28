import 'dart:io' show File, FileMode, FileSystemException;

import 'package:path/path.dart' as p;

/// Appends the log to a file, so that it can be read after the app was closed.
///
/// When the file gets too large, it becomes `log.old.txt` and a new one starts.
class LogFile {
  static const fileName = 'log.txt';
  static const oldFileName = 'log.old.txt';

  final File file;
  final int maxLength;

  /// Called when the file can't be written. Nothing is written afterwards.
  final void Function(Object error) onError;

  final StringBuffer _buffer = StringBuffer();
  Future<void>? _writing;
  bool _hasFailed = false;

  LogFile(
    String folder, {
    required this.onError,
    this.maxLength = 5 * 1024 * 1024,
  }) : file = File(p.join(folder, fileName));

  void write(String text) {
    if (_hasFailed) return;

    _buffer.writeln(text);
    _writing ??= _writeBuffer().whenComplete(() => _writing = null);
  }

  /// Completes when everything is written.
  Future<void> flush() async => await _writing;

  Future<void> _writeBuffer() async {
    try {
      while (_buffer.isNotEmpty) {
        final text = _buffer.toString();
        _buffer.clear();
        await _startNewFileIfTooLarge();
        await file.writeAsString(text, mode: FileMode.append);
      }
    } on FileSystemException catch (e) {
      _hasFailed = true;
      _buffer.clear();
      onError(e);
    }
  }

  Future<void> _startNewFileIfTooLarge() async {
    if (!await file.exists() || await file.length() < maxLength) return;

    final oldFile = File(p.join(p.dirname(file.path), oldFileName));
    if (await oldFile.exists()) await oldFile.delete();
    await file.rename(oldFile.path);
  }
}
