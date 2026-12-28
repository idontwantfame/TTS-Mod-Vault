import 'dart:io' show Directory, File, FileSystemException, Platform;
import 'dart:isolate' show Isolate;
import 'dart:math' show max, min;

import 'package:flutter/material.dart' show debugPrint;
import 'package:hooks_riverpod/hooks_riverpod.dart' show Ref, StateNotifier;
import 'package:path/path.dart' as path;
import 'package:tts_mod_vault/src/state/action_lock.dart'
    show ActionInProgressException, isActionInProgress;
import 'package:tts_mod_vault/src/state/backup/backup_cache.dart'
    show BackupCache;
import 'package:tts_mod_vault/src/state/backup/existing_backups_state.dart'
    show ExistingBackupsState;
import 'package:tts_mod_vault/src/state/backup/models/existing_backup_model.dart'
    show ExistingBackup;
import 'package:tts_mod_vault/src/state/mods/mod_model.dart'
    show Mod;
import 'package:tts_mod_vault/src/state/provider.dart'
    show
        backupCacheProvider,
        backupSortAndFilterProvider,
        directoriesProvider,
        exclusiveActionProvider,
        existingBackupsProvider,
        loadingMessageProvider,
        logProvider,
        modsProvider;
import 'package:tts_mod_vault/src/utils.dart'
    show
        getBackupFilenameByMod,
        getNewNameOfOldBackup,
        getUniqueBackupFilename;
import 'package:tts_mod_vault/src/utils/zip_asset_counter.dart'
    show BackupSummary, ZipAssetCounter;

class ExistingBackupsStateNotifier extends StateNotifier<ExistingBackupsState> {
  final Ref ref;

  ExistingBackupsStateNotifier(this.ref) : super(ExistingBackupsState.empty());

  Future<void> loadExistingBackups() async {
    debugPrint('loadExistingBackups - started at ${DateTime.now()}');

    final backupsDir = ref.read(directoriesProvider).backupsDir;
    final directory = Directory(backupsDir);

    if (backupsDir.isEmpty || !directory.existsSync()) {
      debugPrint(
          'loadExistingBackups - finished at ${DateTime.now()} - backups dir is not set or directory does not exist');
      state = ExistingBackupsState(backups: []);
      return;
    }

    final files = await directory
        .list(recursive: true)
        .where((entity) => entity is File)
        .cast<File>()
        .where((file) => path.extension(file.path).toLowerCase() == '.ttsmod')
        .toList();

    if (files.isEmpty) {
      debugPrint(
          'loadExistingBackups - finished at ${DateTime.now()} - files are empty');
      state = ExistingBackupsState(backups: []);
      return;
    }

    ref.read(loadingMessageProvider.notifier).state = 'Loading backup files';

    // Stat all files to get filesystem metadata
    final fileMetas = <_FileMeta>[];
    for (final file in files) {
      try {
        final stat = await file.stat();
        final normalizedPath = path.normalize(file.path);
        fileMetas.add(_FileMeta(
          filepath: normalizedPath,
          filename: path.basename(file.path),
          parentFolderName: path.basename(path.dirname(normalizedPath)),
          lastModified: stat.modified.millisecondsSinceEpoch ~/ 1000,
          fileSize: stat.size,
        ));
      } catch (e) {
        ref
            .read(logProvider.notifier)
            .addWarning('Could not read the backup ${file.path}: $e');
      }
    }

    // Load cache
    final cache = ref.read(backupCacheProvider);

    // Separate cached vs uncached files
    final backups = <ExistingBackup>[];
    final uncachedMetas = <_FileMeta>[];
    final uncachedIndices = <int>[]; // Index into backups list

    for (final meta in fileMetas) {
      final key =
          BackupCache.cacheKey(meta.filepath, meta.lastModified, meta.fileSize);
      final cached = cache.get(key);

      if (cached != null) {
        backups.add(ExistingBackup(
          filename: meta.filename,
          filepath: meta.filepath,
          parentFolderName: meta.parentFolderName,
          fileSize: meta.fileSize,
          lastModifiedTimestamp: meta.lastModified,
          totalAssetCount: cached.assetCount,
          itemId: cached.itemId,
        ));
      } else {
        uncachedIndices.add(backups.length);
        // Placeholder — will be replaced after isolate processing, unless the
        // backup is damaged
        backups.add(ExistingBackup(
          filename: meta.filename,
          filepath: meta.filepath,
          parentFolderName: meta.parentFolderName,
          fileSize: meta.fileSize,
          lastModifiedTimestamp: meta.lastModified,
          totalAssetCount: 0,
          isReadable: false,
        ));
        uncachedMetas.add(meta);
      }
    }

    debugPrint(
        'loadExistingBackups - ${fileMetas.length - uncachedMetas.length} cache hits, '
        '${uncachedMetas.length} cache misses');

    if (uncachedMetas.isNotEmpty) {
      // Chunk uncached file paths across isolates
      final uncachedPaths = uncachedMetas.map((m) => m.filepath).toList();
      final numberOfIsolates = max(Platform.numberOfProcessors - 2, 2);
      final chunks = _chunkList(uncachedPaths, numberOfIsolates);

      final results = await Future.wait(
        chunks.map((chunk) => Isolate.run(() => _readSummaries(chunk))),
      );

      final allSummaries = results.expand((list) => list).toList();

      // Fill in the placeholders and update cache
      final newCacheEntries = <String, BackupSummary>{};
      for (int j = 0; j < uncachedMetas.length; j++) {
        final meta = uncachedMetas[j];
        final summary = allSummaries[j];
        if (summary == null) {
          ref
              .read(logProvider.notifier)
              .addWarning('Damaged or unreadable backup: ${meta.filepath}');
          continue;
        }
        final idx = uncachedIndices[j];

        backups[idx] = ExistingBackup(
          filename: meta.filename,
          filepath: meta.filepath,
          parentFolderName: meta.parentFolderName,
          fileSize: meta.fileSize,
          lastModifiedTimestamp: meta.lastModified,
          totalAssetCount: summary.assetCount,
          itemId: summary.itemId,
        );

        final key = BackupCache.cacheKey(
            meta.filepath, meta.lastModified, meta.fileSize);
        newCacheEntries[key] = summary;
      }

      // Persist new entries and prune stale ones
      await cache.putAll(newCacheEntries);
      final validKeys = fileMetas
          .map((m) =>
              BackupCache.cacheKey(m.filepath, m.lastModified, m.fileSize))
          .toSet();
      await cache.pruneStaleEntries(validKeys);
    }

    state = ExistingBackupsState(backups: backups);

    ref.read(backupSortAndFilterProvider.notifier).setFolders(backups);

    debugPrint('loadExistingBackups - finished at ${DateTime.now()}');
  }

