import 'dart:io' show File;
import 'dart:ui' show ImageFilter;

import 'package:flutter/material.dart';
import 'package:flutter_hooks/flutter_hooks.dart' show useState;
import 'package:hooks_riverpod/hooks_riverpod.dart'
    show HookConsumerWidget, WidgetRef;
import 'package:tts_mod_vault/src/mods/components/replace_url_dialog.dart'
    show showReplaceUrlDialog;
import 'package:tts_mod_vault/src/mods/components/shared_asset_helpers.dart'
    show
        buildSharedAssetSummary,
        findModsSharingAsset,
        showSharedAssetDialog;
import 'package:tts_mod_vault/src/mods/enums/context_menu_action_enum.dart'
    show ContextMenuActionEnum;
import 'package:tts_mod_vault/src/state/asset/models/asset_model.dart'
    show Asset;
import 'package:tts_mod_vault/src/state/enums/asset_type_enum.dart'
    show AssetTypeEnum;
import 'package:tts_mod_vault/src/state/provider.dart'
    show
        appThemeDataProvider,
        selectedModProvider,
        downloadProvider,
        deleteAssetsProvider,
        modsProvider;
import 'package:tts_mod_vault/src/utils.dart'
    show
        copyToClipboard,
        getFileNameFromPath,
        openFile,
        openInFileExplorer,
        openUrl,
        showSnackBar,
        getFileNameFromURL,
        isMenuActionBlocked;

const _imageHeight = 256.0;

class ImagesViewerGridCard extends HookConsumerWidget {
  final Asset asset;

