import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:tts_mod_vault/src/mods/components/components.dart';
import 'package:tts_mod_vault/src/mods/mods_page.dart';
import 'package:tts_mod_vault/src/state/cleanup/cleanup_state.dart';
import 'package:tts_mod_vault/src/state/provider.dart';

import 'helpers/backup_helpers.dart';
import 'helpers/fake_file_picker.dart';
import 'helpers/test_env.dart';
import 'helpers/widget_helpers.dart';

/// Dialogs that are shown after another dialog or after the page that started
/// the action is gone.
void main() {
  Future<TestEnv> createEnv(
          WidgetTester tester, Future<void> Function(TestEnv env) fill) async =>
      (await tester.runAsync(() async {
        final env = await TestEnv.create();
        await fill(env);
        return env;
      }))!;

  testWidgets('review: Import JSON asks before it replaces a file',
      (tester) async {
    final env = await createEnv(tester, (env) async {
      env.modJson('Mods/Workshop/9.json', {'Note': 'mine'});
      await env.load();
      useFakeFilePicker(env.modJson('Elsewhere/9.json', {'Note': 'new'}).path);
    });
    String noteOf(String name) =>
        '${env.readJson('Mods/Workshop/$name')['Note']}';

    await tester.show(env.container, const ModsColumn());
    await tester.tap(find.byIcon(Icons.upload_file));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Select JSON'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Import'));
    await tester.pumpAndSettle();

    expect(find.byType(ImportJsonDialog), findsNothing);
    expect(find.textContaining('already exists'), findsOneWidget);
    expect(noteOf('9.json'), 'mine');
    await tester.tap(find.text('Confirm'));
    await tester.waitFor(find.text('JSON file imported'));
    expect(noteOf('9.json'), 'new');
    expect(noteOf('9.json.bak'), 'mine');
    await tester.pump(longerThanAnyTimeout);
  });

  testWidgets('review: a fuller backup is replaced when the user agrees',
      (tester) async {
    final env = await createEnv(tester, (env) async {
      env
        ..modJson('Mods/Workshop/1.json', withImages([urlA]))
        ..image(urlA);
      await env.load();
      await env.backUp('1.json');
      File(env.path('Mods/Images/${ttsName(urlA)}.png')).deleteSync();
      await env.load();
      env.container.read(modsProvider.notifier).setSelectedMod(
          env.mod('1.json'));
    });

    await tester.show(env.container, const SelectedModView());
    await tester.tap(find.text('Backup'));
    await tester.pumpAndSettle();
    await tester.tap(find.descendant(
        of: find.byType(SingleModBackupDialog), matching: find.text('Confirm')));
    await tester.waitFor(find.text('Replace the existing backup?'));
    await tester.tap(find.text('Replace'));
    await tester
        .waitUntil(() => !env.container.read(actionInProgressProvider));

    expect(env.backup('Name (1).ttsmod').keys, ['Mods/Workshop/1.json']);
    await tester.pump(longerThanAnyTimeout);
  });

  testWidgets('review: the cleanup asks even if the tab was changed',
      (tester) async {
    final env = await createEnv(tester, (env) async {
      env
        ..modJson('Mods/Workshop/1.json', withImages([urlA]))
        ..image(urlB);
      await env.load();
    });
    CleanUpStatusEnum status() => env.container.read(cleanupProvider).status;

    await tester.show(env.container, const ModsColumn());
    await tester.tap(find.byIcon(Icons.delete_sweep));
    await tester.pump();
    expect(status(), CleanUpStatusEnum.scanning);
    await tester.show(env.container, const SizedBox());
    await tester.waitFor(find.textContaining('1 asset files found'));
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();

    expect(status(), CleanUpStatusEnum.idle);
    expect(env.list('Mods/Images').map(p.extension), ['.png']);
  });
}
