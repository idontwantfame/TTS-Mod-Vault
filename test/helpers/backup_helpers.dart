import 'dart:io';
import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:tts_mod_vault/src/state/bulk_actions/bulk_actions_state.dart';
import 'package:tts_mod_vault/src/state/provider.dart';

import 'test_env.dart';

const urlA = 'https://i.example.com/a.png';
const urlB = 'https://i.example.com/b.png';

/// A disk of about 3 MB, for tests that fill a disk.
final _smallDisk = Platform.environment['SMALL_DISK'] ?? '/small';
final noSmallDisk =
    Directory(_smallDisk).existsSync() ? false : 'needs a small disk';

/// Creates a folder on the small disk that is removed after the test.
String createFolderOnSmallDisk() {
  final folder = Directory(_smallDisk).createTempSync('backups');
  addTearDown(() => folder.deleteSync(recursive: true));
  return folder.path;
}

List<int> randomBytes(int length) {
  final random = Random(1);
  return List.generate(length, (_) => random.nextInt(256));
}

extension BackupTestEnv on TestEnv {
  Future<void> backUp(String mod, [String? folder]) => container
      .read(backupProvider.notifier)
      .createBackup(this.mod(mod), folder ?? backups);

  Future<void> backUpAll({
    BulkBackupBehaviorEnum behavior = BulkBackupBehaviorEnum.replace,
    PostBackupDeletionEnum deletion = PostBackupDeletionEnum.none,
    String? folder,
  }) =>
      container.read(bulkActionsProvider.notifier).backupAllMods(
          allMods, behavior, folder ?? backups, deletion, false);

  Map<String, String> backup(String name) => readZip(p.join(backups, name));
}
