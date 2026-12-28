import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:tts_mod_vault/src/error_handling.dart';
import 'package:tts_mod_vault/src/providers/log_file.dart';
import 'package:tts_mod_vault/src/state/mods/mod_model.dart';
import 'package:tts_mod_vault/src/state/mods/mods_isolates.dart';
import 'package:tts_mod_vault/src/state/provider.dart';

import 'helpers/test_env.dart';

void main() {
  late Directory folder;

  setUp(() {
    folder = Directory.systemTemp.createTempSync('tts_log_test');
    addTearDown(() => folder.deleteSync(recursive: true));
  });

  String read(String name) => File(p.join(folder.path, name)).readAsStringSync();

  test('AUDIT-043 the log is saved with the entries before the file existed',
      () async {
    final env = await TestEnv.create();
    final log = env.container.read(logProvider.notifier)
      ..addError('First problem');

    log
      ..startFile(folder.path)
      ..addWarning('Second problem');
    await log.flushFile();

    final text = read(LogFile.fileName);
    expect(text, stringContainsInOrder(['First problem', 'Second problem']));
    expect(text, contains('${DateTime.now().year}-'));
  });

  test('AUDIT-043 a large log file is replaced and kept once', () async {
    final file = LogFile(folder.path, onError: (e) => fail('$e'), maxLength: 20);

    for (final text in ['first entry, long', 'second entry, long', 'third']) {
      file.write(text);
      await file.flush();
    }

    expect(read(LogFile.oldFileName),
        stringContainsInOrder(['first entry', 'second entry']));
    expect(read(LogFile.fileName), 'third\n');
  });

  test('AUDIT-043 a folder that can not be written is reported once', () async {
    final errors = <Object>[];
    final file =
        LogFile(p.join(folder.path, 'missing'), onError: errors.add);

    file.write('a');
    await file.flush();
    file.write('b');
    await file.flush();

    expect(errors, hasLength(1));
  });

  test('AUDIT-043 errors that nothing handles are logged', () async {
    final env = await TestEnv.create();
    final (onFlutterError, onPlatformError) =
        (FlutterError.onError, PlatformDispatcher.instance.onError);
    addTearDown(() {
      FlutterError.onError = onFlutterError;
      PlatformDispatcher.instance.onError = onPlatformError;
    });
    FlutterError.onError = null;

    logUncaughtErrors(env.container);
    PlatformDispatcher.instance.onError!('from a future', StackTrace.empty);
    for (var i = 0; i < 3; i++) {
      FlutterError.onError!(
          const FlutterErrorDetails(exception: 'from a widget'));
    }
    await Future<void>.delayed(Duration.zero);

    final logs = env.logs.join('\n');
    expect(logs, contains('from a future'));
    expect('from a widget'.allMatches(logs), hasLength(1));
  });

  test('AUDIT-043 a file that can not be read is reported', () async {
    final missing = p.join(folder.path, 'missing.json');

    final result = await processInitialModsInIsolate(InitialModsIsolateData(
        jsonsPaths: [missing], modType: ModTypeEnum.mod));

    expect(result.mods, isEmpty);
    expect(result.errors.single.filePath, missing);
  });

  test('AUDIT-043 a file that can not be read is named, the others are loaded',
      () async {
    final env = await TestEnv.create();
    env.modJson('Mods/Workshop/1.json', {});
    // Can be opened, but reading it fails, like a file on a damaged disk
    Link(env.path('Mods/Workshop/2.json')).createSync('/proc/self/mem');

    await env.load();

    expect(env.allMods, hasLength(1));
    expect(env.logs.join(), contains('2.json'));
  }, skip: !Platform.isLinux);
}
