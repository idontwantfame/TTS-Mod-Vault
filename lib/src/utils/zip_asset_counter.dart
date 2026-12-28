import 'package:path/path.dart' as p;
import 'package:tts_mod_vault/src/utils/zip_central_directory_reader.dart'
    show ZipCentralDirectoryReader;

/// What the app needs to know about a backup without extracting it.
class BackupSummary {
  final int assetCount;

  /// The ID of the item that the backup was made of, see [getBackupEntryName].
  /// Null if the file has no JSON file of an item.
  final String? itemId;

  const BackupSummary({required this.assetCount, required this.itemId});
}

/// Reads the list of files in backups without reading file data.
class ZipAssetCounter {
  static const List<String> _assetFolderPrefixes = [
    'Mods/Assetbundles/',
    'Mods/Audio/',
    'Mods/Images/',
    'Mods/PDF/',
    'Mods/Models/',
  ];

  /// Throws when the file at [zipPath] can't be read.
  static Future<BackupSummary> readSummary(String zipPath) async {
    final names = (await ZipCentralDirectoryReader.readFileNames(zipPath))
        .map((name) => name.replaceAll(r'\', '/'))
        .toList();
    return BackupSummary(
      assetCount: names.where(isAsset).length,
      itemId: _findItemId(names),
    );
  }

  /// Whether the entry called [name] is an asset file.
  static bool isAsset(String name) =>
      !name.endsWith('/') && _assetFolderPrefixes.any(name.startsWith);

  static String? _findItemId(List<String> names) {
    for (final name in names) {
      if (p.posix.extension(name).toLowerCase() != '.json' || isAsset(name)) {
        continue;
      }
      final [root, ...path] = p.posix.split(name);
      if (path.isEmpty) return null;

      // Older versions stored the real names of the folders
      final isInMods = root == 'Mods' ||
          (root != 'Saves' && path.first.toLowerCase() == 'workshop');
      return p.posix.joinAll([isInMods ? 'Mods' : 'Saves', ...path]);
    }
    return null;
  }
}
