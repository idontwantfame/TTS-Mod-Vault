import 'package:file_picker/file_picker.dart' show FilePicker, FileType;
import 'package:flutter/material.dart' show BuildContext, Navigator, showDialog;
import 'package:hooks_riverpod/hooks_riverpod.dart' show Ref, StateNotifier;
import 'package:path/path.dart' as p;
import 'package:tts_mod_vault/src/mods/components/components.dart'
    show BulkUpdateResultsDialog;
import 'package:tts_mod_vault/src/state/action_lock.dart'
    show isBlockedByAction;
import 'package:tts_mod_vault/src/state/backup/backup_state.dart'
    show BackupOutcome, BackupStatusEnum;
import 'package:tts_mod_vault/src/state/backup/backup_status_enum.dart'
    show ExistingBackupStatusEnum;
import 'package:tts_mod_vault/src/state/backup/import_backup.dart'
    show ImportResult, JsonConflictHandler;
import 'package:tts_mod_vault/src/state/bulk_actions/bulk_actions_state.dart'
    show
        BulkActionsState,
        BulkActionsStatusEnum,
        BulkBackupBehaviorEnum,
        PostBackupDeletionEnum;
import 'package:tts_mod_vault/src/state/bulk_actions/mod_update_result.dart'
    show ModUpdateResult, ModUpdateStatus;
import 'package:tts_mod_vault/src/state/download/url_status.dart'
    show UrlCheckOutcome;
import 'package:tts_mod_vault/src/state/mods/asset_references.dart'
    show AssetReferences, AssetReferencesException;
import 'package:tts_mod_vault/src/state/mods/cached_urls.dart' show CachedUrls;
import 'package:tts_mod_vault/src/state/mods/mod_model.dart' show Mod;
import 'package:tts_mod_vault/src/state/provider.dart'
    show
        backupProvider,
        bulkActionsProvider,
        deleteAssetsProvider,
        directoriesProvider,
        downloadProvider,
        importBackupProvider,
        loaderProvider,
        logProvider,
        modsProvider,
        selectedModTypeProvider;

class BulkActionsNotifier extends StateNotifier<BulkActionsState> {
  final Ref ref;

  BulkActionsNotifier(this.ref) : super(const BulkActionsState());

  void _resetState() {
    state = BulkActionsState(
      status: BulkActionsStatusEnum.idle,
      cancelledBulkAction: false,
      currentModNumber: 0,
      totalModNumber: 0,
      statusMessage: "",
    );
  }

  Future<String?> _getBackupFolder() async {
    final backupsDir = ref.read(directoriesProvider).backupsDir;

    final backupFolder = await FilePicker.platform.getDirectoryPath(
      lockParentWindow: true,
      initialDirectory: backupsDir.isEmpty ? null : backupsDir,
    );

    return backupFolder;
  }

  /// Runs [action] and always releases the lock afterwards, also after an error.
  /// Nothing happens while another action is running.
  Future<void> _run(
    BulkActionsStatusEnum status,
    String name,
    Future<void> Function() action, {
    String? startMessage,
    int totalModNumber = 0,
    String statusMessage = '',
  }) async {
    final isBlocked = isBlockedByAction(ref, name,
        except: bulkActionsProvider,
        isBusy: state.status != BulkActionsStatusEnum.idle);
    if (isBlocked) return;

    state = BulkActionsState(
      status: status,
      totalModNumber: totalModNumber,
      statusMessage: statusMessage,
    );
    try {
      if (startMessage != null) {
        ref.read(logProvider.notifier).addInfo(startMessage);
      }
      await action();
    } catch (e) {
      ref.read(logProvider.notifier).addError('The action stopped: $e');
    } finally {
      _resetState();
    }
  }

  Future<List<Mod>> _forEachMod(
    List<Mod> mods,
    String activity,
    Future<void> Function(Mod mod) handle,
  ) =>
      _forEachItem(mods, activity, (mod) => mod.saveName, handle);

