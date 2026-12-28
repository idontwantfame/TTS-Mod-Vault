import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:tts_mod_vault/src/state/provider.dart';

import 'helpers/test_env.dart';
import 'helpers/test_server.dart';

void main() {
  Future<TestServer> startServer() => TestServer.start((request) {
        if (request.uri.path == '/gone') {
          request.response.statusCode = HttpStatus.notFound;
          return;
        }
        request.response.headers.contentType = ContentType('image', 'png');
        if (request.method == 'GET') request.response.add(pngBytes);
      });

  test('AUDIT-021 reports the mods that have invalid URLs', () async {
    final server = await startServer();
    final env = await TestEnv.create();
    env.modJson('Mods/Workshop/1.json', withImages([server.url('gone')]));
    env.modJson('Mods/Workshop/2.json', withImages([server.url('ok')]));
    await env.load();

    await env.container
        .read(bulkActionsProvider.notifier)
        .checkUrlsAllMods(env.allMods);

    expect(env.mod('1.json').invalidUrls, [server.url('gone')]);
    expect(env.mod('2.json').invalidUrls, isEmpty);
    expect(env.logs.last, contains('[WARN]'));
    expect(env.logs.last, contains('1 / 2 mods have invalid URLs'));
  });

  test('AUDIT-021 does not call URLs invalid when no server answers', () async {
    final server = await startServer();
    final env = await TestEnv.create();
    env.modJson('Mods/Workshop/1.json', withImages([server.url('ok')]));
    await env.load();
    await server.stop();

    await env.container
        .read(bulkActionsProvider.notifier)
        .checkUrlsAllMods(env.allMods);

    expect(env.mod('1.json').invalidUrls, isNull);
    expect(env.logs.last, contains('[WARN]'));
    expect(env.logs.last, contains('could not be checked'));
  });

  test('a finished check keeps its result when the assets are refreshed',
      () async {
    final server = await startServer();
    final env = await TestEnv.create();
    env.modJson('Mods/Workshop/1.json', withImages([server.url('gone')]));
    await env.load();
    await env.container
        .read(downloadProvider.notifier)
        .checkModUrlsLive(env.mod('1.json'));

    await env.container
        .read(modsProvider.notifier)
        .updateSelectedMod(env.mod('1.json'));

    expect(env.mod('1.json').invalidUrls, [server.url('gone')]);
  });
}
