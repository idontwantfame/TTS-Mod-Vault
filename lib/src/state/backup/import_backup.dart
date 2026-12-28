import 'dart:io' show File, FileSystemException;
import 'dart:isolate' show ReceivePort;

import 'package:collection/collection.dart' show groupBy;
import 'package:hooks_riverpod/hooks_riverpod.dart' show Ref, StateNotifier;
import 'package:path/path.dart' as p;
import 'package:tts_mod_vault/src/state/backup/import_backup_state.dart'
    show ImportBackupState;
import 'package:tts_mod_vault/src/state/backup/import_isolate.dart'
    show
        BackupContents,
        ImportEntry,
        extractBackup,
        getImportTarget,
        readBackupContents;
import 'package:tts_mod_vault/src/state/mods/item_metadata.dart'
    show extractDateTimeStampFromString;
import 'package:tts_mod_vault/src/state/mods/mod_model.dart' show ModTypeEnum;
import 'package:tts_mod_vault/src/state/mods/mods_isolates.dart'
    show readJsonText;
import 'package:tts_mod_vault/src/state/provider.dart'
    show
        directoriesProvider,
        exclusiveActionProvider,
        existingAssetListsProvider,
        logProvider,
        modsProvider;
import 'package:tts_mod_vault/src/utils.dart' show getAssetKeyFromPath;
import 'package:tts_mod_vault/src/utils/safe_file_writer.dart'
    show copyFileSafely;

/// The user's choice when an imported backup's JSON is older than the local
/// (already imported) JSON file.
enum JsonConflictChoice { keepCurrent, useBackup, cancel }

/// Info shown to the user when deciding which JSON file to keep on import.
class JsonImportConflict {
  final String jsonFileName;
  final String? localDateTimeStamp;
  final String? backupDateTimeStamp;
  final int existingAssetCount;
  final int backupAssetCount;
  final String targetPath;

  const JsonImportConflict({
    required this.jsonFileName,
    required this.localDateTimeStamp,
    required this.backupDateTimeStamp,
    required this.existingAssetCount,
    required this.backupAssetCount,
    required this.targetPath,
  });
}

/// What an import has done.
class ImportResult {
  /// The keys of the assets that were restored.
  final Set<String> assetKeys;

  /// The files that could not be written, with the reason.
  final Map<String, String> failed;

  /// Files that were left out, because they don't belong into a backup.
  final List<String> skipped;
  final bool isCancelled;

  const ImportResult({
    this.assetKeys = const {},
    this.failed = const {},
    this.skipped = const [],
    this.isCancelled = false,
  });
}

typedef JsonConflictHandler = Future<JsonConflictChoice> Function(
    JsonImportConflict conflict);

/// ZIP files store times in steps of two seconds.
const _zipTimeStep = Duration(seconds: 2);

class ImportBackupNotifier extends StateNotifier<ImportBackupState> {
  final Ref ref;

  ImportBackupNotifier(this.ref) : super(const ImportBackupState());

  /// Copies a JSON file, and optionally its image, to [destinationFolder].
  ///
  /// Throws a [FileSystemException] if a file with this name exists there and
  /// [replaceExisting] is false. Replaced files are kept with the extension
  /// `.bak`.
  Future<void> importJson(
    String sourcePath,
    String destinationFolder,
    ModTypeEnum modType,
    String? pngSourcePath, {
    bool replaceExisting = false,
  }) =>
      ref.read(exclusiveActionProvider.notifier).run(() => _importJson(
          sourcePath, destinationFolder, modType, pngSourcePath,
          replaceExisting: replaceExisting));

  Future<void> _importJson(
    String sourcePath,
    String destinationFolder,
    ModTypeEnum modType,
    String? pngSourcePath, {
    required bool replaceExisting,
  }) async {
    state = const ImportBackupState();

    final targetPath = p.join(destinationFolder, p.basename(sourcePath));
    if (await File(targetPath).exists()) {
      if (!replaceExisting) {
        throw FileSystemException('The file already exists', targetPath);
      }
      await copyFileSafely(File(targetPath), '$targetPath.bak');
    }
    await copyFileSafely(File(sourcePath), targetPath);

    if (pngSourcePath != null && pngSourcePath.isNotEmpty) {
      try {
        final imagePath = p.setExtension(targetPath, '.png');
        if (await File(imagePath).exists()) {
          await copyFileSafely(File(imagePath), '$imagePath.bak');
        }
        await copyFileSafely(File(pngSourcePath), imagePath);
      } catch (e) {
        ref.read(logProvider.notifier).addWarning(
            'The JSON file was imported, but not its image: $e');
      }
    }

    await ref.read(modsProvider.notifier).addSingleMod(targetPath, modType);
  }