  /// Calls [handle] for each item until the user cancels. An error only affects
  /// its own item. Returns the items that failed.
  Future<List<T>> _forEachItem<T>(
    List<T> items,
    String activity,
    String Function(T item) getName,
    Future<void> Function(T item) handle,
  ) async {
    final failed = <T>[];

    for (final (index, item) in items.indexed) {
      if (state.cancelledBulkAction) break;

      // Yield to UI thread on every iteration to keep app responsive
      await Future.delayed(Duration.zero);

      final name = getName(item);
      state = state.copyWith(
        currentModNumber: index + 1,
        totalModNumber: items.length,
        statusMessage: '$activity "$name" (${index + 1}/${items.length})',
      );
      try {
        await handle(item);
      } catch (e) {
        failed.add(item);
        ref
            .read(logProvider.notifier)
            .addError('$activity "$name" failed: $e');
      }
    }
    return failed;
  }

  /// Logs how the action called [name] ended.
  void _logSummary(String name, String details, {bool hasProblems = false}) {
    final log = ref.read(logProvider.notifier);
    if (state.cancelledBulkAction) {
      log.addWarning('$name cancelled: $details');
    } else if (hasProblems) {
      log.addWarning('$name finished with problems: $details');
    } else {
      log.addSuccess('$name completed: $details');
    }
  }

  // MARK: Download
  Future<void> downloadAllMods(List<Mod> mods) async {
    final modsNotifier = ref.read(modsProvider.notifier);
    final downloadNotifier = ref.read(downloadProvider.notifier);

    await _run(BulkActionsStatusEnum.downloadAll, 'Bulk download', () async {
      final affectedFilenames = <String>{};
      final failed = await _forEachMod(mods, 'Downloading', (mod) async {
        modsNotifier.setSelectedMod(mod);
        affectedFilenames.addAll(await downloadNotifier.downloadAllFiles(mod));
        await modsNotifier.updateSelectedMod(mod);
      });

      // Refresh other mods that share any of the downloaded assets
      await modsNotifier.refreshModsWithSharedAssets(affectedFilenames);

      _logSummary(
        'Bulk download',
        '${state.currentModNumber} of ${mods.length} mods processed, '
            '${failed.length} failed',
        hasProblems: failed.isNotEmpty,
      );
    },
        startMessage: 'Starting bulk download for ${mods.length} mods',
        totalModNumber: mods.length);
  }

// MARK: Backup
  Future<void> backupAllMods(
    List<Mod> mods,
    BulkBackupBehaviorEnum backupBehavior,
    String? folder,
    PostBackupDeletionEnum postBackupDeletion,
    bool setAsDefaultBackupFolder,
  ) =>
      _backUpMods(
        BulkActionsStatusEnum.backupAll,
        mods,
        backupBehavior,
        folder,
        postBackupDeletion,
        setAsDefaultBackupFolder,
      );

// MARK: DL & Backup
  Future<void> downloadAndBackupAllMods(
    List<Mod> mods,
    BulkBackupBehaviorEnum backupBehavior,
    String? folder,
    PostBackupDeletionEnum postBackupDeletion,
    bool setAsDefaultBackupFolder,
  ) =>
      _backUpMods(
        BulkActionsStatusEnum.downloadAndBackupAll,
        mods,
        backupBehavior,
        folder,
        postBackupDeletion,
        setAsDefaultBackupFolder,
      );

  Future<void> _backUpMods(
    BulkActionsStatusEnum status,
    List<Mod> mods,
    BulkBackupBehaviorEnum behavior,
    String? folder,
    PostBackupDeletionEnum deletion,
    bool setAsDefaultBackupFolder,
  ) async {
    final name = status == BulkActionsStatusEnum.downloadAndBackupAll
        ? 'Download & backup'
        : 'Bulk backup';
    String? newDefaultFolder;

    await _run(
      status,
      name,
      () async {
        final targetFolder = folder != null && folder.isNotEmpty
            ? folder
            : await _getBackupFolder();
        if (targetFolder == null) {
          ref
              .read(logProvider.notifier)
              .addWarning('$name cancelled - no folder selected');
          return;
        }
        ref
            .read(logProvider.notifier)
            .addInfo('$name of ${mods.length} mods → $targetFolder');

        final affectedFilenames = <String>{};
        final report = await _createBackups(
            mods, behavior, targetFolder, affectedFilenames,
            downloadFirst:
                status == BulkActionsStatusEnum.downloadAndBackupAll);

        // Mods can share assets, so nothing is deleted before all are backed up
        final deleted = state.cancelledBulkAction ||
            await _deleteBackedUpAssets(report, deletion, affectedFilenames);

        // Refresh other mods that share any of the affected assets
        await ref
            .read(modsProvider.notifier)
            .refreshModsWithSharedAssets(affectedFilenames);

        _logSummary(name, report.summary,
            hasProblems: report.hasProblems || !deleted);
        if (setAsDefaultBackupFolder && !state.cancelledBulkAction) {
          newDefaultFolder = targetFolder;
        }
      },
      totalModNumber: mods.length,
      statusMessage:
          "Select a folder to backup all ${ref.read(selectedModTypeProvider).label}s",
    );

    // Save the chosen folder as default and reload only after all backups are
    // done, so the reload doesn't disrupt the in-progress backup.
    if (newDefaultFolder case final folder?) {
      await ref
          .read(directoriesProvider.notifier)
          .setAsDefaultBackupDirAndReload(folder);
    }
  }

