import 'package:flutter/material.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart'
    show ConsumerWidget, WidgetRef;
import 'package:tts_mod_vault/src/state/mods/mod_model.dart'
    show AudioAssetVisibility, Mod;
import 'package:tts_mod_vault/src/state/provider.dart'
    show
        actionInProgressProvider,
        appThemeDataProvider,
        modsProvider,
        settingsProvider;
import 'package:tts_mod_vault/src/ui/ui.dart' show AppTooltip;

/// Chooses whether the audio of [selectedMod] is shown, downloaded and backed up.
class AudioAssetsButton extends ConsumerWidget {
  final Mod selectedMod;

  const AudioAssetsButton({super.key, required this.selectedMod});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ignoreAudioAssets = ref.watch(settingsProvider).ignoreAudioAssets;
    final actionInProgress = ref.watch(actionInProgressProvider);
    final t = ref.watch(appThemeDataProvider);

    return AppTooltip(
      message: switch (selectedMod.audioVisibility) {
        AudioAssetVisibility.useGlobalSetting =>
          'Using global setting (${ignoreAudioAssets ? "hidden" : "shown"})',
        AudioAssetVisibility.alwaysShow => 'Override: Show audio assets',
        AudioAssetVisibility.alwaysHide => 'Override: Hide audio assets',
      },
      child: MenuAnchor(
        style: MenuStyle(
          backgroundColor: WidgetStateProperty.all(t.surface),
        ),
        builder: (context, controller, child) {
          final hasOverride = selectedMod.audioVisibility !=
              AudioAssetVisibility.useGlobalSetting;

          final showingAudio = switch (selectedMod.audioVisibility) {
            AudioAssetVisibility.alwaysShow => true,
            AudioAssetVisibility.alwaysHide => false,
            AudioAssetVisibility.useGlobalSetting => !ignoreAudioAssets,
          };

          return IconButton(
            onPressed: actionInProgress
                ? null
                : () {
                    if (controller.isOpen) {
                      controller.close();
                    } else {
                      controller.open();
                    }
                  },
            style: ButtonStyle(
              backgroundColor: WidgetStateProperty.all(
                hasOverride ? t.accent : t.surfaceElevated,
              ),
              foregroundColor: WidgetStateProperty.all(
                hasOverride ? t.surface : t.textPrimary,
              ),
            ),
            padding: EdgeInsets.zero, // removes default padding
            constraints: const BoxConstraints(
              minWidth: 32,
              minHeight: 32,
            ),
            icon: Icon(
              showingAudio ? Icons.volume_up : Icons.volume_off,
            ),
          );
        },
        menuChildren: [
          _buildItem(ref, AudioAssetVisibility.useGlobalSetting, Icons.settings,
              'Use global setting'),
          _buildItem(ref, AudioAssetVisibility.alwaysShow, Icons.volume_up,
              'Show audio'),
          _buildItem(ref, AudioAssetVisibility.alwaysHide, Icons.volume_off,
              'Hide audio'),
        ],
      ),
    );
  }

  Widget _buildItem(WidgetRef ref, AudioAssetVisibility visibility,
      IconData icon, String label) {
    final t = ref.watch(appThemeDataProvider);
    final isSelected = selectedMod.audioVisibility == visibility;

    return MenuItemButton(
      closeOnActivate: true,
      style: MenuItemButton.styleFrom(
        backgroundColor: t.surface,
        foregroundColor: t.textPrimary,
      ),
      onPressed: () async {
        if (!isSelected) await _setVisibility(ref, visibility);
      },
      child: Row(
        spacing: 8,
        children: [
          Icon(isSelected ? Icons.check : null, color: t.textPrimary),
          Icon(icon, color: t.textPrimary),
          Text(label),
        ],
      ),
    );
  }

  Future<void> _setVisibility(
      WidgetRef ref, AudioAssetVisibility visibility) async {
    final modsNotifier = ref.read(modsProvider.notifier);
    await modsNotifier.saveAudioPreference(selectedMod, visibility);
    await modsNotifier.reprocessModAssets(selectedMod.copyWith(
      audioVisibility: visibility,
      // The last URL check covered other assets
      invalidUrls: () => null,
    ));
  }
}
