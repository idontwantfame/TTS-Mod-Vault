import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:tts_mod_vault/src/state/backup/backup_status_enum.dart';
import 'package:tts_mod_vault/src/state/bulk_actions/bulk_actions_state.dart';
import 'package:tts_mod_vault/src/state/provider.dart';

import 'helpers/backup_helpers.dart';
import 'helpers/test_env.dart';

const objectA = 'Saves/Saved Objects/A/Deck.json';
const objectB = 'Saves/Saved Objects/B/Deck.json';

/// The notes of the items in all backups, by the path of the item.
Map<String, String> backedUpNotes(TestEnv env) => {
      for (final file in Directory(env.backups).listSync(recursive: true))
        if (file is File)
          for (final MapEntry(key: name, value: text)
              in readZip(file.path).entries)
            if (name.endsWith('.json'))
              name: (jsonDecode(text) as Map)['Note'] as String,
    };

Future<TestEnv> createEnvWithTwins() async {
  final env = await TestEnv.create(settings: {'showSavedObjects': true});
  env.modJson(objectA, {'Note': 'a'}, name: 'Deck', epoch: 5);
  env.modJson(objectB, {'Note': 'b'}, name: 'Deck', epoch: 5);
  await env.load();
  return env;
}

void main() {
  test('AUDIT-006 items with the same title get their own backups', () async {
    final env = await createEnvWithTwins();

    await env.backUp('A/Deck.json');
    await env.backUp('B/Deck.json');
    await env.load();

    expect(backedUpNotes(env), {objectA: 'a', objectB: 'b'});
    for (final (item, note) in [('A/Deck.json', 'a'), ('B/Deck.json', 'b')]) {
      final mod = env.mod(item);
      expect(mod.backupStatus, ExistingBackupStatusEnum.upToDate);
      expect(readZip(mod.backup!.filepath).values.single, contains('"$note"'));
    }
  });

  test('AUDIT-006 bulk backup keeps the backups of both items', () async {
    final env = await createEnvWithTwins();
    env.modJson('Mods/Workshop/A/mine.json', {'Note': '1'}, name: 'Same');
    env.modJson('Mods/Workshop/B/other.json', {'Note': '2'}, name: 'Same');
    await env.load();

    for (final behavior in BulkBackupBehaviorEnum.values) {
      await env.backUpAll(behavior: behavior);
      await env.load();
    }

    expect(backedUpNotes(env).values, unorderedEquals(['a', 'b', '1', '2']));
    expect(env.allMods.map((mod) => mod.backupStatus),
        everyElement(ExistingBackupStatusEnum.upToDate));
  });

  test('AUDIT-006 a backup only counts for its own item', () async {
    final env = await createEnvWithTwins();

    await env.backUp('A/Deck.json');
    await env.load();

    expect(env.mod('A/Deck.json').backup, isNotNull);
    expect(env.mod('B/Deck.json').backup, isNull);
  });

  test('AUDIT-006 the backup of a deleted item is not replaced', () async {
    final env = await TestEnv.create();
    final deleted =
        env.modJson('Mods/Workshop/mine.json', {'Note': 'a'}, name: 'Same');
    await env.load();
    await env.backUp('mine.json');
    deleted.deleteSync();
    env.modJson('Mods/Workshop/other.json', {'Note': 'b'}, name: 'Same');
    await env.load();

    await env.backUp('other.json');

    expect(backedUpNotes(env).values, unorderedEquals(['a', 'b']));
  });

  test('a backup is still found after the item was moved', () async {
    final env = await TestEnv.create();
    env.modJson('Mods/Workshop/1.json', {'Note': 'a'}, epoch: 5);
    await env.load();
    await env.backUp('1.json');
    Directory(env.path('Mods/Workshop/New')).createSync();
    File(env.path('Mods/Workshop/1.json'))
        .renameSync(env.path('Mods/Workshop/New/1.json'));
    await env.load();

    expect(env.mod('New/1.json').backupStatus,
        ExistingBackupStatusEnum.upToDate);

    await env.backUp('New/1.json');

    expect(env.list('Backups'), hasLength(1));
  });

  test('AUDIT-006 backups with the same name in two folders are both listed',
      () async {
    final env = await TestEnv.create();
    env.modJson('Mods/Workshop/1.json', {'Note': 'a'}, epoch: 5);
    await env.load();
    final folders = [p.join(env.backups, 'A'), p.join(env.backups, 'B')];

    for (final folder in folders) {
      Directory(folder).createSync();
      await env.backUp('1.json', folder);
    }

    expect(
      env.container
          .read(existingBackupsProvider)
          .backups
          .map((backup) => p.dirname(backup.filepath)),
      unorderedEquals(folders),
    );
  });

  test('AUDIT-006 deleting a backup updates its item and falls back', () async {
    final env = await TestEnv.create();
    env.modJson('Mods/Workshop/1.json', {'Note': 'a'}, epoch: 5);
    await env.load();
    final older = Directory(p.join(env.backups, 'A'))..createSync();
    await env.backUp('1.json', older.path);
    final olderBackup = older.listSync().single as File
      ..setLastModifiedSync(DateTime.now().subtract(const Duration(days: 1)));
    await env.backUp('1.json');
    await env.load();
    final backups = env.container.read(existingBackupsProvider.notifier);

    await backups.deleteBackup(env.mod('1.json').backup!);
    expect(env.mod('1.json').backup!.filepath, olderBackup.path);

    await backups.deleteBackup(env.mod('1.json').backup!);
    expect(env.mod('1.json').backup, isNull);
  });
}
