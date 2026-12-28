import 'package:path/path.dart' as p;
import 'package:tts_mod_vault/src/state/action_lock.dart'
    show actionInProgressMessage;
import 'package:tts_mod_vault/src/state/bulk_actions/mod_update_result.dart'
    show DownloadModUpdatesResult, ModUpdateResult, ModUpdateStatus;
import 'package:tts_mod_vault/src/state/download/download_client.dart'
    show DownloadClient;
import 'package:tts_mod_vault/src/state/download/http_client.dart'
    show describeRequestError;
import 'package:tts_mod_vault/src/state/download/workshop_items.dart'
    show WorkshopItems;
import 'package:tts_mod_vault/src/state/mods/mod_model.dart' show Mod;
import 'package:tts_mod_vault/src/state/provider.dart' show logProvider;

/// Updates mods to their latest version on the Workshop.
mixin ModUpdates on DownloadClient, WorkshopItems {
  // MARK: DL MOD Updates
  Future<DownloadModUpdatesResult> downloadModUpdates({
    required List<Mod> mods,
    bool forceUpdate = false,
  }) async {
    if (mods.isEmpty) {
      return const DownloadModUpdatesResult(
        results: [],
        successCount: 0,
        failCount: 0,
        skippedCount: 0,
        summaryMessage: 'No mods selected',
      );
    }

    return runExclusively(
      _getFailedUpdates(mods, actionInProgressMessage),
      () => _downloadModUpdates(mods, forceUpdate),
    );
  }

  DownloadModUpdatesResult _getFailedUpdates(List<Mod> mods, String error) =>
      DownloadModUpdatesResult(
        results: [
          for (final mod in mods)
            ModUpdateResult(
              modId: mod.jsonFileName.replaceAll('.json', ''),
              modName: mod.saveName,
              status: ModUpdateStatus.failed,
              errorMessage: error,
            ),
        ],
        successCount: 0,
        failCount: mods.length,
        skippedCount: 0,
        summaryMessage: 'Error: $error',
      );

  Future<DownloadModUpdatesResult> _downloadModUpdates(
      List<Mod> mods, bool forceUpdate) async {
    try {
      state = state.copyWith(
        isDownloading: true,
        progress: 0.01,
        statusMessage:
            mods.length == 1 ? 'Updating ${mods[0].saveName}' : 'Updating mods',
      );

      // Check which mods need updating
      final modsToUpdate = <({
        String modId,
        String directory,
        int currentEpoch,
        Map<String, dynamic>? fileDetails
      })>[];

      for (final mod in mods) {
        // Extract mod ID from filename (remove .json extension)
        final modId = mod.jsonFileName.replaceAll('.json', '');
        final directory = p.dirname(mod.jsonFilePath);

        // Get current epoch from mod's dateTimeStamp (which contains EpochTime)
        final currentEpoch = mod.dateTimeStamp != null
            ? int.tryParse(mod.dateTimeStamp!) ?? 0
            : 0;

        if (forceUpdate) {
          // Force update - add all mods to the update list (without fileDetails)
          modsToUpdate.add((
            modId: modId,
            directory: directory,
            currentEpoch: currentEpoch,
            fileDetails: null,
          ));
        } else {
          // Fetch latest info from Steam
          final fileDetails = await fetchFileDetails(modId);
          final steamEpoch = fileDetails['time_updated'] as int;

          // Only add to update list if Steam version is newer by more than 60 seconds
          // 60s covers instances of EpochTime and Date being <= 60s apart (it's mostly <= 10s so far)
          final timeDifference = (steamEpoch - currentEpoch).abs();
          if (steamEpoch > currentEpoch && timeDifference > 60) {
            modsToUpdate.add((
              modId: modId,
              directory: directory,
              currentEpoch: currentEpoch,
              fileDetails: fileDetails,
            ));
          }
        }
      }

      if (modsToUpdate.isEmpty) {
        // All mods are already up to date
        final upToDateResults = mods
            .map((mod) => ModUpdateResult(
                  modId: mod.jsonFileName.replaceAll('.json', ''),
                  modName: mod.saveName,
                  status: ModUpdateStatus.upToDate,
                ))
            .toList();

        final summaryMsg = mods.length == 1
            ? 'Mod is already up to date'
            : 'All mods are already up to date';

        return DownloadModUpdatesResult(
          results: upToDateResults,
          successCount: 0,
          failCount: 0,
          skippedCount: mods.length,
          summaryMessage: summaryMsg,
        );
      }

      // Download the mods that need updating
      final results = <ModUpdateResult>[];
      final errorMessages = <String>[];
      int successCount = 0;
      int failCount = 0;

      for (int i = 0; i < modsToUpdate.length; i++) {
        final modInfo = modsToUpdate[i];
        final mod = mods.firstWhere(
            (m) => m.jsonFileName.replaceAll('.json', '') == modInfo.modId);

        try {
          final result = await downloadSingleMod(
            modId: modInfo.modId,
            targetDirectory: modInfo.directory,
            currentIndex: i,
            totalCount: modsToUpdate.length,
            fileDetails: modInfo.fileDetails,
          );

          if (result.startsWith('Mod saved to:')) {
            successCount++;
            results.add(ModUpdateResult(
              modId: modInfo.modId,
              modName: mod.saveName,
              status: ModUpdateStatus.updated,
            ));
          } else {
            failCount++;
            results.add(ModUpdateResult(
              modId: modInfo.modId,
              modName: mod.saveName,
              status: ModUpdateStatus.failed,
              errorMessage: result,
            ));
            errorMessages.add('[${modInfo.modId}] $result');
          }
        } catch (e) {
          failCount++;

          results.add(ModUpdateResult(
            modId: modInfo.modId,
            modName: mod.saveName,
            status: ModUpdateStatus.failed,
            errorMessage: describeRequestError(e),
          ));
          errorMessages
              .add('[${modInfo.modId}] Error: ${describeRequestError(e)}');
        }

        state = state.copyWith(
          statusMessage: modsToUpdate.length == 1
              ? 'Updating ${mods[0].saveName}'
              : 'Updating mods ${i + 1}/${modsToUpdate.length}',
          progress: ((i + 1) / modsToUpdate.length).clamp(0.0, 1.0),
        );
      }

      final skippedCount = mods.length - modsToUpdate.length;

      // Add skipped mods (already up to date) to results
      for (final mod in mods) {
        final modId = mod.jsonFileName.replaceAll('.json', '');
        if (!results.any((r) => r.modId == modId)) {
          results.add(ModUpdateResult(
            modId: modId,
            modName: mod.saveName,
            status: ModUpdateStatus.upToDate,
          ));
        }
      }

      String summary =
          'Updated $successCount of ${modsToUpdate.length} mods${skippedCount > 0 ? ' ($skippedCount already up to date)' : ''}';

      if (successCount == 1 && modsToUpdate.length == 1 && mods.length == 1) {
        summary = 'Updated ${mods[0].saveName}';
        ref.read(logProvider.notifier).addSuccess(summary);
      } else if (failCount > 0) {
        ref
            .read(logProvider.notifier)
            .addWarning('$summary ($failCount failed)');
      } else {
        ref.read(logProvider.notifier).addSuccess(summary);
      }

      final summaryMessage = failCount > 0
          ? '$summary\n\nFailed:\n${errorMessages.join('\n')}'
          : summary;

      return DownloadModUpdatesResult(
        results: results,
        successCount: successCount,
        failCount: failCount,
        skippedCount: skippedCount,
        summaryMessage: summaryMessage,
      );
    } catch (e) {
      final error = describeRequestError(e);
      if (actionCancelToken.isCancelled) {
        ref.read(logProvider.notifier).addWarning('Mod update cancelled');
      } else {
        ref
            .read(logProvider.notifier)
            .addError('Download mod updates error: $error');
      }

      // Return error results for all mods
      return _getFailedUpdates(
          mods,
          switch (error) {
            _ when error.contains('NoSuchMethod') =>
              'Mod is not available on the Workshop',
            _
                when error.contains(
                    "type 'Null' is not a subtype of type 'int' in type cast") =>
              'Mod is unlisted on the Workshop - cannot update',
            _ => error,
          });
    }
  }
}
