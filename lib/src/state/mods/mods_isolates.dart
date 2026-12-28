import 'dart:convert' show utf8;
import 'dart:io' show Directory, File;

import 'package:flutter/material.dart' show debugPrint;
import 'package:path/path.dart' as path;
import 'package:tts_mod_vault/src/state/backup/backup_status_enum.dart'
    show ExistingBackupStatusEnum;
import 'package:tts_mod_vault/src/state/enums/asset_type_enum.dart'
    show AssetTypeEnum;
import 'package:tts_mod_vault/src/state/mods/asset_list_builder.dart'
    show buildAssetListsFromUrls;
import 'package:tts_mod_vault/src/state/mods/cached_urls.dart'
    show CachedUrls, getFileStamp;
import 'package:tts_mod_vault/src/state/mods/item_metadata.dart'
    show extractInitialModMetadata;
import 'package:tts_mod_vault/src/state/mods/mod_model.dart'
    show AudioAssetVisibility, InitialMod, Mod, ModTypeEnum;
import 'package:tts_mod_vault/src/utils.dart'
    show newSteamUserContentUrl, oldCloudUrl;

final urlRegex = RegExp(
  // Scheme-bearing URLs (https://something) are valid in TTS even without a TLD.
  // Scheme-less URLs still require a TLD-like domain (e.g. steamusercontent-a.akamaihd.net/...).
  r'[a-zA-Z]+:\/\/[^{}"\s]+|[a-zA-Z0-9.-]+\.[a-z]{2,}(?:\/[^{}"]*)?',
  caseSensitive: false,
);

class IsolateWorkData {
  final List<List<InitialMod>> batches;

  /// By the path of the JSON file.
  final Map<String, CachedUrls?> cachedUrls;
  final bool ignoreAudioAssets;

  /// By the path of the JSON file.
  final Map<String, AudioAssetVisibility> modAudioPreferences;
  // Asset existence maps for O(1) lookups
  final Map<String, String> existingAssetBundles;
  final Map<String, String> existingAudio;
  final Map<String, String> existingImages;
  final Map<String, String> existingModels;
  final Map<String, String> existingPdf;

  IsolateWorkData({
    required this.batches,
    required this.cachedUrls,
    required this.ignoreAudioAssets,
    required this.modAudioPreferences,
    required this.existingAssetBundles,
    required this.existingAudio,
    required this.existingImages,
    required this.existingModels,
    required this.existingPdf,
  });
}

class IsolateWorkResult {
  final List<Mod> processedMods;
  final List<ModStorageUpdate> storageUpdates;
  final List<FileReadError> errors;

  IsolateWorkResult({
    required this.processedMods,
    required this.storageUpdates,
    required this.errors,
  });
}

/// A JSON file that is missing in the list, because it can't be read.
typedef FileReadError = ({String filePath, String message});

class ModStorageUpdate {
  final String jsonFilePath;
  final CachedUrls urls;

  const ModStorageUpdate(this.jsonFilePath, this.urls);
}

