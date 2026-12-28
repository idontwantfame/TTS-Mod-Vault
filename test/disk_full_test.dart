import 'dart:io';
import 'dart:isolate';

import 'package:flutter_test/flutter_test.dart';
import 'package:tts_mod_vault/src/state/backup/import_isolate.dart';
import 'package:tts_mod_vault/src/state/bulk_actions/bulk_actions_state.dart';
import 'package:tts_mod_vault/src/utils/safe_file_writer.dart';

import 'helpers/backup_helpers.dart';
import 'helpers/test_env.dart';

// All tests that fill the small disk are in this file, so they never run at the
// same time.
void main() {
  test('AUDIT-004 keeps the old backup when a new one fails', () async {
    final env = await TestEnv.create();
    env.modJson('Mods/Workshop/1.json', withImages([urlA]), epoch: 5);
    final image = env.image(urlA, 'small');
    await env.load();
    final folder = createFolderOnSmallDisk();
    await env.backUp('1.json', folder);
    image.writeAsBytesSync(randomBytes(6 * 1024 * 1024));

    await env.backUp('1.json', folder);

    final file = Directory(folder).listSync().single;
    expect(readZip(file.path)['Mods/Images/${ttsName(urlA)}.png'], 'small');
  }, skip: noSmallDisk);

  test('AUDIT-002 deletes no assets when the disk is full', () async {
    final env = await TestEnv.create();
    final urls = [for (var i = 0; i < 6; i++) 'https://i.example.com/p$i.png'];
    env.modJson('Mods/Workshop/1.json', withImages(urls), epoch: 5);
    for (final url in urls) {
      env.image(url).writeAsBytesSync(randomBytes(1024 * 1024));
    }
    await env.load();
    final folder = createFolderOnSmallDisk();

    await env.backUpAll(
        deletion: PostBackupDeletionEnum.deleteAllAssets, folder: folder);

    expect(env.list('Mods/Images'), hasLength(6));
    expect(Directory(folder).listSync(), isEmpty);
    expect(env.logs.join('\n'), contains('[ERR] Backup failed'));
  }, skip: noSmallDisk);

  test('AUDIT-011 a full disk leaves the JSON file unchanged', () async {
    final file = File('${createFolderOnSmallDisk()}/save.json')
      ..writeAsBytesSync(List.filled(1700 * 1024, 'a'.codeUnitAt(0)));
    final before = file.readAsBytesSync();

    await expectLater(editTextFile(file, (text) => '$text$text'),
        throwsA(isA<FileSystemException>()));

    expect(file.readAsBytesSync(), before);
    expect(file.parent.listSync(), hasLength(1));
  }, skip: noSmallDisk);

  test('AUDIT-023 a full disk during an import leaves the old asset', () async {
    final env = await TestEnv.create();
    final image = File('${createFolderOnSmallDisk()}/a.png')
      ..writeAsStringSync('old');
    final zip = writeZip(env.path('b.ttsmod'), {
      'Mods/Images/a.png': 'x' * (6 * 1024 * 1024),
      'Mods/Images/b.png': 'small',
    });
    final progress = ReceivePort();

    final errors = await extractBackup(
      zip,
      {
        'Mods/Images/a.png': image.path,
        'Mods/Images/b.png': '${image.parent.path}/b.png',
      },
      progress.sendPort,
    );
    progress.close();

    expect(errors.keys, ['Mods/Images/a.png']);
    expect(image.readAsStringSync(), 'old');
    expect(image.parent.listSync(), hasLength(2));
  }, skip: noSmallDisk);
}
