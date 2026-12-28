import 'package:flutter/material.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart'
    show ProviderScope, WidgetRef;
import 'package:path/path.dart' as p;
import 'package:tts_mod_vault/src/mods/components/save_as_mod_dialog.dart'
    show SaveAsModDialog;
import 'package:tts_mod_vault/src/mods/enums/context_menu_action_enum.dart'
    show ContextMenuActionEnum;
import 'package:tts_mod_vault/src/state/mods/mod_model.dart'
    show Mod, ModTypeEnum;
import 'package:tts_mod_vault/src/state/provider.dart'
    show
        actionInProgressProvider,
        appThemeDataProvider,
        bulkActionsProvider,
        downloadProvider,
        existingBackupsProvider,
        modsProvider;
import 'package:tts_mod_vault/src/utils/dialogs.dart'
    show
        askAboutJsonConflict,
        copyToClipboard,
        showConfirmDialog,
        showConfirmDialogWithCheckbox,
        showSnackBar;
import 'package:tts_mod_vault/src/utils/menu_actions.dart'
    show isMenuActionBlocked;
import 'package:tts_mod_vault/src/utils/open_externally.dart'
    show openInFileExplorer, openUrl;

void showModContextMenu(
  BuildContext context,
  WidgetRef ref,
  Offset position,
  Mod mod,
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
        value: ContextMenuActionEnum.openImagesViewer,
        child: Row(
          spacing: 8,
          children: [Icon(Icons.image), Text('View Images')],
        ),
      ),
      PopupMenuItem(
        value: ContextMenuActionEnum.openInExplorer,
        child: Row(
          spacing: 8,
          children: [Icon(Icons.folder_open), Text('Open in File Explorer')],
        ),
      ),
      if (mod.modType == ModTypeEnum.mod) ...[
        PopupMenuItem(
          value: ContextMenuActionEnum.openSteamWorkshopPage,
          child: Row(
            spacing: 8,
            children: [
              Icon(Icons.open_in_browser),
              Text('Open Steam Workshop page')
            ],
          ),
        ),
        PopupMenuItem(
          value: ContextMenuActionEnum.updateMod,
          child: Row(
            spacing: 8,
            children: [Icon(Icons.update), Text('Update from Steam Workshop')],
          ),
        ),
      ],
      if (mod.modType == ModTypeEnum.save)
        PopupMenuItem(
          value: ContextMenuActionEnum.saveAsMod,
          child: Row(
            spacing: 8,
            children: [Icon(Icons.drive_file_move), Text('Save as Mod')],
          ),
        ),
      PopupMenuItem(
        value: ContextMenuActionEnum.copySaveName,
        child: Row(
          spacing: 8,
          children: [Icon(Icons.content_copy), Text('Copy Name')],
        ),
      ),
      PopupMenuItem(
        value: ContextMenuActionEnum.copyFilename,
        child: Row(
          spacing: 8,
          children: [Icon(Icons.file_copy), Text('Copy Filename')],
        ),
      ),
      PopupMenuItem(
        value: ContextMenuActionEnum.deleteMod,
        child: Row(
          spacing: 8,
          children: [Icon(Icons.delete), Text('Delete')],
        ),
      ),
      if (mod.backup != null) ...[
        const PopupMenuItem(
          padding: EdgeInsets.zero,
          height: 1,
          child: Divider(height: 1),
        ),
        PopupMenuItem(
          value: 'importBackup',
          child: Row(
            spacing: 8,
            children: [Icon(Icons.unarchive), Text('Import Backup')],
          ),
        ),
        PopupMenuItem(
          value: 'openBackupInExplorer',
          child: Row(
            spacing: 8,
            children: [
              Icon(Icons.folder_open),
              Text('Open Backup in File Explorer')
            ],
          ),
        ),
        PopupMenuItem(
          value: 'copyBackupFilename',
          child: Row(
            spacing: 8,
            children: [Icon(Icons.file_copy), Text('Copy Backup Filename')],
          ),
        ),
        PopupMenuItem(
          value: 'deleteBackup',
          child: Row(
            spacing: 8,
            children: [Icon(Icons.delete), Text('Delete Backup')],
          ),
        ),
      ],
    ],
  ).then((value) async {
    if (value != null &&
        context.mounted &&
        !isMenuActionBlocked(context, ref, value)) {
      switch (value) {
        case 'importBackup':
          await ref.read(bulkActionsProvider.notifier).importBackups(
                filePath: mod.backup!.filepath,
                targetJsonDir: p.dirname(mod.jsonFilePath),
                onJsonConflict: askAboutJsonConflict(context),
              );
          break;

        case 'openBackupInExplorer':
          openInFileExplorer(mod.backup!.filepath);
          break;

        case 'copyBackupFilename':
          if (context.mounted) {
            copyToClipboard(
              context,
              p.basenameWithoutExtension(mod.backup!.filename),
            );
          }
          break;

        case 'deleteBackup':
          if (context.mounted) {
            showConfirmDialog(
              context,
              'Are you sure you want to delete this backup?\n\n${mod.backup!.filename}',
              () async {
                try {
                  final backupName = mod.backup!.filename;

                  await ref
                      .read(existingBackupsProvider.notifier)
                      .deleteBackup(mod.backup!);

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

        case ContextMenuActionEnum.openImagesViewer:
          if (context.mounted) {
            if (ref.read(actionInProgressProvider)) {
              showSnackBar(
                  context, "Finish your current action before viewing images");
              return;
            }

            Navigator.of(context).pushNamed('/images-viewer');
          }
          break;

        case ContextMenuActionEnum.openInExplorer:
          openInFileExplorer(mod.jsonFilePath);
          break;

        case ContextMenuActionEnum.openSteamWorkshopPage:
          openUrl(
              "https://steamcommunity.com/sharedfiles/filedetails/?id=${mod.jsonFileName}");
          break;

        case ContextMenuActionEnum.openBackupInExplorer:
          openInFileExplorer(mod.backup!.filepath);
          break;

        case ContextMenuActionEnum.saveAsMod:
          if (context.mounted) {
            showDialog(
              context: context,
              builder: (context) => SaveAsModDialog(save: mod),
            );
          }
          break;

        case ContextMenuActionEnum.copySaveName:
          if (context.mounted) {
            copyToClipboard(context, mod.saveName);
          }
          break;

        case ContextMenuActionEnum.copyFilename:
          if (context.mounted) {
            copyToClipboard(context, mod.jsonFileName);
          }
          break;

        case ContextMenuActionEnum.updateMod:
          if (context.mounted) {
            showConfirmDialogWithCheckbox(
              context,
              title: 'Update mod',
              message:
                  'Check for updates and download newer version from Steam Workshop',
              checkboxLabel: 'Force update',
              checkboxInfoMessage: 'Re-download mod even if already up to date',
              showWarning: true,
              warningText:
                  "This feature has been tested with various mods, however it's recommended to let\nTabletop Simulator handle updates for subscribed mods to avoid unexpected issues.",
              onConfirm: (forceUpdate) async {
                final result = await ref
                    .read(downloadProvider.notifier)
                    .downloadModUpdates(mods: [mod], forceUpdate: forceUpdate);

                if (context.mounted) {
                  String message = result.summaryMessage;

                  if (message.contains("NoSuchMethod")) {
                    message = "Mod is not available on the Workshop";
                  }
                  if (message.contains(
                      "type 'Null' is not a subtype of type 'int' in type cast")) {
                    message = "Mod is unlisted on the Workshop - cannot update";
                  }
                  showSnackBar(context, message);
                }
              },
            );
          }
          break;

        case ContextMenuActionEnum.backupSubmenu:
          if (context.mounted && mod.backup != null) {
            _showBackupSubmenu(context, ref, position, mod);
          }
          break;

        case ContextMenuActionEnum.deleteMod:
          if (context.mounted) {
            showConfirmDialog(
              context,
              'Are you sure you want to delete\n${mod.saveName}?',
              () async {
                try {
                  await ref.read(modsProvider.notifier).deleteMod(mod);
                  if (context.mounted) {
                    showSnackBar(
                        context, '${mod.saveName} deleted successfully');
                  }
                } catch (e) {
                  if (context.mounted) {
                    showSnackBar(context, 'Failed to delete mod: $e');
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

void _showBackupSubmenu(
  BuildContext context,
  WidgetRef ref,
  Offset parentPosition,
  Mod mod,
) {
  final t = ProviderScope.containerOf(context).read(appThemeDataProvider);
  // Calculate submenu position to the right of parent menu
  const double estimatedParentMenuWidth = 280.0;
  const double estimatedSubmenuWidth = 250.0;
  const double horizontalOffset = 10.0;

  // Get screen size for boundary detection
  final screenSize = MediaQuery.of(context).size;

  // Calculate desired position (to the right)
  double submenuX =
      parentPosition.dx + estimatedParentMenuWidth + horizontalOffset;

  // Check if submenu would go off-screen
  if (submenuX + estimatedSubmenuWidth > screenSize.width) {
    // Position to the left of parent menu instead
    submenuX = parentPosition.dx - estimatedSubmenuWidth - horizontalOffset;

    // Ensure it doesn't go off the left edge either
    if (submenuX < 0) {
      submenuX = 10;
    }
  }

  final submenuPosition = Offset(submenuX, parentPosition.dy);

  showMenu(
    context: context,
    color: Theme.of(context).scaffoldBackgroundColor,
    shape: RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(8),
      side: BorderSide(color: t.border, width: 2),
    ),
    position: RelativeRect.fromLTRB(
      submenuPosition.dx,
      submenuPosition.dy,
      submenuPosition.dx,
      submenuPosition.dy,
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
        mod.backup != null &&
        context.mounted &&
        !isMenuActionBlocked(context, ref, value)) {
      switch (value) {
        case 'import':
          await ref.read(bulkActionsProvider.notifier).importBackups(
                filePath: mod.backup!.filepath,
                targetJsonDir: p.dirname(mod.jsonFilePath),
                onJsonConflict: askAboutJsonConflict(context),
              );
          break;

        case 'openInExplorer':
          openInFileExplorer(mod.backup!.filepath);
          break;

        case 'copyFilename':
          if (context.mounted) {
            copyToClipboard(
              context,
              p.basenameWithoutExtension(mod.backup!.filename),
            );
          }
          break;

        case 'delete':
          if (context.mounted) {
            showConfirmDialog(
              context,
              'Are you sure you want to delete this backup?\n\n${mod.backup!.filename}',
              () async {
                try {
                  final backupName = mod.backup!.filename;

                  await ref
                      .read(existingBackupsProvider.notifier)
                      .deleteBackup(mod.backup!);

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
