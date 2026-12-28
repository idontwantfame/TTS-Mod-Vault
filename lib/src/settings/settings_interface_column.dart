import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show FilteringTextInputFormatter;
import 'package:hooks_riverpod/hooks_riverpod.dart'
    show ConsumerWidget, WidgetRef;
import 'package:tts_mod_vault/src/state/provider.dart'
    show
        ModListDensity,
        ModListStyle,
        appThemeDataProvider,
        appThemeProvider,
        modListDensityProvider,
        modListStyleProvider;
import 'package:tts_mod_vault/src/state/sort_and_filter/backup_sort_and_filter_state.dart'
    show BackupSortOptionEnum;
import 'package:tts_mod_vault/src/state/sort_and_filter/sort_and_filter_state.dart'
    show SortOptionEnum;
import 'package:tts_mod_vault/src/ui/ui.dart'
    show AppThemeData, AppThemeId, AppTooltip;

class SettingsInterfaceColumn extends ConsumerWidget {
  const SettingsInterfaceColumn({
    super.key,
    required this.useBackupsListViewBox,
    required this.showTitleOnCardsBox,
    required this.defaultSortOption,
    required this.defaultBackupSortOption,
    required this.assetUrlFontSize,
    required this.assetUrlFontSizeController,
    required this.assetUrlFontSizeFocusNode,
  });

  final ValueNotifier<bool> useBackupsListViewBox;
  final ValueNotifier<bool> showTitleOnCardsBox;
  final ValueNotifier<SortOptionEnum> defaultSortOption;
  final ValueNotifier<BackupSortOptionEnum> defaultBackupSortOption;
  final ValueNotifier<double> assetUrlFontSize;
  final TextEditingController assetUrlFontSizeController;
  final FocusNode assetUrlFontSizeFocusNode;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = ref.watch(appThemeDataProvider);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // Theme selector
        Row(
          children: [
            const Expanded(
                child: Text('Theme', style: TextStyle(fontSize: 16))),
            _ThemeSelector(),
          ],
        ),
        const SizedBox(height: 16),
        // Mod list style
        Row(
          children: [
            const Expanded(
                child: Text('Mod list style', style: TextStyle(fontSize: 16))),
            _SegmentedPicker<ModListStyle>(
              values: ModListStyle.values,
              current: ref.watch(modListStyleProvider),
              label: (v) => switch (v) {
                ModListStyle.richRows => 'Rich',
                ModListStyle.gridCards => 'Grid',
                ModListStyle.compact => 'Compact',
              },
              onSelect: (v) => ref.read(modListStyleProvider.notifier).set(v),
            ),
          ],
        ),
        const SizedBox(height: 12),
        // List density
        Row(
          children: [
            const Expanded(
                child: Text('List density', style: TextStyle(fontSize: 16))),
            _SegmentedPicker<ModListDensity>(
              values: ModListDensity.values,
              current: ref.watch(modListDensityProvider),
              label: (v) => switch (v) {
                ModListDensity.compact => 'Compact',
                ModListDensity.defaultDensity => 'Default',
                ModListDensity.comfortable => 'Comfortable',
              },
              onSelect: (v) => ref.read(modListDensityProvider.notifier).set(v),
            ),
          ],
        ),
        const SizedBox(height: 16),
        CheckboxListTile(
          title: const Text('Display backups as a list instead of grid'),
          value: useBackupsListViewBox.value,
          checkColor: t.surface,
          activeColor: t.accent,
          contentPadding: EdgeInsets.all(0),
          onChanged: (value) {
            useBackupsListViewBox.value = value ?? useBackupsListViewBox.value;
          },
        ),
        CheckboxListTile(
          title: const Text('Display mod names on grid cards'),
          value: showTitleOnCardsBox.value,
          checkColor: t.surface,
          activeColor: t.accent,
          contentPadding: EdgeInsets.all(0),
          onChanged: (value) {
            showTitleOnCardsBox.value = value ?? showTitleOnCardsBox.value;
          },
        ),
        Row(
          children: [
            Expanded(
              child: Text(
                'Default mod sort',
                style: TextStyle(fontSize: 16),
              ),
            ),
            DropdownButton<SortOptionEnum>(
              value: defaultSortOption.value,
              dropdownColor: t.surface,
              style: TextStyle(color: t.textPrimary),
              underline: Container(height: 2, color: t.border),
              focusColor: Colors.transparent,
              selectedItemBuilder: (BuildContext context) {
                return SortOptionEnum.values.map<Widget>((item) {
                  return Container(
                    alignment: Alignment.centerLeft,
                    child: Text(item.label,
                        style: TextStyle(color: t.textPrimary)),
                  );
                }).toList();
              },
              items: SortOptionEnum.values.map((sortOption) {
                return DropdownMenuItem<SortOptionEnum>(
                  value: sortOption,
                  child: Text(sortOption.label,
                      style: TextStyle(color: t.textPrimary)),
                );
              }).toList(),
              onChanged: (SortOptionEnum? newValue) {
                if (newValue != null) defaultSortOption.value = newValue;
              },
            ),
          ],
        ),
        Row(
          children: [
            Expanded(
              child: Text(
                'Default backup sort',
                style: TextStyle(fontSize: 16),
              ),
            ),
            DropdownButton<BackupSortOptionEnum>(
              value: defaultBackupSortOption.value,
              dropdownColor: t.surface,
              style: TextStyle(color: t.textPrimary),
              underline: Container(height: 2, color: t.border),
              focusColor: Colors.transparent,
              selectedItemBuilder: (BuildContext context) {
                return BackupSortOptionEnum.values.map<Widget>((item) {
                  return Container(
                    alignment: Alignment.centerLeft,
                    child: Text(item.label,
                        style: TextStyle(color: t.textPrimary)),
                  );
                }).toList();
              },
              items: BackupSortOptionEnum.values.map((sortOption) {
                return DropdownMenuItem<BackupSortOptionEnum>(
                  value: sortOption,
                  child: Text(sortOption.label,
                      style: TextStyle(color: t.textPrimary)),
                );
              }).toList(),
              onChanged: (BackupSortOptionEnum? newValue) {
                if (newValue != null) defaultBackupSortOption.value = newValue;
              },
            ),
          ],
        ),
        Row(
          spacing: 4,
          children: [
            Text('Asset URL font size', style: TextStyle(fontSize: 16)),
            AppTooltip(
              message:
                  "Range: 1-99 (up to 1 decimal place)\nDefault value: 12.0",
              child: Icon(Icons.info_outline),
            ),
            Spacer(),
            SizedBox(
              width: 70,
              child: TextField(
                textAlign: TextAlign.center,
                controller: assetUrlFontSizeController,
                cursorColor: t.accent,
                keyboardType:
                    const TextInputType.numberWithOptions(decimal: true),
                inputFormatters: [
                  FilteringTextInputFormatter.allow(RegExp(r'^\d{0,2}\.?\d?$')),
                ],
                style: TextStyle(
                    color: t.textPrimary, fontWeight: FontWeight.bold),
                decoration: InputDecoration(
                  filled: true,
                  fillColor: t.surfaceElevated,
                  border: OutlineInputBorder(
                    borderSide: BorderSide(color: t.border),
                  ),
                  enabledBorder: OutlineInputBorder(
                    borderSide: BorderSide(color: t.border),
                  ),
                  focusedBorder: OutlineInputBorder(
                    borderSide: BorderSide(color: t.accent, width: 1.5),
                  ),
                ),
                focusNode: assetUrlFontSizeFocusNode,
                onChanged: (value) {
                  final num = double.tryParse(value);
                  if (num != null && num >= 1 && num <= 99) {
                    assetUrlFontSize.value = num;
                  }
                },
              ),
            ),
          ],
        ),
      ],
    );
  }
}

