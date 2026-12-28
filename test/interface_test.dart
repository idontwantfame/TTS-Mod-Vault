import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:tts_mod_vault/src/mods/components/components.dart';
import 'package:tts_mod_vault/src/state/backup/backup_status_enum.dart';
import 'package:tts_mod_vault/src/state/mods/mod_model.dart';
import 'package:tts_mod_vault/src/state/provider.dart';

import 'helpers/backup_helpers.dart';
import 'helpers/test_env.dart';

const _audioUrl = 'http://files.example.com/song.mp3';

Map<String, dynamic> _withAudio(String url) => {
      'MusicPlayer': {'CurrentAudioURL': url},
      ...withImages([urlA]),
    };

Future<void> _show(
        WidgetTester tester, ProviderContainer container, Widget child) =>
    tester.pumpWidget(UncontrolledProviderScope(
      container: container,
      child: MaterialApp(home: Scaffold(body: child)),
    ));

/// Returns the message for the user.
Future<String> _backUp(TestEnv env, String pathEnd) async {
  await env.backUp(pathEnd);
  return env.container.read(backupProvider).message;
}

void main() {
  group('AUDIT-044 mod details', () {
    Future<Mod> loadMod({String date = '', String name = 'Name'}) async {
      final env = await TestEnv.create();
      env.modJson('Mods/Workshop/1.json', {}, date: date, name: name);
      await env.load();
      return env.mod('1.json');
    }

    for (final (text, date) in [
      ('12/25/2025 2:05:06 PM', DateTime(2025, 12, 25, 14, 5, 6)),
      ('1/2/2025 12:00:00 AM', DateTime(2025, 1, 2)),
      ('01/02/2025 14:00:00', DateTime(2025, 1, 2, 14)),
      ('25/12/2025 14:00:00', DateTime(2025, 12, 25, 14)),
      ('25.12.2025 14:00:00', DateTime(2025, 12, 25, 14)),
      ('02.01.2025 14:00', DateTime(2025, 1, 2, 14)),
      ('2025-12-25 14:00:00', DateTime(2025, 12, 25, 14)),
      ('31/31/2025 14:00:00', null),
      ('2/30/2025 14:00:00', null),
      ('12/25/2025 25:00:00', null),
      ('yesterday', null),
    ]) {
      test('the date "$text" is ${date ?? 'not used'}', () async {
        final mod = await loadMod(date: text);

        expect(
            mod.dateTimeStamp,
            date == null
                ? isNull
                : '${date.millisecondsSinceEpoch ~/ 1000}');
      });
    }

    for (final (name, shown) in [
      ('The "Best" Game', 'The "Best" Game'),
      (r'Back\slash', r'Back\slash'),
      ('Two\nlines', 'Two lines'),
      ('Café', 'Café'),
    ]) {
      test('the name $shown is complete', () async {
        expect((await loadMod(name: name)).saveName, shown);
      });
    }

    test('names with special characters give a valid backup', () async {
      final env = await TestEnv.create();
      env.modJson('Mods/Workshop/1.json', {}, name: 'The "Best"\n\\Game?');
      await env.load();

      await env.backUp('1.json');

      expect(env.list('Backups'), hasLength(1));
      expect(env.list('Backups').single, isNot(matches(r'["\\?\n]')));
    });
  });

  // Versions up to 3.5.3 stored this default, so it says nothing about a choice
  for (final settings in [
    <String, dynamic>{},
    {'ignoreAudioAssets': true},
  ]) {
    test('backups contain the audio by default, with the settings $settings',
        () async {
      final env = await TestEnv.create(settings: settings);
      env
        ..modJson('Mods/Workshop/1.json', _withAudio(_audioUrl))
        ..image(urlA)
        ..file('Mods/Audio/${ttsName(_audioUrl)}.mp3');
      await env.load();

      final message = await _backUp(env, '1.json');

      expect(env.backup('Name (1).ttsmod'),
          contains('Mods/Audio/${ttsName(_audioUrl)}.mp3'));
      expect(message, isNot(contains('excluded')));
      final updated = await env.container
          .read(modsProvider.notifier)
          .updateModBackup(env.mod('1.json'));
      expect(updated.backupStatus, ExistingBackupStatusEnum.upToDate);
    });
  }

  test('AUDIT-035 a backup without the audio says so', () async {
    final env = await TestEnv.create(settings: {'excludeAudioAssets': true});
    env
      ..modJson('Mods/Workshop/1.json', _withAudio(_audioUrl), name: 'Loud')
      ..modJson('Mods/Workshop/2.json', withImages([urlA]), name: 'Quiet')
      ..image(urlA)
      ..file('Mods/Audio/${ttsName(_audioUrl)}.mp3');
    await env.load();

    final loud = await _backUp(env, '1.json');
    final quiet = await _backUp(env, '2.json');

    expect(loud, contains('audio assets are excluded'));
    expect(quiet, isNot(contains('audio')));
    expect(env.mod('1.json').isAudioExcluded, isTrue);
    expect(env.mod('2.json').isAudioExcluded, isFalse);
  });

  testWidgets('AUDIT-052 changing the tab also ends the search',
      (tester) async {
    final query = StateProvider<String>((ref) => '');
    final container = (await tester.runAsync(TestEnv.create))!.container;
    await _show(tester, container, Search(searchQueryProvider: query));
    await tester.pumpAndSettle();
    await tester.tap(find.byIcon(Icons.search));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'chess');
    await tester.pump(const Duration(seconds: 1));
    expect(container.read(query), 'chess');

    container.read(selectedModTypeProvider.notifier).state = ModTypeEnum.save;
    await tester.pumpAndSettle();

    expect(container.read(query), isEmpty);
    expect(find.text('chess'), findsNothing);
  });

  testWidgets('AUDIT-052 the search survives leaving the page',
      (tester) async {
    final query = StateProvider<String>((ref) => 'chess');
    final container = ProviderContainer();
    addTearDown(container.dispose);

    await _show(tester, container, Search(searchQueryProvider: query));
    await tester.pumpAndSettle();

    expect(container.read(query), 'chess');
    expect(find.text('chess'), findsOneWidget);
  });

  testWidgets('AUDIT-052 the delete dialog says how much is deleted',
      (tester) async {
    final container = ProviderContainer();
    addTearDown(container.dispose);

    await _show(
        tester,
        container,
        BulkDeleteDialog(
            title: 'Delete', itemCount: 12, onConfirm: (_) {}));

    expect(find.textContaining('12 items'), findsOneWidget);
    expect(find.textContaining("can't be undone"), findsOneWidget);
  });

  testWidgets('AUDIT-052 the compact list is smaller than the rich one',
      (tester) async {
    final env = (await tester.runAsync(() async {
      final env = await TestEnv.create();
      env.modJson('Mods/Workshop/1.json', {}, name: 'Chess');
      await env.load();
      return env;
    }))!;
    await _show(tester, env.container, const ModsView());
    double height() => tester.getSize(find.byType(ModsListItem)).height;
    final richHeight = height();

    env.container.read(modListStyleProvider.notifier).set(ModListStyle.compact);
    await tester.pumpAndSettle();

    expect(find.text('Chess'), findsOneWidget);
    expect(height(), lessThan(richHeight * 0.7));
  });

  testWidgets('AUDIT-038 the image viewer decodes pictures at their shown size',
      (tester) async {
    final env = (await tester.runAsync(() async {
      final env = await TestEnv.create();
      env
        ..modJson('Mods/Workshop/1.json', withImages([urlA]))
        ..image(urlA);
      await env.load();
      return env;
    }))!;
    final asset = env.mod('1.json').assetLists.images.single;

    await _show(tester, env.container,
        SizedBox(width: 300, child: ImagesViewerGridCard(asset: asset)));

    final image = tester.widget<Image>(find.byType(Image).first).image;
    expect(image, isA<ResizeImage>());
    expect((image as ResizeImage).height,
        (256 * tester.view.devicePixelRatio).round());
  });
}
