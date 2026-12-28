import 'dart:convert' show json;
import 'dart:ui' show ImageFilter;

import 'package:dio/dio.dart' show Dio, Options, ResponseType;
import 'package:flutter/material.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart' show ProviderScope;
import 'package:package_info_plus/package_info_plus.dart' show PackageInfo;
import 'package:tts_mod_vault/src/state/download/http_client.dart'
    show describeRequestError;
import 'package:tts_mod_vault/src/state/provider.dart' show downloadProvider;
import 'package:tts_mod_vault/src/utils/dialogs.dart' show showSnackBar;
import 'package:tts_mod_vault/src/utils/links.dart'
    show getGitHubReleaseUrl, nexusModsDownloadPageUrl;
import 'package:tts_mod_vault/src/utils/open_externally.dart' show openUrl;
import 'package:tts_mod_vault/src/utils/version.dart' show isNewerVersion;

Future<void> showDownloadLatestVersionDialog(
  BuildContext context,
  String currentVersion,
  String latestVersion,
) async {
  final result = await showDialog<String>(
    context: context,
    builder: (BuildContext context) {
      return BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 2, sigmaY: 2),
        child: AlertDialog(
          content: Text(
            "Your version: $currentVersion\nLatest version: $latestVersion\n\nA new application version is available.\nWould you like to open the download page?",
          ),
          actions: [
            ElevatedButton(
              onPressed: () => Navigator.of(context).pop('cancel'),
              child: const Text('Cancel'),
            ),
            ElevatedButton(
              onPressed: () => Navigator.of(context).pop('nexusmods'),
              child: const Text('Nexus Mods'),
            ),
            ElevatedButton(
              onPressed: () => Navigator.of(context).pop('github'),
              child: const Text('GitHub'),
            ),
          ],
        ),
      );
    },
  );

  switch (result) {
    case 'nexusmods':
      Future.delayed(kThemeChangeDuration, () async {
        final result = await openUrl(nexusModsDownloadPageUrl);
        if (!result && context.mounted) {
          showSnackBar(context, "Failed to open: $nexusModsDownloadPageUrl");
        }
      });
      break;

    case 'github':
      Future.delayed(kThemeChangeDuration, () async {
        final url = getGitHubReleaseUrl(latestVersion);
        final result = await openUrl(url);
        if (!result && context.mounted) {
          showSnackBar(context, "Failed to open: $url");
        }
      });
      break;

    case 'cancel':
    case null:
    default:
      break;
  }
}

/// Returns the version of the latest release if it is newer than this one,
/// otherwise null. Throws if there is no usable answer.
Future<String?> checkForUpdatesOnGitHub(Dio dio) async {
  final response = await dio.get<String>(
    'https://api.github.com/repos/idontwantfame/TTS-Mod-Vault/releases/latest',
    options: Options(
      responseType: ResponseType.plain,
      receiveTimeout: const Duration(seconds: 15),
    ),
  );
  final release = json.decode(response.data!) as Map<String, dynamic>;
  final latestVersion =
      (release['tag_name'] as String).replaceFirst(RegExp('^v'), '');
  final packageInfo = await PackageInfo.fromPlatform();

  return isNewerVersion(packageInfo.version, latestVersion)
      ? latestVersion
      : null;
}

/// Checks for a new version and shows the result. Returns whether there is one.
Future<bool> checkForUpdatesAndTell(BuildContext context) async {
  final dio =
      ProviderScope.containerOf(context).read(downloadProvider.notifier).dio;
  try {
    final newVersion = await checkForUpdatesOnGitHub(dio);
    final packageInfo = await PackageInfo.fromPlatform();
    if (!context.mounted) return false;

    if (newVersion == null) {
      showSnackBar(context, 'No new updates found');
      return false;
    }
    await showDownloadLatestVersionDialog(
        context, packageInfo.version, newVersion);
    return true;
  } catch (e) {
    if (context.mounted) {
      showSnackBar(
          context, 'Could not check for updates: ${describeRequestError(e)}');
    }
    return false;
  }
}
