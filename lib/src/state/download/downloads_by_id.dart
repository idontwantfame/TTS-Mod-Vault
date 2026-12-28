import 'package:collection/collection.dart' show IterableExtension;
import 'package:path/path.dart' as p;
import 'package:tts_mod_vault/src/state/action_lock.dart'
    show actionInProgressMessage;
import 'package:tts_mod_vault/src/state/download/asset_downloads.dart'
    show AssetDownloads;
import 'package:tts_mod_vault/src/state/download/download_by_id_result.dart'
    show DownloadByIdResult, DownloadByIdSummary;
import 'package:tts_mod_vault/src/state/download/download_client.dart'
    show DownloadClient;
import 'package:tts_mod_vault/src/state/download/http_client.dart'
    show describeRequestError;
import 'package:tts_mod_vault/src/state/download/workshop_items.dart'
    show WorkshopItems;
import 'package:tts_mod_vault/src/state/provider.dart'
    show existingAssetListsProvider, logProvider, modsProvider;

/// Downloads mods by their Workshop IDs.
mixin DownloadsById on DownloadClient, AssetDownloads, WorkshopItems {
  // MARK: DL MODS by IDs
  Future<String> downloadModsByIds({
    required List<String> modIds,
    required String targetDirectory,
    bool downloadAssets = false,
  }) async {
    if (modIds.isEmpty) {
      return 'No mod IDs provided';
    }

    return runExclusively(
      actionInProgressMessage,
      () => _downloadModsByIds(modIds, targetDirectory, downloadAssets),
    );
  }

  Future<String> _downloadModsByIds(
    List<String> modIds,
    String targetDirectory,
    bool downloadAssets,
  ) async {
    try {
      // Not setting isDownloading, because the dialog shows the progress
      state = state.copyWith(
        progress: 0.01,
        statusMessage: 'Downloading mods',
      );

      final downloadResults = <DownloadByIdResult>[];

      for (int i = 0; i < modIds.length; i++) {
        final modId = modIds[i].trim();
        if (modId.isEmpty) continue;

        // Show partial progress for current mod (starts at 25% of the segment)
        final baseProgress = i / modIds.length;
        final segmentSize = 1.0 / modIds.length;
        state = state.copyWith(progress: baseProgress + (segmentSize * 0.25));

        String? modName;
        bool success = false;
        String? errorMessage;

        try {
          final result = await downloadSingleMod(
            modId: modId,
            targetDirectory: targetDirectory,
            currentIndex: i,
            totalCount: modIds.length,
          );

          if (result.startsWith('Mod saved to:')) {
            success = true;
            // Try to get the mod name from the newly added mod.
            // Normalise both sides — addSingleMod stores p.normalize(path).
            final jsonFilePath = p.normalize('$targetDirectory/$modId.json');
            final mods = ref.read(modsProvider.notifier).getAllMods();
            final addedMod = mods.firstWhereOrNull(
                (m) => p.normalize(m.jsonFilePath) == jsonFilePath);
            modName = addedMod?.saveName;

            // Optionally download all assets for this mod.
            // Refresh the mod first so fileExists reflects the live
            // existingAssetListsProvider state (it may have changed
            // since addSingleMod built the initial asset lists).
            if (downloadAssets && addedMod != null) {
              final freshMod = await ref
                  .read(modsProvider.notifier)
                  .updateSelectedMod(addedMod);
              ref.read(logProvider.notifier).addInfo(
                  'Starting asset download: ${freshMod.assetCount} assets, '
                  '${freshMod.missingAssetCount} missing');
              state = state.copyWith(
                statusMessage:
                    'Downloading assets for "${freshMod.saveName}"...',
              );
              await downloadFilesOfMod(freshMod);
              // Rescan asset dirs from disk (same as what restart does),
              // then rebuild the mod so fileExists turns green in the UI.
              await ref
                  .read(existingAssetListsProvider.notifier)
                  .loadExistingAssetsLists();
              await ref.read(modsProvider.notifier).updateSelectedMod(freshMod);
            }
          } else {
            errorMessage = result;
          }
        } catch (e) {
          final eString = describeRequestError(e);
          if (eString.contains("NoSuchMethod")) {
            errorMessage = "Mod is not available on the Workshop";
          } else if (eString.contains(
              "type 'Null' is not a subtype of type 'int' in type cast")) {
            errorMessage = "Mod is unlisted - cannot download";
          } else {
            errorMessage = 'Error: $eString';
          }
        }

        downloadResults.add(DownloadByIdResult(
          modId: modId,
          modName: modName,
          success: success,
          errorMessage: errorMessage,
        ));

        // Update progress after completing current mod
        state = state.copyWith(
          statusMessage: 'Downloading mods ${i + 1}/${modIds.length}',
          progress: ((i + 1) / modIds.length).clamp(0.0, 1.0),
        );
      }

      final summary = DownloadByIdSummary(downloadResults);
      final message = summary.toDisplayString();

      if (modIds.length == 1) {
        if (summary.successCount > 0) {
          ref.read(logProvider.notifier).addSuccess(message);
        } else {
          ref.read(logProvider.notifier).addError(message);
        }
      } else {
        if (summary.failCount > 0) {
          ref.read(logProvider.notifier).addWarning(
              'Downloaded ${summary.successCount} of ${summary.totalCount} mods successfully (${summary.failCount} failed)');
        } else {
          ref.read(logProvider.notifier).addSuccess(
              'Downloaded ${summary.successCount} of ${summary.totalCount} mods successfully');
        }
      }

      return message;
    } catch (e) {
      ref.read(logProvider.notifier).addError('Download mods by ID error: $e');
      return 'Error: $e';
    }
  }
}
