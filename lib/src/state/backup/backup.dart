import 'dart:io' show File;
import 'dart:isolate' show Isolate, ReceivePort;

import 'package:file_picker/file_picker.dart' show FilePicker;
import 'package:hooks_riverpod/hooks_riverpod.dart' show Ref, StateNotifier;
import 'package:path/path.dart' as p
    show basename, dirname, isWithin, join, normalize;
import 'package:tts_mod_vault/src/state/backup/backup_isolate.dart'
    show backupIsolate;
import 'package:tts_mod_vault/src/state/backup/backup_state.dart'
    show
        BackupCompleteMessage,
        BackupIsolateData,
        BackupOutcome,
        BackupProgressMessage,
        BackupResult,
        BackupState,
        BackupStatusEnum;
import 'package:tts_mod_vault/src/state/backup/models/existing_backup_model.dart'
    show ExistingBackup;
import 'package:tts_mod_vault/src/state/bulk_actions/bulk_actions_state.dart'
    show BulkActionsStatusEnum;
import 'package:tts_mod_vault/src/state/mods/mod_model.dart' show Mod, ModTypeEnum;
import 'package:tts_mod_vault/src/state/provider.dart'
    show
        bulkActionsProvider,
        directoriesProvider,
        existingBackupsProvider,
        logProvider,
        settingsProvider;
import 'package:tts_mod_vault/src/utils.dart'
    show getBackupFilenameByMod, getUniqueBackupFilename;
import 'package:tts_mod_vault/src/utils/zip_asset_counter.dart'
    show ZipAssetCounter;

class BackupNotifier extends StateNotifier<BackupState> {
  final Ref ref;

  BackupNotifier(this.ref) : super(const BackupState());

  void resetMessage() {
    state = state.copyWith(message: "");
  }

  /// Backs up [mod] to [backupDirectory], or to a folder that the user chooses.
  ///
  /// An existing backup is only replaced once the new one is complete. If it has
  /// assets that the new one would lack, it's kept unless [replaceFullerBackup]
  /// is set.
  Future<BackupResult> createBackup(
    Mod mod, [
    String? backupDirectory,
    bool replaceFullerBackup = false,
  ]) async {
    final hasDirectory = backupDirectory != null && backupDirectory.isNotEmpty;
    state = state.copyWith(
      status: hasDirectory
          ? BackupStatusEnum.backingUp
          : BackupStatusEnum.awaitingBackupFolder,
      currentCount: 0,
      totalCount: 0,
      message: "",
    );

    BackupResult result;
    try {
      final backupDirPath =
          hasDirectory ? backupDirectory : await _pickBackupDirectory();
      if (backupDirPath == null) {
        return const BackupResult(BackupOutcome.cancelled);
      }

      state = state.copyWith(status: BackupStatusEnum.backingUp);
      ref
          .read(logProvider.notifier)
          .addInfo('Creating backup for: ${mod.saveName} → $backupDirPath');

      result = await _createBackupIn(backupDirPath, mod, replaceFullerBackup);
      if (result.isCreated && mod.isAudioExcluded) {
        result = result.withMessage(
            '${result.message}\nIts audio assets are excluded.');
      }
    } catch (e) {
      result = BackupResult(BackupOutcome.failed, message: e.toString());
    } finally {
      state = state.copyWith(status: BackupStatusEnum.idle);
    }

    _logResult(mod, result);
    // The caller asks the user what to do when the existing backup was kept
    if (ref.read(bulkActionsProvider).status == BulkActionsStatusEnum.idle &&
        result.outcome != BackupOutcome.keptExisting) {
      state = state.copyWith(message: result.message);
    }
    return result;
  }

  Future<String?> _pickBackupDirectory() {
    final backupsDir = ref.read(directoriesProvider).backupsDir;
    return FilePicker.platform.getDirectoryPath(
      lockParentWindow: true,
      initialDirectory: backupsDir.isEmpty ? null : backupsDir,
    );
  }

