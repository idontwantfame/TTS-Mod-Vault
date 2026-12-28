import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce_flutter/hive_flutter.dart' show Hive;
import 'package:tts_mod_vault/src/state/mods/mod_model.dart';
import 'package:tts_mod_vault/src/state/provider.dart';
import 'package:tts_mod_vault/src/state/settings/settings_state.dart';
import 'package:tts_mod_vault/src/utils/item_id.dart';

import 'helpers/test_env.dart';

const audio = {
  'MusicPlayer': {'CurrentAudioURL': 'https://a.example.com/song.mp3'},
};

extension on TestEnv {
  AudioAssetVisibility visibility(String item) => mod(item).audioVisibility;

  Future<void> setVisibility(String item, AudioAssetVisibility value) =>
      container.read(modsProvider.notifier).saveAudioPreference(mod(item), value);
}

Future<TestEnv> createEnv({bool showSavedObjects = true}) async {
  final env =
      await TestEnv.create(settings: {'showSavedObjects': showSavedObjects});
  env.modJson('Mods/Workshop/A/1.json', audio);
  env.modJson('Mods/Workshop/B/1.json', audio);
  env.modJson('Saves/Saved Objects/2.json', audio);
  await env.load();
  return env;
}

void main() {
  test('AUDIT-008 a preference applies only to its own item', () async {
    final env = await createEnv();

    await env.setVisibility('A/1.json', AudioAssetVisibility.alwaysShow);
    await env.load();

    expect(env.visibility('A/1.json'), AudioAssetVisibility.alwaysShow);
    expect(env.mod('A/1.json').assetCount, 1);
    expect(env.visibility('B/1.json'), AudioAssetVisibility.useGlobalSetting);
  });

  test('AUDIT-046 a preference survives clearing the cache', () async {
    final env = await createEnv();
    await env.setVisibility('A/1.json', AudioAssetVisibility.alwaysHide);

    await env.container
        .read(modsProvider.notifier)
        .loadModsData(clearCache: true);

    expect(env.visibility('A/1.json'), AudioAssetVisibility.alwaysHide);
  });

  test('AUDIT-046 a preference survives while saved objects are hidden',
      () async {
    final env = await createEnv();
    await env.setVisibility('2.json', AudioAssetVisibility.alwaysHide);
    final settings = env.container.read(settingsProvider.notifier);
    final current = env.container.read(settingsProvider);

    await settings.saveSettings(SettingsState.fromJson(
        {...current.toJson(), 'showSavedObjects': false}));
    await env.load();
    await settings.saveSettings(current);
    await env.load();

    expect(env.visibility('2.json'), AudioAssetVisibility.alwaysHide);
  });

  test('preferences of older versions are taken over once', () async {
    final env = await createEnv();
    await Hive.box<String>('ModMetadata')
        .put('1_ShowAudioAssets', 'alwaysShow');

    await env.load();

    expect(env.visibility('A/1.json'), AudioAssetVisibility.alwaysShow);
    expect(env.visibility('B/1.json'), AudioAssetVisibility.alwaysShow);

    await env.setVisibility('A/1.json', AudioAssetVisibility.useGlobalSetting);
    await env.load();

    expect(env.visibility('A/1.json'), AudioAssetVisibility.useGlobalSetting);
    expect(env.visibility('B/1.json'), AudioAssetVisibility.alwaysShow);
  });

  test('the hash for database keys never changes', () {
    // Reference values for 64-bit FNV-1a
    expect(getStableHash(''), 'cbf29ce484222325');
    expect(getStableHash('a'), 'af63dc4c8601ec8c');
    expect(getStableHash('foobar'), '85944171f73967e8');
  });

  test('an item keeps its ID and path when the folders are moved', () {
    for (final (path, id) in [
      ('/tts/Mods/Workshop/A/1.json', 'Mods/Workshop/A/1.json'),
      ('/tts/My Saves/1.json', 'Saves/1.json'),
    ]) {
      expect(
          getBackupEntryName(path,
              modsPath: '/tts/Mods', savesPath: '/tts/My Saves'),
          id);
      expect(
          getPathOfBackupEntry(id,
              modsPath: '/tts/Mods', savesPath: '/tts/My Saves'),
          path);
    }
  });
}