Future<IsolateWorkResult> processMultipleBatchesInIsolate(
  IsolateWorkData workData,
) async {
  final List<Mod> allProcessedMods = [];
  final List<ModStorageUpdate> allStorageUpdates = [];
  final List<FileReadError> errors = [];

  for (int batchIndex = 0; batchIndex < workData.batches.length; batchIndex++) {
    final batch = workData.batches[batchIndex];

    for (final mod in batch) {
      try {
        var cached = workData.cachedUrls[mod.jsonFilePath];

        if (cached == null || cached.fileStamp != mod.fileStamp) {
          cached = CachedUrls(
              await extractUrlsFromJson(mod.jsonFilePath), mod.fileStamp);
          allStorageUpdates.add(ModStorageUpdate(mod.jsonFilePath, cached));
        }

        // Build asset lists eagerly in isolate with O(1) lookups
        final assetLists = buildAssetListsFromUrls(
          cached.urls,
          workData.existingAssetBundles,
          workData.existingAudio,
          workData.existingImages,
          workData.existingModels,
          workData.existingPdf,
          workData.ignoreAudioAssets,
          mod.jsonFilePath,
          workData.modAudioPreferences,
        );

        final completeMod = Mod.fromInitial(
          mod,
          assetLists: assetLists.$1,
          assetCount: assetLists.$2,
          existingAssetCount: assetLists.$3,
          missingAssetCount: assetLists.$2 - assetLists.$3,
          hasAudioAssets: assetLists.$4,
          audioVisibility: workData.modAudioPreferences[mod.jsonFilePath] ??
              AudioAssetVisibility.useGlobalSetting,
        );

        allProcessedMods.add(completeMod);
      } catch (e) {
        errors.add((filePath: mod.jsonFilePath, message: '$e'));
      }
    }
  }

  return IsolateWorkResult(
    processedMods: allProcessedMods,
    storageUpdates: allStorageUpdates,
    errors: errors,
  );
}

/// The stamp is taken first, so a change in the meantime is noticed later.
Future<CachedUrls> readUrls(String filePath) async {
  final fileStamp = await getFileStamp(filePath);
  return CachedUrls(await extractUrlsFromJson(filePath), fileStamp);
}

Future<Map<String, String>> extractUrlsFromJson(String filePath) async {
  return extractUrlsFromJsonString(await readJsonText(filePath));
}

/// Reads a JSON file. Invalid characters are replaced, because one of them must
/// not hide the rest of the file.
Future<String> readJsonText(String filePath) async {
  return utf8.decode(await File(filePath).readAsBytes(), allowMalformed: true);
}

/// The asset links in [jsonString] exactly as they are written, for example
/// with a space in the middle.
Iterable<String> extractRawLinks(String jsonString) =>
    _extractUrlsWithRegex(jsonString).keys;

Map<String, String> extractUrlsFromJsonString(String jsonString) {
  Map<String, String> urls = {};

  try {
    // Use regex extraction instead of full JSON parsing. A single pass handles
    // both plain JSON and asset URLs embedded as escaped JSON in Lua scripts.
    urls = _extractUrlsWithRegex(jsonString);
  } catch (e) {
    debugPrint('extractUrlsFromJson error: $e');
  }

  Map<String, String> finalUrls = {};

  for (final url in urls.entries) {
    if (url.key.startsWith("file:/")) {
      continue;
    }

    final processedUrls = _processUrl(url.key, url.value);
    finalUrls.addAll(processedUrls);
  }

  return finalUrls.map((key, value) => MapEntry(
        key.replaceAll(oldCloudUrl, newSteamUserContentUrl),
        value,
      ));
}

// Separates one url into multiple entries and/or removes {prefix} such as {en}
// Example input urlKey: {en}https://www.en-example.com{fr}https://www.fr-example.com
Map<String, String> _processUrl(String urlKey, String value) {
  final matches = urlRegex.allMatches(urlKey);

  final urls = matches.map((m) => m.group(0)).nonNulls.toList();

  Map<String, String> finalUrls = {};
  for (final url in urls) {
    final trimmedUrl =
        url.replaceAll(RegExp(r'\\+[rn]'), ''); // Remove literal \r and \n
    finalUrls[trimmedUrl] = value;
  }

  return finalUrls;
}

// Asset links are matched by the exact AssetTypeEnum subtypes, in three forms.
// A Lua script or script state is text inside the JSON file, so its quotes are
// escaped once for each level of nesting: \", \\\" and so on.
final _assetUrlPatterns = [
  for (final type in AssetTypeEnum.values)
    for (final key in type.subtypes) ...[
      // JSON: "Key": "url"
      (key, RegExp('"$key' r'\\*"\s*:\s*\\*"([^"]*)"')),
      // Lua: Key = "url" or ["Key"] = "url"
      (key, RegExp('\\b$key$_luaKeyEnd' r'\s*=\s*\\*"([^"]*)"')),
      // Lua: Key = 'url' or ['Key'] = 'url'
      (key, RegExp('\\b$key$_luaKeyEnd' r"\s*=\s*'([^']*)'")),
    ],
];
const _luaKeyEnd = r"""(?:\\*["']\s*\])?""";
final _trailingBackslashes = RegExp(r'\\+$');
final _escapedSlash = RegExp(r'\\+/');

