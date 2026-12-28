import 'dart:io' show File;

import 'package:path/path.dart' as p;
import 'package:tts_mod_vault/src/state/mods/asset_references.dart'
    show AssetReferences;
import 'package:tts_mod_vault/src/utils.dart'
    show getAssetFileNameFromURL, getAssetKeyFromPath, getAssetKeyFromURL;
import 'package:tts_mod_vault/src/utils/safe_file_writer.dart'
    show copyFileSafely;

/// Gives asset files the names that belong to their new URLs, after the JSON
/// files were changed. [newUrlsByPath] maps the current path to the new URLs.
///
/// A file that is still in use under its old name is copied. That is also done
/// when [references] is null, because the use is unknown then. An existing file
/// is never replaced. Returns a message for each file that failed.
Future<List<String>> moveAssetFiles(
  Map<String, Set<String>> newUrlsByPath,
  AssetReferences? references,
) async {
  final errors = <String>[];

  for (final MapEntry(key: path, value: newUrls) in newUrlsByPath.entries) {
    final oldKey = getAssetKeyFromPath(path);
    final newPaths = {
      for (final url in newUrls)
        if (getAssetKeyFromURL(url) != oldKey)
          p.join(p.dirname(path),
              '${getAssetFileNameFromURL(url)}${p.extension(path)}'),
    };
    final isStillUsed = references == null ||
        references.usersOf(oldKey).isNotEmpty ||
        newPaths.length < newUrls.length;

    for (final newPath in newPaths) {
      try {
        final file = File(path);
        if (!await file.exists() || await File(newPath).exists()) continue;

        isStillUsed || newPath != newPaths.last
            ? await copyFileSafely(file, newPath)
            : await file.rename(newPath);
      } catch (e) {
        errors.add('$path: $e');
      }
    }
  }
  return errors;
}
