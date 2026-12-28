import 'dart:ui' show ImageFilter;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show Clipboard, ClipboardData;
import 'package:hooks_riverpod/hooks_riverpod.dart' show ProviderScope;
import 'package:tts_mod_vault/src/state/backup/import_backup.dart'
    show JsonConflictChoice, JsonConflictHandler, JsonImportConflict;
import 'package:tts_mod_vault/src/state/provider.dart'
    show appThemeDataProvider;
import 'package:tts_mod_vault/src/ui/ui.dart' show AppTooltip;
import 'package:tts_mod_vault/src/utils/timestamps.dart' show formatTimestamp;

void showSnackBar(BuildContext context, String message, {Duration? duration}) {
  final snackBar = SnackBar(
    content: Text(
      message,
      style: TextStyle(fontSize: 20),
    ),
    showCloseIcon: false,
    duration: duration ?? const Duration(milliseconds: 4000),
  );

  ScaffoldMessenger.of(context).showSnackBar(snackBar);
}

void showConfirmDialog(
  BuildContext context,
  String contentMessage,
  VoidCallback onConfirm, [
  VoidCallback? onCancel,
]) async {
  final result = await showDialog<String>(
    context: context,
    builder: (BuildContext context) {
      return BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 2, sigmaY: 2),
        child: AlertDialog(
          content: Text(
            contentMessage,
            style: TextStyle(fontSize: 16),
          ),
          actions: [
            ElevatedButton(
              onPressed: () => Navigator.of(context).pop('cancel'),
              child: const Text('Cancel'),
            ),
            ElevatedButton(
              onPressed: () => Navigator.of(context).pop('confirm'),
              child: const Text('Confirm'),
            ),
          ],
        ),
      );
    },
  );

  switch (result) {
    case 'confirm':
      Future.delayed(kThemeChangeDuration, () => onConfirm());
      break;
    case 'cancel':
    case null:
    default:
      if (onCancel != null) {
        onCancel();
      }
      break;
  }
}

void showBackupConfirmDialog(
  BuildContext context,
  String contentMessage,
  VoidCallback onConfirm,
  VoidCallback onSelectFolder,
) async {
  final result = await showDialog<String>(
    context: context,
    builder: (BuildContext context) {
      return BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 2, sigmaY: 2),
        child: AlertDialog(
          content: Text(contentMessage),
          actions: [
            ElevatedButton(
              onPressed: () => Navigator.of(context).pop('cancel'),
              child: const Text('Cancel'),
            ),
            ElevatedButton.icon(
              onPressed: () => Navigator.of(context).pop('selectFolder'),
              icon: Icon(Icons.folder),
              label: const Text('Select new folder'),
            ),
            ElevatedButton.icon(
              onPressed: () => Navigator.of(context).pop('replace'),
              icon: Icon(Icons.archive),
              label: const Text('Replace'),
            ),
          ],
        ),
      );
    },
  );

  switch (result) {
    case 'replace':
      Future.delayed(kThemeChangeDuration, () => onConfirm());
      break;

    case 'selectFolder':
      onSelectFolder();
      break;

    case 'cancel':
    case null:
    default:
      break;
  }
}

/// Asks the user with [showJsonConflictDialog]. This also works when the widget
/// with [context] is gone by then, for example because the tab was changed.
JsonConflictHandler askAboutJsonConflict(BuildContext context) {
  final navigator = Navigator.of(context);
  return (conflict) async => navigator.mounted
      ? await showJsonConflictDialog(navigator.context, conflict)
      : JsonConflictChoice.cancel;
}