  /// Restores the backup at [filePath].
  ///
  /// [onJsonConflict] is asked before a newer JSON file is replaced. Without it,
  /// the newer file stays. Throws when the backup can't be used; nothing was
  /// written then.
  Future<ImportResult> importBackupFromPath(
    String filePath, {
    JsonConflictHandler? onJsonConflict,
    String? targetJsonDir,
  }) async {
    state = const ImportBackupState();
    final directories = ref.read(directoriesProvider);
    final savesFolderName = p.basename(directories.savesDir);

    final contents = await readBackupContents(filePath, savesFolderName);
    final jsonFolder = targetJsonDir ?? _findCurrentJsonFolder(contents);
    final targets = {
      for (final entry in contents.entries)
        entry.name:
            getImportTarget(entry, directories, contents.json, jsonFolder),
    };

    final jsonName = contents.json?.name;
    final jsonPath = targets[jsonName];
    final choice = jsonPath == null
        ? JsonConflictChoice.useBackup
        : await _chooseJson(contents, jsonPath, onJsonConflict);
    if (choice == JsonConflictChoice.cancel) {
      return const ImportResult(isCancelled: true);
    }

    final failed = await _extract(filePath, {
      for (final MapEntry(key: name, value: target) in targets.entries)
        if (choice == JsonConflictChoice.useBackup || name != jsonName)
          name: target,
    });
    final assetKeys = _addExistingAssets(contents.entries
        .where((entry) => !failed.containsKey(entry.name))
        .map((entry) => (entry, targets[entry.name]!)));

    if (jsonPath != null && !failed.containsKey(jsonName)) {
      await ref.read(modsProvider.notifier).addSingleMod(
            jsonPath,
            ref.read(directoriesProvider.notifier).getModTypeByPath(jsonPath),
          );
    }
    return ImportResult(
      assetKeys: assetKeys,
      failed: failed,
      skipped: contents.skipped,
    );
  }

  /// The folder of the item that the backup belongs to, if it was moved since.
  ///
  /// Mods have a unique file name. Saves in different folders often have the
  /// same one, so their title has to match too.
  String? _findCurrentJsonFolder(BackupContents contents) {
    final json = contents.json;
    if (json == null) return null;

    final storedPath =
        getImportTarget(json, ref.read(directoriesProvider), json, null);
    if (File(storedPath).existsSync()) return null;

    final fileName = p.basename(storedPath).toLowerCase();
    final matches = ref.read(modsProvider.notifier).getAllMods().where((mod) =>
        p.basename(mod.jsonFilePath).toLowerCase() == fileName &&
        (mod.modType != ModTypeEnum.mod) == json.isInSaves &&
        (!json.isInSaves || mod.saveName == contents.saveName?.trim()));
    return matches.length == 1 ? p.dirname(matches.first.jsonFilePath) : null;
  }

  /// Decides whether the JSON file from the backup replaces the one at
  /// [jsonPath].
  Future<JsonConflictChoice> _chooseJson(
    BackupContents contents,
    String jsonPath,
    JsonConflictHandler? onJsonConflict,
  ) async {
    final file = File(jsonPath);
    if (!await file.exists()) return JsonConflictChoice.useBackup;

    final localText = await readJsonText(jsonPath);
    if (localText == contents.jsonText) return JsonConflictChoice.keepCurrent;

    final (localTime, backupTime) = _getTimesToCompare(
      extractDateTimeStampFromString(localText),
      contents.dateTimeStamp,
      await file.lastModified(),
      contents.jsonLastModified!,
    );
    if (!localTime.isAfter(backupTime)) return JsonConflictChoice.useBackup;

    if (onJsonConflict == null) {
      ref.read(logProvider.notifier).addWarning(
          'Kept "${p.basename(jsonPath)}", because it is newer than the backup');
      return JsonConflictChoice.keepCurrent;
    }
    return onJsonConflict(JsonImportConflict(
      jsonFileName: p.basename(jsonPath),
      localDateTimeStamp: _toTimestamp(localTime),
      backupDateTimeStamp: _toTimestamp(backupTime),
      existingAssetCount: ref
              .read(modsProvider.notifier)
              .getModByPath(jsonPath)
              ?.existingAssetCount ??
          0,
      backupAssetCount:
          contents.entries.where((entry) => entry.assetType != null).length,
      targetPath: jsonPath,
    ));
  }

  /// The dates that the game saved in the files, or if they are the same or
  /// missing, the times of the files. This app changes URLs without changing the
  /// saved date.
  (DateTime, DateTime) _getTimesToCompare(
    String? localStamp,
    String? backupStamp,
    DateTime localLastModified,
    DateTime backupLastModified,
  ) {
    final localSeconds = int.tryParse(localStamp ?? '');
    final backupSeconds = int.tryParse(backupStamp ?? '');
    if (localSeconds != null &&
        backupSeconds != null &&
        localSeconds != backupSeconds) {
      return (
        DateTime.fromMillisecondsSinceEpoch(localSeconds * 1000),
        DateTime.fromMillisecondsSinceEpoch(backupSeconds * 1000),
      );
    }
    return (localLastModified, backupLastModified.add(_zipTimeStep));
  }

  String _toTimestamp(DateTime time) =>
      '${time.millisecondsSinceEpoch ~/ Duration.millisecondsPerSecond}';

  /// Returns the errors by name.
  Future<Map<String, String>> _extract(
    String filePath,
    Map<String, String> targets,
  ) async {
    final progress = ReceivePort();
    progress.listen((count) => state = ImportBackupState(
          currentCount: count as int,
          totalCount: targets.length,
        ));
    try {
      return await extractBackup(filePath, targets, progress.sendPort);
    } finally {
      progress.close();
    }
  }

  /// Returns the keys of the assets.
  Set<String> _addExistingAssets(Iterable<(ImportEntry, String)> restored) {
    final assetsByType = groupBy(
      restored.where((asset) => asset.$1.assetType != null),
      (asset) => asset.$1.assetType!,
    ).map((type, assets) => MapEntry(type, [
          for (final (_, path) in assets) (getAssetKeyFromPath(path), path),
        ]));

    final existingAssets = ref.read(existingAssetListsProvider.notifier);
    assetsByType.forEach(existingAssets.addExistingAssetsBatch);
    return {
      for (final assets in assetsByType.values)
        for (final (key, _) in assets) key,
    };
  }
}
