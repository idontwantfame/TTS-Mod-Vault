import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:tts_mod_vault/src/state/provider.dart';

import 'helpers/test_env.dart';
import 'helpers/url_helpers.dart';

void main() {
  test('replaces a URL and renames its file', () async {
    final env = await TestEnv.create();
    env.modJson('Mods/Workshop/1.json', withImages(['https://a.com/x']));
    env.image('https://a.com/x', 'picture');
    await env.load();

    await env.replaceUrl('1.json', 'https://a.com/x');

    expect(env.urlsIn('Mods/Workshop/1.json'), [newUrl]);
    expect(env.list('Mods/Images'), ['${ttsName(newUrl)}.png']);
    expect(env.mod('1.json').existingAssetCount, 1);
  });

  test('AUDIT-017 leaves longer URLs that start the same alone', () async {
    final env = await TestEnv.create();
    env.modJson(
        'Mods/Workshop/1.json',
        withImages([
          'https://a.com/card1',
          'https://a.com/card10',
          'https://proxy.com/?u=https://a.com/card1',
        ]));
    await env.load();

    await env.replaceUrl('1.json', 'https://a.com/card1');

    expect(env.urlsIn('Mods/Workshop/1.json'), [
      newUrl,
      'https://a.com/card10',
      'https://proxy.com/?u=https://a.com/card1',
    ]);
  });

  test('AUDIT-017 replaces every form a URL can have in the file', () async {
    final env = await TestEnv.create();
    env.file('Mods/Workshop/1.json', r'''
{"SaveName": "Name",
 "ObjectStates": [
  {"ImageURL": "{en}https://a.com/x{fr}https://a.com/x"},
  {"ImageURL": "https:\/\/a.com\/x"},
  {"LuaScript": "ImageURL = \"https://a.com/x\"\n ImageURL = 'https://a.com/x'"}
 ]}''');
    await env.load();

    await env.replaceUrl('1.json', 'https://a.com/x');

    final json = File(env.path('Mods/Workshop/1.json')).readAsStringSync();
    expect(json, isNot(contains('a.com')));
    expect(RegExp(RegExp.escape(newUrl)).allMatches(json), hasLength(5));
  });

  for (final value in [
    r'C:\pictures\new',
    'https://a.com/"x',
    'ftp://a.com/x',
    'https://',
    'not a url',
  ]) {
    test('AUDIT-017 rejects "$value" as a new URL', () async {
      final env = await TestEnv.create();
      final json = env.modJson(
          'Mods/Workshop/1.json', withImages(['https://a.com/x']));
      final before = json.readAsStringSync();
      await env.load();

      await expectLater(
          env.replaceUrl('1.json', 'https://a.com/x', to: value), throwsA(anything));

      expect(json.readAsStringSync(), before);
    });
  }

  test('AUDIT-011 keeps a copy of the file before the change', () async {
    final env = await TestEnv.create();
    final json = env.modJson(
        'Mods/Workshop/1.json', withImages(['https://a.com/x']));
    final before = json.readAsStringSync();
    await env.load();

    await env.replaceUrl('1.json', 'https://a.com/x');

    expect(File('${json.path}.bak').readAsStringSync(), before);
    expect(env.list('Mods/Workshop'), ['1.json', '1.json.bak']);
  });

  test('AUDIT-012 other mods keep a shared file', () async {
    final env = await TestEnv.create();
    for (final id in ['1', '2']) {
      env.modJson('Mods/Workshop/$id.json', withImages(['https://a.com/x']));
    }
    env.image('https://a.com/x');
    await env.load();

    await env.replaceUrl('1.json', 'https://a.com/x');
    await env.load();

    expect(env.mod('1.json').existingAssetCount, 1);
    expect(env.mod('2.json').existingAssetCount, 1);
  });

  test('AUDIT-012 does not replace an existing file', () async {
    final env = await TestEnv.create();
    env.modJson('Mods/Workshop/1.json', withImages(['https://a.com/x']));
    env.image('https://a.com/x', 'old');
    final existing = env.image(newUrl, 'existing');
    await env.load();

    await env.replaceUrl('1.json', 'https://a.com/x');

    expect(existing.readAsStringSync(), 'existing');
    expect(env.list('Mods/Images'), hasLength(2));
  });

  test('AUDIT-025 a failure on one mod keeps the list', () async {
    final env = await TestEnv.create();
    for (final id in ['1', '2']) {
      env.modJson('Mods/Workshop/$id.json', withImages(['https://a.com/x']));
    }
    await env.load();
    File(env.path('Mods/Workshop/1.json')).deleteSync();

    await expectLater(env.replaceUrl('1.json', 'https://a.com/x'),
        throwsA(isA<FileSystemException>()));

    expect(env.container.read(modsProvider).hasError, isFalse);
    expect(env.allMods, hasLength(2));
  });
}