  Future<_BackupReport> _createBackups(
    List<Mod> mods,
    BulkBackupBehaviorEnum behavior,
    String targetFolder,
    Set<String> affectedFilenames, {
    required bool downloadFirst,
  }) async {
    final modsNotifier = ref.read(modsProvider.notifier);
    final report = _BackupReport();
    final activity = downloadFirst ? 'Downloading & backing up' : 'Backing up';

    final failed = await _forEachMod(mods, activity, (mod) async {
      var currentMod = mod;
      modsNotifier.setSelectedMod(currentMod);

      if (downloadFirst) {
        affectedFilenames.addAll(await ref
            .read(downloadProvider.notifier)
            .downloadAllFiles(currentMod));
        currentMod = await modsNotifier.updateSelectedMod(currentMod);
        if (state.cancelledBulkAction) return;
      }

      final backupFolder =
          _getFolderForBackup(currentMod, behavior, targetFolder);
      if (backupFolder == null) {
        report.skipped++;
        return;
      }

      final result = await ref
          .read(backupProvider.notifier)
          .createBackup(currentMod, backupFolder);
      switch (result.outcome) {
        case BackupOutcome.created:
          currentMod = await modsNotifier.updateModBackup(currentMod);
          report.created.add((currentMod, result.backedUpPaths));
          if (result.unreadable.isNotEmpty) report.incomplete++;
        case BackupOutcome.keptExisting:
          report.kept.add(currentMod);
        case BackupOutcome.cancelled:
          report.skipped++;
        case BackupOutcome.failed:
          report.failed.add(currentMod);
      }
    });
    report.failed.addAll(failed);
    return report;
  }

  /// Returns the folder for the backup of [mod], or null if the mod has a
  /// backup that must stay.
  String? _getFolderForBackup(
    Mod mod,
    BulkBackupBehaviorEnum behavior,
    String defaultFolder,
  ) {
    if (mod.backupStatus == ExistingBackupStatusEnum.noBackup) {
      return defaultFolder;
    }

    final isReplaced = switch (behavior) {
      BulkBackupBehaviorEnum.skip => false,
      BulkBackupBehaviorEnum.replace => true,
      BulkBackupBehaviorEnum.replaceIfOutOfDate =>
        mod.backupStatus != ExistingBackupStatusEnum.upToDate,
    };
    if (!isReplaced) return null;

    final backup = mod.backup;
    return backup == null ? defaultFolder : p.dirname(backup.filepath);
  }

