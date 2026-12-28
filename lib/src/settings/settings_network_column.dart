import 'package:flutter/material.dart';
import 'package:flutter/services.dart'
    show FilteringTextInputFormatter, LengthLimitingTextInputFormatter;
import 'package:flutter_hooks/flutter_hooks.dart' show useState;
import 'package:hooks_riverpod/hooks_riverpod.dart'
    show HookConsumerWidget, WidgetRef;
import 'package:tts_mod_vault/src/settings/editable_list.dart'
    show EditableStringList;
import 'package:tts_mod_vault/src/state/provider.dart'
    show appThemeDataProvider, downloadProvider;
import 'package:tts_mod_vault/src/ui/ui.dart'
    show AppTooltip, AppTooltipTier, TooltipStrings;

class SettingsNetworkColumn extends HookConsumerWidget {
  const SettingsNetworkColumn({
    super.key,
    required this.textFieldController,
    required this.textFieldFocusNode,
    required this.numberValue,
    required this.ignoredDomains,
    required this.proxyTextFieldController,
    required this.proxyTextFieldFocusNode,
    required this.proxyUrl,
  });

  final TextEditingController textFieldController;
  final FocusNode textFieldFocusNode;
  final ValueNotifier<int> numberValue;
  final ValueNotifier<List<String>> ignoredDomains;
  final TextEditingController proxyTextFieldController;
  final FocusNode proxyTextFieldFocusNode;
  final ValueNotifier<String> proxyUrl;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final proxyTestResult = useState<String?>(null);
    final proxyTesting = useState(false);
    final t = ref.watch(appThemeDataProvider);

    return SingleChildScrollView(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Expanded(
                child: Row(
                  spacing: 4,
                  children: [
                    Text(
                      'Number of concurrent downloads',
                      style: TextStyle(fontSize: 16),
                    ),
                    AppTooltip(
                      message:
                          "Lower the value if you experience working URLs failing to download when downloading from multiple URLs at once\nDefault value: 5",
                      child: Icon(Icons.info_outline),
                    ),
                  ],
                ),
              ),
              SizedBox(
                width: 50,
                child: TextField(
                  textAlign: TextAlign.center,
                  controller: textFieldController,
                  cursorColor: t.accent,
                  keyboardType: TextInputType.number,
                  inputFormatters: [
                    FilteringTextInputFormatter.digitsOnly,
                    LengthLimitingTextInputFormatter(2),
                  ],
                  style: TextStyle(
                      color: t.textPrimary, fontWeight: FontWeight.bold),
                  decoration: InputDecoration(
                    filled: true,
                    fillColor: t.surfaceElevated,
                    border: OutlineInputBorder(
                        borderSide: BorderSide(color: t.border)),
                    enabledBorder: OutlineInputBorder(
                        borderSide: BorderSide(color: t.border)),
                    focusedBorder: OutlineInputBorder(
                        borderSide: BorderSide(color: t.accent, width: 1.5)),
                  ),
                  focusNode: textFieldFocusNode,
                  onChanged: (value) {
                    final num = int.tryParse(value);
                    if (value.startsWith("0")) {
                      textFieldController.text = '1';
                      textFieldController.selection =
                          TextSelection.fromPosition(
                        TextPosition(offset: textFieldController.text.length),
                      );
                      numberValue.value = 1;
                    } else if (num != null && num >= 1 && num <= 99) {
                      numberValue.value = num;
                    }
                  },
                ),
              ),
            ],
          ),
          SizedBox(height: 16),
          EditableStringList(
            title: 'Excluded domains',
            tooltipMessage:
                'Domains listed here are excluded from asset downloads\nExample: imgur.com\nTheir subdomains are excluded too',
            values: ignoredDomains.value,
            addLabel: 'Add domain name',
            onChanged: (list) => ignoredDomains.value = list,
          ),
          SizedBox(height: 16),
          Row(
            children: [
              const Expanded(
                child: Row(
                  spacing: 4,
                  children: [
                    Text(
                      'Proxy URL (optional)',
                      style: TextStyle(fontSize: 16),
                    ),
                    AppTooltip(
                      message: TooltipStrings.proxyUrl,
                      tier: AppTooltipTier.complex,
                      child: Icon(Icons.info_outline),
                    ),
                  ],
                ),
              ),
            ],
          ),
          SizedBox(height: 8),
          TextField(
            controller: proxyTextFieldController,
            cursorColor: t.accent,
            style: TextStyle(color: t.textPrimary),
            decoration: InputDecoration(
              filled: true,
              fillColor: t.surfaceElevated,
              border:
                  OutlineInputBorder(borderSide: BorderSide(color: t.border)),
              enabledBorder:
                  OutlineInputBorder(borderSide: BorderSide(color: t.border)),
              focusedBorder: OutlineInputBorder(
                  borderSide: BorderSide(color: t.accent, width: 1.5)),
              hintText: 'http://proxy.example.com:8080',
              hintStyle: TextStyle(color: t.textMuted),
            ),
            focusNode: proxyTextFieldFocusNode,
            onChanged: (value) {
              proxyUrl.value = value;
              proxyTestResult.value = null;
            },
          ),
          SizedBox(height: 8),
          Row(
            spacing: 8,
            children: [
              ElevatedButton.icon(
                onPressed: proxyTesting.value
                    ? null
                    : () async {
                        proxyTesting.value = true;
                        proxyTestResult.value = null;
                        final result = await ref
                            .read(downloadProvider.notifier)
                            .testConnectionWithUrl(
                                proxyTextFieldController.text);
                        if (!context.mounted) return;
                        proxyTestResult.value = result;
                        proxyTesting.value = false;
                      },
                icon: proxyTesting.value
                    ? SizedBox(
                        width: 14,
                        height: 14,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : Icon(Icons.wifi_tethering),
                label: Text('Test connection'),
              ),
              if (proxyTestResult.value != null)
                Expanded(
                  child: Text(
                    proxyTestResult.value!,
                    style: TextStyle(
                      color: proxyTestResult.value!.startsWith('OK')
                          ? Colors.green
                          : Colors.red,
                      fontSize: 13,
                    ),
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }
}
