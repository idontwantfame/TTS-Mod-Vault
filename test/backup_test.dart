import 'package:flutter_test/flutter_test.dart';
import 'package:tts_mod_vault/src/state/backup/backup_status_enum.dart';
import 'package:tts_mod_vault/src/state/bulk_actions/bulk_actions_state.dart';
import 'package:tts_mod_vault/src/state/provider.dart';

import 'helpers/backup_helpers.dart';
import 'helpers/test_env.dart';

void main() {
  test('a backup contains the JSON file and the assets', () async {
    final env = await TestEnv.create();
    env.modJson('Mods/Workshop/1.json', withImages([urlA]),
        name: 'Chess', epoch: 5);
    env.image(urlA, 'picture');
    await env.load();

    await env.backUp('1.json');

    expect(env.list('Backups'), ['Chess (1).ttsmod']);
    final entries = env.backup('Chess (1).ttsmod');
    expect(entries.keys, contains('Mods/Workshop/1.json'));
    expect(entries['Mods/Images/${ttsName(urlA)}.png'], 'picture');
    await env.container.read(modsProvider.notifier).updateModBackup(
        env.mod('1.json'));
    expect(env.mod('1.json').backupStatus, ExistingBackupStatusEnum.upToDate);
  });

  test('AUDIT-002 keeps an asset that is not in the archive', () async {
    final env = await TestEnv.create();
    env.modJson('Mods/Workshop/1.json', withImages([urlA, urlB]), epoch: 5);
    env.image(urlA);
    final vanished = env.image(urlB);
    await env.load();
    vanished.deleteSync();

    final result = await env.container
        .read(backupProvider.notifier)
        .createBackup(env.mod('1.json'), env.backups);
    vanished.writeAsStringSync('came back');
    await env.container.read(deleteAssetsProvider.notifier).deleteModAssets(
        env.mod('1.json'), PostBackupDeletionEnum.deleteAllAssets,
        backedUpPaths: result.backedUpPaths);

    expect(env.list('Mods/Images'), ['${ttsName(urlB)}.png']);
    expect(env.logs.join('\n'), contains('[WARN]'));
  });

  test('AUDIT-016 backs up exactly the file that belongs to the mod', () async {
    final env = await TestEnv.create();
    const url = '${newHost}ugc/1/card1';
    env.modJson('Mods/Workshop/1.json', withImages([url]), epoch: 5);
    // Wrong files come first in any order that a folder may be listed in
    for (var i = 0; i < 40; i++) {
      if (i == 20) env.image(url, 'right');
      env.image('${oldHost}ugc/1/card1$i', 'wrong');
    }
    await env.load();

    await env.backUp('1.json');

    final entries = env.backup('Name (1).ttsmod')
      ..remove('Mods/Workshop/1.json');
    expect(entries, {'Mods/Images/${ttsName(url)}.png': 'right'});
  });

  test('non-English names are stored correctly', () async {
    final env = await TestEnv.create(settings: {'showSavedObjects': true});
    env.modJson('Saves/Saved Objects/Żółw 龟.json', withImages([urlA]));
    env.image(urlA);
    await env.load();

    await env.backUp('Żółw 龟.json');

    expect(env.backup('Żółw 龟 (saved object).ttsmod'),
        contains('Saves/Saved Objects/Żółw 龟.json'));
  });
}