  /// Deletes assets that the new backups contain, except those that a mod uses
  /// whose backup failed or wasn't renewed. Returns false if not all of them
  /// could be deleted.
  Future<bool> _deleteBackedUpAssets(
    _BackupReport report,
    PostBackupDeletionEnum deletion,
    Set<String> affectedFilenames,
  ) async {
    if (deletion == PostBackupDeletionEnum.none || report.created.isEmpty) {
      return true;
    }

    final modsNotifier = ref.read(modsProvider.notifier);
    final AssetReferences references;
    try {
      references = await modsNotifier.readReferencesFromDisk();
    } on AssetReferencesException catch (e) {
      ref.read(logProvider.notifier).addError('No assets were deleted. $e');
      return false;
    }

    final keptPaths = {
      for (final mod in [...report.failed, ...report.kept])
        for (final asset in mod.getAllAssets())
          if (asset.filePath case final path?) p.normalize(path),
    };
    final backedUpPaths = {
      for (final (mod, paths) in report.created) mod: paths
    };
    final failed = await _forEachMod(
        backedUpPaths.keys.toList(), 'Deleting assets for', (mod) async {
      final deleted =
          await ref.read(deleteAssetsProvider.notifier).deleteModAssets(
                mod,
                deletion,
                backedUpPaths: backedUpPaths[mod]!.difference(keptPaths),
                references: references,
              );
      affectedFilenames.addAll(deleted);
      if (deleted.isNotEmpty) await modsNotifier.updateSelectedMod(mod);
    });
    return failed.isEmpty;
  }

// MARK: Delete Assets
  Future<void> deleteAssetsAllMods(
    List<Mod> mods,
    PostBackupDeletionEnum deletionOption,
  ) async {
    if (mods.isEmpty) return;

    final modsNotifier = ref.read(modsProvider.notifier);

    await _run(
      BulkActionsStatusEnum.deleteAssetsAll,
      'Bulk asset deletion',
      () async {
        final references = await modsNotifier.readReferencesFromDisk();
        final deletedFilenames = <String>{};

        final failed =
            await _forEachMod(mods, 'Deleting assets for', (mod) async {
          modsNotifier.setSelectedMod(mod);
          final deleted = await ref
              .read(deleteAssetsProvider.notifier)
              .deleteModAssets(mod, deletionOption, references: references);
          deletedFilenames.addAll(deleted);
          if (deleted.isNotEmpty) await modsNotifier.updateSelectedMod(mod);
        });

        // Refresh other mods that share any of the deleted assets
        await modsNotifier.refreshModsWithSharedAssets(deletedFilenames);

        _logSummary(
          'Bulk asset deletion',
          '${state.currentModNumber} of ${mods.length} mods processed, '
              '${deletedFilenames.length} assets deleted, '
              '${failed.length} mods failed',
          hasProblems: failed.isNotEmpty,
        );
      },
      startMessage: 'Starting bulk asset deletion for ${mods.length} mods',
      totalModNumber: mods.length,
      statusMessage: 'Deleting assets...',
    );
  }

// MARK: Update URLs
  Future<void> updateUrlPrefixesAllMods(
    List<Mod> mods,
    List<String> oldPrefixes,
    String newPrefix,
    bool renameFile,
  ) async {
    final modsNotifier = ref.read(modsProvider.notifier);
    var hasUpdates = false;

    await _run(BulkActionsStatusEnum.updateUrls, 'URL update', () async {
      final urlsByMod = <String, CachedUrls>{};
      final newUrlsByPath = <String, Set<String>>{};

      final failed = await _forEachMod(mods, 'Updating URLs for', (mod) async {
        final result = await modsNotifier.editUrlPrefixes(
            mod, oldPrefixes, newPrefix, renameFile);
        final urls = result.urls;
        if (urls == null) return;

        urlsByMod[mod.jsonFilePath] = urls;
        for (final MapEntry(key: path, value: urls)
            in result.newUrlsByPath.entries) {
          newUrlsByPath.putIfAbsent(path, () => {}).addAll(urls);
        }
      });

      hasUpdates = urlsByMod.isNotEmpty;
      if (hasUpdates) {
        await modsNotifier.saveUrls(urlsByMod);
        await modsNotifier.renameAssetFiles(newUrlsByPath);
      }

      _logSummary(
        'URL update',
        '${urlsByMod.length} of ${mods.length} mods updated, '
            '${failed.length} failed',
        hasProblems: failed.isNotEmpty,
      );
    },
        startMessage: 'Updating URLs in ${mods.length} mods: '
            '"${oldPrefixes.join('|')}" → "$newPrefix"',
        totalModNumber: mods.length);

    if (hasUpdates) ref.read(loaderProvider).refreshAppData();
  }

// MARK: Update mods
  Future<void> updateModsAll(
    List<Mod> mods,
    bool forceUpdate,
    BuildContext context,
  ) async {
    // The update changes the selection, which can remove [context]
    final navigator = Navigator.of(context);
    final results = <ModUpdateResult>[];
    var isCancelled = false;

    await _run(BulkActionsStatusEnum.updateModsAll, 'Mod update', () async {
      final failed = await _forEachMod(mods, 'Updating', (mod) async {
        ref.read(modsProvider.notifier).setSelectedMod(mod);
        final result = await ref
            .read(downloadProvider.notifier)
            .downloadModUpdates(mods: [mod], forceUpdate: forceUpdate);
        results.addAll(result.results);
      });

      isCancelled = state.cancelledBulkAction;
      results.addAll(_getMissingResults(mods, results, failed));
    },
        startMessage: 'Checking ${mods.length} mods for Workshop updates'
            '${forceUpdate ? ' (force)' : ''}',
        totalModNumber: mods.length,
        statusMessage: 'Checking for mod updates...');

    if (results.isEmpty || !navigator.mounted) return;
    showDialog(
      context: navigator.context,
      builder: (context) => BulkUpdateResultsDialog(
        results: results,
        wasCancelled: isCancelled,
      ),
    );
  }

