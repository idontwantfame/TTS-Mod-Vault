import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:tts_mod_vault/src/state/cleanup/cleanup_state.dart';
import 'package:tts_mod_vault/src/state/provider.dart';

import 'helpers/test_env.dart';

const kept = 'https://i.example.com/keep.png';
const other = 'https://i.example.com/other.png';

Future<List<String>> flagged(TestEnv env) async {
  await env.container.read(cleanupProvider.notifier).startCleanup((_) {});
  return env.container
      .read(cleanupProvider)
      .filesToDelete
      .map(p.basename)
      .toList()
    ..sort();
}

void main() {
  test('offers only unreferenced files for deletion', () async {
    final env = await TestEnv.create();
    env.modJson('Mods/Workshop/1.json', withImages([kept]), epoch: 5);
    env.image(kept);
    env.file('Mods/Images/httpsorphan.png');
    await env.load();

    expect(await flagged(env), ['httpsorphan.png']);
  });

  test('AUDIT-001 keeps a referenced file with the old Steam host name',
      () async {
    final env = await TestEnv.create();
    const url = '${oldHost}ugc/861734852198391028/D75480247FA058266F0D/';
    env.modJson('Mods/Workshop/1.json', withImages([url]), epoch: 5);
    env.image(url);
    await env.load();

    expect(await flagged(env), isEmpty);
  });

  test('AUDIT-001 still offers an old-name file that has a new-name duplicate',
      () async {
    final env = await TestEnv.create();
    const path = 'ugc/861734852198391028/D75480247FA058266F0D/';
    env.modJson('Mods/Workshop/1.json', withImages(['$oldHost$path']),
        epoch: 5);
    env.image('$oldHost$path');
    env.image('$newHost$path');
    await env.load();

    expect(await flagged(env), ['${ttsName('$oldHost$path')}.png']);
  });

  test('AUDIT-003 keeps assets of saved objects that are hidden in the app',
      () async {
    final env = await TestEnv.create();
    env.modJson('Mods/Workshop/1.json', withImages([kept]), epoch: 5);
    env.modJson('Saves/Saved Objects/Dice.json', withImages([other]));
    env.image(other);
    await env.load();

    expect(await flagged(env), isEmpty);
  });

  test('AUDIT-003 keeps assets of mods in ignored subfolders', () async {
    final env = await TestEnv.create(settings: {
      'ignoredSubfolders': ['Old']
    });
    env.modJson('Mods/Workshop/1.json', withImages([kept]), epoch: 5);
    env.modJson('Mods/Workshop/Old/2.json', withImages([other]), epoch: 5);
    env.image(other);
    await env.load();

    expect(await flagged(env), isEmpty);
  });

  test('AUDIT-003 keeps assets of a JSON file with invalid characters',
      () async {
    final env = await TestEnv.create();
    env.modJson('Mods/Workshop/1.json', withImages([kept]), epoch: 5);
    env.file('Mods/Workshop/2.json').writeAsBytesSync([
      ...'{"SaveName":"B'.codeUnits,
      0xE9,
      ...'d","ImageURL": "$other"}'.codeUnits,
    ]);
    env.image(other);
    await env.load();

    expect(await flagged(env), isEmpty);
  });

  test('AUDIT-003 keeps assets of a mod that was added after loading',
      () async {
    final env = await TestEnv.create();
    env.modJson('Mods/Workshop/1.json', withImages([kept]), epoch: 5);
    await env.load();
    env.modJson('Mods/Workshop/2.json', withImages([other]), epoch: 9);
    env.image(other);

    expect(await flagged(env), isEmpty);
  });

  test('AUDIT-003 keeps assets of a save that changed after loading',
      () async {
    final env = await TestEnv.create();
    env.modJson('Saves/TS_Save_1.json', withImages([kept]), epoch: 5);
    await env.load();
    env.modJson('Saves/TS_Save_1.json', withImages([other]), epoch: 5);
    env.image(other);

    expect(await flagged(env), isEmpty);
  });

  for (final (name, content) in [
    ('empty', ''),
    ('cut-off', '{"SaveName": "Half", "ObjectStates": [{"Custom'),
  ]) {
    test('AUDIT-003 stops when a JSON file is $name', () async {
      final env = await TestEnv.create();
      env.modJson('Mods/Workshop/1.json', withImages([kept]), epoch: 5);
      env.file('Mods/Workshop/2.json', content);
      env.image(other);
      await env.load();

      expect(await flagged(env), isEmpty);
      final state = env.container.read(cleanupProvider);
      expect(state.status, CleanUpStatusEnum.error);
      expect(state.errorMessage, contains('2.json'));
    });
  }

  test('AUDIT-003 stops when a folder of mods cannot be read', () async {
    final env = await TestEnv.create();
    env.modJson('Mods/Workshop/1.json', withImages([kept]), epoch: 5);
    env.image(other);
    await env.load();
    Directory(env.path('Saves')).deleteSync(recursive: true);

    expect(await flagged(env), isEmpty);
    expect(env.container.read(cleanupProvider).status, CleanUpStatusEnum.error);
  });

  test('AUDIT-015 keeps assets that only a Lua script uses', () async {
    final env = await TestEnv.create();
    env.modJson(
        'Mods/Workshop/1.json',
        {
          'LuaScript': r'spawnObjectJSON({json = "{\"MeshURL\": '
              r'\"https://i.example.com/lua.obj\"}"})',
          'LuaScriptState': '{"MeshURL": "https://i.example.com/state.obj"}',
        },
        epoch: 5);
    env.file('Mods/Models/httpsiexamplecomluaobj.obj');
    env.file('Mods/Models/httpsiexamplecomstateobj.obj');
    await env.load();

    expect(await flagged(env), isEmpty);
  });
}
