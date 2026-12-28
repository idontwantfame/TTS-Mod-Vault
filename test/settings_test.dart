import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce_flutter/hive_flutter.dart' show Hive;
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:tts_mod_vault/src/settings/settings_dialog.dart';
import 'package:tts_mod_vault/src/state/provider.dart';

import 'helpers/fake_file_picker.dart';
import 'helpers/test_env.dart';

const _settingsKey = 'TTSModVaultSettings';

extension on WidgetTester {
  Future<TestEnv> openSettings() async {
    view
      ..physicalSize = const Size(1600, 1200)
      ..devicePixelRatio = 1;
    addTearDown(view.reset);
    final env = (await runAsync(TestEnv.create))!;
    await pumpWidget(UncontrolledProviderScope(
      container: env.container,
      child: MaterialApp(
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(textScaler: const TextScaler.linear(0.5)),
          child: child!,
        ),
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () => showDialog<void>(
                  context: context, builder: (_) => const SettingsDialog()),
              child: const Text('Open'),
            ),
          ),
        ),
      ),
    ));
    await tap(find.text('Open'));
    await pumpAndSettle();
    return env;
  }

  /// Taps and waits for real file access.
  Future<void> tapAndWait(Finder finder) async {
    await tap(finder);
    for (var i = 0; i < 10; i++) {
      await runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 10)));
      await pump(const Duration(milliseconds: 50));
    }
  }
}

void main() {
  group('AUDIT-045 saved settings that can not be read', () {
    Future<TestEnv> loadSettings(String saved) async {
      final env = await TestEnv.create();
      await Hive.box<String>('AppData').put(_settingsKey, saved);
      await env.container.read(settingsProvider.notifier).initializeSettings();
      return env;
    }

    test('do not reset the others', () async {
      const saved = '{"concurrentDownloads": 7, "ignoredDomains": ["a.com"],'
          '"proxyUrl": 5, "urlReplacementPresets": [3],'
          '"defaultSortOption": "Colour", "showBackupState": false}';

      final env = await loadSettings(saved);

      final settings = env.container.read(settingsProvider);
      expect(settings.concurrentDownloads, 7);
      expect(settings.ignoredDomains, ['a.com']);
      expect(settings.showBackupState, isFalse);
      expect(settings.proxyUrl, isEmpty);
      expect(Hive.box<String>('AppData').toMap().values, contains(saved));
      expect(env.logs.join(), contains('proxyUrl'));
    });

    test('do not prevent the start', () async {
      const saved = '{"concurrentDownloads": 7';

      final env = await loadSettings(saved);

      expect(env.container.read(settingsProvider).concurrentDownloads, 5);
      expect(Hive.box<String>('AppData').toMap().values, contains(saved));
    });
  });

  group('AUDIT-034 the settings dialog', () {
    testWidgets('changes no folder when one of them is invalid',
        (tester) async {
      final env = await tester.openSettings();
      final before = env.container.read(directoriesProvider);
      Directory(env.path('Other/Mods/Workshop')).createSync(recursive: true);
      final saves = Directory(env.path('Other/Saves'))
        ..createSync(recursive: true);

      await tester.tap(find.text('Folders').first);
      await tester.pumpAndSettle();
      useFakeFolderPicker(env.path('Other/Mods'));
      await tester.tapAndWait(find.text('Select').at(0));
      useFakeFolderPicker(saves.path);
      await tester.tapAndWait(find.text('Select').at(1));
      saves.deleteSync();
      await tester.tapAndWait(find.text('Save'));

      final after = env.container.read(directoriesProvider);
      expect(after.modsDir, before.modsDir);
      expect(after.savesDir, before.savesDir);
      expect(find.byType(SettingsDialog), findsOneWidget);
      expect(find.textContaining('Saves folder was not found'), findsOneWidget);
    });

    for (final (field, text, message) in [
      ('5', '', 'between 1 and 99'),
      ('', 'socks5://host:1', 'SOCKS'),
    ]) {
      testWidgets('keeps what was typed when it is invalid: $message',
          (tester) async {
        final env = await tester.openSettings();
        final before = env.container.read(settingsProvider);

        await tester.tap(find.text('Network').first);
        await tester.pumpAndSettle();
        final fields = find.byType(TextField).hitTestable();
        await tester.enterText(
            field.isEmpty ? fields.last : find.widgetWithText(TextField, field),
            text);
        await tester.tapAndWait(find.text('Save'));

        expect(find.byType(SettingsDialog), findsOneWidget);
        expect(find.textContaining(message), findsOneWidget);
        expect(env.container.read(settingsProvider), same(before));
      });
    }

    testWidgets('asks before it resets everything', (tester) async {
      final env = await tester.openSettings();
      final before = env.container.read(settingsProvider);

      await tester.tapAndWait(find.text('Reset to defaults'));

      expect(env.container.read(settingsProvider), same(before));
      await tester.tapAndWait(find.text('Confirm'));
      expect(env.container.read(settingsProvider), isNot(same(before)));
    });
  });
}
