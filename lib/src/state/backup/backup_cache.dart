import 'package:hive_ce_flutter/hive_flutter.dart' show Box, Hive;
import 'package:tts_mod_vault/src/utils/item_id.dart' show getStableHash;
import 'package:tts_mod_vault/src/utils/zip_asset_counter.dart'
    show BackupSummary;

/// Manages a dedicated Hive box that caches what backup files contain.
///
/// Each entry is keyed by the file's path, time and size. This avoids re-reading
/// zip central directories for files that haven't changed.
class BackupCache {
  static const String _boxName = 'BackupContents';

  /// Used by older versions, which only stored the number of assets.
  static const String _oldBoxName = 'BackupCache';

  static const String _assetCountField = 'assetCount';
  static const String _itemIdField = 'itemId';

  late Box<dynamic> _box;
  bool _initialized = false;

  Future<void> initialize() async {
    if (!_initialized) {
      _box = await Hive.openBox<dynamic>(_boxName);
      _initialized = true;
      await Hive.deleteBoxFromDisk(_oldBoxName);
    }
  }

  /// Build the cache key for a backup file.
  static String cacheKey(String filepath, int lastModified, int fileSize) =>
      getStableHash('$filepath|$lastModified|$fileSize');

  /// Returns null on cache miss.
  BackupSummary? get(String key) {
    final entry = _box.get(key);
    if (entry is! Map || entry[_assetCountField] is! int) return null;

    return BackupSummary(
      assetCount: entry[_assetCountField] as int,
      itemId: entry[_itemIdField] as String?,
    );
  }

  /// Bulk-put multiple entries at once.
  Future<void> putAll(Map<String, BackupSummary> entries) =>
      _box.putAll(entries.map((key, summary) => MapEntry(key, {
            _assetCountField: summary.assetCount,
            _itemIdField: summary.itemId,
          })));

  /// Remove entries whose keys are not in [validKeys].
  Future<void> pruneStaleEntries(Set<String> validKeys) => _box.deleteAll(
      _box.keys.where((key) => !validKeys.contains(key)).toList());

  /// Clear the entire cache.
  Future<void> clear() async {
    await _box.clear();
  }
}
