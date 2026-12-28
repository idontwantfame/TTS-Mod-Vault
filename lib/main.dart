import 'package:flutter/material.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart'
    show ProviderContainer, UncontrolledProviderScope;
import 'package:package_info_plus/package_info_plus.dart' show PackageInfo;
import 'package:window_manager/window_manager.dart'
    show WindowOptions, windowManager;
import 'src/app.dart' show App;
import 'src/error_handling.dart' show logUncaughtErrors;

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final container = ProviderContainer();
  logUncaughtErrors(container);

  await windowManager.ensureInitialized();

  final packageInfo = await PackageInfo.fromPlatform();

  WindowOptions windowOptions = WindowOptions(
    minimumSize: const Size(854, 480),
    title: 'TTS Mod Vault ${packageInfo.version}',
    center: true,
  );

  await windowManager.waitUntilReadyToShow(windowOptions, () async {
    await windowManager.show();
    await windowManager.focus();
  });

  runApp(UncontrolledProviderScope(container: container, child: App()));
}
