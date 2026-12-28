import 'package:flutter/material.dart';
import 'package:flutter_hooks/flutter_hooks.dart' show useMemoized;
import 'package:hooks_riverpod/hooks_riverpod.dart'
    show HookConsumerWidget, WidgetRef;
import 'package:tts_mod_vault/src/mods/components/components.dart'
    show SelectedModActionsMenu, SingleModBackupDialog;
import 'package:tts_mod_vault/src/state/action_lock.dart'
    show ActionInProgressException;
import 'package:tts_mod_vault/src/state/backup/backup_state.dart'
    show BackupOutcome;
import 'package:tts_mod_vault/src/ui/ui.dart' show AppTooltip;
import 'package:tts_mod_vault/src/utils.dart' show showSnackBar;
import 'package:tts_mod_vault/src/state/bulk_actions/bulk_actions_state.dart'
    show PostBackupDeletionEnum;
import 'package:tts_mod_vault/src/state/mods/mod_model.dart' show Mod;
import 'package:tts_mod_vault/src/state/provider.dart'
    show
        actionInProgressProvider,
        backupProvider,
        deleteAssetsProvider,
        directoriesProvider,
        downloadProvider,
        exclusiveActionProvider,
        logProvider,
        modsProvider;

class SelectedModActionButtons extends HookConsumerWidget {
  final Mod selectedMod;

  const SelectedModActionButtons({super.key, required this.selectedMod});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final hasMissingFiles = useMemoized(() {
      return selectedMod.getAllAssets().any((asset) => !asset.fileExists);
    }, [selectedMod]);

    final modsNotifier = ref.watch(modsProvider.notifier);
    final downloadNotifier = ref.watch(downloadProvider.notifier);
    final actionInProgress = ref.watch(actionInProgressProvider);

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [
          AppTooltip(
            message: 'Download all missing assets for this mod',
            child: ElevatedButton.icon(
            icon: Icon(Icons.download),
            onPressed: hasMissingFiles
                ? () async {
                    if (actionInProgress) {
                      return;
                    }

                    final downloaded =
                        await downloadNotifier.downloadAllFiles(selectedMod);
                    await modsNotifier.updateSelectedMod(selectedMod);
                    if (downloaded.isNotEmpty) {
                      await modsNotifier.refreshModsWithSharedAssets(downloaded,
                          excludeJsonFilePath: selectedMod.jsonFilePath);
                    }
                  }
                : null,
            label: const Text('Download'),
          )),
          AppTooltip(
            message: 'Backup this mod (optionally download first or delete after)',
            child: ElevatedButton.icon(
            icon: Icon(Icons.archive),
            onPressed: () {
              if (actionInProgress) {
                return;
              }

              showDialog(
                context: context,
                builder: (context) => SingleModBackupDialog(
                  mod: selectedMod,
                  onConfirm: (backupFolder, downloadFirst, postBackupDeletion,
                          setAsDefault) =>
                      _backUp(context, ref, backupFolder, downloadFirst,
                          postBackupDeletion, setAsDefault),
                ),
              );
            },
            label: const Text('Backup'),
          )),
          AppTooltip(
            message: 'More actions',
            child: SelectedModActionsMenu(selectedMod: selectedMod),
          ),
        ],
      ),
    );
  }

  Future<void> _backUp(
    BuildContext context,
    WidgetRef ref,
    String? backupFolder,
    bool downloadFirst,
    PostBackupDeletionEnum postBackupDeletion,
    bool setAsDefault,
  ) async {
    final directoriesNotifier = ref.read(directoriesProvider.notifier);
    // These buttons are replaced by a progress bar during the backup
    final navigator = Navigator.of(context);

    final bool isCreated;
    try {
      isCreated = await ref.read(exclusiveActionProvider.notifier).run(() =>
          _createBackup(
              navigator, ref, backupFolder, downloadFirst, postBackupDeletion));
    } on ActionInProgressException catch (e) {
      if (navigator.mounted) showSnackBar(navigator.context, '$e');
      return;
    }

    // Save the chosen folder as default and reload, only after the backup is
    // done so the reload doesn't disrupt it.
    if (isCreated &&
        setAsDefault &&
        backupFolder != null &&
        backupFolder.isNotEmpty) {
      await directoriesNotifier.setAsDefaultBackupDirAndReload(backupFolder);
    }
  }

  /// Returns whether a new backup was created.
  Future<bool> _createBackup(
    NavigatorState navigator,
    WidgetRef ref,
    String? backupFolder,
    bool downloadFirst,
    PostBackupDeletionEnum postBackupDeletion,
  ) async {
    // Capture provider references before any async operations
    final modsNotifier = ref.read(modsProvider.notifier);
    final downloadNotifier = ref.read(downloadProvider.notifier);
    final backupNotifier = ref.read(backupProvider.notifier);
    final deleteAssetsNotifier = ref.read(deleteAssetsProvider.notifier);
    final logNotifier = ref.read(logProvider.notifier);

    // Use a mutable reference so we always have the fresh mod
    var currentMod = selectedMod;
    final affectedFilenames = <String>{};

    // 1. Download if requested
    if (downloadFirst) {
      affectedFilenames
          .addAll(await downloadNotifier.downloadAllFiles(currentMod));
      currentMod = await modsNotifier.updateSelectedMod(currentMod);
    }

    // 2. Create backup
    var result = await backupNotifier.createBackup(currentMod, backupFolder);
    if (result.outcome == BackupOutcome.keptExisting &&
        navigator.mounted &&
        await _confirmReplacingFullerBackup(
            navigator.context, result.message)) {
      const replaceFullerBackup = true;
      result = await backupNotifier.createBackup(
          currentMod, backupFolder, replaceFullerBackup);
    }
    currentMod = await modsNotifier.updateModBackup(currentMod);

    // 3. Delete assets if requested
    if (result.isCreated && postBackupDeletion != PostBackupDeletionEnum.none) {
      try {
        final deleted = await deleteAssetsNotifier.deleteModAssets(
            currentMod, postBackupDeletion,
            backedUpPaths: result.backedUpPaths);
        affectedFilenames.addAll(deleted);
        if (deleted.isNotEmpty) await modsNotifier.updateSelectedMod(currentMod);
      } catch (e) {
        final message = 'The backup was created, but no assets were deleted. $e';
        logNotifier.addError(message);
        if (navigator.mounted) showSnackBar(navigator.context, message);
      }
    }

    // 4. Refresh other mods that share affected assets
    if (affectedFilenames.isNotEmpty) {
      await modsNotifier.refreshModsWithSharedAssets(affectedFilenames,
          excludeJsonFilePath: currentMod.jsonFilePath);
    }
    return result.isCreated;
  }

  Future<bool> _confirmReplacingFullerBackup(
      BuildContext context, String message) async {
    final isConfirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Replace the existing backup?'),
        content: Text('$message.\n\nReplace it anyway?'),
        actions: [
          ElevatedButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Keep existing backup'),
          ),
          ElevatedButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('Replace'),
          ),
        ],
      ),
    );
    return isConfirmed ?? false;
  }
}