Map<String, String> _extractUrlsWithRegex(String jsonString) {
  final urls = <String, String>{};

  for (final (key, pattern) in _assetUrlPatterns) {
    for (final match in pattern.allMatches(jsonString)) {
      final url = match
          .group(1)!
          .replaceFirst(_trailingBackslashes, '')
          .replaceAll(_escapedSlash, '/');
      if (url.isNotEmpty) urls[url] = key;
    }
  }

  return urls;
}

Future<String?> _getImageFilePathIsolate(
  String modDirectory,
  String fileName,
) async {
  String? imageFilePath;

  final imageWorkshopDir =
      path.join(path.dirname(modDirectory), '$fileName.png');
  final workshopDirFile = File(imageWorkshopDir);

  if (await workshopDirFile.exists()) {
    imageFilePath = imageWorkshopDir;
  } else {
    final imageThumbnailsDir =
        path.join(path.dirname(modDirectory), 'Thumbnails', '$fileName.png');
    final thumbnailsDirFile = File(imageThumbnailsDir);

    if (await thumbnailsDirFile.exists()) {
      imageFilePath = imageThumbnailsDir;
    }
  }

  return imageFilePath;
}

typedef InitialModsResult = ({
  List<InitialMod> mods,
  List<FileReadError> errors,
});

class InitialModsIsolateData {
  final List<String> jsonsPaths;
  final ModTypeEnum modType;

  InitialModsIsolateData({
    required this.jsonsPaths,
    required this.modType,
  });
}

Future<InitialModsResult> processInitialModsInIsolate(
  InitialModsIsolateData data,
) async {
  // Process files in parallel chunks within the isolate
  final chunkSize = 10;
  final List<InitialMod> jsonListMods = [];
  final List<FileReadError> errors = [];

  for (int i = 0; i < data.jsonsPaths.length; i += chunkSize) {
    final chunk = data.jsonsPaths.skip(i).take(chunkSize).toList();

    // Process chunk in parallel
    final futures = chunk
        .map((jsonPath) =>
            _processSingleFileOptimized(jsonPath, data.modType, errors.add))
        .toList();

    final results = await Future.wait(futures);
    jsonListMods.addAll(results.whereType<InitialMod>());
  }

  return (mods: jsonListMods, errors: errors);
}

Future<InitialMod?> _processSingleFileOptimized(
  String jsonPath,
  ModTypeEnum modType,
  void Function(FileReadError error) onError,
) async {
  final jsonFileName = path.basenameWithoutExtension(jsonPath);

  try {
    final initialModMetaData =
        await extractInitialModMetadata(jsonPath, jsonFileName, modType);

    final saveName = initialModMetaData['saveName'] ??
        ''; // Non-null (fallback to jsonFileName)
    final dateTimeStamp = initialModMetaData['dateTimeStamp']; // Can be null

    final parentFolder = path.basename(path.dirname(jsonPath));
    final imageFilePath =
        await _getImageFilePathIsolate(jsonPath, jsonFileName);
    final jsonFileStat = await File(jsonPath).stat();
    final fileStamp = await getFileStamp(jsonPath);

    return InitialMod(
      modType: modType,
      jsonFilePath: jsonPath,
      parentFolderName: parentFolder,
      saveName: saveName.isNotEmpty ? saveName.trim() : jsonFileName,
      backupStatus: ExistingBackupStatusEnum.noBackup,
      createdAtTimestamp: jsonFileStat.changed.millisecondsSinceEpoch ~/ 1000,
      lastModifiedTimestamp:
          jsonFileStat.modified.microsecondsSinceEpoch ~/ 1000,
      dateTimeStamp: dateTimeStamp,
      jsonFileName: jsonFileName,
      imageFilePath: imageFilePath,
      fileStamp: fileStamp,
    );
  } catch (e) {
    onError((filePath: jsonPath, message: '$e'));
    return null;
  }
}

