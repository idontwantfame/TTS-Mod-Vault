import 'dart:ui' show ImageFilter;

import 'package:flutter/material.dart';
import 'package:flutter_hooks/flutter_hooks.dart'
    show useFocusNode, useState, useTextEditingController;
import 'package:hooks_riverpod/hooks_riverpod.dart'
    show HookConsumerWidget, WidgetRef;
import 'package:tts_mod_vault/src/models/url_replacement_preset.dart'
    show UrlReplacementPreset;
import 'package:tts_mod_vault/src/settings/settings_features_column.dart'
    show SettingsFeaturesColumn;
import 'package:tts_mod_vault/src/settings/settings_folders_column.dart'
    show SettingsFoldersColumn;
import 'package:tts_mod_vault/src/settings/settings_interface_column.dart'
    show SettingsInterfaceColumn;
import 'package:tts_mod_vault/src/settings/settings_network_column.dart'
    show SettingsNetworkColumn;
import 'package:tts_mod_vault/src/settings/settings_update_urls_presets_column.dart'
    show SettingsUpdateUrlsPresetsColumn;
import 'package:tts_mod_vault/src/state/download/proxy_address.dart'
    show findProxyError;
import 'package:tts_mod_vault/src/state/mods/mod_model.dart' show ModTypeEnum;
import 'package:tts_mod_vault/src/state/provider.dart'
    show
        directoriesProvider,
        logProvider,
        modsProvider,
        multiModsProvider,
        selectedModTypeProvider,
        settingsProvider;
import 'package:tts_mod_vault/src/state/settings/settings_state.dart'
    show SettingsState;
import 'package:tts_mod_vault/src/utils.dart' show showConfirmDialog;

enum SettingsSection {
  features,
  interface,
  folders,
  network,
  updateUrlsPresets,
}

extension SettingsSectionX on SettingsSection {
  String get label {
    switch (this) {
      case SettingsSection.interface:
        return 'Interface';
      case SettingsSection.network:
        return 'Network';
      case SettingsSection.features:
        return 'Features';
      case SettingsSection.updateUrlsPresets:
        return 'Update URLs Presets';
      case SettingsSection.folders:
        return 'Folders';
    }
  }

  IconData get icon {
    switch (this) {
      case SettingsSection.interface:
        return Icons.display_settings;
      case SettingsSection.network:
        return Icons.cloud_outlined;
      case SettingsSection.features:
        return Icons.extension_outlined;
      case SettingsSection.updateUrlsPresets:
        return Icons.edit;
      case SettingsSection.folders:
        return Icons.folder_outlined;
    }
  }
}

