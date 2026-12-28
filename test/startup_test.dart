import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:tts_mod_vault/src/splash/splash_page.dart';
import 'package:tts_mod_vault/src/state/provider.dart';
import 'package:tts_mod_vault/src/state/storage/storage.dart';

import 'helpers/fake_network.dart';
import 'helpers/test_env.dart';
import 'helpers/widget_helpers.dart';

class _LockedStorage extends Storage {
  bool isLocked = true;
  bool isLoadingBroken = false;

  @override
  Future<void> pruneOrphanedModData(Set<String> validItemIds) async {
    if (isLoadingBroken) throw const FileSystemException('The disk is full');
    await super.pruneOrphanedModData(validItemIds);
  }

  @override
  Future<void> initializeStorage() async {
    if (isLocked) throw const FileSystemException('The file is locked');
    await super.initializeStorage();
  }
}

extension on WidgetTester {
  Future<void> startApp(ProviderContainer container) {
    view
      ..physicalSize = const Size(1280, 720)
      ..devicePixelRatio = 1;
    addTearDown(view.reset);
    return pumpWidget(UncontrolledProviderScope(
      container: container,
      child: MaterialApp(routes: {
        '/': (_) => const SplashPage(),
        '/vault': (_) => const Scaffold(body: Text('The vault')),
      }),
    ));
  }
}

void main() {
  setUp(() {
    PackageInfo.setMockInitialValues(
      appName: 'TTS Mod Vault',
      packageName: 'tts_mod_vault',
      version: '3.5.3',
      buildNumber: '1',
      buildSignature: '',
    );
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
            const MethodChannel('window_manager'), (_) async => false);
  });

  testWidgets('AUDIT-028 a server that never answers does not delay the start',
      (tester) async {
    final neverAnswered = Completer<void>();
    final env = (await tester.runAsync(() async {
      await FakeNetwork.start((_) => neverAnswered.future);
      return TestEnv.create();
    }))!;

    await tester.startApp(env.container);

    await tester.waitFor(find.text('The vault'));
    await tester.pump(longerThanAnyTimeout);
    expect(env.logs.join(), contains('Could not check for updates'));
  });

  testWidgets('AUDIT-028 a new version is announced after the start',
      (tester) async {
    final env = (await tester.runAsync(() async {
      await FakeNetwork.start((request) =>
          request.response.write(jsonEncode({'tag_name': 'v99.0.0'})));
      return TestEnv.create();
    }))!;

    await tester.startApp(env.container);

    await tester.waitFor(find.text('The vault'));
    await tester.waitFor(find.textContaining('Latest version: 99.0.0'));
    await tester.pump(longerThanAnyTimeout);
    expect(find.textContaining('Latest version: 99.0.0'), findsOneWidget);
    expect(find.byType(SplashPage, skipOffstage: false), findsNothing);
  });

  testWidgets('AUDIT-029 a failed start shows the error and can be repeated',
      (tester) async {
    final storage = _LockedStorage();
    final env = (await tester.runAsync(() => TestEnv.create(
        settings: {'checkForUpdatesOnStart': false})))!;
    final container = ProviderContainer(
        overrides: [storageProvider.overrideWithValue(storage)]);
    addTearDown(container.dispose);

    await tester.startApp(container);

    await tester.waitFor(find.textContaining('The file is locked'));
    storage.isLocked = false;
    await tester.tap(find.text('Try again'));
    await tester.waitFor(find.text('The vault'));
    expect(container.read(directoriesProvider).modsDir, env.path('Mods'));
  });

  testWidgets('review: an error while loading is shown and can be repeated',
      (tester) async {
    final storage = _LockedStorage()
      ..isLocked = false
      ..isLoadingBroken = true;
    (await tester.runAsync(
        () => TestEnv.create(settings: {'checkForUpdatesOnStart': false})))!;
    final container = ProviderContainer(
        overrides: [storageProvider.overrideWithValue(storage)]);
    addTearDown(container.dispose);

    await tester.startApp(container);

    await tester.waitFor(find.textContaining('The disk is full'));
    expect(find.text('The vault', skipOffstage: false), findsNothing);
    storage.isLoadingBroken = false;
    await tester.tap(find.text('Try again'));
    await tester.waitFor(find.text('The vault'));
  });
}
