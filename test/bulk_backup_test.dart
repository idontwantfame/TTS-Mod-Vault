import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:tts_mod_vault/src/state/backup/backup_status_enum.dart';
import 'package:tts_mod_vault/src/state/bulk_actions/bulk_actions_state.dart';
import 'package:tts_mod_vault/src/state/mods/mod_model.dart';
import 'package:tts_mod_vault/src/state/provider.dart';

import 'helpers/backup_helpers.dart';
import 'helpers/test_env.dart';

void main() {
  test('deleting after a backup removes the backed-up assets', () async {
    final env = await TestEnv.create();
    env.modJson('Mods/Workshop/1.json', withImages([urlA]), epoch: 5);
    env.image(urlA);
    await env.load();

    await env.backUpAll(deletion: PostBackupDeletionEnum.deleteNonSharedAssets);

    expect(env.list('Mods/Images'), isEmpty);
    expect(env.backup('Name (1).ttsmod'),
        contains('Mods/Images/${ttsName(urlA)}.png'));
  });

  test('AUDIT-002 deletes no assets when the folder is missing', () async {
    final env = await TestEnv.create();
    env.modJson('Mods/Workshop/1.json', withImages([urlA]), epoch: 5);
    env.image(urlA);
    await env.load();

    await env.backUpAll(
        deletion: PostBackupDeletionEnum.deleteAllAssets,
        folder: env.path('missing/folder'));

    expect(env.list('Mods/Images'), hasLength(1));
  });

  test('AUDIT-004 keeps a backup that has assets the new one would lack',
      () async {
    final env = await TestEnv.create();
    env.modJson('Mods/Workshop/1.json', withImages([urlA]), epoch: 5);
    env.image(urlA);
    await env.load();
    await env.backUpAll(deletion: PostBackupDeletionEnum.deleteAllAssets);

    await env.backUpAll();

    expect(env.backup('Name (1).ttsmod'),
        contains('Mods/Images/${ttsName(urlA)}.png'));
    expect(env.list('Backups'), hasLength(1));
  });

  test('AUDIT-004 replaces a fuller backup when the user agrees', () async {
    final env = await TestEnv.create();
    env.modJson('Mods/Workshop/1.json', withImages([urlA]), epoch: 5);
    env.image(urlA);
    await env.load();
    await env.backUpAll(deletion: PostBackupDeletionEnum.deleteAllAssets);

    await env.container.read(backupProvider.notifier).createBackup(
        env.mod('1.json'), env.backups, true);

    expect(env.backup('Name (1).ttsmod').keys, ['Mods/Workshop/1.json']);
  });

  test('AUDIT-004 replaces a backup whose extra assets are no longer used',
      () async {
    final env = await TestEnv.create();
    env.modJson('Mods/Workshop/1.json', withImages([urlA, urlB]), epoch: 5);
    env.image(urlA);
    env.image(urlB);
    await env.load();
    await env.backUp('1.json');
    env.modJson('Mods/Workshop/1.json', withImages([urlB]), epoch: 9);
    await env.load();

    await env.backUpAll();

    expect(env.backup('Name (1).ttsmod').keys,
        isNot(contains('Mods/Images/${ttsName(urlA)}.png')));
  });

  test('AUDIT-007 backs up shared assets for every mod before deleting them',
      () async {
    final env = await TestEnv.create();
    for (final id in ['1', '2']) {
      env.modJson('Mods/Workshop/$id.json', withImages([urlA]),
          name: 'Mod', epoch: 5);
    }
    env.image(urlA);
    await env.load();

    await env.backUpAll(deletion: PostBackupDeletionEnum.deleteAllAssets);

    for (final id in ['1', '2']) {
      expect(env.backup('Mod ($id).ttsmod'),
          contains('Mods/Images/${ttsName(urlA)}.png'),
          reason: 'mod $id');
    }
    expect(env.list('Mods/Images'), isEmpty);
  });

  test('AUDIT-020 changing the tab does not skip backups', () async {
    final env = await TestEnv.create();
    for (final id in ['1', '2']) {
      env.modJson('Mods/Workshop/$id.json', withImages([]), epoch: 5);
    }
    await env.load();

    final running = env.container
        .read(bulkActionsProvider.notifier)
        .downloadAndBackupAllMods(env.allMods, BulkBackupBehaviorEnum.replace,
            env.backups, PostBackupDeletionEnum.none, false);
    env.container.read(selectedModTypeProvider.notifier).state =
        ModTypeEnum.save;
    await running;

    expect(env.list('Backups'), hasLength(2));
  });

  test('AUDIT-020 does not report success after a cancel', () async {
    final env = await TestEnv.create();
    for (final id in ['1', '2', '3']) {
      env.modJson('Mods/Workshop/$id.json', withImages([]), epoch: 5);
    }
    await env.load();
    final notifier = env.container.read(bulkActionsProvider.notifier);

    final running = notifier.downloadAndBackupAllMods(
        env.allMods,
        BulkBackupBehaviorEnum.replace,
        env.backups,
        PostBackupDeletionEnum.none,
        false);
    await notifier.cancelBulkAction();
    await running;

    expect(env.logs.last, contains('[WARN]'));
    expect(env.logs.last, contains('cancelled'));
  });

  test('AUDIT-031 replaces a backup that lacks assets', () async {
    final env = await TestEnv.create();
    env.modJson('Mods/Workshop/1.json', withImages([urlA]), epoch: 5);
    await env.load();
    await env.backUp('1.json');
    env.image(urlA);
    await env.load();
    expect(env.mod('1.json').backupStatus,
        ExistingBackupStatusEnum.assetCountMismatch);

    await env.backUpAll(behavior: BulkBackupBehaviorEnum.replaceIfOutOfDate);

    expect(env.backup('Name (1).ttsmod'),
        contains('Mods/Images/${ttsName(urlA)}.png'));
  });

  test('a mod that is up to date is skipped', () async {
    final env = await TestEnv.create();
    env.modJson('Mods/Workshop/1.json', withImages([]), epoch: 5);
    await env.load();
    await env.backUpAll();
    final file = File(p.join(env.backups, 'Name (1).ttsmod'));
    final before = file.lastModifiedSync();

    await env.backUpAll(behavior: BulkBackupBehaviorEnum.replaceIfOutOfDate);

    expect(file.lastModifiedSync(), before);
    expect(env.logs.last, contains('0 backed up'));
  });

  test('one mod that cannot be backed up does not stop the others', () async {
    final env = await TestEnv.create();
    for (final id in ['1', '2']) {
      env.modJson('Mods/Workshop/$id.json', withImages([]), epoch: 5);
    }
    await env.load();
    final mods = env.allMods;
    File(env.mod('1.json').jsonFilePath).deleteSync();

    await env.container.read(bulkActionsProvider.notifier).backupAllMods(
        mods,
        BulkBackupBehaviorEnum.replace,
        env.backups,
        PostBackupDeletionEnum.none,
        false);

    expect(env.list('Backups'), ['Name (2).ttsmod']);
    expect(env.logs.last, contains('1 failed'));
    expect(env.container.read(actionInProgressProvider), isFalse);
  });
}
