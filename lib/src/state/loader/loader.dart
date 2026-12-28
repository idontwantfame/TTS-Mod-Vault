import 'package:flutter/material.dart' show VoidCallback, debugPrint;
import 'package:hooks_riverpod/hooks_riverpod.dart' show AsyncValueX, Ref;
import 'package:tts_mod_vault/src/state/provider.dart'
    show directoriesProvider, modsProvider;

class LoaderNotifier {
  final Ref ref;

  LoaderNotifier(this.ref);

  /// Calls [onDataLoaded] unless loading failed. The error is in [modsProvider]
  /// then.
  Future<void> loadApp(VoidCallback onDataLoaded) async {
    debugPrint("loadApp");

    await ref.read(directoriesProvider.notifier).saveDirectories();
    await ref.read(modsProvider.notifier).loadModsData();
    if (!ref.read(modsProvider).hasError) onDataLoaded();
  }

  Future<void> refreshAppData([bool clearCache = false]) async {
    debugPrint("refreshAppData");

    await ref.read(modsProvider.notifier).loadModsData(
          clearCache: clearCache,
        );
  }
}
