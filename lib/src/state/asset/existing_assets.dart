import 'dart:io' show Directory, File;
import 'dart:isolate' show Isolate;

import 'package:flutter/foundation.dart' show compute, debugPrint;
import 'package:hooks_riverpod/hooks_riverpod.dart' show Ref, StateNotifier;
import 'package:path/path.dart' as path;
import 'package:tts_mod_vault/src/state/asset/existing_assets_state.dart'
    show ExistingAssetsListsState;
import 'package:tts_mod_vault/src/state/enums/asset_type_enum.dart'
    show AssetTypeEnum;
import 'package:path/path.dart' as p;
import 'package:tts_mod_vault/src/state/provider.dart' show directoriesProvider;
import 'package:tts_mod_vault/src/utils.dart'
    show getFileNameFromURL, newSteamUserContentUrl, oldCloudUrl;

class ExistingAssetsNotifier extends StateNotifier<ExistingAssetsListsState> {
  final Ref ref;

  ExistingAssetsNotifier(this.ref) : super(ExistingAssetsListsState.empty());

  Future<void> loadExistingAssetsLists() async {
    debugPrint('loadExistingAssetsLists - started at ${DateTime.now()}');

    final directoryPaths = {
      for (final type in AssetTypeEnum.values)
        type: ref.read(directoriesProvider.notifier).getDirectoryByType(type)
    };

    final scanned = await Future.wait([
      for (final type in AssetTypeEnum.values)
        compute(_getDirectoryFileNamesAndPaths, directoryPaths[type]!)
    ]);

    final assetMaps = {
      for (final (index, type) in AssetTypeEnum.values.indexed)
        type: _withNewerFiles(type, directoryPaths[type]!, scanned[index])
    };

    state = ExistingAssetsListsState(
      assetBundles: assetMaps[AssetTypeEnum.assetBundle]!,
      audio: assetMaps[AssetTypeEnum.audio]!,
      images: assetMaps[AssetTypeEnum.image]!,
      models: assetMaps[AssetTypeEnum.model]!,
      pdf: assetMaps[AssetTypeEnum.pdf]!,
    );

    debugPrint('loadExistingAssetsLists - finished at ${DateTime.now()}');
  }

  Future<void> setExistingAssetsListByType(AssetTypeEnum type) async {
    final directoryPath =
        ref.read(directoriesProvider.notifier).getDirectoryByType(type);

    final assetMap = await Isolate.run(
      () => _getDirectoryFileNamesAndPaths(directoryPath),
    );

    _updateStateByType(type, _withNewerFiles(type, directoryPath, assetMap));
  }

  /// Adds the files that were stored after the scan listed the directory.
  Map<String, String> _withNewerFiles(
    AssetTypeEnum type,
    String directoryPath,
    Map<String, String> scanned,
  ) =>
      {
        for (final MapEntry(key: name, value: filePath)
            in _getAssetMapByType(type).entries)
          if (!scanned.containsKey(name) &&
              p.isWithin(directoryPath, filePath) &&
              File(filePath).existsSync())
            name: filePath,
        ...scanned,
      };

  void addExistingAsset(AssetTypeEnum type, String filename, String filepath) {
    final currentMap = _getAssetMapByType(type);
    final updatedMap = Map<String, String>.from(currentMap)..[filename] = filepath;
    _updateStateByType(type, updatedMap);
  }

  void addExistingAssetsBatch(AssetTypeEnum type, List<(String, String)> entries) {
    if (entries.isEmpty) return;
    final updatedMap = Map<String, String>.from(_getAssetMapByType(type));
    for (final (filename, filepath) in entries) {
      updatedMap[filename] = filepath;
    }
    _updateStateByType(type, updatedMap);
  }

  Map<String, String> _getAssetMapByType(AssetTypeEnum type) {
    return switch (type) {
      AssetTypeEnum.assetBundle => state.assetBundles,
      AssetTypeEnum.audio => state.audio,
      AssetTypeEnum.image => state.images,
      AssetTypeEnum.model => state.models,
      AssetTypeEnum.pdf => state.pdf,
    };
  }

  void _updateStateByType(AssetTypeEnum type, Map<String, String> assetMap) {
    state = switch (type) {
      AssetTypeEnum.assetBundle => state.copyWith(assetBundles: assetMap),
      AssetTypeEnum.audio => state.copyWith(audio: assetMap),
      AssetTypeEnum.image => state.copyWith(images: assetMap),
      AssetTypeEnum.model => state.copyWith(models: assetMap),
      AssetTypeEnum.pdf => state.copyWith(pdf: assetMap),
    };
  }

  bool doesAssetFileExist(String assetFileName, AssetTypeEnum type) {
    return _getAssetMapByType(type).containsKey(assetFileName);
  }

  String? getAssetFilePath(String assetFilename, AssetTypeEnum type) {
    final filepath = _getAssetMapByType(type)[assetFilename];
    return filepath != null ? path.normalize(filepath) : null;
  }
}

///
/// Top-level function required by Isolate.run
/// Returns a map of filename -> filepath for O(1) lookups
///
Future<Map<String, String>> _getDirectoryFileNamesAndPaths(
    String dirPath) async {
  final directory = Directory(dirPath);

  if (!directory.existsSync()) {
    return <String, String>{};
  }

  final files = await directory
      .list()
      .where((entity) => entity is File)
      .cast<File>()
      .toList();

  final assetMap = <String, String>{};

  for (final file in files) {
    final filename = p.basenameWithoutExtension(file.path).toLowerCase();
    final mappedFilename = filename.startsWith(getFileNameFromURL(oldCloudUrl))
        ? filename.replaceFirst(getFileNameFromURL(oldCloudUrl),
            getFileNameFromURL(newSteamUserContentUrl))
        : filename;

    assetMap[mappedFilename] = file.path;
  }

  return assetMap;
}