  List<List<T>> _chunkList<T>(List<T> list, int chunkSize) {
    final chunks = <List<T>>[];
    final itemsPerChunk = (list.length / chunkSize).ceil();

    for (int i = 0; i < list.length; i += itemsPerChunk) {
      final end = min(i + itemsPerChunk, list.length);
      chunks.add(list.sublist(i, end));
    }

    return chunks;
  }

  void addBackup(ExistingBackup newBackup) {
    state = ExistingBackupsState(backups: [
      for (final backup in state.backups)
        if (!path.equals(backup.filepath, newBackup.filepath)) backup,
      newBackup,
    ]);
  }

  /// The most recent backup of [mod].
  ExistingBackup? getBackupByMod(Mod mod) {
    try {
      final fileNames = _getPossibleFileNames(mod);
      final backups = state.backups.where((backup) =>
          fileNames.contains(backup.filename) &&
          isBackupOf(backup.itemId, mod));
      if (backups.isEmpty) return null;

      final latest = backups.reduce((a, b) =>
          b.lastModifiedTimestamp > a.lastModifiedTimestamp ? b : a);

      // Update its state with the matching mod's filepath
      return latest.matchingModFilepath == null
          ? _updateBackupWithModFilepath(latest, mod.jsonFilePath)
          : latest;
    } catch (e) {
      ref
          .read(logProvider.notifier)
          .addWarning('No backup status for "${mod.saveName}": $e');
      return null;
    }
  }

  /// Whether a backup of the item [itemId] belongs to [mod]. Items can have the
  /// same title and file name, so the name of the backup is not enough.
  ///
  /// It also belongs to [mod] if that was moved, or if the item is not known.
  bool isBackupOf(String? itemId, Mod mod) {
    final directories = ref.read(directoriesProvider.notifier);
    if (itemId == null || itemId == directories.getItemId(mod.jsonFilePath)) {
      return true;
    }
    final itemPath = directories.getItemPath(itemId);
    return path.basename(itemPath).toLowerCase() ==
            path.basename(mod.jsonFilePath).toLowerCase() &&
        !File(itemPath).existsSync();
  }

