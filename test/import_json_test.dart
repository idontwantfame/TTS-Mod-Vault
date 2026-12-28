import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:tts_mod_vault/src/state/mods/mod_model.dart';
import 'package:tts_mod_vault/src/state/provider.dart';

import 'helpers/test_env.dart';

void main() {
  test('AUDIT-005 Import JSON keeps a file that already exists', () async {
    final env = await TestEnv.create();
    env.modJson('Mods/Workshop/9.json', {'Note': 'mine'});
    await env.load();
    final source = env.modJson('Elsewhere/9.json', {'Note': 'theirs'});

    try {
      await env.container.read(importBackupProvider.notifier).importJson(
          source.path, env.path('Mods/Workshop'), ModTypeEnum.mod, null);
    } on FileSystemException {
      // Expected, nobody confirmed the replacement
    }

    expect(env.readJson('Mods/Workshop/9.json')['Note'], 'mine');
  });

  test('imports a JSON file with its image', () async {
    final env = await TestEnv.create();
    final source = env.modJson('Elsewhere/9.json', {}, name: 'New');
    final image = env.file('Elsewhere/picture.png');

    await env.container.read(importBackupProvider.notifier).importJson(
        source.path, env.path('Mods/Workshop'), ModTypeEnum.mod, image.path);

    expect(env.list('Mods/Workshop'), ['9.json', '9.png']);
    expect(env.mod('9.json').saveName, 'New');
  });
}
