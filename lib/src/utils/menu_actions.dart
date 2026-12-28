import 'package:flutter/material.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart' show WidgetRef;
import 'package:tts_mod_vault/src/mods/enums/context_menu_action_enum.dart'
    show ContextMenuActionEnum;
import 'package:tts_mod_vault/src/state/action_lock.dart'
    show actionInProgressMessage;
import 'package:tts_mod_vault/src/state/provider.dart'
    show actionInProgressProvider;
import 'package:tts_mod_vault/src/utils/dialogs.dart' show showSnackBar;

/// Menu entries that change files or lists.
const _changingMenuActions = <Object>{
  'import',
  'importBackup',
  'delete',
  'deleteBackup',
  ContextMenuActionEnum.saveAsMod,
  ContextMenuActionEnum.updateMod,
  ContextMenuActionEnum.deleteMod,
  ContextMenuActionEnum.download,
  ContextMenuActionEnum.deleteAsset,
  ContextMenuActionEnum.replaceUrl,
};

/// Whether the menu entry [value] has to wait for a running action. If so, the
/// user is told.
bool isMenuActionBlocked(BuildContext context, WidgetRef ref, Object? value) =>
    _changingMenuActions.contains(value) &&
    showIfActionInProgress(context, ref);

/// Tells the user when an action is running. Returns whether that is so.
bool showIfActionInProgress(BuildContext context, WidgetRef ref) {
  if (!context.mounted) return true;
  if (!ref.read(actionInProgressProvider)) return false;

  showSnackBar(context, actionInProgressMessage);
  return true;
}
