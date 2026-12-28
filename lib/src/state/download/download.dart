import 'package:tts_mod_vault/src/state/download/asset_downloads.dart'
    show AssetDownloads;
import 'package:tts_mod_vault/src/state/download/download_client.dart'
    show DownloadClient;
import 'package:tts_mod_vault/src/state/download/downloads_by_id.dart'
    show DownloadsById;
import 'package:tts_mod_vault/src/state/download/mod_updates.dart'
    show ModUpdates;
import 'package:tts_mod_vault/src/state/download/url_checks.dart'
    show UrlChecks;
import 'package:tts_mod_vault/src/state/download/workshop_items.dart'
    show WorkshopItems;
import 'package:tts_mod_vault/src/state/provider.dart'
    show downloadProvider, modsProvider, selectedModProvider;

class DownloadNotifier extends DownloadClient
    with UrlChecks, AssetDownloads, WorkshopItems, ModUpdates, DownloadsById {
  DownloadNotifier(super.ref);

  // MARK: Cancel DL button
  Future<void> handleCancelDownloadsButton() async {
    await ref.read(downloadProvider.notifier).cancelAllDownloads();
    if (ref.read(selectedModProvider) != null) {
      await ref
          .read(modsProvider.notifier)
          .updateSelectedMod(ref.read(selectedModProvider)!);
    }
  }

  // MARK: Cancel all DLs
  /// The running action stops soon afterwards.
  Future<void> cancelAllDownloads() async {
    if (!state.isActive) return;

    state = state.copyWith(
      isDownloading: false,
      cancelledDownloads: true,
      progress: 0.0,
    );
    actionCancelToken.cancel();
  }
}
