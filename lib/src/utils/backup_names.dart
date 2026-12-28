import 'package:path/path.dart' as p;
import 'package:tts_mod_vault/src/state/mods/mod_model.dart'
    show Mod, ModTypeEnum;
import 'package:tts_mod_vault/src/utils/item_id.dart'
    show getStableHash, isModId;

String sanitizeFileName(String input) {
  // Replace characters that are invalid in most file systems
  final sanitized = input
      .replaceAll(':', '_') // colon
      .replaceAll('/', '_') // forward slash
      .replaceAll('\\', '_') // backslash
      .replaceAll('*', '_') // asterisk
      .replaceAll('?', '_') // question mark
      .replaceAll('"', '_') // double quote
      .replaceAll('<', '_') // less than
      .replaceAll('>', '_') // greater than
      .replaceAll('|', '_') // pipe
      .replaceAll(RegExp(r'[\x00-\x1F]'), '_'); // control characters

  /* Trim leading/trailing whitespace and dots
     (Leading dots can make files hidden on Unix systems,
     trailing dots/spaces can cause issues on Windows)
  */
  return sanitized.trim().replaceAll(RegExp(r'^\.+|\.+$'), '');
}

String getBackupFilenameByMod(Mod mod, bool forceIncludeJsonFilename) {
  // If json file name is not a number -> do not include it in backup filename unless modified by Setting
  final nameAsNumber = int.tryParse(mod.jsonFileName);

  if (!forceIncludeJsonFilename &&
      nameAsNumber == null &&
      mod.modType == ModTypeEnum.mod) {
    return sanitizeFileName("${mod.saveName}.ttsmod");
  }

  switch (mod.modType) {
    case ModTypeEnum.savedObject:
      return sanitizeFileName("${mod.saveName} (saved object).ttsmod");

    default:
      return sanitizeFileName("${mod.saveName} (${mod.jsonFileName}).ttsmod");
  }
}

/// The name for a backup whose usual name [filename] is taken by another item.
String getUniqueBackupFilename(String filename, String itemId) {
  const hashLength = 8;
  final hash = getStableHash(itemId).substring(0, hashLength);
  return '${p.basenameWithoutExtension(filename)} [$hash].ttsmod';
}

/// The current name for the backup [filename] of the item [itemId], if it has a
/// name from version 1.0 or 1.1. Otherwise null.
///
/// Those versions wrote no space before the bracket: `Title(1234).ttsmod`. Only
/// backups of mods are supported.
String? getNewNameOfOldBackup(String filename, String? itemId) {
  if (itemId == null || !isModId(itemId)) return null;

  final jsonName = p.posix.basenameWithoutExtension(itemId);
  final oldEnding = '($jsonName).ttsmod';
  if (!filename.endsWith(oldEnding)) return null;

  final title = filename.substring(0, filename.length - oldEnding.length);
  if (title.isEmpty || title.endsWith(' ')) return null;

  final newName = sanitizeFileName(int.tryParse(jsonName) == null
      ? '$title.ttsmod'
      : '$title ($jsonName).ttsmod');
  // A title of only dots leaves nothing but the extension
  return newName.endsWith('.ttsmod') ? newName : null;
}
