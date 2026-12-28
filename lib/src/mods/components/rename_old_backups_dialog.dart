import 'package:flutter/material.dart';
import 'package:flutter_hooks/flutter_hooks.dart' show useMemoized, useState;
import 'package:hooks_riverpod/hooks_riverpod.dart'
    show ConsumerWidget, HookConsumerWidget, WidgetRef;
import 'package:path/path.dart' as p;
import 'package:tts_mod_vault/src/state/action_lock.dart'
    show ActionInProgressException;
import 'package:tts_mod_vault/src/state/provider.dart'
    show
        appThemeDataProvider,
        directoriesProvider,
        existingBackupsProvider,
        loaderProvider;
import 'package:tts_mod_vault/src/ui/ui.dart'
    show AppButton, AppButtonVariant, AppTooltip;
import 'package:tts_mod_vault/src/utils.dart' show showSnackBar;

/// Gives backups from version 1.0 and 1.1 their current names, so that they are
/// recognised as backups of their mods.
class RenameOldBackupsDialog extends HookConsumerWidget {
  const RenameOldBackupsDialog({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final backups = ref.watch(existingBackupsProvider).backups;
    final newNamesByPath = useMemoized(
        () => ref.read(existingBackupsProvider.notifier).findOldBackups(),
        [backups]);
    final deselected = useState<Set<String>>(const {});
    final isRenaming = useState(false);
    final selected = {
      for (final MapEntry(key: path, value: name) in newNamesByPath.entries)
        if (!deselected.value.contains(path)) path: name,
    };

    return Dialog(
      backgroundColor: Theme.of(context).colorScheme.surface,
      child: SizedBox(
        width: 1280 * 0.95,
        height: 720 * 0.95,
        child: Padding(
          padding: const EdgeInsets.all(8),
          child: Column(
            spacing: 8,
            children: [
              const _Explanation(),
              Expanded(
                child: newNamesByPath.isEmpty
                    ? const _NothingToRename()
                    : _BackupNames(
                        newNamesByPath: newNamesByPath,
                        selectedPaths: selected.keys.toSet(),
                        onChanged: (path, isSelected) => deselected.value =
                            isSelected
                                ? deselected.value.difference({path})
                                : {...deselected.value, path},
                      ),
              ),
              Row(
                spacing: 8,
                children: [
                  AppButton(
                    label: 'Select All',
                    onPressed: () => deselected.value = const {},
                    variant: AppButtonVariant.secondary,
                  ),
                  AppButton(
                    label: 'Deselect All',
                    onPressed: () =>
                        deselected.value = newNamesByPath.keys.toSet(),
                    variant: AppButtonVariant.secondary,
                  ),
                  Text(
                      '${selected.length} of ${newNamesByPath.length} selected'),
                  const Spacer(),
                  AppButton(
                    label: 'Cancel',
                    onPressed: () => Navigator.pop(context),
                    variant: AppButtonVariant.secondary,
                  ),
                  AppTooltip(
                    message: 'All data is refreshed afterwards.\n'
                        'Existing files are never replaced.',
                    child: AppButton(
                      label: selected.isEmpty
                          ? 'Select files to rename'
                          : 'Rename ${selected.length} '
                              'file${selected.length == 1 ? '' : 's'}',
                      onPressed: selected.isEmpty || isRenaming.value
                          ? null
                          : () {
                              isRenaming.value = true;
                              _rename(context, ref, selected);
                            },
                      icon: const Icon(Icons.edit),
                      variant: AppButtonVariant.primary,
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _rename(BuildContext context, WidgetRef ref,
      Map<String, String> newNamesByPath) async {
    final backupsNotifier = ref.read(existingBackupsProvider.notifier);
    final loader = ref.read(loaderProvider);
    final navigator = Navigator.of(context);
    final route = ModalRoute.of(context);
    void close(String message) {
      if (!navigator.mounted) return;
      showSnackBar(navigator.context, message);
      if (route?.isCurrent ?? false) navigator.pop();
    }

    try {
      final renamed = await backupsNotifier.renameBackups(newNamesByPath);
      final notRenamed = newNamesByPath.length - renamed;
      close([
        '$renamed backup${renamed == 1 ? '' : 's'} renamed',
        if (notRenamed > 0) '$notRenamed not renamed, see the log for details',
      ].join(', '));
      if (renamed > 0) await loader.refreshAppData();
    } on ActionInProgressException catch (e) {
      close('$e');
    }
  }
}

class _Explanation extends StatelessWidget {
  const _Explanation();

  @override
  Widget build(BuildContext context) {
    return const Row(
      spacing: 8,
      children: [
        Expanded(
          child: Text(
            'TTS Mod Vault 1.0 and 1.1 named backups of mods differently, so '
            'they are not recognised as backups of their mods. Here you can '
            'give them their current names.',
            textAlign: TextAlign.center,
          ),
        ),
        AppTooltip(
          message: 'Example: "Chess(1234).ttsmod" becomes '
              '"Chess (1234).ttsmod", and "Chess(file).ttsmod" becomes '
              '"Chess.ttsmod".\n\n'
              'Backups of saves and saved objects are not renamed.',
          child: Icon(Icons.info_outline, size: 30),
        ),
      ],
    );
  }
}

class _NothingToRename extends ConsumerWidget {
  const _NothingToRename();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final hasFolder = ref.watch(directoriesProvider).backupsDir.isNotEmpty;
    return Center(
      child: Text(
        hasFolder
            ? 'No old backups found'
            : 'Set your backups folder in Settings first!',
        style: Theme.of(context).textTheme.bodyLarge,
      ),
    );
  }
}

class _BackupNames extends ConsumerWidget {
  final Map<String, String> newNamesByPath;
  final Set<String> selectedPaths;
  final void Function(String path, bool isSelected) onChanged;

  const _BackupNames({
    required this.newNamesByPath,
    required this.selectedPaths,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = ref.watch(appThemeDataProvider);
    const headerStyle = TextStyle(fontWeight: FontWeight.bold);
    final entries = newNamesByPath.entries.toList();

    return Column(
      spacing: 8,
      children: [
        const Row(
          mainAxisAlignment: MainAxisAlignment.spaceAround,
          children: [
            Text('Current Name', style: headerStyle),
            Text('New Name', style: headerStyle),
          ],
        ),
        Expanded(
          child: ListView.builder(
            itemCount: entries.length,
            itemBuilder: (context, index) {
              final MapEntry(key: path, value: newName) = entries[index];
              return Container(
                padding: const EdgeInsets.symmetric(vertical: 2, horizontal: 8),
                decoration: BoxDecoration(
                  color: t.surfaceElevated,
                  border: Border(bottom: BorderSide(color: t.border)),
                ),
                child: Row(
                  spacing: 4,
                  children: [
                    Expanded(child: _FileName(p.basename(path), tooltip: path)),
                    Expanded(child: _FileName(newName, tooltip: newName)),
                    Checkbox(
                      value: selectedPaths.contains(path),
                      checkColor: t.surface,
                      activeColor: t.accent,
                      onChanged: (value) => onChanged(path, value ?? false),
                    ),
                  ],
                ),
              );
            },
          ),
        ),
      ],
    );
  }
}

class _FileName extends StatelessWidget {
  final String name;
  final String tooltip;

  const _FileName(this.name, {required this.tooltip});

  @override
  Widget build(BuildContext context) {
    return AppTooltip(
      message: tooltip,
      child: Text(
        name,
        overflow: TextOverflow.ellipsis,
        style: const TextStyle(fontWeight: FontWeight.w500),
      ),
    );
  }
}
