import 'package:flutter_test/flutter_test.dart';
import 'package:tts_mod_vault/src/state/mods/mod_model.dart';
import 'package:tts_mod_vault/src/state/provider.dart';

import 'helpers/test_env.dart';

void main() {
  test('AUDIT-018 the folder filter applies to saved objects', () async {
    final env = await TestEnv.create(settings: {'showSavedObjects': true});
    env.modJson('Saves/Saved Objects/A/Deck.json', {}, name: 'Deck');
    env.modJson('Saves/Saved Objects/B/Dice.json', {}, name: 'Dice');
    await env.load();
    env.container.read(selectedModTypeProvider.notifier).state =
        ModTypeEnum.savedObject;

    env.container
        .read(sortAndFilterProvider.notifier)
        .addFilteredFolder('A', ModTypeEnum.savedObject);

    expect(env.container.read(filteredModsProvider).map((m) => m.saveName),
        ['Deck']);
  });
}