  /// The names that this app gives backups of [mod], depending on the settings
  /// and on whether another item's backup has the usual name.
  Set<String> _getPossibleFileNames(Mod mod) {
    final itemId =
        ref.read(directoriesProvider.notifier).getItemId(mod.jsonFilePath);
    return {
      for (final forceJsonFilename in [true, false])
        if (getBackupFilenameByMod(mod, forceJsonFilename) case final name) ...[
          name,
          getUniqueBackupFilename(name, itemId),
        ],
    };
  }

  /// The backups with a name from version 1.0 or 1.1, by their path, and the
  /// names they need to be recognised. Names that already belong to a loaded item
  /// are left out.
  Map<String, String> findOldBackups() {
    final currentNames = {
      for (final mod in ref.read(modsProvider.notifier).getAllMods())
        ..._getPossibleFileNames(mod),
    };
    return {
      for (final backup in state.backups)
        if (!currentNames.contains(backup.filename))
          if (getNewNameOfOldBackup(backup.filename, backup.itemId)
              case final newName?)
            backup.filepath: newName,
    };
  }

  /// Renames the backups in [newNamesByPath] and returns how many were renamed.
  /// Existing files are never replaced. The lists have to be loaded again
  /// afterwards.
  ///
  /// Throws an [ActionInProgressException] while another action is running.
  Future<int> renameBackups(Map<String, String> newNamesByPath) =>
      ref.read(exclusiveActionProvider.notifier).run(() async {
        final log = ref.read(logProvider.notifier);
        var renamed = 0;
        for (final MapEntry(key: filePath, value: newName)
            in newNamesByPath.entries) {
          final newPath = path.join(path.dirname(filePath), newName);
          try {
            if (await File(newPath).exists()) {
              log.addWarning('Not renamed, because "$newName" already exists: '
                  '$filePath');
              continue;
            }
            await File(filePath).rename(newPath);
            renamed++;
          } on FileSystemException catch (e) {
            log.addError('Could not rename $filePath: $e');
          }
        }
        return renamed;
      });

  ExistingBackup _updateBackupWithModFilepath(
      ExistingBackup backup, String? modFilepath) {
    final backupIndex = state.backups.indexWhere(
      (b) => b.filename == backup.filename && b.filepath == backup.filepath,
    );

    if (backupIndex >= 0) {
      final updatedBackups = [...state.backups];
      final updatedBackup = backup.copyWith(matchingModFilepath: modFilepath);
      updatedBackups[backupIndex] = updatedBackup;

      state = ExistingBackupsState(backups: updatedBackups);
      return updatedBackup;
    }

    return backup;
  }

  /// Throws an [ActionInProgressException] while another action is running.
  Future<void> deleteBackup(ExistingBackup backup) async {
    if (state.deletingBackup ||
        isActionInProgress(ref.read, except: existingBackupsProvider)) {
      throw const ActionInProgressException();
    }

    try {
      state = state.copyWith(deletingBackup: true);

      final file = File(backup.filepath);
      if (file.existsSync()) await file.delete();

      // Remove backup from state after successful deletion
      final updatedBackups =
          state.backups.where((b) => b.filepath != backup.filepath).toList();
      state = ExistingBackupsState(backups: updatedBackups);

      // Find and refresh any mods that matched this backup
      final modsNotifier = ref.read(modsProvider.notifier);
      for (final mod in modsNotifier.getAllMods()) {
        if (mod.backup?.filepath == backup.filepath) {
          await modsNotifier.updateModBackup(mod);
        }
      }
    } catch (e) {
      rethrow;
    } finally {
      state = state.copyWith(deletingBackup: false);
    }
  }
}

/// Top-level function for Isolate.run — reads the file lists of a batch of zip
/// files using the custom central directory reader (no process spawning, no full
/// read). Returns null for files that can't be read or have nothing to restore,
/// for example because the end of the file is missing.
Future<List<BackupSummary?>> _readSummaries(List<String> filePaths) async {
  final summaries = <BackupSummary?>[];
  for (final filePath in filePaths) {
    try {
      final summary = await ZipAssetCounter.readSummary(filePath);
      final isEmpty = summary.assetCount == 0 && summary.itemId == null;
      summaries.add(isEmpty ? null : summary);
    } catch (_) {
      summaries.add(null);
    }
  }
  return summaries;
}

class _FileMeta {
  final String filepath;
  final String filename;
  final String parentFolderName;
  final int lastModified;
  final int fileSize;

  _FileMeta({
    required this.filepath,
    required this.filename,
    required this.parentFolderName,
    required this.lastModified,
    required this.fileSize,
  });
}