  Future<BackupResult> _createBackupIn(
    String backupDirPath,
    Mod mod,
    bool replaceFullerBackup,
  ) async {
    final directories = ref.read(directoriesProvider);
    if (![directories.modsDir, directories.savesDir]
        .any((folder) => p.isWithin(folder, mod.jsonFilePath))) {
      return BackupResult(BackupOutcome.failed,
          message: 'Only items in the Mods and Saves folders can be backed up. '
              'This one is at ${mod.jsonFilePath}');
    }
    final backupFileName = await _getBackupFileName(backupDirPath, mod);
    final receivePort = ReceivePort();
    final data = BackupIsolateData(
      jsonFilePath: mod.jsonFilePath,
      imageFilePath: mod.imageFilePath,
      assetFilePaths:
          mod.getAllAssets().map((asset) => asset.filePath).nonNulls.toList(),
      targetBackupFilePath: p.join(backupDirPath, backupFileName),
      modsPath: p.normalize(directories.modsDir),
      savesPath: p.normalize(directories.savesDir),
      replaceFullerBackup: replaceFullerBackup,
      sendPort: receivePort.sendPort,
    );
    final partFile = File(data.partFilePath);

    try {
      final result = await _runIsolate(data, receivePort);
      if (result.isCreated) {
        await partFile.rename(data.targetBackupFilePath);
        _addToExistingBackups(data, result);
      }
      return result;
    } finally {
      receivePort.close();
      if (await partFile.exists()) await partFile.delete();
    }
  }

  /// A name in [folder] that is free or belongs to an older backup of [mod].
  Future<String> _getBackupFileName(String folder, Mod mod) async {
    final name = getBackupFilenameByMod(
        mod, ref.read(settingsProvider).forceBackupJsonFilename);
    final itemId =
        ref.read(directoriesProvider.notifier).getItemId(mod.jsonFilePath);
    final uniqueName = getUniqueBackupFilename(name, itemId);

    if (await File(p.join(folder, uniqueName)).exists()) return uniqueName;
    if (!await File(p.join(folder, name)).exists()) return name;

    final summary = await ZipAssetCounter.readSummary(p.join(folder, name));
    // Mods have a unique file name, so one that was moved is still the same.
    // Another save can have the same name, and its backup must not be lost.
    final isOwn = summary.itemId == null ||
        summary.itemId == itemId ||
        mod.modType == ModTypeEnum.mod &&
            ref
                .read(existingBackupsProvider.notifier)
                .isBackupOf(summary.itemId, mod);
    return isOwn ? name : uniqueName;
  }

  /// Returns when the isolate has ended, so that none of its files are open.
  Future<BackupResult> _runIsolate(
      BackupIsolateData data, ReceivePort receivePort) async {
    BackupResult? result;
    Object? error;

    await Isolate.spawn(
      backupIsolate,
      data,
      onError: receivePort.sendPort,
      onExit: receivePort.sendPort,
    );
    await for (final message in receivePort) {
      if (message is BackupProgressMessage) {
        state = state.copyWith(
          currentCount: message.current,
          totalCount: message.total,
        );
      } else if (message is BackupCompleteMessage) {
        result = message.result;
      } else if (message is List) {
        error = message.first;
      } else if (message == null) {
        break;
      }
    }

    return result ??
        BackupResult(BackupOutcome.failed,
            message: 'The backup process stopped: ${error ?? 'unknown reason'}');
  }

  void _addToExistingBackups(BackupIsolateData data, BackupResult result) {
    final path = data.targetBackupFilePath;
    ref.read(existingBackupsProvider.notifier).addBackup(ExistingBackup(
          filename: p.basename(path),
          filepath: path,
          parentFolderName: p.basename(p.dirname(path)),
          lastModifiedTimestamp: DateTime.now().millisecondsSinceEpoch ~/ 1000,
          totalAssetCount: data.assetFilePaths
              .where((path) => !result.unreadable.containsKey(path))
              .length,
          fileSize: File(path).lengthSync(),
          itemId: ref
              .read(directoriesProvider.notifier)
              .getItemId(data.jsonFilePath),
        ));
  }

  void _logResult(Mod mod, BackupResult result) {
    final log = ref.read(logProvider.notifier);
    switch (result.outcome) {
      case BackupOutcome.created:
        log.addSuccess(result.message);
        if (result.unreadable.isNotEmpty) {
          final details = result.unreadable.entries
              .map((e) => '${e.key}: ${e.value}')
              .join('\n');
          log.addWarning('${result.unreadable.length} file(s) of '
              '"${mod.saveName}" could not be read and are not in the backup:\n'
              '$details');
        }
      case BackupOutcome.cancelled:
        break;
      case BackupOutcome.keptExisting:
        log.addWarning('No new backup of "${mod.saveName}". ${result.message}');
      case BackupOutcome.failed:
        log.addError('Backup failed for "${mod.saveName}": ${result.message}');
    }
  }
}
