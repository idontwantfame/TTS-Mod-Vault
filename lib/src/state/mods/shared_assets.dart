import 'package:tts_mod_vault/src/state/asset/models/asset_lists_model.dart'
    show AssetLists;
import 'package:tts_mod_vault/src/state/mods/asset_list_builder.dart'
    show buildAssetListsFromUrls;
import 'package:tts_mod_vault/src/state/mods/mod_model.dart'
    show AudioAssetVisibility;
import 'package:tts_mod_vault/src/utils.dart' show getAssetKeyFromURL;

/// Finds the paths of mods that reference any of the affected filenames.
/// Runs in an isolate.
Set<String> findAffectedMods(
  Map<String, Map<String, String>?> allModUrls,
  Set<String> affectedFilenames,
  String? excludeJsonFilePath,
) {
  final affectedModPaths = <String>{};

  for (final entry in allModUrls.entries) {
    final modPath = entry.key;
    if (modPath == excludeJsonFilePath) continue;

    final urls = entry.value;
    if (urls == null) continue;

    for (final url in urls.keys) {
      if (affectedFilenames.contains(getAssetKeyFromURL(url))) {
        affectedModPaths.add(modPath);
        break;
      }
    }
  }

  return affectedModPaths;
}

/// Recomputes asset lists for affected mods. Runs in an isolate.
List<(String, AssetLists, int, int, bool)> recomputeAssetLists({
  required Set<String> affectedModPaths,
  required Map<String, Map<String, String>?> allModUrls,
  required Map<String, String> assetBundles,
  required Map<String, String> audio,
  required Map<String, String> images,
  required Map<String, String> models,
  required Map<String, String> pdf,
  required bool ignoreAudioGlobal,
  required Map<String, AudioAssetVisibility> modAudioPreferences,
}) {
  final results = <(String, AssetLists, int, int, bool)>[];

  for (final jsonFilePath in affectedModPaths) {
    final urls = allModUrls[jsonFilePath];
    if (urls == null) continue;

    final assetData = buildAssetListsFromUrls(
      urls,
      assetBundles,
      audio,
      images,
      models,
      pdf,
      ignoreAudioGlobal,
      jsonFilePath,
      modAudioPreferences,
    );

    results.add(
        (jsonFilePath, assetData.$1, assetData.$2, assetData.$3, assetData.$4));
  }

  return results;
}
