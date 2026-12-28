import 'package:flutter/material.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart'
    show HookConsumerWidget, WidgetRef;
import 'package:tts_mod_vault/src/state/download/url_status.dart'
    show UrlCheckOutcome;
import 'package:tts_mod_vault/src/state/mods/mod_model.dart' show Mod;
import 'package:tts_mod_vault/src/state/provider.dart'
    show appThemeDataProvider, downloadProvider, selectedModProvider;
import 'package:tts_mod_vault/src/utils.dart' show copyToClipboard;
import 'package:tts_mod_vault/src/ui/ui.dart'
    show AppDialog, AppButton, AppButtonVariant;

class UrlCheckResultsDialog extends HookConsumerWidget {
  final Mod mod;

  const UrlCheckResultsDialog({super.key, required this.mod});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final selectedMod = ref.watch(selectedModProvider) ?? mod;
    final downloadNotifier = ref.watch(downloadProvider.notifier);
    final downloadState = ref.watch(downloadProvider);
    final t = ref.watch(appThemeDataProvider);

    final invalidUrls = useMemoized(
        () => selectedMod.invalidUrls ?? [], [selectedMod.invalidUrls]);
    final isChecking = useState(mod.invalidUrls == null);
    final hasNoAnswer = useState(false);
    final cancelRequested = useRef(false);

    Future<void> check(Mod mod) async {
      final navigator = Navigator.of(context);
      final outcome =
          await ref.read(downloadProvider.notifier).checkModUrlsLive(mod);
      if (!context.mounted) return;
      if (cancelRequested.value || outcome == UrlCheckOutcome.cancelled) {
        navigator.pop();
      } else {
        hasNoAnswer.value = outcome == UrlCheckOutcome.noAnswer;
        isChecking.value = false;
      }
    }

    useEffect(() {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mod.invalidUrls == null) check(mod);
      });

      return null;
    }, []);

    return PopScope(
      canPop: !isChecking.value,
      child: AppDialog(
        title: selectedMod.saveName,
        width: 1000,
        content: isChecking.value
            ? Column(
                spacing: 12,
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    downloadState.statusMessage ?? 'Checking URLs...',
                    style: const TextStyle(fontSize: 16),
                  ),
                  LinearProgressIndicator(
                    minHeight: 24,
                    backgroundColor: t.border,
                    color: Colors.green,
                    borderRadius: BorderRadius.all(Radius.circular(32)),
                    value: downloadState.progress,
                  ),
                ],
              )
            : Column(
                spacing: 16,
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    hasNoAnswer.value
                        ? 'The URLs could not be checked, because no server answered. Check your internet connection.'
                        : invalidUrls.isNotEmpty
                            ? 'Invalid URLs: ${invalidUrls.length}'
                            : 'All URLs are valid',
                    style: TextStyle(
                      color: invalidUrls.isNotEmpty
                          ? Colors.red
                          : t.textPrimary,
                      fontSize: 16,
                    ),
                  ),
                  if (invalidUrls.isNotEmpty)
                    Flexible(
                      child: ListView.builder(
                        shrinkWrap: true,
                        itemCount: invalidUrls.length,
                        itemBuilder: (context, index) {
                          final url = invalidUrls[index];
                          return _InvalidUrlRow(url: url, index: index);
                        },
                      ),
                    ),
                ],
              ),
        actions: [
          AppButton(
            label: isChecking.value ? 'Cancel' : 'Close',
            onPressed: () {
              if (isChecking.value) {
                cancelRequested.value = true;
                downloadNotifier.cancelAllDownloads();
              } else {
                Navigator.of(context).pop();
              }
            },
            variant: AppButtonVariant.secondary,
          ),
          if (!isChecking.value) ...[
            AppButton(
              label: 'Re-check',
              onPressed: () {
                cancelRequested.value = false;
                isChecking.value = true;
                check(selectedMod);
              },
              icon: const Icon(Icons.refresh),
            ),
            if (invalidUrls.isNotEmpty)
              AppButton(
                label: 'Copy all invalid URLs',
                onPressed: () {
                  final invalidUrlsText = invalidUrls.join('\n');
                  copyToClipboard(context, invalidUrlsText,
                      showSnackBarAfterCopying: false);
                },
                icon: const Icon(Icons.copy_all),
              ),
          ],
        ],
      ),
    );
  }
}

class _InvalidUrlRow extends HookConsumerWidget {
  final String url;
  final int index;

  const _InvalidUrlRow({required this.url, required this.index});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = ref.watch(appThemeDataProvider);
    final isHovered = useState(false);

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: MouseRegion(
        onEnter: (_) => isHovered.value = true,
        onExit: (_) => isHovered.value = false,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              '${index + 1}. ',
              style: TextStyle(fontSize: 16),
            ),
            Expanded(
              child: Text(
                url,
                style: TextStyle(
                    fontSize: 16,
                    backgroundColor: isHovered.value
                        ? t.surfaceElevated
                        : Colors.transparent),
              ),
            ),
            IconButton(
              iconSize: 16,
              padding: EdgeInsets.zero,
              onPressed: () => copyToClipboard(
                context,
                url,
                showSnackBarAfterCopying: false,
              ),
              icon: Icon(Icons.copy,
                  size: 16,
                  color: !isHovered.value ? Colors.transparent : t.textPrimary),
            ),
          ],
        ),
      ),
    );
  }
}
