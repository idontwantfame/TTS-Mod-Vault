import 'dart:io' show Directory, File, FileMode, FileSystemException;

import 'package:archive/archive_io.dart'
    show FileAccess, FileHandle, OutputFileStream, ZipFileEncoder;
import 'package:path/path.dart' as p;
import 'package:tts_mod_vault/src/state/backup/backup_state.dart'
    show
        BackupCompleteMessage,
        BackupIsolateData,
        BackupOutcome,
        BackupProgressMessage,
        BackupResult;
import 'package:tts_mod_vault/src/state/mods/mods_isolates.dart'
    show extractUrlsFromJson;
import 'package:tts_mod_vault/src/utils.dart'
    show getAssetKeyFromPath, getAssetKeyFromURL;
import 'package:tts_mod_vault/src/utils/item_id.dart' show getBackupEntryName;
import 'package:tts_mod_vault/src/utils/zip_asset_counter.dart'
    show ZipAssetCounter;
import 'package:tts_mod_vault/src/utils/zip_central_directory_reader.dart'
    show ZipCentralDirectoryReader, ZipEntryInfo;

/// Formats that hold compressed data, so compressing them again gains nothing.
const _compressedExtensions = {
  '.avif',
  '.gif',
  '.jpg',
  '.mp3',
  '.ogg',
  '.ogv',
  '.pdf',
  '.png',
  '.unity3d',
  '.webp',
};
const _noCompression = 0;

/// Writes a backup to [BackupIsolateData.partFilePath] and checks it. The caller
/// puts it in place, or removes it when the outcome isn't
/// [BackupOutcome.created].
void backupIsolate(BackupIsolateData data) async {
  BackupResult result;
  try {
    result = await _createBackup(data);
  } catch (e) {
    result = BackupResult(BackupOutcome.failed, message: e.toString());
  }
  data.sendPort.send(BackupCompleteMessage(result));
}

Future<BackupResult> _createBackup(BackupIsolateData data) async {
  final optionalPaths = [
    ...data.assetFilePaths,
    if (data.imageFilePath case final path? when path.isNotEmpty) path,
  ];
  final unreadable = {
    for (final path in optionalPaths)
      if (_findReadError(path) case final error?) path: error,
  };
  final assetPaths = data.assetFilePaths
      .where((path) => !unreadable.containsKey(path))
      .toList();

  if (!data.replaceFullerBackup) {
    final lost = await _countAssetsOnlyInExistingBackup(data, assetPaths);
    if (lost > 0) {
      return BackupResult(
        BackupOutcome.keptExisting,
        message:
            'The existing backup was kept, because it has $lost asset file(s) that are missing from your asset folders and would be lost',
      );
    }
  }

  await _writeArchive(data, [
    data.jsonFilePath,
    ...optionalPaths.where((path) => !unreadable.containsKey(path)),
  ]);

  return BackupResult(
    BackupOutcome.created,
    message: 'Backup has been created at ${data.targetBackupFilePath}',
    backedUpPaths: assetPaths.map(p.normalize).toSet(),
    unreadable: unreadable,
  );
}

/// Returns why the file at [path] can't be read, or null if it can.
String? _findReadError(String path) {
  try {
    File(path).openSync().closeSync();
    return null;
  } catch (e) {
    return e.toString();
  }
}

/// Counts the assets that the existing backup has, that the mod still uses, and
/// that aren't among [assetPaths].
Future<int> _countAssetsOnlyInExistingBackup(
  BackupIsolateData data,
  List<String> assetPaths,
) async {
  if (!await File(data.targetBackupFilePath).exists()) return 0;

  final existingNames =
      await ZipCentralDirectoryReader.readFileNames(data.targetBackupFilePath);
  final existingKeys = existingNames
      .where(ZipAssetCounter.isAsset)
      .map(getAssetKeyFromPath)
      .toSet();
  final usedKeys = (await extractUrlsFromJson(data.jsonFilePath))
      .keys
      .map(getAssetKeyFromURL)
      .toSet();

  return existingKeys
      .intersection(usedKeys)
      .difference(assetPaths.map(getAssetKeyFromPath).toSet())
      .length;
}

Future<void> _writeArchive(BackupIsolateData data, List<String> paths) async {
  final folder = p.dirname(data.partFilePath);
  // The archive package would create it, for example below the mount point of a
  // drive that isn't connected
  if (!await Directory(folder).exists()) {
    throw FileSystemException('The backup folder does not exist', folder);
  }

  final entryNamesByPath = {
    for (final path in paths)
      path: getBackupEntryName(path,
          modsPath: data.modsPath, savesPath: data.savesPath)
  };
  final sizesByEntryName = {
    for (final MapEntry(key: path, value: name) in entryNamesByPath.entries)
      name: await File(path).length()
  };

  final handle = FileHandle(data.partFilePath, mode: FileAccess.write);
  try {
    final encoder = ZipFileEncoder()
      ..createWithStream(OutputFileStream.withFileHandle(handle));
    var count = 0;
    for (final MapEntry(key: path, value: name) in entryNamesByPath.entries) {
      await encoder.addFile(File(path), name, _getCompressionLevel(path));
      data.sendPort.send(BackupProgressMessage(++count, paths.length));
    }
    await encoder.close();
  } finally {
    // The encoder leaves the file open when writing fails
    handle.closeSync();
  }

  _flushToDisk(data.partFilePath);
  _checkEntries(
    await ZipCentralDirectoryReader.readEntries(data.partFilePath),
    sizesByEntryName,
  );
}

/// Returns null for the default level.
int? _getCompressionLevel(String path) =>
    _compressedExtensions.contains(p.extension(path).toLowerCase())
        ? _noCompression
        : null;

/// Originals may be deleted next, so the archive must not only be in memory.
void _flushToDisk(String path) {
  final file = File(path).openSync(mode: FileMode.append);
  try {
    file.flushSync();
  } finally {
    file.closeSync();
  }
}

void _checkEntries(List<ZipEntryInfo> entries, Map<String, int> expectedSizes) {
  final sizes = {
    for (final entry in entries) entry.name: entry.uncompressedSize
  };
  for (final expected in expectedSizes.entries) {
    if (sizes[expected.key] != expected.value) {
      throw StateError(
          'the archive is incomplete, ${expected.key} is missing or damaged');
    }
  }
}
