import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:tts_mod_vault/src/state/bulk_actions/bulk_actions_state.dart';
import 'package:tts_mod_vault/src/state/enums/asset_type_enum.dart';
import 'package:tts_mod_vault/src/state/provider.dart';

import 'helpers/backup_helpers.dart';
import 'helpers/fake_network.dart';
import 'helpers/test_env.dart';

const pictureUrl = 'http://i.example.com/picture';

/// Mods with a missing image and a server that holds back its answers.
Future<(TestEnv, Completer<void>, FakeNetwork)> createHeldDownload() async {
  final gate = Completer<void>();
  final network = await FakeNetwork.start((request) async {
    if (request.uri.path == '/picture') await gate.future;
    sendPng(request);
  });
  final env = await TestEnv.create();
  env.modJson('Mods/Workshop/1.json', withImages([pictureUrl]), epoch: 5);
  env.modJson(
      'Mods/Workshop/2.json', withImages(['http://i.example.com/fast']),
      epoch: 5);
  await env.load();
  return (env, gate, network);
}

Future<void> waitForRequest(FakeNetwork network) async {
  while (!network.server.requests.contains('/picture')) {
    await Future.delayed(const Duration(milliseconds: 10));
  }
  await Future.delayed(const Duration(milliseconds: 50));
}

void main() {
  test('AUDIT-019 cleanup does not start during a download', () async {
    final (env, gate, network) = await createHeldDownload();
    final unused = env.file('Mods/Images/unused.png');
    final download = env.container
        .read(downloadProvider.notifier)
        .downloadAllFiles(env.mod('1.json'));
    await waitForRequest(network);

    final cleanup = env.container.read(cleanupProvider.notifier);
    await cleanup.startCleanup((_) {});
    await cleanup.executeDelete();
    gate.complete();

    expect(await download, hasLength(1));
    expect(unused.existsSync(), isTrue);
  });

  test('AUDIT-019 an import does not start during a bulk action', () async {
    final (env, gate, network) = await createHeldDownload();
    final zip = writeZip(env.path('Backups/b.ttsmod'),
        {'Mods/Workshop/9.json': '{"SaveName": "Imported"}'});
    final actions = env.container.read(bulkActionsProvider.notifier);
    final download = actions.downloadAllMods([env.mod('1.json')]);
    await waitForRequest(network);

    await actions.importBackups(filePath: zip);

    expect(env.container.read(bulkActionsProvider).status,
        BulkActionsStatusEnum.downloadAll);
    expect(env.list('Mods/Workshop'), isNot(contains('9.json')));

    gate.complete();
    await download;
    await actions.importBackups(filePath: zip);

    expect(env.list('Mods/Workshop'), contains('9.json'));
  });

  test('AUDIT-019 a second download does not end the first one', () async {
    final (env, gate, network) = await createHeldDownload();
    final downloads = env.container.read(downloadProvider.notifier);
    final first = downloads.downloadAllFiles(env.mod('1.json'));
    await waitForRequest(network);

    final second = await downloads.downloadAllFiles(env.mod('2.json'));

    expect(second, isEmpty);
    expect(env.container.read(downloadProvider).isDownloading, isTrue);
    gate.complete();
    expect(await first, hasLength(1));
    expect(env.container.read(downloadProvider).isDownloading, isFalse);
  });

  test('AUDIT-019 an item update does not end a reload', () async {
    final env = await TestEnv.create();
    env.modJson('Mods/Workshop/1.json', withImages([urlA]), epoch: 5);
    await env.load();
    final mods = env.container.read(modsProvider.notifier);
    final mod = env.mod('1.json');

    final reload = env.load();
    await Future.delayed(const Duration(milliseconds: 50));
    mods.updateMod(mod);
    mods.updateModsBatch([mod]);

    expect(env.container.read(modsProvider), isA<AsyncLoading>());
    await reload;
    expect(env.allMods, hasLength(1));
  });

  test('AUDIT-019 a reload does not start during a download', () async {
    final (env, gate, network) = await createHeldDownload();
    final download = env.container
        .read(downloadProvider.notifier)
        .downloadAllFiles(env.mod('1.json'));
    await waitForRequest(network);

    await env.load();

    expect(env.container.read(modsProvider), isNot(isA<AsyncLoading>()));
    expect(env.logs.join('\n'), contains('[WARN]'));
    gate.complete();
    expect(await download, hasLength(1));
  });

  test('AUDIT-019 a folder scan keeps files that were added meanwhile',
      () async {
    final env = await TestEnv.create();
    await env.load();
    // The scan doesn't list subfolders, like a file that is stored too late
    final file = env.file('Mods/Images/late/asset.png');
    final assets = env.container.read(existingAssetListsProvider.notifier);

    final scan = assets.loadExistingAssetsLists();
    assets
      ..addExistingAsset(AssetTypeEnum.image, 'asset', file.path)
      ..addExistingAsset(
          AssetTypeEnum.image, 'gone', env.path('Mods/Images/gone.png'));
    await scan;

    expect(assets.doesAssetFileExist('asset', AssetTypeEnum.image), isTrue);
    expect(assets.doesAssetFileExist('gone', AssetTypeEnum.image), isFalse);
  });

  test('AUDIT-019 nothing starts while cleanup waits for an answer', () async {
    final env = await TestEnv.create();
    final image = env.image(urlA);
    env.modJson('Mods/Workshop/1.json', withImages([urlB]), epoch: 5);
    await env.load();
    final zip = writeZip(env.path('Backups/b.ttsmod'),
        {'Mods/Workshop/9.json': '{"ImageURL": "$urlA"}'});
    final cleanup = env.container.read(cleanupProvider.notifier);
    await cleanup.startCleanup((_) {});

    await env.container
        .read(bulkActionsProvider.notifier)
        .importBackups(filePath: zip);

    expect(env.list('Mods/Workshop'), ['1.json']);
    await cleanup.executeDelete();
    expect(image.existsSync(), isFalse);
    cleanup.resetState();
    await env.backUp('1.json');
    expect(env.list('Backups'), hasLength(2));
  });
}
