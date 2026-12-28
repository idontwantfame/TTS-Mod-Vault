import 'package:hooks_riverpod/hooks_riverpod.dart' show Notifier;
import 'package:path/path.dart' as p;
import 'package:tts_mod_vault/src/state/action_lock.dart'
    show isBlockedByAction;
import 'package:tts_mod_vault/src/state/asset/models/asset_model.dart'
    show Asset;
import 'package:tts_mod_vault/src/state/delete_assets/delete_assets_state.dart'
    show DeleteAssetsState, DeleteAssetsStatusEnum, SharedAssetInfo, ScanResult;
import 'package:tts_mod_vault/src/state/delete_assets/delete_files.dart'
    show DeleteFilesResult, deleteFiles;
import 'package:tts_mod_vault/src/state/mods/asset_references.dart'
    show AssetReferences;
import 'package:tts_mod_vault/src/state/mods/mod_model.dart'
    show Mod, ModTypeEnum;
import 'package:tts_mod_vault/src/state/provider.dart'
    show
        deleteAssetsProvider,
        directoriesProvider,
        existingAssetListsProvider,
        logProvider,
        modsProvider;
import 'package:tts_mod_vault/src/utils.dart' show getAssetKeyFromURL;
import 'package:tts_mod_vault/src/state/bulk_actions/bulk_actions_state.dart'
    show PostBackupDeletionEnum;
import 'package:tts_mod_vault/src/state/enums/asset_type_enum.dart'
    show AssetTypeEnum;

class DeleteAssetsNotifier extends Notifier<DeleteAssetsState> {
  DeleteAssetsNotifier();

  @override
  DeleteAssetsState build() {
    return const DeleteAssetsState();
  }

  Future<void> scanModAssets(Mod selectedMod) async {
    final isBlocked = isBlockedByAction(ref, 'The deletion of assets',
        except: deleteAssetsProvider);
    if (isBlocked) return;

    state = state.copyWith(
      status: DeleteAssetsStatusEnum.scanning,
      statusMessage: 'Scanning for assets that can be safely deleted...',
    );

    try {
      // Get all existing assets from the selected mod
      final existingModAssets =
          selectedMod.getAllAssets().where((a) => a.fileExists).toList();

      if (existingModAssets.isEmpty) {
        state = state.copyWith(
          status: DeleteAssetsStatusEnum.completed,
          statusMessage: 'No asset files found for ${selectedMod.saveName}',
        );
        return;
      }

      final result = _scanForDeletableAssets(
        selectedMod,
        existingModAssets,
        await ref.read(modsProvider.notifier).readReferencesFromDisk(),
      );

      if (result.filesToDelete.isEmpty && result.sharedFilesToDelete.isEmpty) {
        state = state.copyWith(
          status: DeleteAssetsStatusEnum.completed,
          statusMessage: 'No asset files found for ${selectedMod.saveName}',
        );
        return;
      }

      if (result.filesToDelete.isEmpty) {
        state = state.copyWith(
          status: DeleteAssetsStatusEnum.awaitingConfirmation,
          filesToDelete: result.filesToDelete,
          sharedFilesToDelete: result.sharedFilesToDelete,
          totalFiles: 0,
          sharedAssetInfo: result.sharedAssetInfo,
          statusMessage:
              'All ${result.sharedFilesToDelete.length} asset(s) are shared with other mods',
        );
        return;
      }

      state = state.copyWith(
        status: DeleteAssetsStatusEnum.awaitingConfirmation,
        filesToDelete: result.filesToDelete,
        sharedFilesToDelete: result.sharedFilesToDelete,
        totalFiles: result.filesToDelete.length,
        sharedAssetInfo: result.sharedAssetInfo,
        statusMessage:
            'Found ${result.filesToDelete.length} asset(s) that can be safely deleted',
      );
    } catch (e) {
      state = state.copyWith(
        status: DeleteAssetsStatusEnum.error,
        errorMessage: 'Error scanning assets: $e',
      );
      ref.read(logProvider.notifier).addError('Error scanning assets: $e');
    }
  }

  /// Splits [assets] of [selectedMod] into those that no other JSON file uses
  /// and those that are shared.
  ScanResult _scanForDeletableAssets(
    Mod selectedMod,
    List<Asset> assets,
    AssetReferences references,
  ) {
    final selectedPath = p.normalize(selectedMod.jsonFilePath);
    final filesToDelete = <Asset>[];
    final sharedFilesToDelete = <Asset>[];
    final sharedWith = {for (final type in ModTypeEnum.values) type: 0};
    final sharedAssetDetails = <String, List<String>>{};

    for (final asset in assets) {
      final users = references.usersOf(getAssetKeyFromURL(asset.url));
      // The JSON file changed since it was loaded, so leave this asset alone
      if (users.isEmpty) continue;

      final otherUsers = users.where((path) => path != selectedPath).toList();
      if (otherUsers.isEmpty) {
        filesToDelete.add(asset);
        continue;
      }

      sharedFilesToDelete.add(asset);
      sharedAssetDetails[asset.url] = otherUsers;
      for (final path in otherUsers) {
        final type =
            ref.read(directoriesProvider.notifier).getModTypeByPath(path);
        sharedWith[type] = sharedWith[type]! + 1;
      }
    }

    return ScanResult(
      filesToDelete: filesToDelete,
      sharedFilesToDelete: sharedFilesToDelete,
      sharedAssetInfo: SharedAssetInfo(
        sharedWithMods: sharedWith[ModTypeEnum.mod]!,
        sharedWithSaves: sharedWith[ModTypeEnum.save]!,
        sharedWithSavedObjects: sharedWith[ModTypeEnum.savedObject]!,
        sharedAssetDetails: sharedAssetDetails,
      ),
    );
  }

