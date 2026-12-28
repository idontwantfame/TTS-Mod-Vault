import 'package:hooks_riverpod/hooks_riverpod.dart'
    show AsyncLoading, ProviderBase, ProviderListenable, Ref, StateNotifier;
import 'package:tts_mod_vault/src/state/backup/backup_state.dart'
    show BackupStatusEnum;
import 'package:tts_mod_vault/src/state/bulk_actions/bulk_actions_state.dart'
    show BulkActionsStatusEnum;
import 'package:tts_mod_vault/src/state/cleanup/cleanup_state.dart'
    show CleanUpStatusEnum;
import 'package:tts_mod_vault/src/state/delete_assets/delete_assets_state.dart'
    show DeleteAssetsStatusEnum;
import 'package:tts_mod_vault/src/state/provider.dart';

typedef ReadProvider = T Function<T>(ProviderListenable<T> provider);

const actionInProgressMessage =
    'Another action is running. Wait until it is finished, or cancel it.';

class ActionInProgressException implements Exception {
  const ActionInProgressException();

  @override
  String toString() => actionInProgressMessage;
}

/// Whether an action is running that changes files or lists. Such actions must
/// not overlap.
///
/// A notifier can't read its own provider. It passes that as [except] and checks
/// its own state itself.
bool isActionInProgress(ReadProvider read, {ProviderBase<Object?>? except}) {
  final checks = <ProviderBase<Object?>, bool Function()>{
    deleteAssetsProvider: () =>
        read(deleteAssetsProvider).status != DeleteAssetsStatusEnum.idle,
    cleanupProvider: () =>
        read(cleanupProvider).status != CleanUpStatusEnum.idle,
    backupProvider: () => read(backupProvider).status != BackupStatusEnum.idle,
    bulkActionsProvider: () =>
        read(bulkActionsProvider).status != BulkActionsStatusEnum.idle,
    modsProvider: () => read(modsProvider) is AsyncLoading,
    existingBackupsProvider: () => read(existingBackupsProvider).deletingBackup,
    refreshingSharedAssetsProvider: () => read(refreshingSharedAssetsProvider),
    downloadProvider: () => read(downloadProvider).isActive,
    exclusiveActionProvider: () => read(exclusiveActionProvider),
  };
  return checks.entries
      .any((check) => check.key != except && check.value());
}

/// Like [isActionInProgress], but also logs that [name] was not started.
bool isBlockedByAction(
  Ref ref,
  String name, {
  required ProviderBase<Object?> except,
  bool isBusy = false,
}) {
  if (!isBusy && !isActionInProgress(ref.read, except: except)) return false;

  ref
      .read(logProvider.notifier)
      .addWarning('$name was not started. $actionInProgressMessage');
  return true;
}

/// The lock for actions that have no status of their own. The state is true
/// while such an action runs.
class ExclusiveActionNotifier extends StateNotifier<bool> {
  final Ref ref;

  ExclusiveActionNotifier(this.ref) : super(false);

  /// Runs [action]. Throws an [ActionInProgressException] when another action
  /// is running.
  Future<T> run<T>(Future<T> Function() action) async {
    if (state || isActionInProgress(ref.read, except: exclusiveActionProvider)) {
      throw const ActionInProgressException();
    }

    state = true;
    try {
      return await action();
    } finally {
      if (mounted) state = false;
    }
  }
}
