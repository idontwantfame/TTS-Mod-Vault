import 'dart:io' show File;

class DeleteFilesResult {
  /// Paths of the files that no longer exist.
  final List<String> deleted;

  /// Paths of the files that could not be deleted, with the reason.
  final Map<String, String> failed;

  const DeleteFilesResult({required this.deleted, required this.failed});
}

/// Deletes the files at [paths]. One failure doesn't stop the others.
Future<DeleteFilesResult> deleteFiles(Iterable<String> paths) async {
  final deleted = <String>[];
  final failed = <String, String>{};

  for (final path in paths.toSet()) {
    try {
      final file = File(path);
      if (await file.exists()) await file.delete();
      deleted.add(path);
    } catch (e) {
      failed[path] = e.toString();
    }
  }

  return DeleteFilesResult(deleted: deleted, failed: failed);
}
