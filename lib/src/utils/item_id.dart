import 'package:path/path.dart' as p;

const _savesRoot = 'Saves';
const _modsRoot = 'Mods';

/// The place of the file at [path] inside a backup. It always starts with
/// `Mods` or `Saves`, whatever the folders are called on this computer.
///
/// For the JSON file of a mod, save or saved object, this is also the ID of the
/// item. Unlike the file name, it is unique.
String getBackupEntryName(
  String path, {
  required String modsPath,
  required String savesPath,
}) {
  final (folder, root) = p.isWithin(savesPath, path)
      ? (_savesRoot, savesPath)
      : (_modsRoot, modsPath);
  return p.posix.joinAll([folder, ...p.split(p.relative(path, from: root))]);
}

/// Whether [itemId] belongs to a mod and not to a save or saved object.
bool isModId(String itemId) => p.posix.split(itemId).first == _modsRoot;

/// The file that [entryName] stands for on this computer.
String getPathOfBackupEntry(
  String entryName, {
  required String modsPath,
  required String savesPath,
}) {
  final [folder, ...path] = p.posix.split(entryName);
  return p.joinAll([folder == _savesRoot ? savesPath : modsPath, ...path]);
}

/// A short hash of [text] that is the same in every run (64-bit FNV-1a).
/// Database keys and file names can't have any length.
String getStableHash(String text) {
  const offsetBasis = 0xcbf29ce484222325;
  const prime = 0x100000001b3;

  final hash = text.codeUnits
      .fold(offsetBasis, (hash, codeUnit) => (hash ^ codeUnit) * prime);
  return (hash >>> 32).toRadixString(16).padLeft(8, '0') +
      (hash & 0xffffffff).toRadixString(16).padLeft(8, '0');
}