  const ImagesViewerGridCard({super.key, required this.asset});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = ref.watch(appThemeDataProvider);
    void showImagesViewerGridCardContextMenu(
      BuildContext context,
      WidgetRef ref,
      Offset position,
      Asset asset,
    ) {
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
            value: ContextMenuActionEnum.openFile,
            child: Row(
              spacing: 8,
              children: [
                Icon(Icons.file_open),
                Text('Open File'),
              ],
            ),
          ),
          PopupMenuItem(
            value: ContextMenuActionEnum.openInExplorer,
            child: Row(
              spacing: 8,
              children: [
                Icon(Icons.folder_open),
                Text('Open in File Explorer'),
              ],
            ),
          ),
          PopupMenuItem(
            value: ContextMenuActionEnum.openInBrowser,
            child: Row(
              spacing: 8,
              children: [
                Icon(Icons.open_in_browser),
                Text('Open URL in Browser'),
              ],
            ),
          ),
          PopupMenuItem(
            value: ContextMenuActionEnum.checkUrl,
            child: Row(
              spacing: 8,
              children: [
                Icon(Icons.link),
                Text('Check if invalid'),
              ],
            ),
          ),
          PopupMenuItem(
            value: ContextMenuActionEnum.checkShared,
            child: Row(
              spacing: 8,
              children: [
                Icon(Icons.share),
                Text('Check if shared'),
              ],
            ),
          ),
          PopupMenuItem(
            value: ContextMenuActionEnum.copyUrl,
            child: Row(
              spacing: 8,
              children: [
                Icon(Icons.copy),
                Text('Copy URL'),
              ],
            ),
          ),
          PopupMenuItem(
            value: ContextMenuActionEnum.copyFilename,
            child: Row(
              spacing: 8,
              children: [
                Icon(Icons.file_copy),
                Text('Copy Filename'),
              ],
            ),
          ),
          PopupMenuItem(
            value: ContextMenuActionEnum.deleteAsset,
            child: Row(
              spacing: 8,
              children: [
                Icon(Icons.delete),
                Text('Delete asset file'),
              ],
            ),
          ),
          PopupMenuItem(
            value: ContextMenuActionEnum.replaceUrl,
            child: Row(
              spacing: 8,
              children: [
                Icon(Icons.find_replace),
                Text('Replace URL'),
              ],
            ),
          ),
        ],
      ).then((value) async {
        if (value != null &&
            context.mounted &&
            !isMenuActionBlocked(context, ref, value)) {
          switch (value) {
            case ContextMenuActionEnum.openInBrowser:
              openUrl(asset.url);
              break;

            case ContextMenuActionEnum.openInExplorer:
              if (asset.filePath != null && asset.filePath!.isNotEmpty) {
                openInFileExplorer(asset.filePath!);
              }
              break;

            case ContextMenuActionEnum.openFile:
              if (context.mounted &&
                  asset.filePath != null &&
                  asset.filePath!.isNotEmpty) {
                openFile(context, asset.filePath!);
              }
              break;

            case ContextMenuActionEnum.copyUrl:
              if (context.mounted) {
                copyToClipboard(context, asset.url);
              }
              break;

            case ContextMenuActionEnum.copyFilename:
              if (context.mounted) {
                copyToClipboard(
                  context,
                  getFileNameFromPath(asset.filePath ?? ''),
                );
              }
              break;

            case ContextMenuActionEnum.replaceUrl:
              final mod = ref.read(selectedModProvider);
              if (context.mounted && mod != null) {
                showReplaceUrlDialog(
                    context, ref, asset, AssetTypeEnum.image, mod);
              }
              break;

            case ContextMenuActionEnum.checkUrl:
              if (!context.mounted) break;

              final isLive = await ref
                  .read(downloadProvider.notifier)
                  .isUrlLive(asset.url);

              if (!context.mounted) break;
              showSnackBar(
                  context, isLive ? 'URL is valid' : 'URL is not valid');
              break;

            case ContextMenuActionEnum.checkShared:
              final selectedMod = ref.read(selectedModProvider);
              if (selectedMod == null || !context.mounted) break;

              final sharingMods = await findModsSharingAsset(
                  context, ref, asset.url, selectedMod);
              if (sharingMods == null) break;

              if (!context.mounted) break;
              if (sharingMods.isEmpty) {
                showSnackBar(context, 'Asset is not shared with other mods');
              } else {
                showSharedAssetDialog(context, sharingMods);
              }
              break;

            case ContextMenuActionEnum.deleteAsset:
              final selectedMod = ref.read(selectedModProvider);
              if (selectedMod == null || !context.mounted) break;

              final sharingMods = await findModsSharingAsset(
                  context, ref, asset.url, selectedMod);
              if (sharingMods == null) break;

              final isShared = sharingMods.isNotEmpty;
              if (!context.mounted) break;
              final confirmed = await showDialog<bool>(
                context: context,
                builder: (dialogContext) => BackdropFilter(
                  filter: ImageFilter.blur(sigmaX: 2, sigmaY: 2),
                  child: AlertDialog(
                    title: Text(isShared
                        ? 'Delete shared asset file'
                        : 'Delete asset file'),
                    content: Text(isShared
                        ? '${buildSharedAssetSummary(sharingMods)}\n\nDelete anyway?'
                        : 'Are you sure you want to delete this file?\n\n${getFileNameFromURL(asset.url)}'),
                    actions: [
                      if (isShared)
                        ElevatedButton(
                          onPressed: () =>
                              showSharedAssetDialog(dialogContext, sharingMods),
                          child: const Text('View Details'),
                        ),
                      ElevatedButton(
                        onPressed: () => Navigator.of(dialogContext).pop(false),
                        child: const Text('Cancel'),
                      ),
                      ElevatedButton.icon(
                        onPressed: () => Navigator.of(dialogContext).pop(true),
                        icon: Icon(Icons.delete),
                        label: const Text('Delete'),
                      ),
                    ],
                  ),
                ),
              );
              if (confirmed != true || !context.mounted) break;

              final modsNotifier = ref.read(modsProvider.notifier);
              final deleted = await ref
                  .read(deleteAssetsProvider.notifier)
                  .deleteSingleAsset(asset.filePath, AssetTypeEnum.image);

              if (deleted) {
                await modsNotifier.updateSelectedMod(selectedMod);
                final filename = getFileNameFromURL(asset.url);
                await modsNotifier.refreshModsWithSharedAssets({filename},
                    excludeJsonFilePath: selectedMod.jsonFilePath);
              }
              if (!context.mounted) break;
              showSnackBar(
                  context, deleted ? 'File deleted' : 'Failed to delete file');
              break;

            default:
              break;
          }
        }
      });
    }

    final isHovered = useState(false);
    return Stack(
      children: [
        Image.file(
          File(asset.filePath!),
          height: _imageHeight,
          // Decode at the size that is shown, some images are very large
          cacheHeight: (_imageHeight * MediaQuery.devicePixelRatioOf(context))
              .round(),
          fit: BoxFit.contain,
          errorBuilder: (context, error, stackTrace) {
            return Container(
              color: t.background,
              child: Center(
                  child: Text(
                'Failed to load image',
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: t.textPrimary,
                  fontSize: 24,
                ),
              )),
            );
          },
        ),
        GestureDetector(
          onTapUp: (details) => showImagesViewerGridCardContextMenu(
              context, ref, details.globalPosition, asset),
          onDoubleTap: () {
            if (asset.filePath != null && asset.filePath!.isNotEmpty) {
              openFile(context, asset.filePath!);
            }
          },
          onSecondaryTapUp: (details) => showImagesViewerGridCardContextMenu(
              context, ref, details.globalPosition, asset),
          child: MouseRegion(
            onEnter: (event) => isHovered.value = true,
            onExit: (event) => isHovered.value = false,
            child: AnimatedContainer(
              duration: Duration(milliseconds: 150),
              decoration: BoxDecoration(
                border: Border.all(
                  width: 4,
                  color: isHovered.value ? t.borderHighlight : Colors.transparent,
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}