  /// Results for the mods that failed or whose turn never came.
  List<ModUpdateResult> _getMissingResults(
    List<Mod> mods,
    List<ModUpdateResult> results,
    List<Mod> failed,
  ) {
    final idsWithResult = {for (final result in results) result.modId};
    return [
      for (final mod in mods)
        if (!idsWithResult.contains(mod.jsonFileName))
          ModUpdateResult(
            modId: mod.jsonFileName,
            modName: mod.saveName,
            status: ModUpdateStatus.failed,
            errorMessage: failed.contains(mod)
                ? 'See the log for details'
                : 'Cancelled by user',
          ),
    ];
  }

  // MARK: Check URLs
  Future<void> checkUrlsAllMods(List<Mod> mods) async {
    final downloadNotifier = ref.read(downloadProvider.notifier);
    final modsNotifier = ref.read(modsProvider.notifier);

    await _run(BulkActionsStatusEnum.checkUrlsAll, 'Bulk URL check', () async {
      int withInvalid = 0;
      int withoutAnswer = 0;

      final failed = await _forEachMod(mods, 'Checking URLs for', (mod) async {
        final outcome = await downloadNotifier.checkModUrlsLive(mod);
        if (outcome == UrlCheckOutcome.noAnswer) withoutAnswer++;
        if (outcome != UrlCheckOutcome.checked) return;

        // Read the updated mod to see if it has invalid URLs
        final updated = modsNotifier.getModByPath(mod.jsonFilePath);
        if (updated?.invalidUrls?.isNotEmpty ?? false) withInvalid++;
      });

      if (state.cancelledBulkAction) return;

      final notChecked = withoutAnswer + failed.length;
      final summary = [
        withInvalid == 0
            ? 'No invalid URLs found in ${mods.length - notChecked} mods'
            : '$withInvalid / ${mods.length} mods have invalid URLs',
        if (withoutAnswer > 0)
          '$withoutAnswer could not be checked, because no server answered',
        if (failed.isNotEmpty) '${failed.length} failed',
      ].join(', ');
      withInvalid + notChecked == 0
          ? ref.read(logProvider.notifier).addSuccess(summary)
          : ref.read(logProvider.notifier).addWarning(summary);
    },
        startMessage: 'Starting bulk URL check for ${mods.length} mods',
        totalModNumber: mods.length);
  }

  // MARK: Import
  /// Without [onJsonConflict], newer JSON files are never replaced.
  Future<void> importBackups({
    String? filePath,
    JsonConflictHandler? onJsonConflict,
    String? targetJsonDir,
  }) async {
    await _run(BulkActionsStatusEnum.importingBackups, 'Import', () async {
      final filePaths = filePath != null && filePath.isNotEmpty
          ? [filePath]
          : await _pickBackups();
      if (filePaths.isEmpty) return;

      ref.read(logProvider.notifier).addInfo('Importing ${filePaths.length} '
          'backup file${filePaths.length == 1 ? '' : 's'}');

      final results = <ImportResult>[];
      final failed = await _forEachItem(
        filePaths,
        'Importing',
        p.basenameWithoutExtension,
        (path) async {
          final result = await ref
              .read(importBackupProvider.notifier)
              .importBackupFromPath(
                path,
                onJsonConflict: onJsonConflict,
                targetJsonDir: targetJsonDir,
              );
          _logImportProblems(path, result);
          results.add(result);
        },
      );

      // Refresh other mods that share any of the imported assets
      await ref.read(modsProvider.notifier).refreshModsWithSharedAssets(
          {for (final result in results) ...result.assetKeys});

      _logImportSummary(filePaths.length, failed.length, results);
    }, statusMessage: 'Select TTSMOD files to import');
  }

