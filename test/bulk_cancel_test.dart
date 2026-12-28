import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:tts_mod_vault/src/state/bulk_actions/bulk_actions.dart';
import 'package:tts_mod_vault/src/state/bulk_actions/bulk_actions_state.dart';
import 'package:tts_mod_vault/src/state/download/download.dart';
import 'package:tts_mod_vault/src/state/provider.dart';

import 'helpers/test_env.dart';

class _RunningAction extends BulkActionsNotifier {
  _RunningAction(super.ref, BulkActionsStatusEnum status) {
    state = BulkActionsState(status: status, statusMessage: 'Running');
  }
}

class _Downloads extends DownloadNotifier {
  _Downloads(super.ref);

  var isCancelled = false;

  @override
  Future<void> cancelAllDownloads() async => isCancelled = true;
}

void main() {
  const messages = {
    BulkActionsStatusEnum.idle: 'Running',
    BulkActionsStatusEnum.updateUrls: 'Cancelling URL update for all mods',
    BulkActionsStatusEnum.downloadAll: 'Cancelling download of all mods',
    BulkActionsStatusEnum.backupAll: 'Cancelling backup of all mods',
    BulkActionsStatusEnum.downloadAndBackupAll:
        'Cancelling download & backup of all mods',
    BulkActionsStatusEnum.updateModsAll: 'Cancelling updating mods',
    BulkActionsStatusEnum.importingBackups: 'Cancelling importing backups',
    BulkActionsStatusEnum.deleteAssetsAll:
        'Cancelling asset deletion for all mods',
    BulkActionsStatusEnum.checkUrlsAll: 'Cancelling URL check',
  };
  const withDownloads = {
    BulkActionsStatusEnum.downloadAll,
    BulkActionsStatusEnum.downloadAndBackupAll,
    BulkActionsStatusEnum.updateModsAll,
    BulkActionsStatusEnum.checkUrlsAll,
  };

  for (final status in BulkActionsStatusEnum.values) {
    test('cancelling ${status.name} stops what is running', () async {
      final env = await TestEnv.create();
      late final _Downloads downloads;
      final container = ProviderContainer(parent: env.container, overrides: [
        downloadProvider.overrideWith((ref) => downloads = _Downloads(ref)),
        bulkActionsProvider.overrideWith((ref) => _RunningAction(ref, status)),
      ]);
      addTearDown(container.dispose);
      container.read(downloadProvider);

      await container.read(bulkActionsProvider.notifier).cancelBulkAction();

      final state = container.read(bulkActionsProvider);
      expect(state.statusMessage, messages[status]);
      expect(state.cancelledBulkAction, status != BulkActionsStatusEnum.idle);
      expect(downloads.isCancelled, withDownloads.contains(status));
    });
  }
}
