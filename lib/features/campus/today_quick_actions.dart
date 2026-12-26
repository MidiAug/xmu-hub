import 'package:flutter/material.dart';
import 'package:xmu_hub/app/app_service_symbol.dart';
import 'package:xmu_hub/app/chrome.dart';
import 'package:xmu_hub/core/theme/app_tokens.dart';
import 'package:xmu_hub/core/widgets/app_tactile_surface.dart';
import 'package:xmu_hub/features/campus/today_shortcuts.dart';

class QuickActionsStrip extends StatelessWidget {
  const QuickActionsStrip({
    super.key,
    required this.shortcuts,
    required this.resolveTap,
    this.onEdit,
  });

  final List<TodayShortcutId> shortcuts;
  final VoidCallback? Function(TodayShortcutId id) resolveTap;
  final VoidCallback? onEdit;

  Widget _buildPill(TodayShortcutId id) {
    final def = todayShortcutDefOf(id);
    return _QuickActionPill(
      key: ValueKey(def.actionKey),
      label: def.label,
      hint: def.hint,
      icon: def.icon,
      tone: def.tone,
      onTap: resolveTap(id),
    );
  }

  @override
  Widget build(BuildContext context) {
    final p = AppPalette.of(context);
    final highContrast = MediaQuery.highContrastOf(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: Padding(
                padding: const EdgeInsets.only(left: 4),
                child: Text(
                  '快捷入口',
                  style: AppTypography.listTitle.copyWith(color: p.ink),
                ),
              ),
            ),
            AppTextLink(
              '编辑',
              key: const ValueKey('today-edit-shortcuts'),
              icon: null,
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
              onPressed: onEdit ?? () {},
            ),
          ],
        ),
        const SizedBox(height: 8),
        if (shortcuts.isEmpty)
          DecoratedBox(
            key: const ValueKey('today-quick-actions'),
            decoration: BoxDecoration(
              color: p.insetSurface,
              borderRadius: BorderRadius.circular(AppRadii.card),
              border: highContrast ? Border.all(color: p.borderStrong) : null,
            ),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      '暂未添加快捷入口',
                      style: AppTypography.control.copyWith(
                        fontWeight: FontWeight.w400,
                        color: p.muted,
                      ),
                    ),
                  ),
                  AppTextLink(
                    '添加',
                    key: const ValueKey('today-add-shortcuts'),
                    icon: null,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 6,
                      vertical: 4,
                    ),
                    onPressed: onEdit ?? () {},
                  ),
                ],
              ),
            ),
          )
        else
          Column(
            key: const ValueKey('today-quick-actions'),
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (var i = 0; i < shortcuts.length; i += 2) ...[
                if (i > 0) const SizedBox(height: 8),
                if (i + 1 < shortcuts.length)
                  Row(
                    children: [
                      Expanded(child: _buildPill(shortcuts[i])),
                      const SizedBox(width: 10),
                      Expanded(child: _buildPill(shortcuts[i + 1])),
                    ],
                  )
                else
                  _buildPill(shortcuts[i]),
              ],
            ],
          ),
      ],
    );
  }
}

class _QuickActionPill extends StatelessWidget {
  const _QuickActionPill({
    super.key,
    required this.label,
    required this.hint,
    required this.icon,
    required this.tone,
    this.onTap,
  });

  final String label;
  final String hint;
  final IconData icon;
  final AppServiceTone tone;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final p = AppPalette.of(context);
    final highContrast = MediaQuery.highContrastOf(context);
    return AppTactileSurface(
      haptic: AppHapticTier.light,
      enabled: onTap != null,
      child: DecoratedBox(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(AppRadii.service),
          boxShadow: highContrast
              ? null
              : [
                  BoxShadow(
                    color: Colors.black.withValues(
                      alpha: p.isDark ? 0.20 : 0.035,
                    ),
                    blurRadius: 14,
                    offset: const Offset(0, 4),
                  ),
                ],
        ),
        child: AppHoverSurface(
          onTap: onTap,
          outlined: true,
          backgroundColor: p.surface,
          hoverColor: p.hover,
          pressedColor: p.cardHover,
          borderRadius: BorderRadius.circular(AppRadii.service),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          child: Row(
            children: [
              AppServiceSymbol(icon: icon, size: 34, tone: tone),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    AppTruncatedText(
                      label,
                      style: AppTypography.listTitle.copyWith(color: p.ink),
                    ),
                    const SizedBox(height: 1),
                    AppTruncatedText(
                      hint,
                      style: AppTypography.control.copyWith(
                        fontWeight: FontWeight.w400,
                        color: p.muted,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
