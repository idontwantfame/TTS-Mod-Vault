import 'dart:convert' show utf8;
import 'dart:io' show File, Platform;
import 'dart:isolate' show Isolate, SendPort;

import 'package:archive/archive.dart' show Archive, ArchiveFile, ZipDecoder;
import 'package:archive/archive_io.dart'
    show FileAccess, FileHandle, InputFileStream, OutputFileStream;
import 'package:collection/collection.dart' show IterableExtension;
import 'package:path/path.dart' as p;
import 'package:tts_mod_vault/src/state/directories/directories_state.dart'
    show DirectoriesState;
import 'package:tts_mod_vault/src/state/enums/asset_type_enum.dart'
    show AssetTypeEnum;
import 'package:tts_mod_vault/src/state/mods/item_metadata.dart'
    show extractDateTimeStampFromString, extractSaveName;
import 'package:tts_mod_vault/src/utils/asset_file_types.dart' show isAssetFile;
import 'package:tts_mod_vault/src/utils/safe_file_writer.dart'
    show copyFileSafely;

const _workshopFolder = 'workshop';
const _jsonExtension = '.json';
const _thumbnailExtensions = {'.png', '.jpg', '.jpeg'};

/// Far more than real files have.
const _maxJsonSize = 512 * 1024 * 1024;
const _maxFileSize = 2 * 1024 * 1024 * 1024;

/// A file in a backup that can be restored.
class ImportEntry {
  final String name;

  /// The path below the `Mods` or `Saves` folder.
  final List<String> path;
  final bool isInSaves;
  final AssetTypeEnum? assetType;

  const ImportEntry({
    required this.name,
    required this.path,
    required this.isInSaves,
    required this.assetType,
  });

  bool get isJson =>
      assetType == null && p.extension(path.last).toLowerCase() == _jsonExtension;
}

class BackupContents {
  final List<ImportEntry> entries;

  /// The names of files that don't belong into a backup.
  final List<String> skipped;

  /// The file of the mod, save or saved object.
  final ImportEntry? json;
  final String jsonText;
  final DateTime? jsonLastModified;

  const BackupContents({
    required this.entries,
    required this.skipped,
    required this.json,
    required this.jsonText,
    required this.jsonLastModified,
  });

  String? get dateTimeStamp => extractDateTimeStampFromString(jsonText);

  String? get saveName => extractSaveName(jsonText);
}

/// Lists what the backup at [backupPath] contains without extracting it.
///
/// Throws a [FormatException] if it isn't a backup, or if one of its files would
/// end up outside of the game's folders.
Future<BackupContents> readBackupContents(
  String backupPath,
  String savesFolderName,
) =>
    Isolate.run(() => _readArchive(
        backupPath, (archive) async => _listContents(archive, savesFolderName)));

BackupContents _listContents(Archive archive, String savesFolderName) {
  final entries = <ImportEntry>[];
  final skipped = <String>[];
  ImportEntry? json;

  for (final file in archive) {
    if (!file.isFile) continue;

    final entry = parseBackupEntry(file.name, savesFolderName);
    if (entry == null ||
        file.isSymbolicLink ||
        (entry.isJson && json != null)) {
      skipped.add(file.name);
      continue;
    }
    entries.add(entry);
    if (entry.isJson) json = entry;
  }
  if (entries.isEmpty) {
    throw const FormatException('This is not a backup, or it is damaged');
  }

  final jsonFile = json == null ? null : archive.find(json.name);
  if (jsonFile != null) _checkSize(jsonFile, _maxJsonSize);
  return BackupContents(
    entries: entries,
    skipped: skipped,
    json: json,
    jsonText: jsonFile == null
        ? ''
        : utf8.decode(jsonFile.content as List<int>, allowMalformed: true),
    jsonLastModified: jsonFile == null ? null : _getLastModified(jsonFile),
  );
}

