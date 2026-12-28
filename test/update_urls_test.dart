import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:tts_mod_vault/src/state/provider.dart';

import 'helpers/test_env.dart';
import 'helpers/url_helpers.dart';

void main() {
  test('AUDIT-012 finds URLs that the file has with the old Steam host',
      () async {
    final env = await TestEnv.create();
    env.modJson('Mods/Workshop/1.json', withImages(['${oldHost}ugc/1/A/']));
    env.image('${oldHost}ugc/1/A/');
    await env.load();

    await env.updatePrefix('1.json', newHost, 'https://mirror.com/');

    expect(env.urlsIn('Mods/Workshop/1.json'), ['https://mirror.com/ugc/1/A/']);
    expect(env.mod('1.json').existingAssetCount, 1);
  });

  test('AUDIT-012 renames nothing when the URL is not in the file', () async {
    final env = await TestEnv.create();
    env.modJson('Mods/Workshop/1.json', withImages(['https://a.com/x']));
    env.image('https://a.com/x');
    await env.load();
    env.modJson('Mods/Workshop/1.json', withImages(['https://b.com/y']));

    await env.updatePrefix('1.json', 'https://a.com/', 'https://mirror.com/');

    expect(env.list('Mods/Images'), ['${ttsName('https://a.com/x')}.png']);
  });

  test('several old prefixes are replaced, each URL once', () async {
    final env = await TestEnv.create();
    env.modJson(
        'Mods/Workshop/1.json',
        withImages([
          'http://pastebin.com/raw.php?i=abcd',
          'http://pastebin.com/raw/5678',
          'http://pastebin.com/two',
        ]));
    await env.load();

    await env.updatePrefix(
        '1.json',
        'http://pastebin.com/raw.php?i=|http://pastebin.com/raw/|http://pastebin.com/',
        'https://pastebin.com/raw/');

    expect(env.urlsIn('Mods/Workshop/1.json'), [
      'https://pastebin.com/raw/abcd',
      'https://pastebin.com/raw/5678',
      'https://pastebin.com/raw/two',
    ]);
  });

  test('the old Steam host can be replaced by the new one', () async {
    final env = await TestEnv.create();
    env.modJson('Mods/Workshop/1.json', withImages(['${oldHost}ugc/1/A/']));
    env.image('${oldHost}ugc/1/A/');
    await env.load();

    await env.updatePrefix('1.json', oldHost, newHost);

    expect(env.urlsIn('Mods/Workshop/1.json'), ['${newHost}ugc/1/A/']);
    expect(env.mod('1.json').existingAssetCount, 1);
  });

  test('all mods are updated in bulk, also after one of them fails', () async {
    final env = await TestEnv.create();
    for (final id in ['1', '2', '3']) {
      env.modJson('Mods/Workshop/$id.json', withImages(['https://a.com/x']));
    }
    env.image('https://a.com/x');
    await env.load();
    final mods = env.allMods;
    File(env.path('Mods/Workshop/1.json')).deleteSync();

    await env.container
        .read(bulkActionsProvider.notifier)
        .updateUrlPrefixesAllMods(
            mods, ['https://a.com/'], 'https://mirror.com/', true);
    await env.load();

    for (final id in ['2', '3']) {
      expect(env.urlsIn('Mods/Workshop/$id.json'), ['https://mirror.com/x']);
      expect(env.mod('$id.json').existingAssetCount, 1);
    }
    expect(env.logs.join('\n'), contains('2 of 3 mods updated, 1 failed'));
  });
}
