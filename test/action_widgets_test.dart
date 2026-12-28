import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tts_mod_vault/src/mods/components/components.dart';
import 'package:tts_mod_vault/src/state/bulk_actions/bulk_actions_state.dart';
import 'package:tts_mod_vault/src/state/delete_assets/delete_assets_state.dart';
import 'package:tts_mod_vault/src/state/provider.dart';

import 'helpers/backup_helpers.dart';
import 'helpers/fake_network.dart';
import 'helpers/test_env.dart';
import 'helpers/widget_helpers.dart';

void main() {
  testWidgets('AUDIT-053 leaving the panel during a delete scan locks nothing',
      (tester) async {
    final env = (await tester.runAsync(() async {
      final env = await TestEnv.create();
      env
        ..modJson('Mods/Workshop/1.json', withImages([urlA]))
        ..image(urlA);
      await env.load();
      return env;
    }))!;
    DeleteAssetsStatusEnum status() =>
        env.container.read(deleteAssetsProvider).status;

    await tester.show(
        env.container, SelectedModActionsMenu(selectedMod: env.mod('1.json')));
    await tester.tap(find.byType(IconButton).first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Delete asset files'));
    await tester.pump();
    expect(status(), DeleteAssetsStatusEnum.scanning);
    await tester.show(env.container, const SizedBox());

    await tester.waitUntil(() => status() == DeleteAssetsStatusEnum.idle);
    expect(tester.takeException(), isNull);
    expect(env.container.read(actionInProgressProvider), isFalse);
  });

  group('AUDIT-013 updating several mods', () {
    Future<(TestEnv, FakeNetwork)> createMods(WidgetTester tester) async =>
        (await tester.runAsync(() async {
          final network = await FakeNetwork.start(sendPng);
          final env = await TestEnv.create();
          for (final id in ['11', '22', '33']) {
            env.modJson('Mods/Workshop/$id.json', {},
                name: 'Mod $id', epoch: 5);
          }
          await env.load();
          return (env, network);
        }))!;

    /// Starts the update from a widget that is removed immediately, like the
    /// view for several mods when the update selects a single one.
    Future<void> startUpdate(WidgetTester tester, TestEnv env) async {
      await tester.show(
        env.container,
        Builder(
          builder: (context) => TextButton(
            onPressed: () => env.container
                .read(bulkActionsProvider.notifier)
                .updateModsAll(env.allMods, false, context),
            child: const Text('Update'),
          ),
        ),
      );
      await tester.tap(find.text('Update'));
      await tester.show(env.container, const SizedBox());
    }

    bool isIdle(TestEnv env) =>
        env.container.read(bulkActionsProvider).status ==
        BulkActionsStatusEnum.idle;

    testWidgets('goes on after a failure and shows all results',
        (tester) async {
      final (env, network) = await createMods(tester);
      network.missingMods.add('11');

      await startUpdate(tester, env);
      await tester.waitUntil(() => isIdle(env));
      await tester.pumpAndSettle();

      expect(find.byType(BulkUpdateResultsDialog), findsOneWidget);
      final dialog = tester.widget<BulkUpdateResultsDialog>(
          find.byType(BulkUpdateResultsDialog));
      expect({
        for (final result in dialog.results) result.modId: result.status.name
      }, {
        '11': 'failed',
        '22': 'updated',
        '33': 'updated',
      });
      await tester.pump(longerThanAnyTimeout);
    });

    testWidgets('names the mods that a cancel left out', (tester) async {
      final (env, network) = await createMods(tester);
      final gate = network.steamGate = Completer<void>();

      await startUpdate(tester, env);
      await tester.waitUntil(() => network.server.requests.isNotEmpty);
      env.container.read(bulkActionsProvider.notifier).cancelBulkAction();
      await tester.waitUntil(() => isIdle(env));
      gate.complete();
      await tester.pumpAndSettle();

      final dialog = tester.widget<BulkUpdateResultsDialog>(
          find.byType(BulkUpdateResultsDialog));
      expect(dialog.wasCancelled, isTrue);
      expect(dialog.results, hasLength(3));
      expect(env.readJson('Mods/Workshop/11.json')['SaveName'], 'Mod 11');
    });
  });
}
