import 'dart:io' show Directory, File, FileSystemException;
import 'dart:isolate' show Isolate;
import 'dart:math' show max;

import 'package:collection/collection.dart' show IterableExtension;
import 'package:flutter/foundation.dart' show protected;
import 'package:flutter/material.dart' show debugPrint;
import 'package:hooks_riverpod/hooks_riverpod.dart'
    show AsyncNotifier, AsyncValue, AsyncValueX;
import 'package:path/path.dart' as p;
import 'package:tts_mod_vault/src/state/asset/models/asset_lists_model.dart'
    show AssetLists;
import 'package:tts_mod_vault/src/state/backup/backup_status_enum.dart'
    show ExistingBackupStatusEnum;
import 'package:tts_mod_vault/src/state/backup/models/existing_backup_model.dart'
    show ExistingBackup;
import 'package:tts_mod_vault/src/state/mods/asset_list_builder.dart'
    show buildAssetListsFromUrls;
import 'package:tts_mod_vault/src/state/mods/asset_references.dart'
    show AssetReferences, readAssetReferences;
import 'package:tts_mod_vault/src/state/mods/cached_urls.dart'
    show CachedUrls, getFileStamp;
import 'package:tts_mod_vault/src/state/mods/mod_model.dart'
    show AudioAssetVisibility, Mod, ModTypeEnum;
import 'package:tts_mod_vault/src/state/mods/mod_url_edits.dart'
    show ModUrlEdits;
import 'package:tts_mod_vault/src/state/mods/mods_isolates.dart'
    show InitialModsIsolateData, processInitialModsInIsolate, readUrls;
import 'package:tts_mod_vault/src/state/mods/mods_loading.dart'
    show ModsLoading;
import 'package:tts_mod_vault/src/state/mods/mods_state.dart' show ModsState;
import 'package:tts_mod_vault/src/state/mods/shared_assets.dart'
    show findAffectedMods, recomputeAssetLists;
import 'package:tts_mod_vault/src/state/provider.dart'
    show
        directoriesProvider,
        exclusiveActionProvider,
        existingAssetListsProvider,
        existingBackupsProvider,
        logProvider,
        multiModsProvider,
        refreshingSharedAssetsProvider,
        settingsProvider,
        sortAndFilterProvider,
        storageProvider;
import 'package:tts_mod_vault/src/utils/safe_file_writer.dart'
    show copyFileSafely;