/// Lists the JSON files of mods, saves or saved objects in [directoryPath].
///
/// [onError] is called for each folder that can't be read. The listing goes on
/// with the other folders unless [onError] throws.
Future<List<String>> getJsonFilesInDirectory({
  required String directoryPath,
  required List<String> ignoredSubfolders,
  required void Function(Object error) onError,
}) async {
  final List<String> jsonFilePaths = [];
  final List<String> excludeFiles = [
    'WorkshopFileInfos.json',
    'SaveFileInfos.json'
  ];

  final directory = Directory(directoryPath);

  if (!await directory.exists()) {
    return jsonFilePaths;
  }

  final entities = directory.list(recursive: true).handleError(onError);
  await for (final entity in entities) {
    if (entity is File &&
        path.extension(entity.path).toLowerCase() == '.json') {
      if (ignoredSubfolders.any((folder) {
        final relativePath = path.relative(entity.path, from: directoryPath);
        return path.split(path.dirname(relativePath)).contains(folder);
      })) {
        continue;
      }

      final fileName = path.basename(entity.path);
      if (excludeFiles.contains(fileName)) {
        continue;
      }

      jsonFilePaths.add(path.normalize(entity.path));
    }
  }

  return jsonFilePaths;
}

/// Creates adaptive batches based on file sizes and complexity
Future<List<List<InitialMod>>> createAdaptiveBatchesInIsolate(
    List<InitialMod> mods) async {
  const int targetBatchSizeBytes = 50 * 1024 * 1024; // 50MB per batch
  const int maxModsPerBatch = 100;
  const int minModsPerBatch = 5;
  const int parallelStatChunkSize = 100; // Process 100 file stats at a time

  // Get all file sizes in parallel chunks
  final List<(InitialMod, int)> modsWithSizes = [];

  for (int i = 0; i < mods.length; i += parallelStatChunkSize) {
    final chunk = mods.skip(i).take(parallelStatChunkSize).toList();

    // Process this chunk in parallel
    final chunkResults = await Future.wait(
      chunk.map((mod) async {
        try {
          final file = File(mod.jsonFilePath);
          return (mod, await file.length());
        } catch (e) {
          debugPrint(
              'createAdaptiveBatchesInIsolate - error getting file size for ${mod.jsonFilePath}: $e');
          return (mod, 0);
        }
      }),
    );

    modsWithSizes.addAll(chunkResults);
  }

  // Now create batches using the sizes we collected
  List<List<InitialMod>> batches = [];
  List<InitialMod> currentBatch = [];
  int currentBatchSize = 0;

  for (final (mod, fileSizeInBytes) in modsWithSizes) {
    if (fileSizeInBytes == 0) continue; // Skip files we couldn't read

    final shouldCreateNewBatch = currentBatch.isNotEmpty &&
        (currentBatch.length >= maxModsPerBatch ||
            (currentBatchSize + fileSizeInBytes > targetBatchSizeBytes &&
                currentBatch.length >= minModsPerBatch));

    if (shouldCreateNewBatch) {
      batches.add(List.from(currentBatch));
      currentBatch = [mod];
      currentBatchSize = fileSizeInBytes;
    } else {
      currentBatch.add(mod);
      currentBatchSize += fileSizeInBytes;
    }
  }

  // Add the last batch if it's not empty
  if (currentBatch.isNotEmpty) {
    batches.add(currentBatch);
  }

  // If there are no batches, create one with all mods
  if (batches.isEmpty && mods.isNotEmpty) {
    batches.add(mods);
  }

  return batches;
}
