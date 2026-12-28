import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:tts_mod_vault/src/state/provider.dart';
import 'package:tts_mod_vault/src/state/settings/settings_state.dart';

import 'helpers/fake_network.dart';
import 'helpers/test_env.dart';
import 'helpers/test_server.dart';

const pictureUrl = 'http://i.example.com/Picture';
const jpegBytes = [0xFF, 0xD8, 0xFF, 0xE0, 0, 0x10, 0x4A, 0x46, 0x49, 0x46, 0];

Future<TestEnv> createEnv(
  List<String> urls, {
  Map<String, dynamic> settings = const {},
}) async {
  final env = await TestEnv.create(settings: settings);
  env.modJson('Mods/Workshop/1.json', withImages(urls), epoch: 5);
  await env.load();
  return env;
}

extension on TestEnv {
  Future<Set<String>> download({bool force = false}) => container
      .read(downloadProvider.notifier)
      .downloadAllFiles(mod('1.json'), force: force);
}

void main() {
  test('downloads a missing image', () async {
    await FakeNetwork.start(sendPng);
    final env = await createEnv([pictureUrl]);

    await env.download();
    await env.load();

    expect(env.images.values.single, pngBytes);
    expect(env.mod('1.json').existingAssetCount, 1);
  });

  test('AUDIT-037 keeps the case of the URL in the file name', () async {
    await FakeNetwork.start(sendPng);
    final env = await createEnv([pictureUrl]);

    await env.download();

    expect(env.images.keys.single, 'httpiexamplecomPicture.png');
  });

  for (final body in [
    '',
    '<!doctype html><p>gone',
    '<html lang="en">gone</html>',
    '\n  <HTML>gone</HTML>',
    '{"error": "gone"}',
    'Not Found',
  ]) {
    test('AUDIT-014 does not store ${jsonEncode(body)} as an image', () async {
      await FakeNetwork.start((request) => request.response.write(body));
      final env = await createEnv([pictureUrl]);
      final good = env.image(pictureUrl, 'good');
      await env.load();

      final downloaded = await env.download(force: true);

      expect(downloaded, isEmpty);
      expect(env.images, hasLength(1));
      expect(good.readAsStringSync(), 'good');
      expect(env.logs.join('\n'), contains('[WARN] Download failed'));
    });
  }

  test('AUDIT-014 downloading a mod by ID keeps existing assets', () async {
    final network = await FakeNetwork.start(sendPng);
    network.modContent = withImages([pictureUrl, 'http://i.example.com/new']);
    final env = await createEnv([]);
    final good = env.image(pictureUrl, 'good');
    await env.load();

    await env.container.read(downloadProvider.notifier).downloadModsByIds(
          modIds: ['11'],
          targetDirectory: env.path('Mods/Workshop'),
          downloadAssets: true,
        );

    expect(network.server.requests, isNot(contains('/Picture')));
    expect(good.readAsStringSync(), 'good');
    expect(env.images, hasLength(2));
    expect(env.mod('11.json').existingAssetCount, 2);
  });

  test('AUDIT-048 URLs with one file name are downloaded once', () async {
    final network = await FakeNetwork.start(sendPng);
    final env = await createEnv(
        ['http://i.example.com/a-b', 'http://i.example.com/ab']);

    await env.download();

    expect(network.server.requests, hasLength(1));
    expect(env.images, hasLength(1));
    expect(env.logs.join('\n'), isNot(contains('failed')));
  });

  test('AUDIT-049 an interrupted download is tried again', () async {
    var attempts = 0;
    await FakeNetwork.start((request) async {
      if (++attempts > 1) return sendPng(request);

      final socket = await request.response.detachSocket(writeHeaders: false);
      socket.write('HTTP/1.1 200 OK\r\nContent-Length: 1000\r\n\r\npart');
      await socket.flush();
      socket.destroy();
    });
    final env = await createEnv([pictureUrl]);

    await env.download();

    expect(attempts, 2);
    expect(env.images.values.single, pngBytes);
  });

  test('AUDIT-049 waits as long as a busy server asks for', () async {
    var attempts = 0;
    final watch = Stopwatch()..start();
    await FakeNetwork.start((request) {
      if (++attempts > 1) return sendPng(request);
      request.response
        ..statusCode = HttpStatus.tooManyRequests
        ..headers.set(HttpHeaders.retryAfterHeader, '2');
    });
    final env = await createEnv([pictureUrl]);

    await env.download();

    expect(attempts, 2);
    expect(watch.elapsed, greaterThan(const Duration(milliseconds: 1900)));
    expect(env.images, hasLength(1));
  });

  test('AUDIT-050 the previous file is removed when the type changes',
      () async {
    await FakeNetwork.start(sendPng);
    final env = await createEnv([pictureUrl]);
    env.file('Mods/Images/${ttsName(pictureUrl)}.jpg').writeAsBytesSync(
        jpegBytes);
    await env.load();

    await env.download(force: true);

    expect(env.images.keys.single, endsWith('.png'));
  });

  test('AUDIT-052 excluded domains match whole names only', () async {
    final network = await FakeNetwork.start(sendPng);
    final env = await createEnv([
      'http://pinterest.com/a',
      'http://img.t.co/b',
      'http://t.co/c',
    ], settings: {
      'ignoredDomains': ['t.co']
    });

    await env.download();

    expect(network.server.requests, ['/a']);
  });

  test('assets with the old Steam host count as soon as they are there',
      () async {
    final network = await FakeNetwork.start(sendPng);
    final env = await createEnv(['${oldHost}ugc/1/AB/']);

    await env.download();
    final mods = env.container.read(modsProvider.notifier);
    final updated = await mods.updateSelectedMod(env.mod('1.json'));
    await env.download();

    expect(updated.existingAssetCount, 1);
    expect(network.server.requests, hasLength(1));
  });

  group('Workshop updates', () {
    test('an update replaces the mod', () async {
      await FakeNetwork.start(sendPng);
      final env = await createEnv([]);

      final result = await env.container
          .read(downloadProvider.notifier)
          .downloadModUpdates(mods: [env.mod('1.json')]);

      expect(result.successCount, 1);
      expect(env.readJson('Mods/Workshop/1.json')['SaveName'], 'New title');
    });

    test('AUDIT-022 a cancelled update changes nothing and blocks nothing',
        () async {
      final network = await FakeNetwork.start(sendPng);
      final env = await createEnv([pictureUrl]);
      final gate = network.steamGate = Completer();
      final downloads = env.container.read(downloadProvider.notifier);

      final update = downloads.downloadModUpdates(mods: [env.mod('1.json')]);
      await Future.delayed(const Duration(milliseconds: 200));
      await downloads.cancelAllDownloads();
      gate.complete();
      final result = await update;

      expect(result.successCount, 0);
      expect(env.readJson('Mods/Workshop/1.json')['SaveName'], 'Name');
      expect(env.container.read(downloadProvider).cancelledDownloads, isFalse);
      expect(await env.download(), hasLength(1));
    });
  });

  group('proxy', () {
    test('AUDIT-027 is used for all requests', () async {
      final network = await FakeNetwork.start(sendPng);
      final env = await createEnv([pictureUrl],
          settings: {'proxyUrl': 'http://proxy.example.com:3128'});

      await env.download();
      await env.container
          .read(downloadProvider.notifier)
          .downloadModUpdates(mods: [env.mod('1.json')]);

      expect(network.connections, hasLength(greaterThan(1)));
      expect(network.connections, everyElement(endsWith('proxy')));
    });

    test('AUDIT-027 and 047 can be changed later and stays private', () async {
      final network = await FakeNetwork.start(sendPng);
      final env = await createEnv([pictureUrl]);
      await env.download();
      final settings = env.container.read(settingsProvider.notifier);

      await settings.saveSettings(SettingsState.fromJson({
        ...env.container.read(settingsProvider).toJson(),
        'proxyUrl': 'http://user:secret@proxy.example.com:3128',
      }));
      await env.download(force: true);

      expect(network.connections,
          ['i.example.com direct', 'i.example.com proxy']);
      expect(env.logs.join('\n'), contains('proxy.example.com:3128'));
      expect(env.logs.join('\n'), isNot(contains('secret')));
    });

    test('AUDIT-026 a SOCKS proxy fails with a clear message', () async {
      final network = await FakeNetwork.start(sendPng);
      final env = await createEnv([pictureUrl],
          settings: {'proxyUrl': 'socks5://proxy.example.com:1080'});

      await env.download();

      expect(network.connections, isEmpty);
      expect(env.logs.join('\n'), contains('SOCKS proxies are not supported'));
    });
  });
}
