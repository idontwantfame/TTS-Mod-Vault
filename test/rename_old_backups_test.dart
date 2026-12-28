import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tts_mod_vault/src/backups/backups_page.dart';
import 'package:tts_mod_vault/src/mods/components/rename_old_backups_dialog.dart';
import 'package:tts_mod_vault/src/state/backup/backup_status_enum.dart';
import 'package:tts_mod_vault/src/state/provider.dart';
import 'package:tts_mod_vault/src/utils.dart';

import 'helpers/backup_helpers.dart';
import 'helpers/test_env.dart';
import 'helpers/widget_helpers.dart';

/// Versions 1.0 and 1.1 wrote no space before the bracket.
void main() {
  const saves = [
    'Campaign (TS_Save_1).ttsmod',
    'Castle (saved object).ttsmod',
  ];

  /// Backs up a mod, a save, a saved object and a mod with brackets in its title.
  Future<TestEnv> createBackups(WidgetTester tester) async =>
      (await tester.runAsync(() async {
        final env = await TestEnv.create(settings: {'showSavedObjects': true});
        env
          ..image(urlA)
          ..modJson('Mods/Workshop/123.json', withImages([urlA]), name: 'Chess')
          ..modJson('Mods/Workshop/go.json', withImages([urlA]),
              name: 'Go (English)')
          ..modJson('Saves/TS_Save_1.json', withImages([urlA]),
              name: 'Campaign')
          ..modJson('Saves/Saved Objects/Castle.json', withImages([urlA]));
        await env.load();
        for (final item in [
          '123.json',
          'go.json',
          'Save_1.json',
          'Castle.json'
        ]) {
          await env.backUp(item);
        }
        return env;
      }))!;

  Future<void> useOldName(WidgetTester tester, TestEnv env) =>
      tester.runAsync(() async {
        File(env.path('Backups/Chess (123).ttsmod'))
            .renameSync(env.path('Backups/Chess(123).ttsmod'));
        await env.load();
      });

  for (final (oldName, itemId, newName) in [
    ('Chess(123).ttsmod', 'Mods/Workshop/123.json', 'Chess (123).ttsmod'),
    ('Chess(file).ttsmod', 'Mods/Workshop/file.json', 'Chess.ttsmod'),
    (
      'Go (English)(5).ttsmod',
      'Mods/Workshop/5.json',
      'Go (English) (5).ttsmod'
    ),
    ('Chess (123).ttsmod', 'Mods/Workshop/123.json', null),
    ('Chess (file).ttsmod', 'Mods/Workshop/file.json', null),
    ('Go (English).ttsmod', 'Mods/Workshop/go.json', null),
    ('Go(English).ttsmod', 'Mods/Workshop/go.json', null),
    ('Campaign(TS_Save_1).ttsmod', 'Saves/TS_Save_1.json', null),
    ('Chess(123).ttsmod', null, null),
    ('(123).ttsmod', 'Mods/Workshop/123.json', null),
    ('.(file).ttsmod', 'Mods/Workshop/file.json', null),
  ]) {
    test('the new name of "$oldName" with $itemId is $newName', () {
      expect(getNewNameOfOldBackup(oldName, itemId), newName);
    });
  }

  test('a title that looks like an old name is left alone', () async {
    final env = await TestEnv.create();
    env.modJson('Mods/Workshop/test.json', {}, name: 'Chess(test)');
    await env.load();
    await env.backUp('test.json');
    await env.load();

    expect(env.list('Backups'), ['Chess(test).ttsmod']);
    expect(
        env.container.read(existingBackupsProvider.notifier).findOldBackups(),
        isEmpty);
  });

  testWidgets('backups with a current name are not offered', (tester) async {
    final env = await createBackups(tester);
    expect(env.list('Backups'), [
      'Campaign (TS_Save_1).ttsmod',
      'Castle (saved object).ttsmod',
      'Chess (123).ttsmod',
      'Go (English).ttsmod'
    ]);
    await tester.runAsync(env.load);

    await tester.show(env.container, const RenameOldBackupsDialog());
    await tester.pumpAndSettle();

    for (final name in env.list('Backups')) {
      expect(find.text(name), findsNothing);
    }
    expect(find.text('No old backups found'), findsOneWidget);
  });

  testWidgets('the button on the Backups page renames old backups',
      (tester) async {
    final env = await createBackups(tester);
    await useOldName(tester, env);
    expect(env.mod('123.json').backupStatus, ExistingBackupStatusEnum.noBackup);

    await tester.show(env.container, const BackupsPage());
    await tester.pumpAndSettle();
    await tester.tap(find.byIcon(Icons.drive_file_rename_outline));
    await tester.pumpAndSettle();
    final dialog = find.byType(RenameOldBackupsDialog);
    Finder inDialog(String text) =>
        find.descendant(of: dialog, matching: find.text(text));
    expect(inDialog('Chess(123).ttsmod'), findsOneWidget);
    expect(inDialog('Chess (123).ttsmod'), findsOneWidget);
    for (final name in [...saves, 'Go (English).ttsmod']) {
      expect(inDialog(name), findsNothing);
    }

    await tester.tap(inDialog('Rename 1 file'));
    await tester.waitFor(find.text('1 backup renamed'));
    await tester.pump(const Duration(seconds: 1));

    expect(dialog, findsNothing);
    await tester.waitUntil(() =>
        env.allMods.isNotEmpty &&
        env.mod('123.json').backupStatus == ExistingBackupStatusEnum.upToDate);
    expect(env.list('Backups'),
        [...saves, 'Chess (123).ttsmod', 'Go (English).ttsmod']);
    await tester.pump(longerThanAnyTimeout);
  });

  testWidgets('an existing file is never replaced', (tester) async {
    final env = await createBackups(tester);
    await useOldName(tester, env);
    await tester.runAsync(() async {
      env.file('Backups/Chess (123).ttsmod', 'other');
      await env.load();
    });

    await tester.show(env.container, const BackupsPage());
    await tester.tap(find.byIcon(Icons.drive_file_rename_outline));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Rename 1 file'));
    await tester.waitFor(find.textContaining('1 not renamed'));

    expect(File(env.path('Backups/Chess (123).ttsmod')).readAsStringSync(),
        'other');
    expect(env.list('Backups'), contains('Chess(123).ttsmod'));
    await tester.pump(longerThanAnyTimeout);
  });

  testWidgets('the button waits while another action runs', (tester) async {
    final env = (await tester.runAsync(TestEnv.create))!;
    env.container.read(refreshingSharedAssetsProvider.notifier).state = true;

    await tester.show(env.container, const BackupsPage());
    await tester.tap(find.byIcon(Icons.drive_file_rename_outline));
    await tester.pump();

    expect(find.byType(RenameOldBackupsDialog), findsNothing);
  });
}
