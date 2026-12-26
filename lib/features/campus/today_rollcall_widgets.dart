import 'dart:async';

import 'package:flutter/material.dart';
import 'package:xmu_hub/app/chrome.dart';
import 'package:xmu_hub/core/theme/app_tokens.dart';
import 'package:xmu_hub/core/widgets/app_tactile_surface.dart';
import 'package:xmu_hub/features/campus/today_card_surface.dart';
import 'package:xmu_hub/features/campus/today_home_logic.dart';
import 'package:xmu_hub/features/rollcall/rollcall_models.dart';

class HeroPendingRollcallStrip extends StatelessWidget {
  const HeroPendingRollcallStrip({
    super.key,
    required this.item,
    required this.spotlight,
    required this.onOpen,
  });

  final RollcallItem item;
  final bool spotlight;
  final VoidCallback? onOpen;

  @override
  Widget build(BuildContext context) {
    final p = AppPalette.of(context);
    final label = rollcallTypeLabel(item.type);
    final ctaLabel = item.isQrcode ? '扫码签到' : '立即签到';
    final bg = spotlight ? Colors.white.withValues(alpha: 0.12) : p.accentSoft;
    final border = spotlight
        ? const Color(0xFF60A5FA).withValues(alpha: 0.55)
        : p.primary.withValues(alpha: 0.25);
    final accent = spotlight ? const Color(0xFF93C5FD) : p.primary;
    final textColor = spotlight ? Colors.white : p.ink;

    return Container(
      key: const ValueKey('today-hero-rollcall-pending'),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(AppRadii.subWell),
        border: Border.all(color: border),
      ),
      child: Row(
        children: [
          Icon(
            item.isQrcode
                ? AppIcons.qr
                : item.isRadar
                ? AppIcons.radar
                : AppIcons.rollcall,
            size: 16,
            color: accent,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: AppTypography.control.copyWith(
                fontWeight: FontWeight.w600,
                color: textColor,
              ),
            ),
          ),
          const SizedBox(width: 8),
          FilledButton(
            key: const ValueKey('today-hero-rollcall-cta'),
            onPressed: onOpen,
            style: FilledButton.styleFrom(
              minimumSize: const Size(0, AppDensity.controlHeightCompact),
              padding: const EdgeInsets.symmetric(horizontal: 12),
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              visualDensity: VisualDensity.compact,
              backgroundColor: spotlight ? const Color(0xFF3B82F6) : p.primary,
              foregroundColor: Colors.white,
            ),
            child: Text(ctaLabel),
          ),
        ],
      ),
    );
  }
}

class HeroAnsweredRollcallBadge extends StatelessWidget {
  const HeroAnsweredRollcallBadge({super.key, required this.spotlight});

  final bool spotlight;

