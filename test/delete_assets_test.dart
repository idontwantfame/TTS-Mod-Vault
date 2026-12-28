import 'package:flutter_test/flutter_test.dart';
import 'package:tts_mod_vault/src/state/bulk_actions/bulk_actions_state.dart';
import 'package:tts_mod_vault/src/state/delete_assets/delete_assets_state.dart';
import 'package:tts_mod_vault/src/state/delete_assets/delete_files.dart';
import 'package:tts_mod_vault/src/state/mods/mod_model.dart';
import 'package:tts_mod_vault/src/state/provider.dart';

import 'helpers/test_env.dart';

const own = 'https://i.example.com/own.png';
const shared = 'https://i.example.com/shared.png';

/// One mod with its own asset and one that a hidden saved object also uses.
Future<TestEnv> envWithSharedAsset() async {
  final env = await TestEnv.create();
  env.modJson('Mods/Workshop/1.json', withImages([own, shared]), epoch: 5);
  env.modJson('Saves/Saved Objects/Dice.json', withImages([shared]));
  env.image(own);
  env.image(shared);
  await env.load();
  return env;
}

void main() {
  test('AUDIT-003 treats an asset of a hidden saved object as shared',
      () async {
    final env = await envWithSharedAsset();
    final notifier = env.container.read(deleteAssetsProvider.notifier);

    await notifier.scanModAssets(env.mod('1.json'));

    final state = env.container.read(deleteAssetsProvider);
    expect(state.filesToDelete.map((a) => a.url), [own]);
    expect(state.sharedFilesToDelete.map((a) => a.url), [shared]);
    expect(state.sharedAssetInfo!.sharedWithSavedObjects, 1);
    expect(await notifier.executeDelete(), hasLength(1));
    expect(env.list('Mods/Images'), ['${ttsName(shared)}.png']);
  });

  test('AUDIT-003 names the hidden saved object that shares an asset',
      () async {
    final env = await envWithSharedAsset();

    final sharing = await env.container
        .read(deleteAssetsProvider.notifier)
        .getModsSharingAsset(shared, env.mod('1.json').jsonFilePath);

    expect(sharing, {
      ModTypeEnum.savedObject: ['Dice']
    });
  });

  test('AUDIT-003 deletes nothing when a JSON file is incomplete', () async {
    final env = await envWithSharedAsset();
    env.file('Saves/TS_Save_1.json', '{"SaveName": "Half');
    final notifier = env.container.read(deleteAssetsProvider.notifier);

    await notifier.scanModAssets(env.mod('1.json'));

    final state = env.container.read(deleteAssetsProvider);
    expect(state.status, DeleteAssetsStatusEnum.error);
    expect(state.errorMessage, contains('TS_Save_1.json'));
    expect(env.list('Mods/Images'), hasLength(2));
  });

  test('AUDIT-003 bulk deletion keeps assets of a hidden saved object',
      () async {
    final env = await envWithSharedAsset();

    await env.container.read(bulkActionsProvider.notifier).deleteAssetsAllMods(
        env.allMods, PostBackupDeletionEnum.deleteNonSharedAssets);

    expect(env.list('Mods/Images'), ['${ttsName(shared)}.png']);
  });

  test('AUDIT-013 unlocks the app when there is nothing to delete', () async {
    final env = await TestEnv.create();
    env.modJson('Mods/Workshop/1.json', withImages([shared]), epoch: 5);
    env.modJson('Mods/Workshop/2.json', withImages([shared]), epoch: 5);
    env.image(shared);
    await env.load();

    await env.container.read(bulkActionsProvider.notifier).deleteAssetsAllMods(
        env.allMods, PostBackupDeletionEnum.deleteNonSharedAssets);

    expect(env.container.read(deleteAssetsProvider).status,
        DeleteAssetsStatusEnum.idle);
    expect(env.container.read(actionInProgressProvider), isFalse);
  });

  test('AUDIT-023 reports files that could not be deleted', () async {
    final env = await envWithSharedAsset();
    // The system refuses to delete this file, even for an administrator
    const protected = '/proc/version';

    final result =
        await deleteFiles([protected, env.path('Mods/Images/missing.png')]);
    env.container.read(logProvider.notifier).addDeletedFiles(result);

    expect(result.failed.keys, [protected]);
    expect(env.logs.last, contains('[ERR] Could not delete 1 file'));
    expect(env.logs.last, contains(protected));
  }, testOn: 'linux');
}
