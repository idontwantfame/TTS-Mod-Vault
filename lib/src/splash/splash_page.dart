import 'dart:async' show Completer, unawaited;
import 'dart:io' show Directory;

import 'package:dio/dio.dart' show Dio;
import 'package:flutter/material.dart';
import 'package:flutter_hooks/flutter_hooks.dart'
    show useEffect, useMemoized, useRef, useState;
import 'package:hive_ce_flutter/hive_flutter.dart' show Hive, HiveX;
import 'package:hooks_riverpod/hooks_riverpod.dart'
    show HookConsumerWidget, WidgetRef;
import 'package:package_info_plus/package_info_plus.dart' show PackageInfo;
import 'package:tts_mod_vault/src/mods/components/components.dart'
    show ErrorMessage, MessageProgressIndicator;
import 'package:tts_mod_vault/src/providers/log_provider.dart' show LogNotifier;
import 'package:tts_mod_vault/src/splash/components/select_directories_widget.dart'
    show SelectDirectoriesWidget;
import 'package:tts_mod_vault/src/state/download/http_client.dart'
    show describeRequestError;
import 'package:tts_mod_vault/src/state/provider.dart'
    show
        appThemeProvider,
        directoriesProvider,
        downloadProvider,
        loaderProvider,
        loadingMessageProvider,
        logPanelHeightProvider,
        logProvider,
        modListDensityProvider,
        modListStyleProvider,
        ModListDensity,
        ModListStyle,
        modsProvider,
        settingsProvider,
        storageProvider,
        backupCacheProvider;
import 'package:tts_mod_vault/src/state/storage/storage.dart' show Storage;
import 'package:tts_mod_vault/src/ui/theme/app_theme_id.dart' show AppThemeId;
import 'package:tts_mod_vault/src/utils.dart'
    show checkForUpdatesOnGitHub, showDownloadLatestVersionDialog;
import 'package:window_manager/window_manager.dart' show windowManager;

class SplashPage extends HookConsumerWidget {
  const SplashPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final directoriesNotifier = ref.watch(directoriesProvider.notifier);
    final loadingMessage = ref.watch(loadingMessageProvider);
    final loaderNotifier = ref.watch(loaderProvider);
    final modsError = ref.watch(modsProvider).error;

    final initialModsDirExists = useState(false);
    final initialSavesDirExists = useState(false);
    final showSelectDirectories = useState(false);

    final startError = useState<Object?>(null);
    final isStarting = useState(false);
    final hasCheckedForUpdates = useRef(false);
    final isClosed = useMemoized(Completer<void>.new);

    Future<void> start() async {
      if (isStarting.value) return;
      isStarting.value = true;
      startError.value = null;
      final log = ref.read(logProvider.notifier);
      try {
        await _maximizeWindow(log);

        // Initialize storage, TTS Data Directory and Settings
        await Hive.initFlutter('TTS Mod Vault');
        final storage = ref.read(storageProvider);
        await storage.initializeStorage();
        if (storage.folder case final folder?) log.startFile(folder);
        await ref.read(backupCacheProvider).initialize();
        await ref.read(settingsProvider.notifier).initializeSettings();
        _applyUiPrefs(ref);
        directoriesNotifier.initializeDirectories();
        if (!context.mounted) return;

        // Must not delay the start
        if (ref.read(settingsProvider).checkForUpdatesOnStart &&
            !hasCheckedForUpdates.value) {
          hasCheckedForUpdates.value = true;
          unawaited(_showNewVersion(Navigator.of(context),
              ref.read(downloadProvider.notifier).dio, log, isClosed.future));
        }

        final modsDir = ref.read(directoriesProvider).modsDir;
        final savesDir = ref.read(directoriesProvider).savesDir;

        final modsDirExists = await Directory(modsDir).exists();
        final savesDirExists = await Directory(savesDir).exists();

        if (modsDirExists && savesDirExists) {
          await loaderNotifier.loadApp(
            () => Navigator.of(context).pushReplacementNamed('/vault'),
          );
        } else {
          initialModsDirExists.value = modsDirExists;
          initialSavesDirExists.value = savesDirExists;
          showSelectDirectories.value = true;
        }
      } catch (e, stack) {
        log.addError('The start failed: $e\n$stack');
        if (context.mounted) startError.value = e;
      } finally {
        if (context.mounted) isStarting.value = false;
      }
    }

    useEffect(() {
      WidgetsBinding.instance.addPostFrameCallback((_) => start());
      return isClosed.complete;
    }, []);

    final error = isStarting.value ? null : startError.value ?? modsError;

    return SafeArea(
      child: Scaffold(
        body: Center(
          child: error != null
              ? ErrorMessage(e: error, onRetry: start)
              : !showSelectDirectories.value
                  ? MessageProgressIndicator(message: loadingMessage)
                  : SelectDirectoriesWidget(
                      initialModsDirExists: initialModsDirExists.value,
                      initialSavesDirExists: initialSavesDirExists.value,
                    ),
        ),
      ),
    );
  }
}

/// Small delay as a workaround for Windows Release issue
Future<void> _maximizeWindow(LogNotifier log) async {
  await Future.delayed(const Duration(milliseconds: 100));
  try {
    if (await windowManager.isMaximizable() &&
        !await windowManager.isMaximized()) {
      await windowManager.maximize();
    }
  } catch (e) {
    log.addWarning('The window could not be maximized: $e');
  }
}

/// Shows a dialog if there is a new version, but not before the splash page is
/// closed: the next page would replace the dialog instead of the splash page.
Future<void> _showNewVersion(NavigatorState navigator, Dio dio, LogNotifier log,
    Future<void> splashPageClosed) async {
  try {
    final newVersion = await checkForUpdatesOnGitHub(dio);
    if (newVersion == null) return;

    final packageInfo = await PackageInfo.fromPlatform();
    await splashPageClosed;
    if (!navigator.mounted) return;
    await showDownloadLatestVersionDialog(
        navigator.context, packageInfo.version, newVersion);
  } catch (e) {
    log.addWarning(
        'Could not check for updates: ${describeRequestError(e)}');
  }
}

/// Re-applies saved UI preferences after storage has been initialized.
/// Providers start with defaults before storage is ready; this syncs them.
void _applyUiPrefs(WidgetRef ref) {
  final s = ref.read(storageProvider);

  final theme = s.getUiPref(Storage.appThemeIdKey);
  if (theme != null) {
    ref.read(appThemeProvider.notifier).setTheme(
      AppThemeId.values.firstWhere((e) => e.name == theme,
          orElse: () => AppThemeId.purpleDark),
    );
  }

  final height = s.getUiPref(Storage.logPanelHeightKey);
  if (height != null) {
    ref.read(logPanelHeightProvider.notifier).set(
        double.tryParse(height) ?? 280.0);
  }

  final style = s.getUiPref(Storage.modListStyleKey);
  if (style != null) {
    ref.read(modListStyleProvider.notifier).set(
      ModListStyle.values.firstWhere((e) => e.name == style,
          orElse: () => ModListStyle.richRows),
    );
  }

  final density = s.getUiPref(Storage.modListDensityKey);
  if (density != null) {
    ref.read(modListDensityProvider.notifier).set(
      ModListDensity.values.firstWhere((e) => e.name == density,
          orElse: () => ModListDensity.defaultDensity),
    );
  }
}
