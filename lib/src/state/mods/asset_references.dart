import 'dart:io' show Directory, Platform;
import 'dart:isolate' show Isolate;
import 'dart:math' show max;

import 'package:collection/collection.dart' show ListExtensions;
import 'package:tts_mod_vault/src/state/mods/mods_isolates.dart'
    show
        extractRawLinks,
        extractUrlsFromJsonString,
        getJsonFilesInDirectory,
        readJsonText;
import 'package:tts_mod_vault/src/utils.dart' show getAssetKeyFromURL;

/// Thrown when it isn't certain which asset files are in use. Nothing may be
/// deleted in that case.
class AssetReferencesException implements Exception {
  final String message;

  const AssetReferencesException(this.message);

  @override
  String toString() => message;
}

/// Which JSON files use which asset files.
class AssetReferences {
  final Map<String, Set<String>> _jsonPathsByAssetKey;

  const AssetReferences(this._jsonPathsByAssetKey);

  Set<String> get assetKeys => _jsonPathsByAssetKey.keys.toSet();

  /// Paths of the JSON files that use the asset with [assetKey].
  Set<String> usersOf(String assetKey) =>
      _jsonPathsByAssetKey[assetKey] ?? const {};
}

/// Reads the asset links of every JSON file in [directories] from disk.
///
/// This deliberately ignores the cache, the list on screen and the display
/// settings: a file that the app doesn't show still needs its assets. Throws
/// if a folder or a file can't be read completely.
Future<AssetReferences> readAssetReferences(List<String> directories) async {
  final jsonPaths = await Isolate.run(() => _listJsonFiles(directories));

  final numberOfIsolates = max(Platform.numberOfProcessors - 2, 2);
  final chunkSize = max((jsonPaths.length / numberOfIsolates).ceil(), 1);
  final chunks = await Future.wait(
    jsonPaths
        .slices(chunkSize)
        .map((chunk) => Isolate.run(() => _readAssetKeys(chunk))),
  );

  final jsonPathsByAssetKey = <String, Set<String>>{};
  for (final entry in chunks.expand((chunk) => chunk.entries)) {
    for (final assetKey in entry.value) {
      jsonPathsByAssetKey.putIfAbsent(assetKey, () => {}).add(entry.key);
    }
  }
  return AssetReferences(jsonPathsByAssetKey);
}

Future<List<String>> _listJsonFiles(List<String> directories) async {
  final jsonPaths = <String>{};
  for (final directory in directories) {
    if (!await Directory(directory).exists()) {
      throw AssetReferencesException('The folder $directory was not found');
    }
    jsonPaths.addAll(await getJsonFilesInDirectory(
      directoryPath: directory,
      ignoredSubfolders: const [],
      onError: (error) => throw AssetReferencesException(
          'The folder $directory could not be read: $error'),
    ));
  }
  return jsonPaths.toList();
}

Future<Map<String, Set<String>>> _readAssetKeys(List<String> jsonPaths) async {
  final assetKeysByJsonPath = <String, Set<String>>{};
  for (final jsonPath in jsonPaths) {
    final String text;
    try {
      text = (await readJsonText(jsonPath)).trim();
    } catch (e) {
      throw AssetReferencesException('$jsonPath could not be read: $e');
    }
    if (!text.endsWith('}') && !text.endsWith(']')) {
      throw AssetReferencesException(
          '$jsonPath is empty or incomplete, so the assets it uses are unknown');
    }
    // The app ends URLs at a space. Other programs may not, so a file that is
    // named after the whole link counts as used, too.
    assetKeysByJsonPath[jsonPath] = {
      ...extractUrlsFromJsonString(text).keys,
      ...extractRawLinks(text),
    }.map(getAssetKeyFromURL).toSet();
  }
  return assetKeysByJsonPath;
}
