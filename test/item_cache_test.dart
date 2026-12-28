import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce_flutter/hive_flutter.dart' show Hive;
import 'package:tts_mod_vault/src/state/backup/backup_status_enum.dart';
import 'package:tts_mod_vault/src/state/mods/mod_model.dart';
import 'package:tts_mod_vault/src/state/provider.dart';

import 'helpers/backup_helpers.dart';
import 'helpers/test_env.dart';

List<String> urlsOf(Mod mod) =>
    mod.getAllAssets().map((asset) => asset.url).toList();

void main() {
  test('AUDIT-008 items with the same file name keep their own URLs', () async {
    final env = await TestEnv.create(settings: {'showSavedObjects': true});
    env.modJson('Mods/Workshop/A/1.json', withImages([urlA]));
    env.modJson('Mods/Workshop/B/1.json', withImages([urlB]));
    env.modJson('Saves/1.json', withImages([]));

    for (var refresh = 0; refresh < 3; refresh++) {
      await env.load();

      expect(urlsOf(env.mod('A/1.json')), [urlA]);
      expect(urlsOf(env.mod('B/1.json')), [urlB]);
      expect(urlsOf(env.mod('Saves/1.json')), isEmpty);
    }
  });

  test('AUDIT-008 an item with the same file name is refreshed too', () async {
    final env = await TestEnv.create();
    env.modJson('Mods/Workshop/A/1.json', withImages([urlA]));
    env.modJson('Mods/Workshop/B/1.json', withImages([urlA, urlB]));
    env.image(urlA);
    await env.load();
    final mods = env.container.read(modsProvider.notifier);
    final image = env.image(urlB);
    await env.container
        .read(existingAssetListsProvider.notifier)
        .loadExistingAssetsLists();
    image.deleteSync();

    await mods.refreshModsWithSharedAssets({ttsName(urlB).toLowerCase()});

    expect(env.mod('A/1.json').assetCount, 1);
    expect(env.mod('B/1.json').existingAssetCount, 2);
  });

  test('AUDIT-009 a file that changed without a new date is read again',
      () async {
    final env = await TestEnv.create();
    env.modJson('Mods/Workshop/1.json', withImages([urlA]), epoch: 5);
    await env.load();
    env.modJson('Mods/Workshop/1.json', withImages([urlA, urlB]), epoch: 5);

    await env.load();

    expect(urlsOf(env.mod('1.json')), unorderedEquals([urlA, urlB]));
  });

  test('AUDIT-009 a file with another size and the same time is read again',
      () async {
    final env = await TestEnv.create();
    final file =
        env.modJson('Mods/Workshop/1.json', withImages([urlA]), epoch: 5);
    final lastModified = file.lastModifiedSync();
    await env.load();
    env
        .modJson('Mods/Workshop/1.json', withImages([urlA, urlB]), epoch: 5)
        .setLastModifiedSync(lastModified);

    await env.load();

    expect(urlsOf(env.mod('1.json')), hasLength(2));
  });

  test('AUDIT-015 URLs that an older version stored are not used', () async {
    final env = await TestEnv.create();
    env.modJson('Mods/Workshop/1.json', withImages([urlA, urlB]), epoch: 5);
    await Hive.box<dynamic>('ModUrls').put('1', {urlA: 'ImageURL'});
    await Hive.box<String>('ModMetadata').putAll({
      '1': '1',
      '1DateTimeStamp': '5',
    });

    await env.load();

    expect(urlsOf(env.mod('1.json')), hasLength(2));
    expect(Hive.box<dynamic>('ModUrls').keys, hasLength(1));
  });

  group('backup status', () {
    late TestEnv env;

    setUp(() async {
      env = await TestEnv.create();
      env.modJson('Mods/Workshop/1.json', withImages([urlA]), epoch: 5);
      env.image(urlA);
      await env.load();
      await env.backUp('1.json');
      await env.load();
    });

    ExistingBackupStatusEnum status() => env.mod('1.json').backupStatus;

    test('is up to date after a backup', () {
      expect(status(), ExistingBackupStatusEnum.upToDate);
    });

    test('AUDIT-009 is out of date after a change without a new date',
        () async {
      env
          .modJson('Mods/Workshop/1.json', withImages([urlA, urlA]), epoch: 5)
          .setLastModifiedSync(DateTime.now().add(const Duration(seconds: 5)));

      await env.load();

      expect(status(), ExistingBackupStatusEnum.outOfDate);
    });

    test('is up to date after the backup was imported', () async {
      env.modJson('Mods/Workshop/1.json', {}, epoch: 1);
      await env.load();

      await env.container
          .read(bulkActionsProvider.notifier)
          .importBackups(filePath: env.mod('1.json').backup!.filepath);

      expect(status(), ExistingBackupStatusEnum.upToDate);
      await env.load();
      expect(status(), ExistingBackupStatusEnum.upToDate);
    });
  });
}
