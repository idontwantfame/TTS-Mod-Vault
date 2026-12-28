import 'dart:io' show Directory, Platform;
import 'package:flutter/material.dart' show debugPrint;
import 'package:hooks_riverpod/hooks_riverpod.dart' show Ref, StateNotifier;
import 'package:tts_mod_vault/src/state/enums/asset_type_enum.dart'
    show AssetTypeEnum;
import 'package:tts_mod_vault/src/state/mods/mod_model.dart' show ModTypeEnum;
import 'package:tts_mod_vault/src/state/provider.dart'
    show modsProvider, storageProvider;
import 'package:tts_mod_vault/src/utils/item_id.dart'
    show getBackupEntryName, getPathOfBackupEntry;

import 'directories_state.dart'
    show DirectoriesState, DirectoriesStateExtensions;
import 'package:path/path.dart' as path;

class DirectoriesNotifier extends StateNotifier<DirectoriesState> {
  final Ref ref;

  DirectoriesNotifier(this.ref) : super(DirectoriesState.empty());

  void initializeDirectories() {
    debugPrint("initializeDirectories");

    final modsDir = ref.read(storageProvider).getModsDir() ??
        path.joinAll([_getDefaultTtsDirectory(), 'Mods']);
    final savesDir = ref.read(storageProvider).getSavesDir() ??
        path.joinAll([_getDefaultTtsDirectory(), 'Saves']);
    final backupsDir = ref.read(storageProvider).getBackupsDir() ?? "";
    state = DirectoriesState.fromDirs(modsDir, savesDir, backupsDir);
  }

  String _getDefaultTtsDirectory() {
    debugPrint("_getDefaultTtsDirectory");

    final String userHome = _getUserHome();

    if (Platform.isWindows) {
      return path
          .joinAll([userHome, 'Documents', 'My Games', 'Tabletop Simulator']);
    }

    if (Platform.isMacOS) {
      return path.joinAll([userHome, 'Library', 'Tabletop Simulator']);
    }

    final String snapDir = path.joinAll([
      userHome,
      'snap',
      'steam',
      'common',
      '.local',
      'share',
      'Tabletop Simulator',
    ]);

    if (Directory(snapDir).existsSync()) {
      return snapDir;
    }

    return path.joinAll([userHome, '.local', 'share', 'Tabletop Simulator']);
  }

  String _getUserHome() {
    if (Platform.isWindows) {
      return Platform.environment['USERPROFILE'] ?? '';
    }
    return Platform.environment['HOME'] ?? '';
  }

  Future<void> saveDirectories() async {
    debugPrint('saveDirectories');
    await ref.read(storageProvider).saveModsDir(state.modsDir);
    await ref.read(storageProvider).saveSavesDir(state.savesDir);
    await ref.read(storageProvider).saveBackupsDir(state.backupsDir);
  }

  Future<bool> isModsDirectoryValid(
    String initialDir, [
    updateState = true,
  ]) async {
    final directory = Directory(initialDir);

    final doesDirectoryExist = await directory.exists();

    if (!doesDirectoryExist) return false;

    bool result = false;

    if (directory.path.endsWith('Mods')) {
      result = true;
      if (updateState) {
        state = state.updateMods(initialDir);
      }
    } else {
      result = await Directory(path.join(initialDir, 'Mods')).exists();
      if (result && updateState) {
        state = state.updateMods(path.joinAll([initialDir, 'Mods']));
      }
    }

    return result;
  }

  Future<bool> isSavesDirectoryValid(
    String initialDir, [
    updateState = true,
    allowCustomPath = false,
  ]) async {
    final directory = Directory(initialDir);

    final doesDirectoryExist = await directory.exists();

    if (!doesDirectoryExist) return false;

    if (allowCustomPath) {
      if (updateState) {
        state = state.updateSaves(initialDir);
      }
      return true;
    }

    bool result = false;

    if (directory.path.endsWith('Saves')) {
      result = true;
      if (updateState) {
        state = state.updateSaves(initialDir);
      }
    } else {
      result = await Directory(path.join(initialDir, 'Saves')).exists();
      if (result && updateState) {
        state = state.updateSaves(path.joinAll([initialDir, 'Saves']));
      }
    }

    return result;
  }

  /// Returns what is wrong with the folders, or null. Changes nothing.
  Future<String?> findDirectoriesError({
    required String modsDir,
    required String savesDir,
    required String backupsDir,
    required bool allowCustomSavesFolder,
  }) async {
    if (!await isModsDirectoryValid(modsDir, false)) {
      return 'The Mods folder was not found: $modsDir';
    }
    if (!await isSavesDirectoryValid(savesDir, false, allowCustomSavesFolder)) {
      return 'The Saves folder was not found: $savesDir';
    }
    if (backupsDir != state.backupsDir &&
        backupsDir.isNotEmpty &&
        !await Directory(backupsDir).exists()) {
      return 'The Backups folder was not found: $backupsDir';
    }
    return null;
  }

  /// Uses and saves the folders, which must be valid.
  Future<void> changeDirectories({
    required String modsDir,
    required String savesDir,
    required String backupsDir,
    required bool allowCustomSavesFolder,
  }) async {
    await isModsDirectoryValid(modsDir);
    await isSavesDirectoryValid(savesDir, true, allowCustomSavesFolder);
    updateBackupsDirectory(backupsDir);
    await saveDirectories();
  }

  void updateBackupsDirectory(String backupsDir) {
    state = state.updateBackups(backupsDir);
  }

  /// Persists [folder] as the default backups directory and triggers a full
  /// data reload so backup state is recomputed against the new folder.
  /// Call this only AFTER backup work has completed, since the reload would
  /// otherwise disrupt an in-progress backup.
  Future<void> setAsDefaultBackupDirAndReload(String folder) async {
    if (folder.isEmpty || state.backupsDir == folder) return;
    updateBackupsDirectory(folder);
    await saveDirectories();
    ref.read(modsProvider.notifier).loadModsData();
  }

  String getDirectoryByType(AssetTypeEnum type) {
    switch (type) {
      case AssetTypeEnum.assetBundle:
        return state.assetBundlesDir;
      case AssetTypeEnum.audio:
        return state.audioDir;
      case AssetTypeEnum.image:
        return state.imagesDir;
      case AssetTypeEnum.model:
        return state.modelsDir;
      case AssetTypeEnum.pdf:
        return state.pdfDir;
    }
  }

  /// The ID of the item at [jsonFilePath]. It stays the same when the game's
  /// folders are moved.
  String getItemId(String jsonFilePath) => getBackupEntryName(
        path.normalize(jsonFilePath),
        modsPath: path.normalize(state.modsDir),
        savesPath: path.normalize(state.savesDir),
      );

  /// The JSON file of the item with the ID [itemId].
  String getItemPath(String itemId) => getPathOfBackupEntry(
        itemId,
        modsPath: path.normalize(state.modsDir),
        savesPath: path.normalize(state.savesDir),
      );

  /// The type of the item at [jsonFilePath], judged by the folder it is in.
  ModTypeEnum getModTypeByPath(String jsonFilePath) {
    if (path.isWithin(state.savedObjectsDir, jsonFilePath)) {
      return ModTypeEnum.savedObject;
    }
    if (path.isWithin(state.savesDir, jsonFilePath)) {
      return ModTypeEnum.save;
    }
    return ModTypeEnum.mod;
  }

  String? getRawDirectoryByType(AssetTypeEnum type) {
    switch (type) {
      case AssetTypeEnum.image:
        return state.imagesRawDir;
      case AssetTypeEnum.model:
        return state.modelsRawDir;
      default:
        return null;
    }
  }
}
