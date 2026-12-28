import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

const longerThanAnyTimeout = Duration(minutes: 2);

extension WidgetHelpers on WidgetTester {
  /// Shows [child] in a large window. The font of the tests is wider than real
  /// ones, so the text is smaller.
  ///
  /// Another call replaces the page like a change of the tab does; dialogs stay.
  Future<void> show(ProviderContainer container, Widget child) {
    view
      ..physicalSize = const Size(1280, 1000)
      ..devicePixelRatio = 1;
    addTearDown(view.reset);
    return pumpWidget(UncontrolledProviderScope(
      container: container,
      child: MaterialApp(
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(textScaler: const TextScaler.linear(0.5)),
          child: child!,
        ),
        home: Scaffold(body: child),
      ),
    ));
  }

  /// Lets real file and network access go on until [isDone].
  Future<void> waitUntil(bool Function() isDone) async {
    const step = Duration(milliseconds: 20);
    for (var i = 0; i < 200 && !isDone(); i++) {
      await runAsync(() => Future<void>.delayed(step));
      await pump(step);
    }
    expect(isDone(), isTrue);
  }

  /// Like [waitUntil], until [finder] finds something.
  Future<void> waitFor(Finder finder) async {
    await waitUntil(() => finder.evaluate().isNotEmpty);
    expect(finder, findsOneWidget);
  }
}