class ModsStateNotifier extends AsyncNotifier<ModsState>
    with ModsLoading, ModUrlEdits {
  @override
  Future<ModsState> build() async {
    return ModsState(mods: [], saves: [], savedObjects: []);
  }

  List<Mod> getAllMods() {
    return state.maybeWhen(
      data: (state) => [...state.mods, ...state.saves, ...state.savedObjects],
      orElse: () => [],
    );
  }

  /// The list stays as it is, because one item must not hide the others.
  void _logUpdateError(Mod mod, Object error, StackTrace stack) {
    debugPrint('Updating "${mod.saveName}" failed: $error\n$stack');
    ref
        .read(logProvider.notifier)
        .addError('Could not refresh "${mod.saveName}": $error');
  }

  /// The current version of the item at [jsonFilePath], if it is loaded.
  Mod? getModByPath(String jsonFilePath) {
    final path = p.normalize(jsonFilePath);
    return getAllMods()
        .firstWhereOrNull((mod) => p.normalize(mod.jsonFilePath) == path);
  }

  /// Reads from disk which assets are in use. Every decision to delete a file
  /// must be based on this and not on [getAllMods], which leaves out items that
  /// are hidden, ignored, unreadable or newer than the last refresh.
  @override
  Future<AssetReferences> readReferencesFromDisk() {
    final directories = ref.read(directoriesProvider);
    return readAssetReferences([directories.workshopDir, directories.savesDir]);
  }

  /// The asset URLs of [mod]. They are read again if its file changed.
  Future<Map<String, String>> getUrlsByMod(Mod mod) async {
    final cached =
        ref.read(storageProvider).getModUrls(_getItemId(mod.jsonFilePath));
    if (cached != null &&
        cached.fileStamp == await getFileStamp(mod.jsonFilePath)) {
      return cached.urls;
    }

    final current = await readUrls(mod.jsonFilePath);
    await saveUrls({mod.jsonFilePath: current});
    return current.urls;
  }

  /// Stores the URLs of items, by the path of their JSON file.
  @override
  Future<void> saveUrls(Map<String, CachedUrls> urlsByPath) =>
      ref.read(storageProvider).saveModUrls(
          urlsByPath.map((path, urls) => MapEntry(_getItemId(path), urls)));

  Future<void> saveAudioPreference(Mod mod, AudioAssetVisibility visibility) =>
      ref
          .read(storageProvider)
          .setModAudioPreference(_getItemId(mod.jsonFilePath), visibility);

  String _getItemId(String jsonFilePath) =>
      ref.read(directoriesProvider.notifier).getItemId(jsonFilePath);

  // TODO remove & replace with getCompleteMod + updateMod?
  Future<Mod> updateSelectedMod(Mod selectedMod) async {
    try {
      if (getModByPath(selectedMod.jsonFilePath) == null) return selectedMod;

      final updatedMod =
          await getCompleteMod(selectedMod, await getUrlsByMod(selectedMod));
      updateMod(updatedMod);
      return updatedMod;
    } catch (e, stack) {
      _logUpdateError(selectedMod, e, stack);
    }

    return selectedMod;
  }

  /// Whether there is a list to change. A reload replaces the list anyway.
  bool get _canUpdateList => state.hasValue && !state.isLoading;

  @override
  void updateMod(Mod mod) {
    try {
      if (!_canUpdateList) return;

      final items = state.value!.getItems(mod.modType);
      final index = _findIndex(items, mod.jsonFilePath);
      if (index == -1) return;

      state = AsyncValue.data(
          state.value!.withItems(mod.modType, [...items]..[index] = mod));
    } catch (e, stack) {
      _logUpdateError(mod, e, stack);
    }
  }

  int _findIndex(List<Mod> items, String jsonFilePath) {
    final path = p.normalize(jsonFilePath);
    return items.indexWhere((mod) => p.normalize(mod.jsonFilePath) == path);
  }

  Future<void> addSingleMod(String jsonFilePath, ModTypeEnum modType) async {
    debugPrint('addSingleMod - path: $jsonFilePath, type: ${modType.label}');

    try {
      if (!state.hasValue) return;

      final result = await Isolate.run(
          () => processInitialModsInIsolate(InitialModsIsolateData(
                jsonsPaths: [p.normalize(jsonFilePath)],
                modType: modType,
              )));

      if (result.errors.isNotEmpty) {
        throw FileSystemException(
            result.errors.first.message, result.errors.first.filePath);
      }

      final newMod = result.mods.first;

      // Get URLs and complete mod data
      final cachedUrls = await readUrls(newMod.jsonFilePath);
      final tempMod = Mod.fromInitial(
        newMod,
        assetLists: AssetLists(
            assetBundles: [], audio: [], images: [], models: [], pdf: []),
        assetCount: 0,
        existingAssetCount: 0,
        missingAssetCount: 0,
        audioVisibility: ref
            .read(storageProvider)
            .getModAudioPreference(_getItemId(newMod.jsonFilePath)),
        hasAudioAssets: false,
      );
      final completeMod = await getCompleteMod(tempMod, cachedUrls.urls);

      await saveUrls({newMod.jsonFilePath: cachedUrls});

      if (!_canUpdateList) return;

      // Add to appropriate list or replace if already exists
      final items = state.value!.getItems(modType);
      final index = _findIndex(items, completeMod.jsonFilePath);
      state = AsyncValue.data(state.value!.withItems(
        modType,
        index == -1
            ? [...items, completeMod]
            : ([...items]..[index] = completeMod),
      ));
      _addFolder(modType, completeMod.parentFolderName);

      // Set as selected mod
      setSelectedMod(completeMod);
    } catch (e, stack) {
      debugPrint('addSingleMod error: $e\n$stack');
      ref
          .read(logProvider.notifier)
          .addError('Could not load $jsonFilePath: $e');
      rethrow;
    }
  }

  void _addFolder(ModTypeEnum modType, String folder) {
    final filters = ref.read(sortAndFilterProvider.notifier);
    switch (modType) {
      case ModTypeEnum.mod:
        filters.addModFolder(folder);
      case ModTypeEnum.save:
        filters.addSaveFolder(folder);
      case ModTypeEnum.savedObject:
        filters.addSavedObjectFolder(folder);
    }
  }

  /// Copies a save's JSON file (and its sibling image) into [targetFolder] using
  /// [fileName] as the new base name, then registers it as a mod.
  ///
  /// Returns a result message describing the outcome. If a file with the chosen
  /// name already exists in [targetFolder], nothing is copied and a warning
  /// message is returned.
  Future<String> saveAsMod(
    Mod save,
    String targetFolder,
    String fileName,
  ) async {
    try {
      return await ref
          .read(exclusiveActionProvider.notifier)
          .run(() => _saveAsMod(save, targetFolder, fileName));
    } catch (e) {
      debugPrint('saveAsMod error: $e');
      ref
          .read(logProvider.notifier)
          .addError('Saving "${save.saveName}" as a mod failed: $e');
      return 'Failed to save as mod: $e';
    }
  }

  Future<String> _saveAsMod(
    Mod save,
    String targetFolder,
    String fileName,
  ) async {
    // Strip a typed ".json", but nothing else that follows a dot
    final name = p.basename(fileName.trim());
    final baseName = p.extension(name).toLowerCase() == '.json'
        ? p.basenameWithoutExtension(name)
        : name;
    if (baseName.isEmpty) {
      return 'Please enter a valid file name';
    }

    final targetPath = p.join(targetFolder, '$baseName.json');

    // Warn and abort on collision instead of overwriting
    if (File(targetPath).existsSync()) {
      return 'A file named "$baseName.json" already exists in the target folder';
    }

    // Ensure the target folder exists
    await Directory(targetFolder).create(recursive: true);

    // Copy the JSON file
    await copyFileSafely(File(save.jsonFilePath), targetPath);

    // Copy the sibling image if present (failure does not abort the operation)
    if (save.imageFilePath != null && save.imageFilePath!.isNotEmpty) {
      try {
        final imageSource = File(save.imageFilePath!);
        if (imageSource.existsSync()) {
          await imageSource.copy(p.join(targetFolder, '$baseName.png'));
        }
      } catch (e) {
        ref.read(logProvider.notifier).addWarning(
            'The image of "${save.saveName}" could not be copied: $e');
      }
    }

    // Register the copied file as a mod
    await addSingleMod(targetPath, ModTypeEnum.mod);

    return '${save.saveName} saved as mod successfully';
  }

  @override
  @protected
  Mod withCurrentBackup(Mod mod) {
    try {
      return _withBackup(mod, _findBackup(mod));
    } catch (e, stack) {
      _logUpdateError(mod, e, stack);
      return mod;
    }
  }

  ExistingBackup? _findBackup(Mod mod) =>
      ref.read(existingBackupsProvider.notifier).getBackupByMod(mod);

  /// [mod] with [backup] and the status that follows from it.
  Mod _withBackup(Mod mod, ExistingBackup? backup) => mod.copyWith(
        backup: () => backup,
        backupStatus: getModBackupStatus(
          backup,
          mod.dateTimeStamp,
          mod.lastModifiedTimestamp,
          mod.existingAssetCount,
        ),
      );

  Mod _withAssetLists(Mod mod, (AssetLists, int, int, bool) data) {
    final (assetLists, assetCount, existingAssetCount, hasAudioAssets) = data;
    return mod.copyWith(
      assetLists: assetLists,
      assetCount: assetCount,
      existingAssetCount: existingAssetCount,
      hasAudioAssets: hasAudioAssets,
    );
  }

  (AssetLists, int, int, bool) _buildAssetLists(
      Mod mod, Map<String, String> urls) {
    final existingAssets = ref.read(existingAssetListsProvider);
    return buildAssetListsFromUrls(
      urls,
      existingAssets.assetBundles,
      existingAssets.audio,
      existingAssets.images,
      existingAssets.models,
      existingAssets.pdf,
      ref.read(settingsProvider).ignoreAudioAssets,
      mod.jsonFilePath,
      {mod.jsonFilePath: mod.audioVisibility},
    );
  }

  @override
  Future<Mod> getCompleteMod(
    Mod mod,
    Map<String, String> jsonURLs, {
    bool refreshLastModified = false,
  }) async {
    final backup = _findBackup(mod);
    final updated = _withAssetLists(mod, _buildAssetLists(mod, jsonURLs));
    if (!refreshLastModified) return _withBackup(updated, backup);

    final fileStat = await File(mod.jsonFilePath).stat();
    return _withBackup(
      updated.copyWith(
          lastModifiedTimestamp:
              fileStat.modified.microsecondsSinceEpoch ~/ 1000),
      backup,
    );
  }

  /// A backup is out of date when the game saved a newer version, or when the
  /// file was changed in another way since. A damaged one has to be replaced, too.
  ExistingBackupStatusEnum getModBackupStatus(
    ExistingBackup? backup,
    String? dateTimeStamp,
    int lastModifiedTimestamp,
    int existingAssetCount,
  ) {
    if (backup == null) return ExistingBackupStatusEnum.noBackup;

    final lastChange = max(
      int.tryParse(dateTimeStamp ?? '') ?? 0,
      lastModifiedTimestamp ~/ Duration.millisecondsPerSecond,
    );
    if (!backup.isReadable || backup.lastModifiedTimestamp < lastChange) {
      return ExistingBackupStatusEnum.outOfDate;
    }
    return backup.totalAssetCount == existingAssetCount
        ? ExistingBackupStatusEnum.upToDate
        : ExistingBackupStatusEnum.assetCountMismatch;
  }

  /// Finds all mods that reference any of the [affectedFilenames] and
  /// re-processes their asset lists against the current existingAssetListsProvider.
  /// Skips [excludeJsonFilePath] (typically the already-updated selected mod).
  /// Heavy computation runs in isolates to avoid UI lag.
  Future<void> refreshModsWithSharedAssets(
    Set<String> affectedFilenames, {
    String? excludeJsonFilePath,
  }) async {
    if (!state.hasValue || affectedFilenames.isEmpty) return;

    ref.read(refreshingSharedAssetsProvider.notifier).state = true;
    try {
      // 1. Read all data on UI thread (fast provider reads)
      final existingAssets = ref.read(existingAssetListsProvider);
      final ignoreAudioGlobal = ref.read(settingsProvider).ignoreAudioAssets;
      final allMods = getAllMods();
      final modAudioPreferences = {
        for (final mod in allMods) mod.jsonFilePath: mod.audioVisibility,
      };
      final allModUrls = {
        for (final mod in allMods)
          mod.jsonFilePath: ref
              .read(storageProvider)
              .getModUrls(_getItemId(mod.jsonFilePath))
              ?.urls,
      };

      // 2. Find affected mods in isolate
      final affectedModPaths = await Isolate.run(
        () => findAffectedMods(
            allModUrls, affectedFilenames, excludeJsonFilePath),
      );

      if (affectedModPaths.isEmpty) return;

      // 3. Recompute asset lists in isolate
      final recomputedResults = await Isolate.run(
        () => recomputeAssetLists(
          affectedModPaths: affectedModPaths,
          allModUrls: allModUrls,
          assetBundles: existingAssets.assetBundles,
          audio: existingAssets.audio,
          images: existingAssets.images,
          models: existingAssets.models,
          pdf: existingAssets.pdf,
          ignoreAudioGlobal: ignoreAudioGlobal,
          modAudioPreferences: modAudioPreferences,
        ),
      );

      // 4. Apply updates in a single batch on UI thread
      final recomputed = {
        for (final (path, lists, count, existing, hasAudio)
            in recomputedResults)
          path: (lists, count, existing, hasAudio),
      };
      updateModsBatch([
        for (final mod in allMods)
          if (recomputed[mod.jsonFilePath] case final data?)
            _withBackup(_withAssetLists(mod, data), mod.backup),
      ]);
    } finally {
      ref.read(refreshingSharedAssetsProvider.notifier).state = false;
    }
  }

  /// Updates multiple mods in a single state mutation, triggering only one rebuild.
  void updateModsBatch(List<Mod> updatedMods) {
    if (!_canUpdateList || updatedMods.isEmpty) return;

    try {
      final updatedByPath = {
        for (final mod in updatedMods) p.normalize(mod.jsonFilePath): mod,
      };
      final types = {for (final mod in updatedMods) mod.modType};

      state = AsyncValue.data(types.fold(
        state.value!,
        (current, type) => current.withItems(type, [
          for (final mod in current.getItems(type))
            updatedByPath[p.normalize(mod.jsonFilePath)] ?? mod,
        ]),
      ));
    } catch (e, stack) {
      debugPrint('updateModsBatch error: $e\n$stack');
      ref.read(logProvider.notifier).addError('Could not refresh the list: $e');
    }
  }

  Future<Mod> updateModBackup(Mod mod) async {
    final updatedMod = _withBackup(mod, _findBackup(mod));
    updateMod(updatedMod);
    return updatedMod;
  }

  void updateModInvalidUrls(Mod mod, List<String> invalidUrls) =>
      updateMod(mod.copyWith(invalidUrls: () => invalidUrls));

  /// Re-processes a single mod's assets with updated audio preference
  Future<void> reprocessModAssets(Mod mod) async {
    try {
      if (!state.hasValue) return;

      final urls = await getUrlsByMod(mod);

      // Rebuild asset lists with current preference
      updateMod(_withBackup(
          _withAssetLists(mod, _buildAssetLists(mod, urls)), mod.backup));
    } catch (e, stack) {
      _logUpdateError(mod, e, stack);
    }
  }

  void setSelectedMod(Mod mod) {
    ref.read(multiModsProvider.notifier).state = {mod.jsonFilePath};
  }

  @override
  void resetSelectedMod() {
    ref.read(multiModsProvider.notifier).state = {};
  }

  Future<void> deleteMod(Mod mod) =>
      ref.read(exclusiveActionProvider.notifier).run(() => _deleteMod(mod));

  Future<void> _deleteMod(Mod mod) async {
    try {
      if (!state.hasValue) return;

      // Delete JSON file
      final jsonFile = File(mod.jsonFilePath);
      if (await jsonFile.exists()) {
        await jsonFile.delete();
      }

      // Delete image file if it exists
      if (mod.imageFilePath != null) {
        final imageFile = File(mod.imageFilePath!);
        if (await imageFile.exists()) {
          await imageFile.delete();
        }
      }

      // Clean up cached storage data
      await ref.read(storageProvider).deleteMod(_getItemId(mod.jsonFilePath));

      if (!_canUpdateList) return;

      // Remove from state
      final path = p.normalize(mod.jsonFilePath);
      state = AsyncValue.data(state.value!.withItems(mod.modType, [
        for (final item in state.value!.getItems(mod.modType))
          if (p.normalize(item.jsonFilePath) != path) item,
      ]));

      resetSelectedMod();
    } catch (e) {
      ref
          .read(logProvider.notifier)
          .addError('Deleting "${mod.saveName}" failed: $e');
      rethrow;
    }
  }
}
