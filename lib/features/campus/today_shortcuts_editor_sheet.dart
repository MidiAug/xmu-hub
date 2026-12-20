import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:xmu_hub/app/app_service_symbol.dart';
import 'package:xmu_hub/app/chrome.dart';
import 'package:xmu_hub/core/theme/app_tokens.dart';
import 'package:xmu_hub/features/campus/today_shortcuts.dart';

/// Opens the adaptive modal / bottom sheet for editing Today Quick Shortcuts.
Future<void> showTodayShortcutsEditor(BuildContext context) {
  return showAppAdaptiveModal<void>(
    context: context,
    title: '编辑快捷入口',
    subtitle: '调整今日页底部显示的常用服务与顺序',
    desktopMaxWidth: 500,
    mobileMaxHeightFraction: 0.86,
    builder: (_) => const TodayShortcutsEditorBody(),
  );
}

/// Interactive body for adding, removing, and reordering Today Quick Shortcuts.
class TodayShortcutsEditorBody extends ConsumerWidget {
  const TodayShortcutsEditorBody({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = AppPalette.of(context);
    final enabled = ref.watch(todayShortcutsProvider);
    final controller = ref.read(todayShortcutsProvider.notifier);
    final enabledSet = enabled.toSet();
    final available = [
      for (final def in todayShortcutCatalog)
        if (!enabledSet.contains(def.id)) def,
    ];

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Flexible(
          child: SingleChildScrollView(
            key: const ValueKey('today-shortcuts-editor-body'),
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
          AppSectionHeading(
            inset: 0,
            trailing: Text('${enabled.length} 项'),
            child: const Text('已添加'),
          ),
          if (enabled.isEmpty)
            Container(
              key: const ValueKey('today-shortcuts-editor-empty'),
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 16),
              decoration: BoxDecoration(
                color: p.surface,
                borderRadius: BorderRadius.circular(AppRadii.card),
                border: Border.all(color: p.divider),
              ),
              child: Text(
                '暂未添加快捷入口，可从下方选择添加',
                style: AppTypography.control.copyWith(
                  fontWeight: FontWeight.w400,
                  color: p.muted,
                ),
              ),
            )
          else
            Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (var i = 0; i < enabled.length; i++) ...[
                  if (i > 0) const SizedBox(height: 8),
                  _EnabledShortcutRow(
                    def: todayShortcutDefOf(enabled[i]),
                    canMoveUp: i > 0,
                    canMoveDown: i < enabled.length - 1,
                    onMoveUp: () => controller.reorder(i, i - 1),
                    onMoveDown: () => controller.reorder(i, i + 1),
                    onRemove: () => controller.toggle(enabled[i]),
                  ),
                ],
              ],
            ),
          const SizedBox(height: 18),
          AppSectionHeading(
            inset: 0,
            trailing: Text('${available.length} 项'),
            child: const Text('更多可添加'),
          ),
          if (available.isEmpty)
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
              decoration: BoxDecoration(
                color: p.surface,
                borderRadius: BorderRadius.circular(AppRadii.card),
                border: Border.all(color: p.divider),
              ),
              child: Text(
                '已添加全部快捷入口',
                style: AppTypography.control.copyWith(
                  fontWeight: FontWeight.w400,
                  color: p.muted,
                ),
              ),
            )
          else
            Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (var i = 0; i < available.length; i++) ...[
                  if (i > 0) const SizedBox(height: 8),
                  _AvailableShortcutRow(
                    def: available[i],
                    onAdd: () => controller.toggle(available[i].id),
                  ),
                ],
              ],
            ),
              ],
            ),
          ),
        ),
        Divider(height: 1, thickness: 1, color: p.divider),
        SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 10),
            child: Center(
              child: TextButton(
                key: const ValueKey('today-shortcuts-reset'),
                onPressed: controller.resetDefault,
                style: TextButton.styleFrom(
                  foregroundColor: p.muted,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 8,
                  ),
                  minimumSize: Size(0, AppDensity.controlHeight(context)),
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                ),
                child: const Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(AppIcons.refresh, size: 15),
                    SizedBox(width: 6),
                    Text('恢复默认'),
                  ],
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _EnabledShortcutRow extends StatelessWidget {
  const _EnabledShortcutRow({
    required this.def,
    required this.canMoveUp,
    required this.canMoveDown,
    required this.onMoveUp,
    required this.onMoveDown,
    required this.onRemove,
  });

  final TodayShortcutDef def;
  final bool canMoveUp;
  final bool canMoveDown;
  final VoidCallback onMoveUp;
  final VoidCallback onMoveDown;
  final VoidCallback onRemove;

  @override
  Widget build(BuildContext context) {
    final p = AppPalette.of(context);
    return Container(
      key: ValueKey('shortcut-enabled-${def.id.name}'),
      padding: const EdgeInsets.fromLTRB(12, 8, 6, 8),
      decoration: BoxDecoration(
        color: p.surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: p.divider),
      ),
      child: Row(
        children: [
          AppServiceSymbol(icon: def.icon, size: 34, tone: def.tone),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                AppTruncatedText(
                  def.label,
                  style: AppTypography.body.copyWith(
                    fontWeight: FontWeight.w600,
                    color: p.ink,
                  ),
                ),
                const SizedBox(height: 1),
                AppTruncatedText(
                  def.hint,
                  style: AppTypography.caption.copyWith(color: p.muted),
                ),
              ],
            ),
          ),
          AppIconButton(
            key: ValueKey('shortcut-up-${def.id.name}'),
            tooltip: '上移',
            icon: Icon(
              CupertinoIcons.chevron_up,
              size: 15,
              color: canMoveUp ? p.muted : p.subtle.withValues(alpha: 0.45),
            ),
            onPressed: canMoveUp ? onMoveUp : null,
          ),
          AppIconButton(
            key: ValueKey('shortcut-down-${def.id.name}'),
            tooltip: '下移',
            icon: Icon(
              AppIcons.down,
              size: 15,
              color: canMoveDown ? p.muted : p.subtle.withValues(alpha: 0.45),
            ),
            onPressed: canMoveDown ? onMoveDown : null,
          ),
          AppIconButton(
            key: ValueKey('shortcut-remove-${def.id.name}'),
            tooltip: '移除',
            icon: Icon(AppIcons.remove, size: 17, color: p.danger),
            onPressed: onRemove,
          ),
        ],
      ),
    );
  }
}

class _AvailableShortcutRow extends StatelessWidget {
  const _AvailableShortcutRow({
    required this.def,
    required this.onAdd,
  });

  final TodayShortcutDef def;
  final VoidCallback onAdd;

  @override
  Widget build(BuildContext context) {
    final p = AppPalette.of(context);
    return AppHoverSurface(
      key: ValueKey('shortcut-add-${def.id.name}'),
      onTap: onAdd,
      outlined: true,
      backgroundColor: p.surface,
      hoverColor: p.hover,
      pressedColor: p.cardHover,
      borderRadius: BorderRadius.circular(14),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      child: Row(
        children: [
          AppServiceSymbol(icon: def.icon, size: 34, tone: def.tone),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                AppTruncatedText(
                  def.label,
                  style: AppTypography.body.copyWith(
                    fontWeight: FontWeight.w600,
                    color: p.ink,
                  ),
                ),
                const SizedBox(height: 1),
                AppTruncatedText(
                  def.hint,
                  style: AppTypography.caption.copyWith(color: p.muted),
                ),
              ],
            ),
          ),
          Icon(AppIcons.add, size: 17, color: p.primary),
        ],
      ),
    );
  }
}