  Future<List<String>> _pickBackups() async {
    final backupsDir = ref.read(directoriesProvider).backupsDir;

    final result = await FilePicker.platform.pickFiles(
      type: FileType.custom,
      lockParentWindow: true,
      initialDirectory: backupsDir.isEmpty ? null : backupsDir,
      allowedExtensions: ['ttsmod'],
      allowMultiple: true,
    );
    return [
      for (final file in result?.files ?? const [])
        if (file.path case final String path when path.isNotEmpty) path,
    ];
  }

  void _logImportProblems(String path, ImportResult result) {
    final log = ref.read(logProvider.notifier);
    final fileName = p.basename(path);

    if (result.failed.isNotEmpty) {
      final details =
          result.failed.entries.map((e) => '${e.key}: ${e.value}').join('\n');
      log.addError('${result.failed.length} file(s) of "$fileName" could not be '
          'imported:\n$details');
    }
    if (result.skipped.isNotEmpty) {
      log.addWarning('${result.skipped.length} file(s) of "$fileName" were left '
          'out, because their folder or type is unknown:\n'
          '${result.skipped.join('\n')}');
    }
  }

  void _logImportSummary(int total, int failed, List<ImportResult> results) {
    final imported = results.where((result) => !result.isCancelled);
    final assetCount =
        imported.fold(0, (sum, result) => sum + result.assetKeys.length);
    final failedFiles =
        imported.fold(0, (sum, result) => sum + result.failed.length);

    _logSummary(
      'Import',
      [
        '${imported.length} of $total backups imported with $assetCount assets',
        if (failedFiles > 0) '$failedFiles files could not be written',
        if (failed > 0) '$failed failed',
      ].join(', '),
      hasProblems: failed > 0 || imported.any((r) => r.failed.isNotEmpty),
    );
  }

  // MARK: Cancel
  /// The running action stops after the current item.
  Future<void> cancelBulkAction() async {
    final items = 'all ${ref.read(selectedModTypeProvider).label}s';
    final message = switch (state.status) {
      BulkActionsStatusEnum.idle => null,
      BulkActionsStatusEnum.updateUrls => 'Cancelling URL update for $items',
      BulkActionsStatusEnum.downloadAll => 'Cancelling download of $items',
      BulkActionsStatusEnum.backupAll => 'Cancelling backup of $items',
      BulkActionsStatusEnum.downloadAndBackupAll =>
        'Cancelling download & backup of $items',
      BulkActionsStatusEnum.updateModsAll => 'Cancelling updating mods',
      BulkActionsStatusEnum.importingBackups => 'Cancelling importing backups',
      BulkActionsStatusEnum.deleteAssetsAll =>
        'Cancelling asset deletion for $items',
      BulkActionsStatusEnum.checkUrlsAll => 'Cancelling URL check',
    };
    if (message == null) return;

    if (_isDownloading) {
      ref.read(downloadProvider.notifier).cancelAllDownloads();
    }
    state = state.copyWith(cancelledBulkAction: true, statusMessage: message);
  }

  bool get _isDownloading => switch (state.status) {
        BulkActionsStatusEnum.downloadAll ||
        BulkActionsStatusEnum.updateModsAll ||
        BulkActionsStatusEnum.checkUrlsAll =>
          true,
        BulkActionsStatusEnum.downloadAndBackupAll =>
          ref.read(backupProvider).status == BackupStatusEnum.idle,
        _ => false,
      };
}

/// What happened to the mods of a bulk backup.
class _BackupReport {
  /// The mods that have a new backup, with the asset files it contains.
  final List<(Mod, Set<String>)> created = [];
  final List<Mod> failed = [];
  int skipped = 0;

  /// The mods whose existing backup has assets that a new one would lack.
  final List<Mod> kept = [];
  int incomplete = 0;

  bool get hasProblems => failed.isNotEmpty || kept.isNotEmpty || incomplete > 0;

  String get summary => [
        '${created.length} backed up',
        if (incomplete > 0) '$incomplete of them without some unreadable files',
        '$skipped skipped',
        if (kept.isNotEmpty)
          '${kept.length} kept because the existing backup has more assets',
        '${failed.length} failed',
      ].join(', ');
}
