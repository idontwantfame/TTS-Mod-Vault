import 'package:tts_mod_vault/src/state/asset/models/asset_lists_model.dart'
    show AssetLists;
import 'package:tts_mod_vault/src/state/asset/models/asset_model.dart'
    show Asset;
import 'package:tts_mod_vault/src/state/enums/asset_type_enum.dart'
    show AssetTypeEnum;
import 'package:tts_mod_vault/src/state/mods/mod_model.dart'
    show AudioAssetVisibility;
import 'package:tts_mod_vault/src/utils.dart' show getFileNameFromURL;

/// Builds AssetLists from URLs with O(1) existence checks
/// This function runs in isolate and doesn't have access to Riverpod
/// Returns: (AssetLists, totalCount, existingCount, hasAudio)
(AssetLists, int, int, bool) buildAssetListsFromUrls(
  Map<String, String> urlsData,
  Map<String, String> assetBundles,
  Map<String, String> audio,
  Map<String, String> images,
  Map<String, String> models,
  Map<String, String> pdf,
  bool ignoreAudioGlobal,
  String modJsonFilePath,
  Map<String, AudioAssetVisibility> modAudioPreferences,
) {
  // Group URLs by type
  Map<AssetTypeEnum, List<String>> urlsByType = {
    for (final type in AssetTypeEnum.values) type: [],
  };

  // Track if mod has audio assets (regardless of filtering)
  bool hasAudioInJson = false;

  for (final entry in urlsData.entries) {
    for (final assetType in AssetTypeEnum.values) {
      if (assetType.subtypes.contains(entry.value)) {
        // Check if this is an audio asset
        if (assetType == AssetTypeEnum.audio) {
          hasAudioInJson = true;

          // Use switch expression for type-safe handling
          final modVisibility = modAudioPreferences[modJsonFilePath] ??
              AudioAssetVisibility.useGlobalSetting;

          final ignoreAudio = switch (modVisibility) {
            AudioAssetVisibility.alwaysShow => false,
            AudioAssetVisibility.alwaysHide => true,
            AudioAssetVisibility.useGlobalSetting => ignoreAudioGlobal,
          };

          if (ignoreAudio) {
            break; // Skip adding to urlsByType
          }
        }

        urlsByType[assetType]!.add(entry.key);
        break;
      }
    }
  }

  // Build Asset objects with O(1) lookups
  final allAssets = <List<Asset>>[];

  for (final type in AssetTypeEnum.values) {
    final assetMap = switch (type) {
      AssetTypeEnum.assetBundle => assetBundles,
      AssetTypeEnum.audio => audio,
      AssetTypeEnum.image => images,
      AssetTypeEnum.model => models,
      AssetTypeEnum.pdf => pdf,
    };

    final assets = urlsByType[type]!.map((url) {
      final filename = getFileNameFromURL(url);
      final filepath = assetMap[filename]; // O(1) lookup!

      return Asset(
        url: url,
        fileExists: filepath != null,
        type: type,
        filePath: filepath,
      );
    }).toList();

    allAssets.add(assets);
  }

  final totalCount = allAssets.expand((list) => list).length;
  final existingFilesCount = allAssets
      .expand((list) => list)
      .where((asset) => asset.fileExists)
      .length;

  return (
    AssetLists(
      assetBundles: allAssets[0],
      audio: allAssets[1],
      images: allAssets[2],
      models: allAssets[3],
      pdf: allAssets[4],
    ),
    totalCount,
    existingFilesCount,
    hasAudioInJson,
  );
}
