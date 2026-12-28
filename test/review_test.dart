import 'dart:io';

import 'package:archive/archive.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:tts_mod_vault/src/models/log_entry.dart';
import 'package:tts_mod_vault/src/state/backup/backup_state.dart';
import 'package:tts_mod_vault/src/state/backup/import_isolate.dart';
import 'package:tts_mod_vault/src/state/bulk_actions/bulk_actions_state.dart';
import 'package:tts_mod_vault/src/state/download/proxy_address.dart';
import 'package:tts_mod_vault/src/state/backup/backup_status_enum.dart';
import 'package:tts_mod_vault/src/state/mods/mod_model.dart';
import 'package:tts_mod_vault/src/state/provider.dart';
import 'package:tts_mod_vault/src/utils/asset_url_editor.dart';

import 'helpers/backup_helpers.dart';
import 'helpers/fake_network.dart';
import 'helpers/test_env.dart';
import 'helpers/test_server.dart';

/// Defects that the review of the corrections found.
void main() {
  group('files that are in use are kept', () {
    test('by the cleanup, if the URL contains a space', () async {
      const url = 'https://i.example.com/my picture.png';
      final env = await TestEnv.create();
      env
        ..modJson('Mods/Workshop/1.json', withImages([url, urlA]))
        ..image(url)
        ..image(urlB);
      await env.load();
      final cleanup = env.container.read(cleanupProvider.notifier);

      await cleanup.startCleanup((_) {});

      expect(
          env.container.read(cleanupProvider).filesToDelete.map(p.basename),
          ['${ttsName(urlB)}.png']);
    });

    test('after a bulk backup, if another mod kept its older backup', () async {
      final env = await TestEnv.create();
      env
        ..modJson('Mods/Workshop/1.json', withImages([urlA, urlB]), name: 'One')
        ..image(urlA)
        ..image(urlB);
      await env.load();
      await env.backUp('1.json');
      File(env.path('Mods/Images/${ttsName(urlB)}.png')).deleteSync();
      env.modJson('Mods/Workshop/2.json', withImages([urlA]), name: 'Two');
      await env.load();

      await env.backUpAll(deletion: PostBackupDeletionEnum.deleteAllAssets);

      expect(env.logs.last, contains('1 kept'));
      expect(env.list('Mods/Images'), ['${ttsName(urlA)}.png']);
    });
  });

  group('backups', () {
    test('that are cut off do not count as up to date', () async {
      final env = await TestEnv.create();
      env.modJson('Mods/Workshop/1.json', {});
      await env.load();
      await env.backUp('1.json');
      final file = File(p.join(env.backups, 'Name (1).ttsmod'));
      final bytes = file.readAsBytesSync();
      file.writeAsBytesSync(bytes.sublist(0, bytes.length - 10));

      await env.load();

      expect(env.mod('1.json').backupStatus, ExistingBackupStatusEnum.outOfDate);
      expect(env.logs.join('\n'), contains('Damaged or unreadable backup'));
    });

    test('of items outside the folders of the game are refused', () async {
      final env = await TestEnv.create();
      final json = env.modJson('Elsewhere/7.json', {});
      await env.container
          .read(modsProvider.notifier)
          .addSingleMod(json.path, ModTypeEnum.mod);

      final result = await env.container
          .read(backupProvider.notifier)
          .createBackup(env.mod('7.json'), env.backups);

      expect(result.outcome, BackupOutcome.failed);
      expect(result.message, contains('Mods and Saves folders'));
      expect(env.list('Backups'), isEmpty);
    });
  });

  group('imports', () {
    test('keep the image that they replace', () async {
      final env = await TestEnv.create();
      env
        ..modJson('Mods/Workshop/9.json', {})
        ..file('Mods/Workshop/9.png', 'mine');
      await env.load();
      final source = env.modJson('Elsewhere/9.json', {});
      final image = env.file('Elsewhere/9.png', 'theirs');

      await env.container.read(importBackupProvider.notifier).importJson(
          source.path, env.path('Mods/Workshop'), ModTypeEnum.mod, image.path,
          replaceExisting: true);

      String read(String name) =>
          File(env.path('Mods/Workshop/$name')).readAsStringSync();
      expect(read('9.png'), 'theirs');
      expect(read('9.png.bak'), 'mine');
    });

    test('refuse a JSON file of an impossible size', () async {
      final folder = Directory.systemTemp.createTempSync('large');
      addTearDown(() => folder.deleteSync(recursive: true));
      final path = p.join(folder.path, 'a.ttsmod');
      final archive = Archive()
        ..addFile(ArchiveFile.string('Mods/Workshop/1.json', '{}'));
      final bytes = ZipEncoder().encode(archive);
      _declareSize(bytes, 3 * 1024 * 1024 * 1024);
      File(path).writeAsBytesSync(bytes);

      await expectLater(
          readBackupContents(path, 'Saves'),
          throwsA(isA<FormatException>().having(
              (e) => e.message, 'message', contains('too large'))));
    });

    test('refuse names that mean a hidden stream on Windows', () {
      const name = 'Mods/Workshop/a.json:b.json';

      expect(() => parseBackupEntry(name, 'Saves', isWindows: true),
          throwsFormatException);
      expect(parseBackupEntry(name, 'Saves', isWindows: false), isNotNull);
    });
  });

  group('downloads', () {
    test('of files without end are stopped', () async {
      const threeGigabytes = 3 * 1024 * 1024 * 1024;
      await FakeNetwork.start((request) async {
        request.response
          ..bufferOutput = false
          ..contentLength = threeGigabytes;
        request.response.add(pngBytes);
        await request.response.flush();
        await Future<void>.delayed(const Duration(seconds: 5));
      });
      final env = await TestEnv.create();
      env.modJson('Mods/Workshop/1.json', withImages([urlA]));
      await env.load();

      await env.container
          .read(downloadProvider.notifier)
          .downloadAllFiles(env.mod('1.json'))
          .timeout(const Duration(seconds: 4));

      expect(env.list('Mods/Images'), isEmpty);
      expect(env.logs.join('\n'), contains('too large'));
    });

    test('of mods accept nothing but Workshop IDs', () async {
      await FakeNetwork.start(sendPng);
      final env = await TestEnv.create();
      await env.load();

      final message = await env.container
          .read(downloadProvider.notifier)
          .downloadModsByIds(
              modIds: ['../55'], targetDirectory: env.path('Mods/Workshop'));

      expect(message, contains('not the ID'));
      expect(env.list('Mods'), isEmpty);
    });
  });

  for (final status in [408, 429, 503]) {
    test('a URL is not called invalid when the server answers $status',
        () async {
      final server = await TestServer.start(
          (request) => request.response.statusCode = status);
      final env = await TestEnv.create();
      env.modJson('Mods/Workshop/1.json', withImages([server.url('a')]));
      await env.load();

      await env.container
          .read(downloadProvider.notifier)
          .checkModUrlsLive(env.mod('1.json'));

      expect(env.mod('1.json').invalidUrls, isNull);
    });
  }

  test('proxy settings that HttpClient would print in an error are refused',
      () {
    for (final credentials in ['token', 'me:', ':secret', 'me:a;DIRECT', '']) {
      expect(findProxyError('http://$credentials@host:1'),
          contains('user:password@host:port'),
          reason: credentials);
    }
    expect(findProxyError('http://me:a:b@host:1'), isNull);
  });

  test('a line break in a name does not look like another log entry', () {
    final entry = LogEntry(
        message: 'Skipped a\n[00:00:00] [OK] b\u0007', level: LogLevel.warning);

    final lines = entry.fullLogLine.split('\n');

    expect(lines, hasLength(2));
    expect(lines.last, '    [00:00:00] [OK] b ');
  });

  test('URLs with control characters are refused', () {
    expect(findAssetUrlError('https://i.example.com/a\u0001'), isNotNull);
  });
}

/// Changes the size of the only file in the archive [bytes] in both headers.
void _declareSize(List<int> bytes, int size) {
  for (final (signature, offset) in [(0x04034b50, 22), (0x02014b50, 24)]) {
    int byteOf(int value, int i) => (value >> (8 * i)) & 0xFF;
    final start = Iterable<int>.generate(bytes.length - 4).firstWhere(
        (at) => [0, 1, 2, 3].every((i) => bytes[at + i] == byteOf(signature, i)));
    for (var i = 0; i < 4; i++) {
      bytes[start + offset + i] = byteOf(size, i);
    }
  }
}