  @override
  Widget build(BuildContext context) {
    final p = AppPalette.of(context);
    final bg = spotlight
        ? const Color(0xFF10B981).withValues(alpha: 0.18)
        : p.successSurface;
    final border = spotlight
        ? const Color(0xFF34D399).withValues(alpha: 0.35)
        : p.success.withValues(alpha: 0.24);
    final fg = spotlight ? const Color(0xFF6EE7B7) : p.success;

    return Align(
      alignment: Alignment.centerLeft,
      child: Container(
        key: const ValueKey('today-hero-rollcall-answered'),
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
        decoration: BoxDecoration(
          color: bg,
          borderRadius: BorderRadius.circular(AppRadii.pill),
          border: Border.all(color: border),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(AppIcons.checkCircle, size: 15, color: fg),
            const SizedBox(width: 6),
            Text(
              '已签到',
              style: AppTypography.control.copyWith(
                fontWeight: FontWeight.w600,
                color: fg,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class HeroIdleRollcallActions extends StatelessWidget {
  const HeroIdleRollcallActions({
    super.key,
    required this.spotlight,
    required this.refreshing,
    required this.onRefresh,
    required this.onScanQr,
  });

  final bool spotlight;
  final bool refreshing;
  final Future<void> Function()? onRefresh;
  final VoidCallback? onScanQr;

  @override
  Widget build(BuildContext context) {
    final p = AppPalette.of(context);
    final bg = spotlight ? Colors.white.withValues(alpha: 0.08) : p.surfaceHigh;
    final border = spotlight ? Colors.white.withValues(alpha: 0.16) : p.divider;
    final fg = spotlight ? Colors.white.withValues(alpha: 0.88) : p.ink;
    final iconColor = spotlight ? const Color(0xFF93C5FD) : p.primary;

    Widget pill({
      required Key key,
      required Widget icon,
      required String label,
      required VoidCallback? onTap,
    }) {
      return AppTactileSurface(
        enabled: onTap != null,
        child: Semantics(
          button: true,
          label: label,
          child: MouseRegion(
            cursor: onTap != null
                ? SystemMouseCursors.click
                : SystemMouseCursors.basic,
            child: GestureDetector(
              key: key,
              behavior: HitTestBehavior.opaque,
              onTap: onTap,
              child: Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 6,
                ),
                decoration: BoxDecoration(
                  color: bg,
                  borderRadius: BorderRadius.circular(AppRadii.pill),
                  border: Border.all(color: border),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    icon,
                    const SizedBox(width: 6),
                    Text(
                      label,
                      style: AppTypography.control.copyWith(
                        fontWeight: FontWeight.w600,
                        color: fg,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
    }

    return Wrap(
      key: const ValueKey('today-hero-rollcall-actions'),
      spacing: 8,
      runSpacing: 8,
      children: [
        if (onRefresh != null)
          pill(
            key: const ValueKey('today-hero-check-rollcall'),
            icon: refreshing
                ? SizedBox(
                    width: 14,
                    height: 14,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: iconColor,
                    ),
                  )
                : Icon(AppIcons.refresh, size: 15, color: iconColor),
            label: refreshing ? '检测中' : '检测签到',
            onTap: refreshing
                ? null
                : () {
                    unawaited(onRefresh!());
                  },
          ),
        if (onScanQr != null)
          pill(
            key: const ValueKey('today-hero-scan-qr'),
            icon: Icon(AppIcons.qr, size: 15, color: iconColor),
            label: '扫码',
            onTap: onScanQr,
          ),
      ],
    );
  }
}

class OtherPendingRollcallsStrip extends StatelessWidget {
  const OtherPendingRollcallsStrip({
    super.key,
    required this.items,
    required this.onOpenRollcallItem,
  });

  final List<RollcallItem> items;
  final ValueChanged<RollcallItem>? onOpenRollcallItem;

  @override
  Widget build(BuildContext context) {
    final p = AppPalette.of(context);
    return TodayCardSurface(
      key: const ValueKey('today-other-rollcalls-strip'),
      accentTint: true,
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (var i = 0; i < items.length; i++) ...[
            if (i > 0) ...[
              const SizedBox(height: 8),
              Divider(height: 1, thickness: 1, color: p.divider),
              const SizedBox(height: 8),
            ],
            Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      AppTruncatedText(
                        items[i].courseTitle.isEmpty
                            ? '进行中的签到'
                            : items[i].courseTitle,
                        style: AppTypography.listTitle.copyWith(color: p.ink),
                      ),
                      const SizedBox(height: 4),
                      AppStatusBadge(
                        rollcallTypeLabel(items[i].type),
                        tone: AppStatusTone.accent,
                        pill: true,
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 10),
                FilledButton(
                  key: ValueKey(
                    'today-other-rollcall-cta-${items[i].rollcallId}',
                  ),
                  onPressed: onOpenRollcallItem == null
                      ? null
                      : () => onOpenRollcallItem!(items[i]),
                  style: FilledButton.styleFrom(
                    minimumSize: const Size(0, AppDensity.controlHeightCompact),
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    visualDensity: VisualDensity.compact,
                  ),
                  child: Text(items[i].isQrcode ? '扫码签到' : '立即签到'),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

class InitialSyncStatusPill extends StatelessWidget {
  const InitialSyncStatusPill({super.key});

  @override
  Widget build(BuildContext context) {
    final p = AppPalette.of(context);
    return Container(
      key: const ValueKey('today-initial-sync-pill'),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: p.accentSoft,
        borderRadius: BorderRadius.circular(AppRadii.subWell),
        border: Border.all(color: p.primary.withValues(alpha: 0.2)),
      ),
      child: Row(
        children: [
          SizedBox(
            width: 12,
            height: 12,
            child: CircularProgressIndicator(
              strokeWidth: 1.8,
              color: p.primary,
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              '正在同步课表、作业与校园信息',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: AppTypography.control.copyWith(
                fontWeight: FontWeight.w500,
                color: p.primary,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class RollcallFeedbackPill extends StatelessWidget {
  const RollcallFeedbackPill({super.key, required this.feedback});

  final TodayRollcallFeedback feedback;

  @override
  Widget build(BuildContext context) {
    final p = AppPalette.of(context);
    final (Color bg, Color fg, IconData icon) = switch (feedback.tone) {
      TodayRollcallFeedbackTone.info => (
        p.accentSoft,
        p.primary,
        AppIcons.rollcall,
      ),
      TodayRollcallFeedbackTone.success => (
        p.successSurface,
        p.success,
        AppIcons.checkCircle,
      ),
      TodayRollcallFeedbackTone.warning => (
        p.warningSurface,
        p.warning,
        AppIcons.clock,
      ),
      TodayRollcallFeedbackTone.error => (
        p.dangerSoft,
        p.danger,
        AppIcons.refresh,
      ),
    };
    return Container(
      key: const ValueKey('today-rollcall-feedback'),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(AppRadii.subWell),
        border: Border.all(color: fg.withValues(alpha: 0.24)),
      ),
      child: Row(
        children: [
          Icon(icon, size: 15, color: fg),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              feedback.message,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: AppTypography.control.copyWith(
                fontWeight: FontWeight.w600,
                color: fg,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
