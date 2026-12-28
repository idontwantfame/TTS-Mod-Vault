import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:tts_mod_vault/src/state/backup/import_backup.dart';
import 'package:tts_mod_vault/src/state/provider.dart';

import 'helpers/test_env.dart';

const url = 'https://i.example.com/p.png';

String json(String note, {int epoch = 1, List<String> urls = const []}) =>
    jsonEncode({
      'SaveName': 'Game',
      'EpochTime': epoch,
      'Note': note,
      ...withImages(urls),
    });

extension on TestEnv {
  String zip(Map<String, String> entries) =>
      writeZip(p.join(backups, 'b.ttsmod'), entries);

  Future<void> import(
    String path, {
    JsonConflictChoice? choice,
    String? targetJsonDir,
  }) =>
      container.read(bulkActionsProvider.notifier).importBackups(
            filePath: path,
            targetJsonDir: targetJsonDir,
            onJsonConflict: choice == null
                ? null
                : (conflict) async {
                    conflicts.add(conflict.jsonFileName);
                    return choice;
                  },
          );
}

final conflicts = <String>[];

void main() {
  setUp(conflicts.clear);

  test('restores the JSON file, its image and the assets', () async {
    final env = await TestEnv.create();
    final zip = env.zip({
      'Mods/Workshop/5.json': json('backup', urls: [url]),
      'Mods/Workshop/5.png': 'thumbnail',
      'Mods/Images/${ttsName(url)}.png': 'picture',
    });

    await env.import(zip);

    expect(env.readJson('Mods/Workshop/5.json')['Note'], 'backup');
    expect(env.list('Mods/Workshop'), ['5.json', '5.png']);
    expect(env.mod('5.json').existingAssetCount, 1);
    expect(env.logs.last, contains('[OK]'));
    expect(env.logs.last, contains('1 of 1'));
  });

  const items = {
    'mod': 'Mods/Workshop/77.json',
    'save': 'Saves/TS_Save_7.json',
    'saved object': 'Saves/Saved Objects/Deck.json',
  };
  for (final MapEntry(key: type, value: path) in items.entries) {
    for (final choice in [
      JsonConflictChoice.keepCurrent,
      JsonConflictChoice.useBackup,
    ]) {
      test('AUDIT-005 asks before a newer $type is replaced: ${choice.name}',
          () async {
        final env = await TestEnv.create(settings: {'showSavedObjects': true});
        env.file(path, json('newer', epoch: 2000));
        await env.load();
        final zip = env.zip({path: json('backup', epoch: 1000)});

        await env.import(zip, choice: choice);

        expect(conflicts, [p.basename(path)]);
        expect(env.readJson(path)['Note'],
            choice == JsonConflictChoice.useBackup ? 'backup' : 'newer');
      });
    }

    test('AUDIT-005 a newer $type stays when nobody can be asked', () async {
      final env = await TestEnv.create(settings: {'showSavedObjects': true});
      env.file(path, json('newer', epoch: 2000));
      await env.load();
      final zip = env.zip({path: json('backup', epoch: 1000)});

      await env.import(zip);

      expect(env.readJson(path)['Note'], 'newer');
      expect(env.logs.join('\n'), contains('[WARN]'));
    });
  }

  test('AUDIT-005 a replaced file is kept as a copy', () async {
    final env = await TestEnv.create();
    env.file('Mods/Workshop/5.json', json('local', epoch: 1));
    await env.load();
    final zip = env.zip({'Mods/Workshop/5.json': json('backup', epoch: 9)});

    await env.import(zip, choice: JsonConflictChoice.cancel);

    expect(conflicts, isEmpty);
    expect(env.readJson('Mods/Workshop/5.json')['Note'], 'backup');
    expect(File(env.path('Mods/Workshop/5.json.bak')).readAsStringSync(),
        contains('local'));
  });

  test('AUDIT-005 asks when the local file was edited after the backup',
      () async {
    final env = await TestEnv.create();
    final file = env.file('Mods/Workshop/5.json', json('local'))
      ..setLastModifiedSync(DateTime.now().add(const Duration(hours: 2)));
    await env.load();
    final zip = env.zip({'Mods/Workshop/5.json': json('backup')});

    await env.import(zip, choice: JsonConflictChoice.keepCurrent);

    expect(conflicts, ['5.json']);
    expect(file.readAsStringSync(), contains('local'));
  });

  test('AUDIT-005 does not ask when both files are the same', () async {
    final env = await TestEnv.create();
    env.file('Mods/Workshop/5.json', json('same'))
        .setLastModifiedSync(DateTime.now().add(const Duration(hours: 2)));
    await env.load();
    final zip = env.zip({'Mods/Workshop/5.json': json('same')});

    await env.import(zip, choice: JsonConflictChoice.keepCurrent);

    expect(conflicts, isEmpty);
  });

  test('a cancelled import changes nothing', () async {
    final env = await TestEnv.create();
    env.file('Mods/Workshop/5.json', json('newer', epoch: 2000));
    await env.load();
    final zip = env.zip({
      'Mods/Workshop/5.json': json('backup', epoch: 1000),
      'Mods/Images/${ttsName(url)}.png': 'picture',
    });

    await env.import(zip, choice: JsonConflictChoice.cancel);

    expect(env.readJson('Mods/Workshop/5.json')['Note'], 'newer');
    expect(env.list('Mods/Images'), isEmpty);
  });

  test('a mod that was moved is restored to where it is now', () async {
    final env = await TestEnv.create();
    env.file('Mods/Workshop/Moved/5.json', json('local', epoch: 1));
    await env.load();
    final zip = env.zip({
      'Mods/Workshop/5.json': json('backup', epoch: 9),
      'Mods/Workshop/Thumbnails/5.png': 'thumbnail',
    });

    await env.import(zip);

    expect(env.readJson('Mods/Workshop/Moved/5.json')['Note'], 'backup');
    expect(env.list('Mods/Workshop'), isEmpty);
    expect(env.list('Mods/Workshop/Moved/Thumbnails'), ['5.png']);
  });

  test('AUDIT-005 restores saves to a saves folder with another name',
      () async {
    final env = await TestEnv.create(savesFolder: 'My Saves');
    final zip = env.zip({'Saves/TS_Save_1.json': json('backup')});

    await env.import(zip);

    expect(env.readJson('My Saves/TS_Save_1.json')['Note'], 'backup');
    expect(env.mod('TS_Save_1.json').saveName, 'Game');
  });

  for (final folder in ['../', 'Mods/Images/../../../', r'Mods\Images\..\..\..\', '/tmp/']) {
    test('AUDIT-010 rejects a backup with an entry in $folder', () async {
      final env = await TestEnv.create();
      final outside = File('${env.root.path}-outside.png');
      addTearDown(() {
        if (outside.existsSync()) outside.deleteSync();
      });
      final zip = env.zip({
        'Mods/Workshop/5.json': json('backup'),
        '$folder${p.basename(outside.path)}': 'x',
      });

      await env.import(zip);

      expect(env.list('Mods/Workshop'), isEmpty);
      expect(outside.existsSync(), isFalse);
      expect(env.logs.join('\n'), contains('[ERR]'));
    });
  }

  test('AUDIT-010 and 033 only known folders and file types are imported',
      () async {
    final env = await TestEnv.create();
    final zip = env.zip({
      'Mods/Workshop/5.json': json('backup'),
      'Mods/Workshop/run.sh': 'x',
      'Mods/Images/tool.exe': 'x',
      'Mods/Images/picture.png': 'x',
      'Mods/Other/picture.png': 'x',
      'notes.txt': 'x',
    });

    await env.import(zip);

    expect(env.list('Mods/Workshop'), ['5.json']);
    expect(env.list('Mods/Images'), ['picture.png']);
    expect(Directory(env.path('Mods/Other')).existsSync(), isFalse);
    expect(env.logs.join('\n'), contains('tool.exe'));
  });

  test('AUDIT-023 an asset that cannot be written is reported', () async {
    final env = await TestEnv.create();
    Directory(env.path('Mods/Images/${ttsName(url)}.png')).createSync();
    final zip = env.zip({
      'Mods/Workshop/5.json': json('backup', urls: [url]),
      'Mods/Images/${ttsName(url)}.png': 'picture',
    });

    await env.import(zip);

    expect(env.mod('5.json').existingAssetCount, 0);
    expect(env.logs.join('\n'), contains('[ERR]'));
    expect(env.logs.last, contains('[WARN]'));
  });

  test('AUDIT-023 a damaged backup is reported', () async {
    final env = await TestEnv.create();
    final file = env.file('bad.ttsmod', 'not a zip');

    await env.import(file.path);

    expect(env.logs.join('\n'), contains('[ERR]'));
    expect(env.logs.last, isNot(contains('[OK]')));
    expect(env.container.read(actionInProgressProvider), isFalse);
  });

  for (final host in [newHost, oldHost]) {
    test('AUDIT-024 imported assets of $host count at once', () async {
      final env = await TestEnv.create();
      final steamUrl = '${host}ugc/1/ABCDEF/';
      final zip = env.zip({
        'Mods/Workshop/5.json': json('backup', urls: [steamUrl]),
        'Mods/Images/${ttsName(steamUrl)}.png': 'picture',
      });

      await env.import(zip);

      expect(env.mod('5.json').existingAssetCount, 1);
    });
  }
}
