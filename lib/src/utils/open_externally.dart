import 'dart:io' show Directory, Platform, Process;

import 'package:flutter/material.dart';
import 'package:open_filex/open_filex.dart' show OpenFilex;
import 'package:path/path.dart' as p;
import 'package:tts_mod_vault/src/utils/asset_file_types.dart' show isAssetFile;
import 'package:tts_mod_vault/src/utils/dialogs.dart' show showSnackBar;
import 'package:url_launcher/url_launcher.dart'
    show LaunchMode, canLaunchUrl, launchUrl;

Future<void> openInFileExplorer(String filePath) async {
  final normalizedPath = p.normalize(filePath);

  try {
    if (Platform.isWindows) {
      await Process.run('explorer.exe', ['/select,', normalizedPath]);
    } else if (Platform.isMacOS) {
      await Process.run('open', ['-R', normalizedPath]);
    } else if (Platform.isLinux) {
      final directory = Directory(p.dirname(normalizedPath));
      await Process.run('xdg-open', [directory.path]);
    }
  } catch (e) {
    debugPrint('Error opening file in explorer: $e');
  }
}

/// Opens an asset with the system's default program for its type. Files of other
/// types are refused, because opening them could start a program.
Future<void> openFile(BuildContext context, String filePath) async {
  if (!isAssetFile(filePath)) {
    showSnackBar(
        context, 'Files of this type are not opened: ${p.basename(filePath)}');
    return;
  }

  try {
    await OpenFilex.open(p.normalize(filePath));
  } catch (e) {
    if (context.mounted) showSnackBar(context, 'Could not open the file: $e');
  }
}

Future<bool> openUrl(String url) async {
  try {
    if (url.isEmpty) return false;

    // URLs without a scheme (e.g. "example.com/path") parse as relative URIs
    // which url_launcher cannot open. Default to https.
    final schemeUrl = url.startsWith('http://') || url.startsWith('https://')
        ? url
        : 'https://$url';

    final Uri uri = Uri.parse(schemeUrl);

    if (await canLaunchUrl(uri)) {
      await launchUrl(uri, mode: LaunchMode.externalApplication);
      return true;
    }
    return false;
  } catch (e) {
    debugPrint('openUrl error: $e');
    return false;
  }
}