/// Returns null for a file that isn't restored: one in an unknown folder or of
/// an unknown type. Throws a [FormatException] for a path that could lead out of
/// the game's folders.
ImportEntry? parseBackupEntry(
  String name,
  String savesFolderName, {
  bool? isWindows,
}) {
  final parts = name.replaceAll(r'\', '/').split('/');
  // Windows would write to a hidden stream of the file before the colon
  final hasStreamName =
      (isWindows ?? Platform.isWindows) && parts.any((part) => part.contains(':'));
  if (parts.first.isEmpty ||
      parts.contains('..') ||
      hasStreamName ||
      RegExp('^[a-zA-Z]:').hasMatch(name)) {
    throw FormatException('The backup contains the invalid path "$name"');
  }

  final [root, ...path] =
      parts.where((part) => part.isNotEmpty && part != '.').toList();
  if (path.isEmpty) return null;

  final folder = path.first.toLowerCase();
  final isSavesFolder = root == 'Saves' || root == savesFolderName;
  final assetType = isSavesFolder
      ? null
      : AssetTypeEnum.values
          .firstWhereOrNull((type) => type.label.toLowerCase() == folder);
  final isInMods = assetType != null || folder == _workshopFolder;

  // Older versions stored the real name of the saves folder
  final isInSaves = isSavesFolder || (root != 'Mods' && !isInMods);
  if (!isInSaves && (!isInMods || path.length < 2)) return null;

  final extension = p.extension(path.last).toLowerCase();
  final isKnownType = assetType != null
      ? extension.isEmpty || isAssetFile(path.last)
      : extension == _jsonExtension || _thumbnailExtensions.contains(extension);
  if (!isKnownType) return null;

  return ImportEntry(
    name: name,
    path: path,
    isInSaves: isInSaves,
    assetType: assetType,
  );
}

/// Where to restore [entry]. If [jsonFolder] is set, the JSON file and its image
/// go there and not to the folder that is stored in the backup.
String getImportTarget(
  ImportEntry entry,
  DirectoriesState directories,
  ImportEntry? json,
  String? jsonFolder,
) {
  final storedJsonFolder = json == null ? null : p.dirname(p.joinAll(json.path));
  final storedPath = p.joinAll(entry.path);

  final (root, path) = switch (entry.assetType) {
    AssetTypeEnum.assetBundle => (directories.assetBundlesDir, _below(entry)),
    AssetTypeEnum.audio => (directories.audioDir, _below(entry)),
    AssetTypeEnum.image => (directories.imagesDir, _below(entry)),
    AssetTypeEnum.model => (directories.modelsDir, _below(entry)),
    AssetTypeEnum.pdf => (directories.pdfDir, _below(entry)),
    null
        when jsonFolder != null &&
            storedJsonFolder != null &&
            entry.isInSaves == json?.isInSaves &&
            p.isWithin(storedJsonFolder, storedPath) =>
      (jsonFolder, p.relative(storedPath, from: storedJsonFolder)),
    null when entry.isInSaves => (directories.savesDir, storedPath),
    null => (directories.workshopDir, _below(entry)),
  };

  final target = p.normalize(p.join(root, path));
  if (!p.isWithin(p.normalize(root), target)) {
    throw FormatException('The backup contains the invalid path "${entry.name}"');
  }
  return target;
}

String _below(ImportEntry entry) => p.joinAll(entry.path.skip(1));

/// Extracts files of the backup at [backupPath]. [targetsByName] maps their
/// names in the backup to their new paths. Sends the number of finished files to
/// [progressPort].
///
/// A file that can't be written doesn't stop the others. Returns the errors by
/// name.
Future<Map<String, String>> extractBackup(
  String backupPath,
  Map<String, String> targetsByName,
  SendPort progressPort,
) =>
    Isolate.run(() => _readArchive(backupPath,
        (archive) => _extractFiles(archive, targetsByName, progressPort)));

Future<Map<String, String>> _extractFiles(
  Archive archive,
  Map<String, String> targetsByName,
  SendPort progressPort,
) async {
  final errors = <String, String>{};
  var count = 0;

  for (final MapEntry(key: name, value: target) in targetsByName.entries) {
    try {
      final file = archive.find(name);
      if (file == null) throw const FormatException('Not in the backup');
      await _extractFile(file, target);
    } catch (e) {
      errors[name] = '$e';
    }
    progressPort.send(++count);
  }
  return errors;
}

/// Files are unpacked in memory, so a huge one would end the app.
void _checkSize(ArchiveFile file, int maxSize) {
  if (file.size > maxSize) {
    throw FormatException('"${file.name}" in the backup is too large');
  }
}

/// Replaces the file at [target] only once the new one is complete.
Future<void> _extractFile(ArchiveFile file, String target) async {
  _checkSize(file, _maxFileSize);
  final newFile = File('$target.tmp');
  try {
    await newFile.create(recursive: true);

    final handle = FileHandle(newFile.path, mode: FileAccess.write);
    try {
      final output = OutputFileStream.withFileHandle(handle);
      file.writeContent(output);
      output.flush();
    } finally {
      // The output stream leaves the file open when writing fails
      handle.closeSync();
      file.clear();
    }
    if (await newFile.length() != file.size) {
      throw const FormatException('The file in the backup is damaged');
    }

    if (p.extension(target).toLowerCase() == _jsonExtension) {
      await newFile.setLastModified(_getLastModified(file));
      if (await File(target).exists()) {
        await copyFileSafely(File(target), '$target.bak');
      }
    }
    await newFile.rename(target);
  } finally {
    if (await newFile.exists()) await newFile.delete();
  }
}

Future<T> _readArchive<T>(
  String path,
  Future<T> Function(Archive archive) read,
) async {
  final input = InputFileStream(path);
  try {
    return await read(ZipDecoder().decodeStream(input));
  } finally {
    input.closeSync();
  }
}

/// ZIP files store local time as packed bits, in steps of two seconds.
DateTime _getLastModified(ArchiveFile file) {
  final time = file.lastModTime;
  return DateTime(
    ((time >> 25) & 0x7f) + 1980,
    (time >> 21) & 0x0f,
    (time >> 16) & 0x1f,
    (time >> 11) & 0x1f,
    (time >> 5) & 0x3f,
    (time & 0x1f) * 2,
  );
}