  /// Deletes the scanned files and returns the keys of the deleted assets.
  Future<List<String>> executeDelete({bool includeShared = false}) async {
    if (state.status != DeleteAssetsStatusEnum.awaitingConfirmation) {
      return [];
    }

    state = state.copyWith(
      status: DeleteAssetsStatusEnum.deleting,
      currentFile: 0,
      statusMessage: 'Deleting assets...',
    );

    try {
      final (deletedKeys, result) = await _deleteAssets([
        ...state.filesToDelete,
        if (includeShared) ...state.sharedFilesToDelete,
      ]);

      state = result.failed.isEmpty
          ? state.copyWith(
              status: DeleteAssetsStatusEnum.completed,
              currentFile: deletedKeys.length,
              statusMessage:
                  'Successfully deleted ${deletedKeys.length} asset(s)',
            )
          : state.copyWith(
              status: DeleteAssetsStatusEnum.error,
              currentFile: deletedKeys.length,
              errorMessage:
                  'Deleted ${deletedKeys.length} asset(s), but ${result.failed.length} could not be deleted. See the log for details.',
            );

      return deletedKeys;
    } catch (e) {
      state = state.copyWith(
        status: DeleteAssetsStatusEnum.error,
        errorMessage: 'Error deleting assets: $e',
      );
      ref.read(logProvider.notifier).addError('Error deleting assets: $e');
      return [];
    }
  }

  /// Deletes the files of [assets], logs the outcome and updates the list of
  /// existing assets. Returns the keys of the deleted assets.
  Future<(List<String>, DeleteFilesResult)> _deleteAssets(
      List<Asset> assets) async {
    final result = await deleteFiles(assets.map((a) => a.filePath).nonNulls);

    ref.read(logProvider.notifier).addDeletedFiles(result);
    await _refreshExistingAssets();

    final deletedPaths = result.deleted.toSet();
    final deletedKeys = {
      for (final asset in assets)
        if (deletedPaths.contains(asset.filePath)) getAssetKeyFromURL(asset.url)
    };
    return (deletedKeys.toList(), result);
  }

  Future<void> _refreshExistingAssets() async {
    for (final type in AssetTypeEnum.values) {
      await ref
          .read(existingAssetListsProvider.notifier)
          .setExistingAssetsListByType(type);
    }
  }

  void resetState() {
    state = const DeleteAssetsState();
  }

  /// Returns a map of mod type to list of display names that share this asset.
  /// The item at [currentJsonFilePath] is excluded from the result.
  ///
  /// Throws if the JSON files on disk can't all be read.
  Future<Map<ModTypeEnum, List<String>>> getModsSharingAsset(
      String assetUrl, String currentJsonFilePath) async {
    final references =
        await ref.read(modsProvider.notifier).readReferencesFromDisk();
    final namesByPath = {
      for (final mod in ref.read(modsProvider.notifier).getAllMods())
        p.normalize(mod.jsonFilePath):
            mod.saveName.isEmpty ? mod.jsonFileName : mod.saveName
    };

    final sharingMods = <ModTypeEnum, List<String>>{};
    for (final path in references.usersOf(getAssetKeyFromURL(assetUrl))) {
      if (path == p.normalize(currentJsonFilePath)) continue;

      final type =
          ref.read(directoriesProvider.notifier).getModTypeByPath(path);
      sharingMods
          .putIfAbsent(type, () => [])
          .add(namesByPath[path] ?? p.basenameWithoutExtension(path));
    }
    return sharingMods;
  }

  /// Deletes a single asset file by its file path.
  /// Returns true if deleted successfully.
  Future<bool> deleteSingleAsset(String? filePath, AssetTypeEnum type) async {
    if (filePath == null || filePath.isEmpty) return false;

    final result = await deleteFiles([filePath]);
    ref.read(logProvider.notifier).addDeletedFiles(result);
    if (result.deleted.isEmpty) return false;

    await ref
        .read(existingAssetListsProvider.notifier)
        .setExistingAssetsListByType(type);
    return true;
  }

  /// Deletes assets of a single mod based on [deletionOption] and returns the
  /// keys of the deleted assets.
  ///
  /// After a backup, [backedUpPaths] must hold the files that the verified
  /// archive contains. No other file is deleted. [references] saves reading the
  /// JSON files again when several mods are handled in a row.
  ///
  /// Throws if the JSON files on disk can't all be read.
  Future<List<String>> deleteModAssets(
    Mod mod,
    PostBackupDeletionEnum deletionOption, {
    Set<String>? backedUpPaths,
    AssetReferences? references,
  }) async {
    if (deletionOption == PostBackupDeletionEnum.none) return [];

    final assets = mod
        .getAllAssets()
        .where((a) =>
            a.filePath != null &&
            (backedUpPaths == null ||
                backedUpPaths.contains(p.normalize(a.filePath!))))
        .toList();
    if (assets.isEmpty) return [];

    state = state.copyWith(status: DeleteAssetsStatusEnum.scanning);
    try {
      final scanResult = _scanForDeletableAssets(
        mod,
        assets,
        references ??
            await ref.read(modsProvider.notifier).readReferencesFromDisk(),
      );
      final assetsToDelete = [
        ...scanResult.filesToDelete,
        if (deletionOption == PostBackupDeletionEnum.deleteAllAssets)
          ...scanResult.sharedFilesToDelete,
      ];
      if (assetsToDelete.isEmpty) return [];

      final (deletedKeys, _) = await _deleteAssets(assetsToDelete);
      return deletedKeys;
    } finally {
      state = state.copyWith(status: DeleteAssetsStatusEnum.idle);
    }
  }
}
