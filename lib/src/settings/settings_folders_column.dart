import 'package:file_picker/file_picker.dart' show FilePicker;
import 'package:flutter/material.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart'
    show ConsumerWidget, WidgetRef;
import 'package:path/path.dart' as path;
import 'package:tts_mod_vault/src/settings/editable_list.dart'
    show EditableStringList;
import 'package:tts_mod_vault/src/settings/section_header.dart'
    show SectionHeader;
import 'package:tts_mod_vault/src/state/directories/directories.dart'
    show DirectoriesNotifier;
import 'package:tts_mod_vault/src/state/provider.dart'
    show appThemeDataProvider;
import 'package:tts_mod_vault/src/ui/ui.dart' show AppTooltip;
import 'package:tts_mod_vault/src/utils.dart' show showSnackBar;

class SettingsFoldersColumn extends ConsumerWidget {
  const SettingsFoldersColumn({
    super.key,
    required this.modsDir,
    required this.directoriesNotifier,
    required this.savesDir,
    required this.backupsDir,
    required this.ignoredSubfolders,
    required this.allowCustomSavesFolder,
  });

  final ValueNotifier<String> modsDir;
  final DirectoriesNotifier directoriesNotifier;
  final ValueNotifier<String> savesDir;
  final ValueNotifier<String> backupsDir;
  final ValueNotifier<List<String>> ignoredSubfolders;
  final ValueNotifier<bool> allowCustomSavesFolder;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = ref.watch(appThemeDataProvider);
    return SingleChildScrollView(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            spacing: 4,
            children: [
              SectionHeader(title: "Mods Folder"),
              AppTooltip(
                message:
                    'All subfolders of the chosen folder are included\nData will be refreshed if saving changes to a folder',
                child: Icon(Icons.info_outline),
              ),
            ],
          ),
          Row(
            spacing: 8,
            children: [
              Expanded(
                child: Container(
                  padding: const EdgeInsets.all(4),
                  decoration: BoxDecoration(
                    border: Border.all(color: t.border),
                    borderRadius: BorderRadius.circular(4),
                    color: t.surfaceElevated,
                  ),
                  child: SelectableText(
                    modsDir.value,
                    style: TextStyle(color: t.textPrimary),
                  ),
                ),
              ),
              ElevatedButton(
                onPressed: () async {
                  String? ttsDir;
                  try {
                    ttsDir = await FilePicker.platform.getDirectoryPath(
                      lockParentWindow: true,
                    );
                  } catch (e) {
                    debugPrint("File picker error $e");
                    if (context.mounted) {
                      showSnackBar(context, "Failed to open file picker");
                      Navigator.pop(context);
                    }
                    return;
                  }

                  if (ttsDir == null) return;

                  if (!await directoriesNotifier.isModsDirectoryValid(
                      ttsDir, false)) {
                    if (context.mounted) {
                      showSnackBar(context, 'Invalid Mods folder');
                    }
                  } else {
                    modsDir.value = ttsDir.endsWith('Mods')
                        ? ttsDir
                        : path.join(ttsDir, 'Mods');
                  }
                },
                child: const Text('Select'),
              ),
            ],
          ),
          SizedBox(height: 16),
          Row(
            spacing: 4,
            children: [
              SectionHeader(title: "Saves Folder"),
              AppTooltip(
                message:
                    'All subfolders of the chosen folder are included\nData will be refreshed if saving changes to a folder',
                child: Icon(Icons.info_outline),
              ),
            ],
          ),
          Row(
            spacing: 8,
            children: [
              Expanded(
                child: Container(
                  padding: const EdgeInsets.all(4),
                  decoration: BoxDecoration(
                    border: Border.all(color: t.border),
                    borderRadius: BorderRadius.circular(4),
                    color: t.surfaceElevated,
                  ),
                  child: SelectableText(
                    savesDir.value,
                    style: TextStyle(color: t.textPrimary),
                  ),
                ),
              ),
              ElevatedButton(
                onPressed: () async {
                  String? ttsDir;
                  try {
                    ttsDir = await FilePicker.platform.getDirectoryPath(
                      lockParentWindow: true,
                    );
                  } catch (e) {
                    debugPrint("File picker error $e");
                    if (context.mounted) {
                      showSnackBar(context, "Failed to open file picker");
                      Navigator.pop(context);
                    }
                    return;
                  }

                  if (ttsDir == null) return;

                  if (allowCustomSavesFolder.value) {
                    savesDir.value = ttsDir;
                  } else if (!await directoriesNotifier.isSavesDirectoryValid(
                      ttsDir, false)) {
                    if (context.mounted) {
                      showSnackBar(context, 'Invalid Saves folder');
                    }
                  } else {
                    savesDir.value = ttsDir.endsWith('Saves')
                        ? ttsDir
                        : path.join(ttsDir, 'Saves');
                  }
                },
                child: const Text('Select'),
              ),
            ],
          ),
          CheckboxListTile(
            title: Row(
              spacing: 4,
              children: [
                const Text('Allow custom Saves folder path'),
                AppTooltip(
                  message:
                      'When enabled, the Saves folder is not required to be named "Saves"',
                  child: Icon(Icons.info_outline),
                ),
              ],
            ),
            value: allowCustomSavesFolder.value,
            checkColor: t.surface,
            activeColor: t.accent,
            contentPadding: EdgeInsets.zero,
            onChanged: (value) {
              allowCustomSavesFolder.value =
                  value ?? allowCustomSavesFolder.value;
            },
          ),
          SizedBox(height: 16),
          Row(
            spacing: 4,
            children: [
              SectionHeader(title: "Backups Folder"),
              AppTooltip(
                message:
                    'Backup Folder is required for Backup State feature to work after a restart or data refresh\nData will be refreshed if saving changes to a folder',
                child: Icon(Icons.info_outline),
              ),
            ],
          ),
          Row(
            spacing: 8,
            children: [
              Expanded(
                child: Container(
                  padding: const EdgeInsets.all(4),
                  decoration: BoxDecoration(
                    border: Border.all(color: t.border),
                    borderRadius: BorderRadius.circular(4),
                    color: t.surfaceElevated,
                  ),
                  child: SelectableText(
                    backupsDir.value,
                    style: TextStyle(color: t.textPrimary),
                  ),
                ),
              ),
              ElevatedButton(
                onPressed: () async {
                  String? dir;
                  try {
                    dir = await FilePicker.platform.getDirectoryPath(
                      lockParentWindow: true,
                    );
                  } catch (e) {
                    debugPrint("File picker error $e");
                    if (context.mounted) {
                      showSnackBar(context, "Failed to open file picker");
                      Navigator.pop(context);
                    }
                    return;
                  }

                  if (dir != null) {
                    backupsDir.value = dir;
                  }
                },
                child: const Text('Select'),
              ),
              ElevatedButton(
                onPressed: () {
                  backupsDir.value = '';
                },
                child: const Text('Reset'),
              ),
            ],
          ),
          SizedBox(height: 16),
          EditableStringList(
            title: 'Excluded subfolders',
            tooltipMessage:
                'Subfolders inside Mods, Saves, and Saved Objects listed here will not be processed\nManual refresh of data is needed after saving changes\nNames are case-sensitive',
            values: ignoredSubfolders.value,
            addLabel: 'Add subfolder name',
            onChanged: (list) => ignoredSubfolders.value = list,
          ),
        ],
      ),
    );
  }
}
