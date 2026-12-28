import 'package:file_picker/file_picker.dart'
    show FilePicker, FilePickerResult, FileType;
import 'package:flutter/material.dart';
import 'package:flutter_hooks/flutter_hooks.dart' show useState;
import 'package:hooks_riverpod/hooks_riverpod.dart'
    show HookConsumerWidget, WidgetRef;
import 'package:path/path.dart' as path;
import 'package:tts_mod_vault/src/state/mods/mod_model.dart' show ModTypeEnum;
import 'package:tts_mod_vault/src/state/provider.dart' show appThemeDataProvider, directoriesProvider;
import 'package:tts_mod_vault/src/utils.dart' show showSnackBar;
import 'package:tts_mod_vault/src/ui/ui.dart'
    show AppDialog, AppButton, AppButtonVariant;

class ImportJsonDialog extends HookConsumerWidget {
  final Function(
    String jsonFilePath,
    String destinationFolder,
    ModTypeEnum modType,
    String? pngFilePath,
  ) onConfirm;

  const ImportJsonDialog({
    super.key,
    required this.onConfirm,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final workshopDir = ref.watch(directoriesProvider).workshopDir;
    final t = ref.watch(appThemeDataProvider);
    final savesDir = ref.watch(directoriesProvider).savesDir;
    final savedObjectsDir = ref.watch(directoriesProvider).savedObjectsDir;

    final jsonFile = useState<FilePickerResult?>(null);
    final pngFile = useState<FilePickerResult?>(null);
    final folderPath = useState(workshopDir);
    final modType = useState(ModTypeEnum.mod);

    return AppDialog(
      width: 700,
      content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: 8,
            children: [
              const Text(
                'Import JSON',
                style: TextStyle(fontSize: 20, fontWeight: FontWeight.w500),
              ),
              Row(
                children: [
                  Text(
                    'JSON filepath: ${jsonFile.value != null ? jsonFile.value!.files.single.name : ''}',
                    style: const TextStyle(fontSize: 16),
                  ),
                  Spacer(),
                ],
              ),
              AppButton(
                label: 'Select JSON',
                onPressed: () async {
                  try {
                    final result = await FilePicker.platform.pickFiles(
                      type: FileType.custom,
                      lockParentWindow: true,
                      allowedExtensions: ['json'],
                      allowMultiple: false,
                    );
                    if (result != null && result.files.isNotEmpty) {
                      jsonFile.value = result;
                    }
                  } catch (e) {
                    if (context.mounted) showSnackBar(context, e.toString());
                  }
                },
                icon: const Icon(Icons.file_open),
              ),
              Row(
                children: [
                  Text(
                    'Image filepath: ${pngFile.value != null ? pngFile.value!.files.single.name : ''}',
                    style: const TextStyle(fontSize: 16),
                  ),
                  if (pngFile.value != null)
                    IconButton(
                      icon: const Icon(Icons.clear),
                      onPressed: () => pngFile.value = null,
                      tooltip: 'Clear selection',
                    ),
                  Spacer(),
                ],
              ),
              AppButton(
                label: 'Select Image (Optional)',
                onPressed: () async {
                  try {
                    final result = await FilePicker.platform.pickFiles(
                      type: FileType.custom,
                      lockParentWindow: true,
                      allowedExtensions: ['png'],
                      allowMultiple: false,
                    );
                    if (result != null && result.files.isNotEmpty) {
                      pngFile.value = result;
                    }
                  } catch (e) {
                    if (context.mounted) showSnackBar(context, e.toString());
                  }
                },
                icon: const Icon(Icons.image),
              ),
              if (jsonFile.value != null && pngFile.value != null)
                Text(
                  'Will be saved as: ${path.basenameWithoutExtension(jsonFile.value!.files.single.name)}.png',
                  style: TextStyle(fontSize: 14, fontStyle: FontStyle.italic),
                ),
              // const Divider(),
              Row(
                spacing: 8,
                children: [
                  Text(
                    'Type:',
                    style: TextStyle(fontSize: 16),
                  ),
                  DropdownButton<ModTypeEnum>(
                    value: modType.value,
                    dropdownColor: t.surface,
                    style: TextStyle(color: t.textPrimary),
                    underline: Container(
                      height: 2,
                      color: t.border,
                    ),
                    focusColor: Colors.transparent,
                    selectedItemBuilder: (BuildContext context) {
                      return ModTypeEnum.values.map<Widget>((item) {
                        return Container(
                          alignment: Alignment.centerLeft,
                          child: Text(
                            item.label.toUpperCase(),
                            style: TextStyle(color: t.textPrimary),
                          ),
                        );
                      }).toList();
                    },
                    items: ModTypeEnum.values.map((type) {
                      return DropdownMenuItem<ModTypeEnum>(
                        value: type,
                        child: Text(
                          type.label.toUpperCase(),
                          style: TextStyle(color: t.textPrimary),
                        ),
                      );
                    }).toList(),
                    onChanged: (ModTypeEnum? newValue) {
                      if (newValue != null) {
                        modType.value = newValue;

                        switch (newValue) {
                          case ModTypeEnum.mod:
                            folderPath.value = workshopDir;
                            break;
                          case ModTypeEnum.save:
                            folderPath.value = savesDir;
                            break;
                          case ModTypeEnum.savedObject:
                            folderPath.value = savedObjectsDir;
                            break;
                        }
                      }
                    },
                  ),
                ],
              ),
              Text(
                'Import to: ${folderPath.value}',
                style: const TextStyle(fontSize: 16),
              ),
            ],
          ),
      actions: [
        AppButton(
          label: 'Select folder',
          onPressed: () async {
            try {
              final initialFolder = folderPath.value;
              final normalizedPath = path.normalize(initialFolder);
              final folder = await FilePicker.platform.getDirectoryPath(
                lockParentWindow: true,
                initialDirectory: normalizedPath,
              );
              if (folder != null) {
                folderPath.value = folder;
              }
            } catch (e) {
              if (context.mounted) showSnackBar(context, e.toString());
            }
          },
          icon: const Icon(Icons.folder),
        ),
        const Spacer(),
        AppButton(
          label: 'Cancel',
          onPressed: () => Navigator.pop(context),
          variant: AppButtonVariant.secondary,
        ),
        AppButton(
          label: 'Import',
          onPressed: () {
            if (jsonFile.value == null || folderPath.value.isEmpty) {
              return;
            }

            // Before [onConfirm], because that can show another dialog
            Navigator.pop(context);
            final filePath = jsonFile.value!.files.single.path!;
            onConfirm.call(
              filePath,
              folderPath.value,
              modType.value,
              pngFile.value?.files.single.path,
            );
          },
          icon: const Icon(Icons.upload_file),
          variant: AppButtonVariant.primary,
        ),
      ],
    );
  }
}
