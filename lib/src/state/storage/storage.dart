import 'dart:convert' show json, jsonDecode;

import 'package:flutter/material.dart' show debugPrint;
import 'package:hive_ce_flutter/hive_flutter.dart' show Box, Hive, HiveX;
import 'package:path/path.dart' as p;
import 'package:tts_mod_vault/src/state/mods/cached_urls.dart' show CachedUrls;
import 'package:tts_mod_vault/src/state/mods/mod_model.dart'
    show AudioAssetVisibility;
import 'package:tts_mod_vault/src/state/settings/settings_state.dart'
    show SettingsState;
import 'package:tts_mod_vault/src/utils/item_id.dart' show getStableHash;

class Storage {
  bool _initialized = false;
  late Box<dynamic> _urlsBox;
  late Box<String> _metadataBox;
  late Box<String> _appDataBox;

  static const String _folderName = 'TTS Mod Vault';

  // Boxes
  static const String urlsBox = 'ModUrls';
  static const String metadataBox = 'ModMetadata';
  static const String appDataBox = 'AppData';

  // Keys
  static const String audioPreferenceSuffix = '_AudioPreference';
  static const String oldAudioPreferenceSuffix = '_ShowAudioAssets';
  static const String _urlsField = 'urls';
  static const String _fileStampField = 'fileStamp';
  static const String modsDirKey = 'ModsDir';
  static const String savesDirKey = 'SavesDir';
  static const String backupsDirKey = 'BackupsDir';
  static const String settingsKey = 'TTSModVaultSettings';
  static const String oldSettingsKey = 'TTSModVaultSettings_Unreadable';
  static const String appThemeIdKey = 'AppThemeId';
  static const String logPanelHeightKey = 'LogPanelHeight';
  static const String detailPanelExpandedKey = 'DetailPanelExpanded';
  static const String modListStyleKey = 'ModListStyle';
  static const String modListDensityKey = 'ModListDensity';

  /// Stores the data in the documents folder of the user.
  Future<void> initializeFolder() => Hive.initFlutter(_folderName);

  Future<void> initializeStorage() async {
    debugPrint("initializeStorage");

    if (!_initialized) {
      _urlsBox = await Hive.openBox<dynamic>(urlsBox);
      _metadataBox = await Hive.openBox<String>(metadataBox);
      _appDataBox = await Hive.openBox<String>(appDataBox);

      _initialized = true;
    }
  }

  /// The folder that contains the data of this app, or null if there is none.
  String? get folder {
    final path = _appDataBox.path;
    return path == null ? null : p.dirname(path);
  }

  // SETTINGS
  Future<void> saveSettings(SettingsState state) async {
    final settingsJson = json.encode(state.toJson());

    await _appDataBox.put(settingsKey, settingsJson);
  }

  Map<String, dynamic>? getSettings() {
    final jsonStr = _appDataBox.get(settingsKey);

    if (jsonStr == null) return null;

    return jsonDecode(jsonStr);
  }

  /// Keeps a copy of the stored settings, because not all of them can be read.
  Future<void> keepUnreadableSettings() async {
    final settings = _appDataBox.get(settingsKey);
    if (settings != null) await _appDataBox.put(oldSettingsKey, settings);
  }

  Future<void> deleteSettings() async {
    await _appDataBox.delete(settingsKey);
  }

  // MODS DIR
  Future<void> saveModsDir(String value) async {
    await _appDataBox.put(modsDirKey, value);
  }

  String? getModsDir() {
    return _appDataBox.get(modsDirKey);
  }

  Future<void> deleteModsDir() async {
    await _appDataBox.delete(modsDirKey);
  }

  // SAVES DIR
  Future<void> saveSavesDir(String value) async {
    await _appDataBox.put(savesDirKey, value);
  }

  String? getSavesDir() {
    return _appDataBox.get(savesDirKey);
  }

  Future<void> deleteSavesDir() async {
    await _appDataBox.delete(savesDirKey);
  }

