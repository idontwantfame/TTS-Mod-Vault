import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tts_mod_vault/src/mods/components/components.dart';
import 'package:tts_mod_vault/src/state/mods/mod_model.dart';
import 'package:tts_mod_vault/src/state/provider.dart';
import 'package:tts_mod_vault/src/state/settings/settings_state.dart';

import 'helpers/backup_helpers.dart';
import 'helpers/test_env.dart';
import 'helpers/widget_helpers.dart';

const _audioUrl = 'http://files.example.com/song.mp3';

void main() {
  testWidgets('the menu of an item hides and shows its audio', (tester) async {
    final env = (await tester.runAsync(() async {
      final env = await TestEnv.create();
      env.modJson('Mods/Workshop/1.json', {
        'MusicPlayer': {'CurrentAudioURL': _audioUrl},
        ...withImages([urlA]),
      });
      await env.load();
      return env;
    }))!;
    final mods = env.container.read(modsProvider.notifier);
    Mod mod() => env.mod('1.json');
    Future<void> choose(String label) async {
      final button = mod().assetLists.audio.isEmpty
          ? Icons.volume_off
          : Icons.volume_up;
      await tester.tap(find.byIcon(button).first);
      await tester.pumpAndSettle();
      await tester.tap(find.text(label));
      await tester.pump();
    }

    mods
      ..updateModInvalidUrls(mod(), [urlA])
      ..setSelectedMod(mod());
    await tester.show(env.container, const SelectedModView());
    await tester.pumpAndSettle();

    await choose('Hide audio');
    await tester.waitUntil(() => mod().assetLists.audio.isEmpty);
    expect(mod().audioVisibility, AudioAssetVisibility.alwaysHide);
    expect(mod().isAudioExcluded, isTrue);
    expect(mod().assetCount, 1);
    expect(mod().invalidUrls, isNull,
        reason: 'the last URL check covered other assets');
    await tester.pumpAndSettle();

    await choose('Show audio');
    await tester.waitUntil(() => mod().assetLists.audio.isNotEmpty);
    expect(mod().audioVisibility, AudioAssetVisibility.alwaysShow);
    expect(mod().assetCount, 2);

    await tester.runAsync(env.load);
    expect(mod().audioVisibility, AudioAssetVisibility.alwaysShow);
    await tester.pump(longerThanAnyTimeout);
  });

  for (final isExcluded in [true, false]) {
    test('the choice to exclude audio ($isExcluded) is kept', () {
      final saved = {
        ...SettingsState.defaultState().toJson(),
        'excludeAudioAssets': isExcluded,
      };

      final stored = SettingsState.fromJson(saved).toJson();

      expect(SettingsState.fromJson(stored).ignoreAudioAssets, isExcluded);
    });
  }
}
