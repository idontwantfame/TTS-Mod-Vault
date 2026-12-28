import 'dart:io' show Platform;
import 'dart:isolate' show Isolate;
import 'dart:math' show max;

import 'package:collection/collection.dart' show groupBy;
import 'package:flutter/foundation.dart' show compute, protected;
import 'package:flutter/material.dart' show VoidCallback, debugPrint;
import 'package:hooks_riverpod/hooks_riverpod.dart'
    show AsyncNotifier, AsyncValue;
import 'package:tts_mod_vault/src/state/action_lock.dart'
    show isBlockedByAction;
import 'package:tts_mod_vault/src/state/mods/cached_urls.dart' show CachedUrls;
import 'package:tts_mod_vault/src/state/mods/mod_model.dart'
    show InitialMod, Mod, ModTypeEnum;
import 'package:tts_mod_vault/src/state/mods/mods_isolates.dart'
    show
        FileReadError,
        InitialModsIsolateData,
        InitialModsResult,
        IsolateWorkData,
        ModStorageUpdate,
        createAdaptiveBatchesInIsolate,
        getJsonFilesInDirectory,
        processInitialModsInIsolate,
        processMultipleBatchesInIsolate;
import 'package:tts_mod_vault/src/state/mods/mods_state.dart' show ModsState;
import 'package:tts_mod_vault/src/state/provider.dart'
    show
        backupCacheProvider,
        directoriesProvider,
        existingAssetListsProvider,
        existingBackupsProvider,
        loadingMessageProvider,
        logProvider,
        modsProvider,
        multiModsProvider,
        settingsProvider,
        sortAndFilterProvider,
        storageProvider;

