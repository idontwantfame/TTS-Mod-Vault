import 'package:flutter/material.dart';
import 'package:flutter_hooks/flutter_hooks.dart' show useTextEditingController;
import 'package:hooks_riverpod/hooks_riverpod.dart'
    show HookConsumerWidget, WidgetRef;
import 'package:tts_mod_vault/src/models/url_replacement_preset.dart'
    show UrlReplacementPreset;
import 'package:tts_mod_vault/src/state/provider.dart'
    show appThemeDataProvider;

class SettingsUpdateUrlsPresetsColumn extends StatelessWidget {
  const SettingsUpdateUrlsPresetsColumn({
    super.key,
    required this.urlPresets,
  });

  final ValueNotifier<List<UrlReplacementPreset>> urlPresets;

  @override
  Widget build(BuildContext context) {
    return SingleChildScrollView(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: 8,
        children: [
          ...urlPresets.value.asMap().entries.map((entry) {
            final index = entry.key;
            final preset = entry.value;

            return Container(
              padding: const EdgeInsets.all(4),
              decoration: BoxDecoration(
                color: Colors.grey[850],
                borderRadius: BorderRadius.circular(4),
              ),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          preset.label,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(fontSize: 16),
                        ),
                        Text(
                          'Old prefix: ${preset.oldUrl}',
                          overflow: TextOverflow.ellipsis,
                        ),
                        Text(
                          'New prefix: ${preset.newUrl}',
                          overflow: TextOverflow.ellipsis,
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    icon: const Icon(Icons.edit_outlined, size: 18),
                    onPressed: () async {
                      final result = await showDialog<UrlReplacementPreset>(
                        context: context,
                        builder: (context) =>
                            _PresetEditorDialog(preset: preset),
                      );
                      if (result != null) {
                        final newList =
                            List<UrlReplacementPreset>.from(urlPresets.value);
                        newList[index] = result;
                        urlPresets.value = newList;
                      }
                    },
                  ),
                  IconButton(
                    icon: const Icon(Icons.delete_outline, size: 18),
                    onPressed: () {
                      final newList =
                          List<UrlReplacementPreset>.from(urlPresets.value);
                      newList.removeAt(index);
                      urlPresets.value = newList;
                    },
                  ),
                ],
              ),
            );
          }),
          const SizedBox(height: 8),
          ElevatedButton.icon(
            onPressed: () async {
              final result = await showDialog<UrlReplacementPreset>(
                context: context,
                builder: (context) => const _PresetEditorDialog(),
              );
              if (result != null) {
                urlPresets.value = [...urlPresets.value, result];
              }
            },
            icon: const Icon(Icons.add),
            label: const Text('Add preset'),
          ),
        ],
      ),
    );
  }
}

class _PresetEditorDialog extends HookConsumerWidget {
  final UrlReplacementPreset? preset;

  const _PresetEditorDialog({this.preset});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = ref.watch(appThemeDataProvider);
    final labelController = useTextEditingController(text: preset?.label ?? '');
    final oldUrlController =
        useTextEditingController(text: preset?.oldUrl ?? '');
    final newUrlController =
        useTextEditingController(text: preset?.newUrl ?? '');

    return AlertDialog(
      title: Text(preset == null ? 'Add Preset' : 'Edit Preset'),
      content: SizedBox(
        width: 500,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Preset Label',
              style: TextStyle(fontSize: 14, fontWeight: FontWeight.w500),
            ),
            const SizedBox(height: 4),
            TextField(
              controller: labelController,
              autofocus: true,
              style: TextStyle(fontSize: 14, color: t.textPrimary),
              decoration: InputDecoration(
                filled: true,
                fillColor: t.surfaceElevated,
                border:
                    OutlineInputBorder(borderSide: BorderSide(color: t.border)),
                enabledBorder:
                    OutlineInputBorder(borderSide: BorderSide(color: t.border)),
                focusedBorder: OutlineInputBorder(
                    borderSide: BorderSide(color: t.accent, width: 1.5)),
                contentPadding:
                    const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
              ),
            ),
            const SizedBox(height: 12),
            const Text(
              'Old URL Prefix',
              style: TextStyle(fontSize: 14, fontWeight: FontWeight.w500),
            ),
            const SizedBox(height: 4),
            TextField(
              controller: oldUrlController,
              style: TextStyle(fontSize: 14, color: t.textPrimary),
              decoration: InputDecoration(
                filled: true,
                fillColor: t.surfaceElevated,
                border:
                    OutlineInputBorder(borderSide: BorderSide(color: t.border)),
                enabledBorder:
                    OutlineInputBorder(borderSide: BorderSide(color: t.border)),
                focusedBorder: OutlineInputBorder(
                    borderSide: BorderSide(color: t.accent, width: 1.5)),
                contentPadding:
                    const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
              ),
            ),
            const SizedBox(height: 12),
            const Text(
              'New URL Prefix',
              style: TextStyle(fontSize: 14, fontWeight: FontWeight.w500),
            ),
            const SizedBox(height: 4),
            TextField(
              controller: newUrlController,
              style: TextStyle(fontSize: 14, color: t.textPrimary),
              decoration: InputDecoration(
                filled: true,
                fillColor: t.surfaceElevated,
                border:
                    OutlineInputBorder(borderSide: BorderSide(color: t.border)),
                enabledBorder:
                    OutlineInputBorder(borderSide: BorderSide(color: t.border)),
                focusedBorder: OutlineInputBorder(
                    borderSide: BorderSide(color: t.accent, width: 1.5)),
                contentPadding:
                    const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
              ),
            ),
          ],
        ),
      ),
      actions: [
        ElevatedButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        ElevatedButton.icon(
          onPressed: () {
            final label = labelController.text.trim();
            final oldUrl = oldUrlController.text.trim();
            final newUrl = newUrlController.text.trim();

            if (label.isEmpty || oldUrl.isEmpty || newUrl.isEmpty) {
              return;
            }

            Navigator.pop(
              context,
              UrlReplacementPreset(
                label: label,
                oldUrl: oldUrl,
                newUrl: newUrl,
              ),
            );
          },
          icon: Icon(preset == null ? Icons.add : Icons.edit),
          label: Text(preset == null ? 'Add' : 'Edit'),
        ),
      ],
    );
  }
}
