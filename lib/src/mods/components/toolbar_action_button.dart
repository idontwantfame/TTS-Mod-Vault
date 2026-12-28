import 'package:flutter/material.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart'
    show ConsumerWidget, WidgetRef;
import 'package:tts_mod_vault/src/state/provider.dart'
    show appThemeDataProvider;
import 'package:tts_mod_vault/src/ui/ui.dart' show AppTooltip, AppTooltipTier;

/// Styled icon action button for the toolbar
class ToolbarActionButton extends ConsumerWidget {
  final IconData icon;
  final String tooltip;
  final VoidCallback? onPressed;
  final bool disabled;
  final AppTooltipTier tier;

  const ToolbarActionButton({
    super.key,
    required this.icon,
    required this.tooltip,
    this.onPressed,
    this.disabled = false,
    this.tier = AppTooltipTier.standard,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = ref.watch(appThemeDataProvider);
    final active = onPressed != null && !disabled;
    return AppTooltip(
      message: tooltip,
      tier: tier,
      child: GestureDetector(
        onTap: active ? onPressed : null,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 120),
          padding: const EdgeInsets.all(6),
          decoration: BoxDecoration(
            color: Colors.transparent,
            borderRadius: BorderRadius.circular(5),
          ),
          child: Icon(
            icon,
            size: 17,
            color: active ? t.textSecondary : t.textMuted,
          ),
        ),
      ),
    );
  }
}
