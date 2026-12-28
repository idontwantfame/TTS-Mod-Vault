import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:tts_mod_vault/src/mods/components/components.dart';
import 'package:tts_mod_vault/src/state/provider.dart';
import 'package:tts_mod_vault/src/ui/ui.dart';

import 'helpers/fake_file_picker.dart';
import 'helpers/test_env.dart';

extension on WidgetTester {
  /// Shows [widget] in a window of 1280 x 720.
  Future<void> show(ProviderContainer container, Widget widget) {
    view
      ..physicalSize = const Size(1280, 720)
      ..devicePixelRatio = 1;
    addTearDown(view.reset);
    return pumpWidget(UncontrolledProviderScope(
      container: container,
      child: MaterialApp(
        // The test font is about twice as wide as a real one
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(textScaler: const TextScaler.linear(0.5)),
          child: child!,
        ),
        home: Scaffold(body: widget),
      ),
    ));
  }

  /// Creates the environment, which needs real file access.
  Future<TestEnv> createEnv([void Function(TestEnv env)? addFiles]) async =>
      (await runAsync(() async {
        final env = await TestEnv.create();
        addFiles?.call(env);
        await env.load();
        return env;
      }))!;
}

void main() {
  for (final rows in [5, 100]) {
    testWidgets('AUDIT-032 a dialog with $rows rows keeps its buttons visible',
        (tester) async {
      final env = await tester.createEnv();

      await tester.show(
        env.container,
        AppDialog(
          title: 'Results',
          width: 800,
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Flexible(
                child: ListView.builder(
                  shrinkWrap: true,
                  itemCount: rows,
                  itemBuilder: (_, i) =>
                      SizedBox(height: 30, child: Text('row $i')),
                ),
              ),
            ],
          ),
          actions: const [Text('Close')],
        ),
      );

      expect(tester.takeException(), isNull);
      expect(tester.getBottomLeft(find.text('Close')).dy, lessThan(720));
    });
  }

  for (final isTicked in [false, true]) {
    testWidgets(
        'AUDIT-030 the default backup folder ${isTicked ? 'changes when' : 'stays unless'} the user asks for it',
        (tester) async {
      final env = await tester.createEnv(
          (env) => env.modJson('Mods/Workshop/1.json', {}, name: 'Chess'));
      final directories = env.container.read(directoriesProvider.notifier);
      if (isTicked) directories.updateBackupsDirectory('');
      final before = env.container.read(directoriesProvider).backupsDir;
      final chosen = env.path('Elsewhere');
      useFakeFolderPicker(chosen);
      (String?, bool)? confirmed;

      await tester.show(
        env.container,
        SingleModBackupDialog(
          mod: env.mod('1.json'),
          onConfirm: (folder, _, __, setAsDefault) =>
              confirmed = (folder, setAsDefault),
        ),
      );
      await tester.tap(find.text('Select folder'));
      await tester.pumpAndSettle();
      if (isTicked) {
        await tester.tap(find.byType(Checkbox).last);
        await tester.pumpAndSettle();
      }
      await tester.tap(find.text('Confirm'));
      await tester.pump();

      expect(confirmed, (chosen, isTicked));
      expect(env.container.read(directoriesProvider).backupsDir, before);
    });
  }
}