/// Shown when an imported backup's JSON is OLDER than the local (already
/// imported) JSON file. Lets the user choose which file to keep.
Future<JsonConflictChoice> showJsonConflictDialog(
  BuildContext context,
  JsonImportConflict conflict,
) async {
  final result = await showDialog<JsonConflictChoice>(
    context: context,
    barrierDismissible: true,
    builder: (BuildContext context) {
      return BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 2, sigmaY: 2),
        child: AlertDialog(
          title: const Text('Backup is older than your current file'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'The backup for "${conflict.jsonFileName}" contains an older '
                'version of the file than the one you currently have.\n\n'
                'Choose which file to keep:',
                style: const TextStyle(fontSize: 16),
              ),
              const SizedBox(height: 16),
              Text(
                'Your current file: '
                '${formatTimestamp(conflict.localDateTimeStamp) ?? 'N/A'}\n'
                '${conflict.existingAssetCount} asset files',
                style: const TextStyle(fontSize: 16),
              ),
              const SizedBox(height: 8),
              Text(
                'Backup file: '
                '${formatTimestamp(conflict.backupDateTimeStamp) ?? 'N/A'}\n'
                '${conflict.backupAssetCount} asset files',
                style: const TextStyle(fontSize: 16),
              ),
              const SizedBox(height: 16),
              Text(
                'Either way, the asset files from the backup will be imported — '
                'only the JSON file is affected by your choice.',
                style: TextStyle(
                  fontSize: 14,
                  fontStyle: FontStyle.italic,
                  color: Colors.white,
                ),
              ),
            ],
          ),
          actions: [
            ElevatedButton(
              onPressed: () =>
                  Navigator.of(context).pop(JsonConflictChoice.cancel),
              child: const Text('Cancel'),
            ),
            ElevatedButton.icon(
              onPressed: () =>
                  Navigator.of(context).pop(JsonConflictChoice.useBackup),
              icon: const Icon(Icons.unarchive),
              label: const Text('Use backup JSON file'),
            ),
            ElevatedButton.icon(
              onPressed: () =>
                  Navigator.of(context).pop(JsonConflictChoice.keepCurrent),
              icon: const Icon(Icons.shield),
              label: const Text('Keep current JSON file'),
            ),
          ],
        ),
      );
    },
  );

  return result ?? JsonConflictChoice.cancel;
}

Future<void> showConfirmDialogWithCheckbox(
  BuildContext context, {
  required String title,
  String message = "",
  required void Function(bool checkboxValue) onConfirm,
  required String checkboxLabel,
  required String checkboxInfoMessage,
  bool showWarning = false,
  String warningText = "",
}) async {
  bool checkboxValue = false;

  final result = await showDialog<Map<String, dynamic>>(
    context: context,
    builder: (BuildContext context) {
      return StatefulBuilder(
        builder: (context, setState) {
          return BackdropFilter(
            filter: ImageFilter.blur(sigmaX: 2, sigmaY: 2),
            child: AlertDialog(
              content: Column(
                spacing: 16,
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(title, style: TextStyle(fontSize: 18)),
                      if (showWarning)
                        AppTooltip(
                            message: warningText,
                            child: Icon(Icons.warning_amber_rounded, size: 32)),
                    ],
                  ),
                  if (message.isNotEmpty)
                    Text(
                      message,
                      style: TextStyle(fontSize: 16),
                    ),
                  Row(
                    spacing: 4,
                    children: [
                      Checkbox(
                        value: checkboxValue,
                        checkColor: ProviderScope.containerOf(context)
                            .read(appThemeDataProvider)
                            .surface,
                        activeColor: ProviderScope.containerOf(context)
                            .read(appThemeDataProvider)
                            .accent,
                        visualDensity: VisualDensity.compact,
                        onChanged: (value) {
                          setState(() {
                            checkboxValue = value ?? false;
                          });
                        },
                      ),
                      Text(
                        checkboxLabel,
                        style: TextStyle(fontSize: 16),
                      ),
                      AppTooltip(
                        message: checkboxInfoMessage,
                        child: Icon(
                          Icons.info_outline,
                          size: 26,
                        ),
                      )
                    ],
                  ),
                ],
              ),
              actions: [
                ElevatedButton(
                  onPressed: () => Navigator.of(context).pop({
                    'action': 'cancel',
                    'checkboxValue': checkboxValue,
                  }),
                  child: const Text('Cancel'),
                ),
                ElevatedButton(
                  onPressed: () => Navigator.of(context).pop({
                    'action': 'confirm',
                    'checkboxValue': checkboxValue,
                  }),
                  child: const Text('Confirm'),
                ),
              ],
            ),
          );
        },
      );
    },
  );

  if (result != null && result['action'] == 'confirm') {
    Future.delayed(
      kThemeChangeDuration,
      () => onConfirm(result['checkboxValue'] as bool),
    );
  }
}

Future<void> copyToClipboard(BuildContext context, String textToCopy,
    {bool showSnackBarAfterCopying = true}) async {
  await Clipboard.setData(ClipboardData(text: textToCopy));
  if (context.mounted && showSnackBarAfterCopying) {
    showSnackBar(
      context,
      '$textToCopy copied to clipboard',
    );
  }
}
