import 'dart:io' show File;

/// Another program changed the file while it was being edited.
class FileChangedException implements Exception {
  final String path;

  const FileChangedException(this.path);

  @override
  String toString() =>
      'The file was changed by another program in the meantime: $path';
}

/// Applies [edit] to the text of [file]. The file is replaced as described at
/// [replaceFileSafely]. Returns false if [edit] changes nothing.
Future<bool> editTextFile(File file, String Function(String text) edit) async {
  final lastModified = await file.lastModified();
  final text = await file.readAsString();
  final newText = edit(text);
  if (newText == text) return false;

  await replaceFileSafely(file, newText, expectedLastModified: lastModified);
  return true;
}

/// Replaces the content of [file] in one step, so that it is never incomplete.
/// The previous version is kept next to it with the extension `.bak`.
///
/// Throws a [FileChangedException] when the file was modified after
/// [expectedLastModified].
Future<void> replaceFileSafely(
  File file,
  String content, {
  DateTime? expectedLastModified,
}) async {
  final exists = await file.exists();
  // Replace the file that a link points to, not the link
  final target = exists ? File(await file.resolveSymbolicLinks()) : file;
  final newFile = File('${target.path}.tmp');

  Future<void> checkNotModified() async {
    if (expectedLastModified != null &&
        await target.lastModified() != expectedLastModified) {
      throw FileChangedException(file.path);
    }
  }

  try {
    await newFile.writeAsString(content, flush: true);
    await checkNotModified();
    if (exists) await copyFileSafely(target, '${target.path}.bak');
    await checkNotModified();
    await newFile.rename(target.path);
  } finally {
    if (await newFile.exists()) await newFile.delete();
  }
}

/// Replaces the content of [file] in one step, without keeping the previous one.
Future<void> writeBytesSafely(File file, List<int> bytes) async {
  final newFile = File('${file.path}.tmp');
  try {
    await newFile.writeAsBytes(bytes, flush: true);
    await newFile.rename(file.path);
  } finally {
    if (await newFile.exists()) await newFile.delete();
  }
}

/// Copies [file] to [newPath], which gets a complete copy or none at all.
Future<void> copyFileSafely(File file, String newPath) async {
  final newFile = File('$newPath.tmp');
  try {
    await file.copy(newFile.path);
    await newFile.rename(newPath);
  } finally {
    if (await newFile.exists()) await newFile.delete();
  }
}
