import 'package:flutter/foundation.dart' show compute;
import 'package:hooks_riverpod/hooks_riverpod.dart' show AsyncNotifier;
import 'package:tts_mod_vault/src/state/asset/models/asset_model.dart'
    show Asset;
import 'package:tts_mod_vault/src/state/enums/asset_type_enum.dart'
    show AssetTypeEnum;
import 'package:tts_mod_vault/src/state/mods/asset_files.dart'
    show moveAssetFiles;
import 'package:tts_mod_vault/src/state/mods/asset_references.dart'
    show AssetReferences, AssetReferencesException;
import 'package:tts_mod_vault/src/state/mods/cached_urls.dart' show CachedUrls;
import 'package:tts_mod_vault/src/state/mods/mod_model.dart' show Mod;
import 'package:tts_mod_vault/src/state/mods/mods_isolates.dart' show readUrls;
import 'package:tts_mod_vault/src/state/mods/mods_state.dart' show ModsState;
import 'package:tts_mod_vault/src/state/mods/url_prefix_edits.dart'
    show
        UpdateUrlPrefixesParams,
        UpdateUrlPrefixesResult,
        replaceUrlInJsonFile,
        updateUrlPrefixesFilesIsolate;
import 'package:tts_mod_vault/src/state/provider.dart'
    show exclusiveActionProvider, existingAssetListsProvider, logProvider;
import 'package:tts_mod_vault/src/utils/asset_url_editor.dart'
    show findAssetUrlError, findUrlPrefixError;

/// Top-level function for compute.
Future<bool> _replaceUrl((String, String, String) data) {
  final (jsonFilePath, oldUrl, newUrl) = data;
  return replaceUrlInJsonFile(jsonFilePath, oldUrl, newUrl);
}

/// Replaces asset URLs in the files of items.
mixin ModUrlEdits on AsyncNotifier<ModsState> {
  Future<AssetReferences> readReferencesFromDisk();
  Future<Mod> getCompleteMod(Mod mod, Map<String, String> jsonURLs,
      {bool refreshLastModified = false});
  Future<void> saveUrls(Map<String, CachedUrls> urlsByPath);
  void updateMod(Mod mod);

  /// Replaces the URL of [oldAsset] in the file of [selectedMod].
  ///
  /// Throws when that isn't possible. The file is unchanged then.
  Future<void> updateModAsset({
    required Mod selectedMod,
    required Asset oldAsset,
    required AssetTypeEnum assetType,
    required String newAssetUrl,
    required bool renameFile,
  }) async {
    if (!state.hasValue) return;

    try {
      final urlError = findAssetUrlError(newAssetUrl);
      if (urlError != null) throw FormatException(urlError);

      final jsonFilePath = selectedMod.jsonFilePath;
      final oldUrl = oldAsset.url;
      await ref.read(exclusiveActionProvider.notifier).run(() async {
        if (!await compute(_replaceUrl, (jsonFilePath, oldUrl, newAssetUrl))) {
          throw StateError('The file does not contain the URL $oldUrl');
        }

        if (renameFile && oldAsset.filePath != null) {
          await renameAssetFiles({
            oldAsset.filePath!: {newAssetUrl}
          });
        }
        await _updateModUrls(selectedMod, await readUrls(jsonFilePath));
      });
    } catch (e) {
      ref
          .read(logProvider.notifier)
          .addError('Replacing a URL in "${selectedMod.saveName}" failed: $e');
      rethrow;
    }
  }

  /// Replaces URL prefixes in the file of [mod].
  ///
  /// Throws when that isn't possible. The file is unchanged then.
  Future<void> updateUrlPrefixes(
    Mod mod,
    List<String> oldPrefixes,
    String newPrefix,
    bool renameFile,
  ) async {
    try {
      await ref.read(exclusiveActionProvider.notifier).run(() async {
        final result =
            await editUrlPrefixes(mod, oldPrefixes, newPrefix, renameFile);
        final urls = result.urls;
        if (urls == null) return;

        await renameAssetFiles(result.newUrlsByPath);
        await _updateModUrls(mod, urls);
      });
    } catch (e) {
      ref
          .read(logProvider.notifier)
          .addError('Updating the URLs of "${mod.saveName}" failed: $e');
      rethrow;
    }
  }

  /// Replaces URL prefixes in the file of [mod] and nothing else. The caller has
  /// to rename the asset files and update the app's data.
  Future<UpdateUrlPrefixesResult> editUrlPrefixes(
    Mod mod,
    List<String> oldPrefixes,
    String newPrefix,
    bool renameFile,
  ) {
    final prefixError = findUrlPrefixError(newPrefix);
    if (prefixError != null) throw FormatException(prefixError);

    return compute(
      updateUrlPrefixesFilesIsolate,
      UpdateUrlPrefixesParams(
        mod.jsonFilePath,
        oldPrefixes.map((prefix) => prefix.trim()).toList(),
        newPrefix,
        renameFile,
        {for (final asset in mod.getAllAssets()) asset.url: asset.filePath},
      ),
    );
  }

  /// Gives asset files the names for their new URLs. Call this after all JSON
  /// files were changed, because it reads from them which files are shared.
  Future<void> renameAssetFiles(Map<String, Set<String>> newUrlsByPath) async {
    if (newUrlsByPath.isEmpty) return;
    final log = ref.read(logProvider.notifier);

    AssetReferences? references;
    try {
      references = await readReferencesFromDisk();
    } on AssetReferencesException catch (e) {
      log.addWarning('Asset files are copied and not renamed. $e');
    }

    for (final error in await moveAssetFiles(newUrlsByPath, references)) {
      log.addError('Could not rename an asset file. $error');
    }
    await ref
        .read(existingAssetListsProvider.notifier)
        .loadExistingAssetsLists();
  }

  Future<void> _updateModUrls(Mod mod, CachedUrls urls) async {
    final completeMod =
        await getCompleteMod(mod, urls.urls, refreshLastModified: true);
    await saveUrls({mod.jsonFilePath: urls});
    updateMod(completeMod);
  }
}