/// Loads all items from disk.
mixin ModsLoading on AsyncNotifier<ModsState> {
  /// The progress indicator would only flicker if it was shown for less time.
  static const _minimumLoadingTime = Duration(milliseconds: 500);

  static int get _isolateCount => max(Platform.numberOfProcessors - 2, 2);

  Future<void> saveUrls(Map<String, CachedUrls> urlsByPath);
  void resetSelectedMod();

  @protected
  Mod withCurrentBackup(Mod mod);

  Future<void> loadModsData({
    VoidCallback? onDataLoaded,
    bool clearCache = false,
  }) async {
    if (isBlockedByAction(ref, 'Refresh', except: modsProvider)) return;

    final startTime = DateTime.now();
    debugPrint('loadModsData START: $startTime');

    _showMessage('Loading');
    state = const AsyncValue.loading();

    if (clearCache) await _clearCache();
    await _loadBackups();

    try {
      _showMessage('Loading existing asset files');
      await ref
          .read(existingAssetListsProvider.notifier)
          .loadExistingAssetsLists();

      _showMessage('Creating lists of items to load');
      final pathsByType = await _listAllJsonFiles();
      final items = await _readItems(pathsByType);
      final loaded = _groupByType(items);

      // Set filters state
      ref.read(sortAndFilterProvider.notifier).resetState();
      ref.read(sortAndFilterProvider.notifier).setFolders(items);

      final remainingTime =
          _minimumLoadingTime - DateTime.now().difference(startTime);
      if (remainingTime > Duration.zero) await Future.delayed(remainingTime);

      state = AsyncValue.data(loaded);
      _keepSelection(items);
      _logLoaded(loaded, DateTime.now().difference(startTime));

      // Used in Loader
      onDataLoaded?.call();
    } catch (e) {
      debugPrint('loadModsData error: $e');
      ref.read(logProvider.notifier).addError('Failed to load mods: $e');
      state = AsyncValue.error(e, StackTrace.current);
    }
  }

  void _showMessage(String message) =>
      ref.read(loadingMessageProvider.notifier).state = message;

  Future<void> _clearCache() async {
    try {
      await ref.read(storageProvider).clearAllModData();
      await ref.read(backupCacheProvider).clear();
    } catch (e) {
      ref
          .read(logProvider.notifier)
          .addWarning('Could not clear the cache: $e');
    }
  }

  Future<void> _loadBackups() async {
    try {
      // Contains setting loading message provider
      await ref.read(existingBackupsProvider.notifier).loadExistingBackups();
    } catch (e) {
      ref.read(logProvider.notifier).addError('Could not load the backups: $e');
    }
  }

  Future<List<(ModTypeEnum, List<String>)>> _listAllJsonFiles() async {
    final directories = ref.read(directoriesProvider);
    final settings = ref.read(settingsProvider);
    final ignoredSubfolders = settings.ignoredSubfolders;

    final jsonPaths = await Future.wait([
      _listJsonFiles(directories.workshopDir, ignoredSubfolders),
      _listJsonFiles(
          directories.savesDir, ["Saved Objects", ...ignoredSubfolders]),
      if (settings.showSavedObjects)
        _listJsonFiles(directories.savedObjectsDir, ignoredSubfolders),
    ]);
    return [
      (ModTypeEnum.mod, jsonPaths[0]),
      (ModTypeEnum.save, jsonPaths[1]),
      if (settings.showSavedObjects) (ModTypeEnum.savedObject, jsonPaths[2]),
    ];
  }

  /// Lists JSON files and logs the folders that can't be read.
  Future<List<String>> _listJsonFiles(
    String directoryPath,
    List<String> ignoredSubfolders,
  ) async {
    final (jsonPaths, errors) = await Isolate.run(() async {
      final errors = <String>[];
      final jsonPaths = await getJsonFilesInDirectory(
        directoryPath: directoryPath,
        ignoredSubfolders: ignoredSubfolders,
        onError: (error) => errors.add('$error'),
      );
      return (jsonPaths, errors);
    });
    for (final error in errors) {
      ref
          .read(logProvider.notifier)
          .addError('Could not read a folder: $error');
    }
    return jsonPaths;
  }

  void _logItemsNotLoaded(Iterable<String> jsonPaths, Iterable<Mod> loaded) {
    final loadedPaths = loaded.map((mod) => mod.jsonFilePath).toSet();
    final notLoaded =
        jsonPaths.where((path) => !loadedPaths.contains(path)).toList();
    if (notLoaded.isEmpty) return;

    ref.read(logProvider.notifier).addWarning(
        '${notLoaded.length} file(s) are empty or could not be read:\n'
        '${notLoaded.join('\n')}');
  }

  Future<List<Mod>> _readItems(
      List<(ModTypeEnum, List<String>)> pathsByType) async {
    debugPrint('loadModsData - getting initial mods ${DateTime.now()}');
    final initialMods = await getInitialMods(pathsByType);
    await _tidyStorage(initialMods);

    debugPrint('loadModsData - creating adaptive batches, ${DateTime.now()}');
    final batches = await compute(createAdaptiveBatchesInIsolate, initialMods);
    final workData = [
      for (final batchesOfIsolate
          in _distributeBatchesAcrossIsolates(batches, _isolateCount))
        _createWorkData(batchesOfIsolate),
    ];

    _showMessage(_describeItemsToLoad(pathsByType));
    debugPrint('Starting ${workData.length} isolates for '
        '${batches.length} batches');
    final results = await Future.wait([
      for (final data in workData)
        compute(processMultipleBatchesInIsolate, data),
    ]);
    debugPrint('All isolates completed at ${DateTime.now()}');

    for (final result in results) {
      _logReadErrors(result.errors);
    }
    final items = [for (final result in results) ...result.processedMods];
    _logItemsNotLoaded(pathsByType.expand((e) => e.$2), items);
    await _saveReadUrls(results.expand((result) => result.storageUpdates));
    return items;
  }

  String _describeItemsToLoad(List<(ModTypeEnum, List<String>)> pathsByType) {
    final counts = [for (final (_, paths) in pathsByType) paths.length];
    return counts.length > 2
        ? 'Loading ${counts[0]} mods, ${counts[1]} saves and ${counts[2]} saved objects'
        : 'Loading ${counts[0]} mods and ${counts[1]} saves';
  }

  /// Moves old entries to their current keys and removes those of items that are
  /// no longer on disk.
  Future<void> _tidyStorage(List<InitialMod> initialMods) async {
    final storage = ref.read(storageProvider);
    final namesById = {
      for (final mod in initialMods)
        _getItemId(mod.jsonFilePath): mod.jsonFileName,
    };
    await storage.migrateAudioPreferences(namesById);
    await storage.pruneOrphanedModData(namesById.keys.toSet());
  }

  IsolateWorkData _createWorkData(List<List<InitialMod>> batches) {
    final storage = ref.read(storageProvider);
    final existingAssets = ref.read(existingAssetListsProvider);
    final paths = [
      for (final batch in batches)
        for (final mod in batch) mod.jsonFilePath,
    ];

    return IsolateWorkData(
      batches: batches,
      cachedUrls: {
        for (final path in paths) path: storage.getModUrls(_getItemId(path)),
      },
      ignoreAudioAssets: ref.read(settingsProvider).ignoreAudioAssets,
      modAudioPreferences: {
        for (final path in paths)
          path: storage.getModAudioPreference(_getItemId(path)),
      },
      // Pass asset maps for O(1) existence checks in isolate
      existingAssetBundles: existingAssets.assetBundles,
      existingAudio: existingAssets.audio,
      existingImages: existingAssets.images,
      existingModels: existingAssets.models,
      existingPdf: existingAssets.pdf,
    );
  }

  Future<void> _saveReadUrls(Iterable<ModStorageUpdate> updates) async {
    if (updates.isEmpty) return;

    _showMessage('Updating cached data');
    await saveUrls({
      for (final update in updates) update.jsonFilePath: update.urls,
    });
  }

  ModsState _groupByType(List<Mod> items) {
    final byType = groupBy(items.map(withCurrentBackup), (mod) => mod.modType);
    return ModsState(
      mods: byType[ModTypeEnum.mod] ?? [],
      saves: byType[ModTypeEnum.save] ?? [],
      savedObjects: byType[ModTypeEnum.savedObject] ?? [],
    );
  }

  /// Only a single selected item stays selected, if it still exists.
  void _keepSelection(List<Mod> items) {
    final selected = ref.read(multiModsProvider);
    if (selected.length != 1 ||
        !items.any((mod) => mod.jsonFilePath == selected.first)) {
      resetSelectedMod(); // TODO rename this + setSelectedMod
    }
  }

  void _logLoaded(ModsState loaded, Duration elapsed) {
    debugPrint('loadModsData total time: $elapsed');
    final total =
        loaded.mods.length + loaded.saves.length + loaded.savedObjects.length;
    ref.read(logProvider.notifier).addInfo('Loaded $total items'
        ' (${loaded.mods.length} mods, ${loaded.saves.length} saves)'
        ' in ${elapsed.inMilliseconds}ms');
  }

  Future<List<InitialMod>> getInitialMods(
    List<(ModTypeEnum type, List<String>)> allPaths,
  ) async {
    List<InitialMod> allMods = [];
    int allPathsLength = 0;

    for (final paths in allPaths) {
      allPathsLength += paths.$2.length;
    }

    if (allPathsLength == 0) {
      return [];
    }

    final numberOfIsolates = _isolateCount;
    final chunkSize = (allPathsLength / numberOfIsolates).ceil();
    final totalChunks = (allPathsLength / chunkSize).ceil();

    debugPrint(
        'getInitialMods - Processing $allPathsLength files in $totalChunks chunks using $numberOfIsolates isolates');

    // Process files in chunks across multiple isolates
    List<Future<InitialModsResult>> futures = [];

    for (final paths in allPaths) {
      for (int i = 0; i < paths.$2.length; i += chunkSize) {
        final chunk = paths.$2.skip(i).take(chunkSize).toList();

        final isolateData = InitialModsIsolateData(
          jsonsPaths: chunk,
          modType: paths.$1,
        );

        futures
            .add(Isolate.run(() => processInitialModsInIsolate(isolateData)));

        // Limit concurrent isolates to prevent overwhelming the system
        if (futures.length >= numberOfIsolates) {
          final results = await Future.wait(futures);
          for (final result in results) {
            allMods.addAll(result.mods);
            _logReadErrors(result.errors);
          }
          futures.clear();
        }
      }
    }

    // Process any remaining futures
    if (futures.isNotEmpty) {
      final results = await Future.wait(futures);
      for (final result in results) {
        allMods.addAll(result.mods);
        _logReadErrors(result.errors);
      }
    }

    debugPrint('getInitialMods - Completed processing ${allMods.length} files');
    return allMods;
  }

  void _logReadErrors(List<FileReadError> errors) {
    for (final error in errors) {
      ref
          .read(logProvider.notifier)
          .addError('Missing in the list, because it can\'t be read: '
              '${error.filePath}\n${error.message}');
    }
  }

  /// Distributes batches evenly across the specified number of isolates
  List<List<List<InitialMod>>> _distributeBatchesAcrossIsolates(
      List<List<InitialMod>> batches, int numberOfIsolates) {
    final List<List<List<InitialMod>>> batchesPerIsolate = [];

    // Initialize empty lists for each isolate
    for (int i = 0; i < numberOfIsolates; i++) {
      batchesPerIsolate.add(<List<InitialMod>>[]);
    }

    final baseBatchesPerIsolate = batches.length ~/ numberOfIsolates;
    final remainder = batches.length % numberOfIsolates;

    int batchIndex = 0;
    for (int isolateIndex = 0;
        isolateIndex < numberOfIsolates;
        isolateIndex++) {
      final batchesForThisIsolate =
          baseBatchesPerIsolate + (isolateIndex < remainder ? 1 : 0);

      for (int j = 0; j < batchesForThisIsolate; j++) {
        if (batchIndex < batches.length) {
          batchesPerIsolate[isolateIndex].add(batches[batchIndex++]);
        }
      }
    }

    // Remove empty isolate work (shouldn't happen, but just in case)
    return batchesPerIsolate.where((batches) => batches.isNotEmpty).toList();
  }

  String _getItemId(String jsonFilePath) =>
      ref.read(directoriesProvider.notifier).getItemId(jsonFilePath);
}