  // BACKUPS DIR
  Future<void> saveBackupsDir(String value) async {
    await _appDataBox.put(backupsDirKey, value);
  }

  String? getBackupsDir() {
    return _appDataBox.get(backupsDirKey);
  }

  Future<void> deleteBackupsDir() async {
    await _appDataBox.delete(backupsDirKey);
  }

  // MOD DATA
  // Items are identified by their ID, because file names are not unique. See
  // getBackupEntryName.
  CachedUrls? getModUrls(String itemId) {
    final entry = _urlsBox.get(getStableHash(itemId));
    if (entry is! Map) return null;

    final urls = entry[_urlsField];
    final fileStamp = entry[_fileStampField];
    if (urls is! Map || fileStamp is! String) return null;
    return CachedUrls(Map<String, String>.from(urls), fileStamp);
  }

  Future<void> saveModUrls(Map<String, CachedUrls> urlsByItemId) =>
      _urlsBox.putAll(urlsByItemId.map((itemId, cached) => MapEntry(
            getStableHash(itemId),
            {_fileStampField: cached.fileStamp, _urlsField: cached.urls},
          )));

  // Per-mod audio asset preference
  AudioAssetVisibility getModAudioPreference(String itemId) =>
      switch (_metadataBox.get(_getAudioKey(itemId))) {
        'alwaysShow' => AudioAssetVisibility.alwaysShow,
        'alwaysHide' => AudioAssetVisibility.alwaysHide,
        _ => AudioAssetVisibility.useGlobalSetting,
      };

  Future<void> setModAudioPreference(
    String itemId,
    AudioAssetVisibility visibility,
  ) =>
      visibility == AudioAssetVisibility.useGlobalSetting
          ? _metadataBox.delete(_getAudioKey(itemId))
          : _metadataBox.put(_getAudioKey(itemId), visibility.name);

  String _getAudioKey(String itemId) =>
      '${getStableHash(itemId)}$audioPreferenceSuffix';

  /// Older versions stored the preference by file name. It applied to all items
  /// with that name, so each of them gets it.
  Future<void> migrateAudioPreferences(
      Map<String, String> fileNamesByItemId) async {
    final oldKeys = <String>{};
    for (final MapEntry(key: itemId, value: fileName)
        in fileNamesByItemId.entries) {
      final oldKey = '$fileName$oldAudioPreferenceSuffix';
      final value = _metadataBox.get(oldKey);
      if (value == null) continue;

      oldKeys.add(oldKey);
      await _metadataBox.put(_getAudioKey(itemId), value);
    }
    await _metadataBox.deleteAll(oldKeys);
  }

  Future<void> deleteMod(String itemId) async {
    await Future.wait([
      _metadataBox.delete(_getAudioKey(itemId)),
      _urlsBox.delete(getStableHash(itemId)),
    ]);
  }

  /// Clears what can be read from the files again. Preferences stay.
  Future<void> clearAllModData() => pruneOrphanedModData({});

  /// Removes cached data of all items that are not in [validItemIds].
  /// Preferences stay, because an item can be missing only for now, for example
  /// when saved objects are hidden.
  Future<void> pruneOrphanedModData(Set<String> validItemIds) async {
    final validKeys = validItemIds.map(getStableHash).toSet();
    await _urlsBox.deleteAll(
        _urlsBox.keys.where((key) => !validKeys.contains(key)).toList());
    await _metadataBox.deleteAll(_metadataBox.keys
        .where((key) =>
            !'$key'.endsWith(audioPreferenceSuffix) &&
            !'$key'.endsWith(oldAudioPreferenceSuffix))
        .toList());
  }

  // UI PREFERENCES
  // Returns null if storage isn't initialized yet (safe to call before initializeStorage)
  String? getUiPref(String key) => _initialized ? _appDataBox.get(key) : null;
  Future<void> saveUiPref(String key, String value) => _appDataBox.put(key, value);
}