class _ThemeSelector extends ConsumerWidget {
  const _ThemeSelector();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = ref.watch(appThemeDataProvider);
    final current = ref.watch(appThemeProvider);

    return Row(
      spacing: 10,
      children: AppThemeId.values.map((id) {
        final themeData = AppThemeData.forId(id);
        final isSelected = id == current;
        return AppTooltip(
          message: id.label,
          child: GestureDetector(
            onTap: () => ref.read(appThemeProvider.notifier).setTheme(id),
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 150),
              width: 28,
              height: 28,
              decoration: BoxDecoration(
                color: themeData.accent,
                shape: BoxShape.circle,
                border: Border.all(
                  color: isSelected ? t.textPrimary : Colors.transparent,
                  width: 2.5,
                ),
                boxShadow: isSelected
                    ? [
                        BoxShadow(
                            color: themeData.accent.withValues(alpha: 0.5),
                            blurRadius: 6)
                      ]
                    : null,
              ),
            ),
          ),
        );
      }).toList(),
    );
  }
}

class _SegmentedPicker<T> extends ConsumerWidget {
  final List<T> values;
  final T current;
  final String Function(T) label;
  final void Function(T) onSelect;

  const _SegmentedPicker({
    required this.values,
    required this.current,
    required this.label,
    required this.onSelect,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = ref.watch(appThemeDataProvider);
    return Row(
      children: values.map((v) {
        final active = v == current;
        return GestureDetector(
          onTap: () => onSelect(v),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
            decoration: BoxDecoration(
              color: active ? t.accent : t.surfaceElevated,
              border: Border.all(color: active ? t.accent : t.border),
              borderRadius: BorderRadius.circular(4),
            ),
            child: Text(
              label(v),
              style: TextStyle(
                color: active ? t.accentText : t.textSecondary,
                fontSize: 11,
                fontWeight: active ? FontWeight.w600 : FontWeight.normal,
              ),
            ),
          ),
        );
      }).toList(),
    );
  }
}