class SettingsDialog extends HookConsumerWidget {
  const SettingsDialog({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final directoriesNotifier = ref.watch(directoriesProvider.notifier);
    final settings = ref.watch(settingsProvider);

    final selectedSection = useState<SettingsSection>(SettingsSection.features);

    // UI
    final useBackupsListViewBox = useState(settings.useBackupsListView);
    final showTitleOnCardsBox = useState(settings.showTitleOnCards);
    final defaultSortOption = useState(settings.defaultSortOption);
    final defaultBackupSortOption = useState(settings.defaultBackupSortOption);
    final assetUrlFontSize = useState(settings.assetUrlFontSize);
    final assetUrlFontSizeController =
        useTextEditingController(text: settings.assetUrlFontSize.toString());
    final assetUrlFontSizeFocusNode = useFocusNode();

    // Network
    final concurrentDownloadsValue = useState(settings.concurrentDownloads);
    final textFieldController = useTextEditingController(
        text: concurrentDownloadsValue.value.toString());
    final textFieldFocusNode = useFocusNode();
    final ignoredDomains =
        useState<List<String>>(List.from(settings.ignoredDomains));
    final proxyUrl = useState(settings.proxyUrl);
    final proxyTextFieldController =
        useTextEditingController(text: proxyUrl.value);
    final proxyTextFieldFocusNode = useFocusNode();

    // Features
    final checkForUpdatesOnStartBox = useState(settings.checkForUpdatesOnStart);
    final forceBackupJsonFilename = useState(settings.forceBackupJsonFilename);
    final showSavedObjects = useState(settings.showSavedObjects);
    final showBackupState = useState(settings.showBackupState);
    final ignoreAudioAssets = useState(settings.ignoreAudioAssets);
    final allowCustomSavesFolder = useState(settings.allowCustomSavesFolder);
    final urlPresets = useState<List<UrlReplacementPreset>>(
      List.from(settings.urlReplacementPresets),
    );

    // Folders
    final modsDir = useState(ref.read(directoriesProvider).modsDir);
    final savesDir = useState(ref.read(directoriesProvider).savesDir);
    final backupsDir = useState(ref.read(directoriesProvider).backupsDir);
    final ignoredSubfolders =
        useState<List<String>>(List.from(settings.ignoredSubfolders));

    final errorMessage = useState<String?>(null);

    /// Saves the settings and loads the data again if they affect it.
    Future<void> applySettings(SettingsState newState,
        {bool directoriesChanged = false}) async {
      final oldIgnoreAudioAssets = ref.read(settingsProvider).ignoreAudioAssets;
      await ref.read(settingsProvider.notifier).saveSettings(newState);

      if (directoriesChanged) {
        await directoriesNotifier.changeDirectories(
          modsDir: modsDir.value,
          savesDir: savesDir.value,
          backupsDir: backupsDir.value,
          allowCustomSavesFolder: newState.allowCustomSavesFolder,
        );
      }
      if (directoriesChanged ||
          oldIgnoreAudioAssets != newState.ignoreAudioAssets) {
        ref.read(modsProvider.notifier).loadModsData();
      }
      if (context.mounted) Navigator.pop(context);
    }

    Future<void> saveSettingsChanges() async {
      final concurrentDownloads = int.tryParse(textFieldController.text) ?? 0;
      final directories = ref.read(directoriesProvider);
      final directoriesChanged = directories.modsDir != modsDir.value ||
          directories.savesDir != savesDir.value ||
          directories.backupsDir != backupsDir.value;

      errorMessage.value = concurrentDownloads < 1 || concurrentDownloads > 99
          ? 'The number of concurrent downloads must be between 1 and 99'
          : findProxyError(proxyTextFieldController.text) ??
              (directoriesChanged
                  ? await directoriesNotifier.findDirectoriesError(
                      modsDir: modsDir.value,
                      savesDir: savesDir.value,
                      backupsDir: backupsDir.value,
                      allowCustomSavesFolder: allowCustomSavesFolder.value,
                    )
                  : null);
      if (errorMessage.value != null) return;

      final newState = SettingsState(
        useBackupsListView: useBackupsListViewBox.value,
        showTitleOnCards: showTitleOnCardsBox.value,
        checkForUpdatesOnStart: checkForUpdatesOnStartBox.value,
        concurrentDownloads: concurrentDownloads,
        showSavedObjects: showSavedObjects.value,
        showBackupState: showBackupState.value,
        defaultSortOption: defaultSortOption.value,
        defaultBackupSortOption: defaultBackupSortOption.value,
        forceBackupJsonFilename: forceBackupJsonFilename.value,
        ignoreAudioAssets: ignoreAudioAssets.value,
        allowCustomSavesFolder: allowCustomSavesFolder.value,
        urlReplacementPresets: urlPresets.value
            .where((p) =>
                p.label.trim().isNotEmpty ||
                p.oldUrl.trim().isNotEmpty ||
                p.newUrl.trim().isNotEmpty)
            .toList(),
        assetUrlFontSize: assetUrlFontSize.value,
        ignoredSubfolders: ignoredSubfolders.value,
        ignoredDomains: ignoredDomains.value,
        proxyUrl: proxyTextFieldController.text.trim(),
      );

      if (ref.read(selectedModTypeProvider) == ModTypeEnum.savedObject &&
          !showSavedObjects.value) {
        ref.read(selectedModTypeProvider.notifier).state = ModTypeEnum.mod;
        ref.read(multiModsProvider.notifier).state = {};
      }

      await applySettings(newState, directoriesChanged: directoriesChanged);
    }

    return BackdropFilter(
      filter: ImageFilter.blur(sigmaX: 2, sigmaY: 2),
      child: Dialog(
        child: SizedBox(
          width: 900,
          height: 520,
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              children: [
                const Align(
                  alignment: Alignment.centerLeft,
                  child: Text(
                    'Settings',
                    style: TextStyle(fontSize: 24, fontWeight: FontWeight.bold),
                  ),
                ),
                const SizedBox(height: 16),
                Expanded(
                  child: Row(
                    children: [
                      NavigationRail(
                        extended: true,
                        selectedIndex: selectedSection.value.index,
                        onDestinationSelected: (index) {
                          selectedSection.value = SettingsSection.values[index];
                        },
                        destinations: SettingsSection.values.map((section) {
                          return NavigationRailDestination(
                            icon: Icon(section.icon),
                            label: Text(section.label),
                          );
                        }).toList(),
                      ),
                      const VerticalDivider(width: 1),
                      Expanded(
                        child: Padding(
                          padding: const EdgeInsets.only(left: 24),
                          child: IndexedStack(
                            index: selectedSection.value.index,
                            children: SettingsSection.values.map((e) {
                              switch (e) {
                                case SettingsSection.features:
                                  return SettingsFeaturesColumn(
                                    checkForUpdatesOnStartBox:
                                        checkForUpdatesOnStartBox,
                                    showSavedObjects: showSavedObjects,
                                    showBackupState: showBackupState,
                                    forceBackupJsonFilename:
                                        forceBackupJsonFilename,
                                    ignoreAudioAssets: ignoreAudioAssets,
                                  );

                                case SettingsSection.interface:
                                  return SettingsInterfaceColumn(
                                    useBackupsListViewBox:
                                        useBackupsListViewBox,
                                    showTitleOnCardsBox: showTitleOnCardsBox,
                                    defaultSortOption: defaultSortOption,
                                    defaultBackupSortOption:
                                        defaultBackupSortOption,
                                    assetUrlFontSize: assetUrlFontSize,
                                    assetUrlFontSizeController:
                                        assetUrlFontSizeController,
                                    assetUrlFontSizeFocusNode:
                                        assetUrlFontSizeFocusNode,
                                  );

                                case SettingsSection.folders:
                                  return SettingsFoldersColumn(
                                    modsDir: modsDir,
                                    directoriesNotifier: directoriesNotifier,
                                    savesDir: savesDir,
                                    backupsDir: backupsDir,
                                    ignoredSubfolders: ignoredSubfolders,
                                    allowCustomSavesFolder:
                                        allowCustomSavesFolder,
                                  );

                                case SettingsSection.network:
                                  return SettingsNetworkColumn(
                                    textFieldController: textFieldController,
                                    textFieldFocusNode: textFieldFocusNode,
                                    numberValue: concurrentDownloadsValue,
                                    ignoredDomains: ignoredDomains,
                                    proxyTextFieldController:
                                        proxyTextFieldController,
                                    proxyTextFieldFocusNode:
                                        proxyTextFieldFocusNode,
                                    proxyUrl: proxyUrl,
                                  );

                                case SettingsSection.updateUrlsPresets:
                                  return SettingsUpdateUrlsPresetsColumn(
                                    urlPresets: urlPresets,
                                  );
                              }
                            }).toList(),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 12),
                Row(
                  spacing: 8,
                  children: [
                    ElevatedButton(
                      onPressed: () => showConfirmDialog(
                        context,
                        'Do you want to reset all settings to their defaults?\n\n'
                        'This also removes your URL presets, excluded domains '
                        'and subfolders, and the proxy. The folders stay as '
                        'they are.',
                        () {
                          ref
                              .read(logProvider.notifier)
                              .addInfo('Settings reset to defaults');
                          applySettings(SettingsState.defaultState());
                        },
                      ),
                      child: const Text('Reset to defaults'),
                    ),
                    Expanded(
                      child: Text(
                        errorMessage.value ?? '',
                        textAlign: TextAlign.end,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(color: Colors.red),
                      ),
                    ),
                    ElevatedButton(
                      onPressed: () => Navigator.pop(context),
                      child: const Text('Cancel'),
                    ),
                    ElevatedButton.icon(
                      onPressed: saveSettingsChanges,
                      icon: Icon(Icons.save),
                      label: const Text('Save'),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
