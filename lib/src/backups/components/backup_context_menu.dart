import 'package:flutter/material.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart'
    show ProviderScope, WidgetRef;
import 'package:path/path.dart' as p;
import 'package:tts_mod_vault/src/state/backup/models/existing_backup_model.dart'
    show ExistingBackup;
import 'package:tts_mod_vault/src/state/provider.dart'
    show appThemeDataProvider, bulkActionsProvider, existingBackupsProvider;
import 'package:tts_mod_vault/src/utils/dialogs.dart'
    show askAboutJsonConflict, copyToClipboard, showConfirmDialog, showSnackBar;
import 'package:tts_mod_vault/src/utils/menu_actions.dart'
    show isMenuActionBlocked;
import 'package:tts_mod_vault/src/utils/open_externally.dart'
    show openInFileExplorer;

void showBackupContextMenu(
  BuildContext context,
  WidgetRef ref,
  Offset position,
  ExistingBackup backup,
  bool hasMatchingMod,
) {
  final t = ProviderScope.containerOf(context).read(appThemeDataProvider);
  showMenu(
    context: context,
    color: Theme.of(context).scaffoldBackgroundColor,
    shape: RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(8),
      side: BorderSide(color: t.border, width: 2),
    ),
    position: RelativeRect.fromLTRB(
      position.dx,
      position.dy,
      position.dx,
      position.dy,
    ),
    items: [
      PopupMenuItem(
        value: 'import',
        child: Row(
          spacing: 8,
          children: [Icon(Icons.unarchive), Text('Import Backup')],
        ),
      ),
      PopupMenuItem(
        value: 'openInExplorer',
        child: Row(
          spacing: 8,
          children: [Icon(Icons.folder_open), Text('Open in File Explorer')],
        ),
      ),
      PopupMenuItem(
        value: 'copyFilename',
        child: Row(
          spacing: 8,
          children: [Icon(Icons.file_copy), Text('Copy Filename')],
        ),
      ),
      PopupMenuItem(
        value: 'delete',
        child: Row(
          spacing: 8,
          children: [Icon(Icons.delete), Text('Delete')],
        ),
      ),
    ],
  ).then((value) async {
    if (value != null &&
        context.mounted &&
        !isMenuActionBlocked(context, ref, value)) {
      switch (value) {
        case 'import':
          await ref.read(bulkActionsProvider.notifier).importBackups(
                filePath: backup.filepath,
                targetJsonDir: backup.matchingModFilepath != null
                    ? p.dirname(backup.matchingModFilepath!)
                    : null,
                onJsonConflict: askAboutJsonConflict(context),
              );
          break;

        case 'openInExplorer':
          openInFileExplorer(backup.filepath);
          break;

        case 'copyFilename':
          if (context.mounted) {
            copyToClipboard(
              context,
              p.basenameWithoutExtension(backup.filename),
            );
          }
          break;

        case 'delete':
          if (context.mounted) {
            showConfirmDialog(
              context,
              'Are you sure you want to delete this backup?\n\n${backup.filename}',
              () async {
                try {
                  final backupName = backup.filename;

                  await ref
                      .read(existingBackupsProvider.notifier)
                      .deleteBackup(backup);

                  if (context.mounted) {
                    showSnackBar(context, '$backupName deleted successfully');
                  }
                } catch (e) {
                  if (context.mounted) {
                    showSnackBar(context, 'Failed to delete backup: $e');
                  }
                }
              },
            );
          }
          break;

        default:
          break;
      }
    }
  });
}
