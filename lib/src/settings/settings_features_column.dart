import 'package:flutter/material.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart'
    show ConsumerWidget, WidgetRef;
import 'package:tts_mod_vault/src/state/provider.dart'
    show appThemeDataProvider;
import 'package:tts_mod_vault/src/ui/ui.dart' show AppTooltip;

class SettingsFeaturesColumn extends ConsumerWidget {
  const SettingsFeaturesColumn({
    super.key,
    required this.checkForUpdatesOnStartBox,
    required this.showSavedObjects,
    required this.showBackupState,
    required this.forceBackupJsonFilename,
    required this.ignoreAudioAssets,
  });

  final ValueNotifier<bool> checkForUpdatesOnStartBox;
  final ValueNotifier<bool> showSavedObjects;
  final ValueNotifier<bool> showBackupState;
  final ValueNotifier<bool> forceBackupJsonFilename;
  final ValueNotifier<bool> ignoreAudioAssets;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = ref.watch(appThemeDataProvider);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        CheckboxListTile(
          title: const Text('Check for updates on start'),
          value: checkForUpdatesOnStartBox.value,
          checkColor: t.surface,
          activeColor: t.accent,
          contentPadding: EdgeInsets.all(0),
          onChanged: (value) {
            checkForUpdatesOnStartBox.value =
                value ?? checkForUpdatesOnStartBox.value;
          },
        ),
        CheckboxListTile(
          title: Row(
            spacing: 4,
            children: [
              const Text('Show Saved Objects'),
              AppTooltip(
                message:
                    "Show Saved Objects next to Mods and Saves, manual refresh of data is needed after enabling if TTS Mod Vault was opened while this setting was disabled",
                child: Icon(Icons.info_outline),
              ),
            ],
          ),
          value: showSavedObjects.value,
          checkColor: t.surface,
          activeColor: t.accent,
          contentPadding: EdgeInsets.all(0),
          onChanged: (value) {
            showSavedObjects.value = value ?? showSavedObjects.value;
          },
        ),
        CheckboxListTile(
          title: Row(
            spacing: 4,
            children: [
              const Text(
                'Force JSON name in Backup filename',
                overflow: TextOverflow.ellipsis,
              ),
              AppTooltip(
                message:
                    """By default, the JSON filename is included in the Mod backup filename only if the JSON filename is a number.
This setting has no effect on backups of Saves and Saved Objects because they already always include the JSON filename.

Mod backup filenames example:
JSON file name: 1234.json + Mod name: ExampleGame => Backup name: ExampleGame (1234).ttsmod
JSON file name: test.json + Mod name: ExampleGame => Backup name: ExampleGame.ttsmod

By enabling this setting, the JSON filename will be included even if it's not a number.
JSON file name: test.json + Mod name: ExampleGame => Backup name: ExampleGame (test).ttsmod

Additionally, when this setting is enabled and the tool tries to find a matching backup file, it will first try to find it
by name containing the JSON filename (ExampleGame (test).ttsmod). If that fails, it will try to find it without
the JSON filename (ExampleGame.ttsmod).""",
                child: Icon(Icons.info_outline),
              ),
            ],
          ),
          value: forceBackupJsonFilename.value,
          checkColor: t.surface,
          activeColor: t.accent,
          contentPadding: EdgeInsets.all(0),
          onChanged: (value) {
            forceBackupJsonFilename.value =
                value ?? forceBackupJsonFilename.value;
          },
        ),
        CheckboxListTile(
          title: Row(
            spacing: 4,
            children: [
              const Text('Show Backup State'),
              AppTooltip(
                message:
                    "Backups Folder is required to show Backup State after a restart or data refresh",
                child: Icon(Icons.info_outline),
              ),
            ],
          ),
          value: showBackupState.value,
          checkColor: t.surface,
          activeColor: t.accent,
          contentPadding: EdgeInsets.all(0),
          onChanged: (value) {
            showBackupState.value = value ?? showBackupState.value;
          },
        ),
        CheckboxListTile(
          title: Row(
            spacing: 4,
            children: [
              const Text('Exclude audio assets'),
              AppTooltip(
                message:
                    "When enabled, audio assets will not be available for download and backup unless modified on per-mod basis\nData will be refreshed after changing this setting",
                child: Icon(Icons.info_outline),
              ),
            ],
          ),
          value: ignoreAudioAssets.value,
          checkColor: t.surface,
          activeColor: t.accent,
          contentPadding: EdgeInsets.all(0),
          onChanged: (value) {
            ignoreAudioAssets.value = value ?? ignoreAudioAssets.value;
          },
        ),
      ],
    );
  }
}
