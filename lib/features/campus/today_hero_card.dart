import 'package:flutter/material.dart';
import 'package:xmu_hub/app/chrome.dart';
import 'package:xmu_hub/core/theme/app_tokens.dart';
import 'package:xmu_hub/core/widgets/app_animated_metric.dart';
import 'package:xmu_hub/features/agenda/agenda_providers.dart';
import 'package:xmu_hub/features/campus/today_card_surface.dart';
import 'package:xmu_hub/features/campus/today_copywriting.dart';
import 'package:xmu_hub/features/campus/today_home_logic.dart';
import 'package:xmu_hub/features/campus/today_rollcall_widgets.dart';
import 'package:xmu_hub/features/rollcall/rollcall_models.dart';

class SignedOutHeroCard extends StatelessWidget {
  const SignedOutHeroCard({super.key, this.onSignIn});

  final VoidCallback? onSignIn;

  @override
  Widget build(BuildContext context) {
    final p = AppPalette.of(context);
    final touch = AppMobileUi.useTouchChrome(context);
    return TodayCardSurface(
      accentTint: true,
      padding: EdgeInsets.all(touch ? AppSpace.md : AppSpace.lg),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const AppStatusBadge('未登录', tone: AppStatusTone.neutral, pill: true),
          const SizedBox(height: AppSpace.md),
          Text(
            '登录厦大账号，开启今日概览',
            style: AppTypography.cardTitle.copyWith(
              height: 1.25,
              fontWeight: FontWeight.w700,
              letterSpacing: -0.3,
              color: p.ink,
            ),
          ),
          const SizedBox(height: AppSpace.xs),
          Text(
            '自动汇总今日课程、教室位置、作业与近期考试安排',
            style: AppTypography.control.copyWith(
              fontWeight: FontWeight.w400,
              color: p.muted,
            ),
          ),
          if (onSignIn != null) ...[
            const SizedBox(height: AppSpace.lg),
            AppButton(
              key: const ValueKey('today-sign-in-button'),
              label: '前往登录',
              icon: AppIcons.login,
              onPressed: onSignIn,
            ),
          ],
        ],
      ),
    );
  }
}

class TodayClassHeroCard extends StatelessWidget {
  const TodayClassHeroCard({
    super.key,
    required this.hero,
    required this.onTimetable,
    this.rollcallRefreshing = false,
    this.onRefreshRollcalls,
    this.onOpenRollcallItem,
    this.onScanQr,
  });

  final TodayHeroSummary hero;
  final VoidCallback onTimetable;
  final bool rollcallRefreshing;
  final Future<void> Function()? onRefreshRollcalls;
  final ValueChanged<RollcallItem>? onOpenRollcallItem;
  final VoidCallback? onScanQr;

  @override
  Widget build(BuildContext context) {
    final p = AppPalette.of(context);
    final touch = AppMobileUi.useTouchChrome(context);
    final loading = hero.loading;
    final current = hero.courses.current;
    final next = hero.courses.next;
    final primary = hero.primary;
    final secondary = hero.secondary;
    final calmCopy = hero.calmCopy;
    final ongoingProgress = hero.ongoingProgress;
    final heroPendingRollcall = hero.pending;

    final spotlight =
        !loading && primary != null && !MediaQuery.highContrastOf(context);
    final heroInk = spotlight ? Colors.white : p.ink;
    final heroMuted = spotlight
        ? Colors.white.withValues(alpha: 0.72)
        : p.muted;
    final heroDivider = spotlight
        ? Colors.white.withValues(alpha: 0.14)
        : p.divider;

    return TodayCardSurface(
      key: const ValueKey('today-class-hero'),
      accentTint: !loading && primary != null,
      spotlight: spotlight,
      padding: EdgeInsets.all(touch ? AppSpace.md : AppSpace.lg),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: loading
                      ? const AppStatusBadge(
                          '读取中',
                          tone: AppStatusTone.neutral,
                          pill: true,
                        )
                      : current != null
                      ? _LiveStatusEyebrow(
                          label: '正在上课',
                          trailing: hero.remainingLabel!,
                          color: spotlight
                              ? const Color(0xFF7CB8FF)
                              : p.primary,
                          trailingColor: spotlight
                              ? Colors.white.withValues(alpha: 0.84)
                              : null,
                          glow: true,
                        )
                      : next != null
                      ? _LiveStatusEyebrow(
                          label: '下一节',
                          trailing:
                              '${formatRelativeCountdown(hero.untilNext!)}上课',
                          color: spotlight
                              ? const Color(0xFF34D399)
                              : p.success,
                          trailingColor: spotlight
                              ? Colors.white.withValues(alpha: 0.84)
                              : null,
                          glow: spotlight,
                        )
                      : calmCopy?.badgeLabel != null
                      ? AppStatusBadge(
                          calmCopy!.badgeLabel!,
                          tone:
                              calmCopy.scenario ==
                                  TodayCalmScenario.scheduleSyncing
                              ? AppStatusTone.accent
                              : AppStatusTone.neutral,
                          pill: true,
                        )
                      : const SizedBox.shrink(),
                ),
              ),
              AppTextLink(
                '课表',
                key: const ValueKey('today-open-timetable'),
                textStyle: spotlight
                    ? AppTypography.control.copyWith(
                        fontWeight: FontWeight.w600,
                        color: const Color(0xFF93C5FD),
                      )
                    : null,
                onPressed: onTimetable,
              ),
            ],
          ),
          SizedBox(height: touch ? 10 : 14),
          if (loading)
            const TodaySkeleton(lines: 3)
          else if (calmCopy != null)
            _HeroCalmMessage(title: calmCopy.title, detail: calmCopy.subtitle)
          else ...[
            AppTruncatedText(
              primary!.title,
              key: const ValueKey('today-hero-course-title'),
              style: AppTypography.cardTitle.copyWith(
                height: 1.25,
                fontWeight: FontWeight.w700,
                letterSpacing: -0.3,
                color: heroInk,
              ),
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 14,
              runSpacing: 6,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                _MetaChip(
                  icon: AppIcons.clock,
                  label: '${formatHm(primary.start)}–${formatHm(primary.end)}',
                  highlight: current != null,
                  tabular: true,
                  onDark: spotlight,
                ),
                _MetaChip(
                  icon: AppIcons.location,
                  label: primary.room.isEmpty ? '教室未提供' : primary.room,
                  onDark: spotlight,
                ),
              ],
            ),
            if (ongoingProgress != null) ...[
              const SizedBox(height: 12),
              AppMicroGauge(
                progress: ongoingProgress,
                height: 4,
                fillColor: spotlight ? const Color(0xFF60A5FA) : p.primary,
                trackColor: spotlight
                    ? Colors.white.withValues(alpha: 0.16)
                    : p.accentSoft,
                livePulse: true,
              ),
            ],
            if (heroPendingRollcall != null) ...[
              const SizedBox(height: 12),
              HeroPendingRollcallStrip(
                item: heroPendingRollcall,
                spotlight: spotlight,
                onOpen: onOpenRollcallItem == null
                    ? null
                    : () => onOpenRollcallItem!(heroPendingRollcall),
              ),
            ] else if (hero.answered) ...[
              const SizedBox(height: 12),
              HeroAnsweredRollcallBadge(spotlight: spotlight),
            ] else if (hero.inRollcallWindow &&
                (onRefreshRollcalls != null || onScanQr != null)) ...[
              const SizedBox(height: 12),
              HeroIdleRollcallActions(
                spotlight: spotlight,
                refreshing: rollcallRefreshing,
                onRefresh: onRefreshRollcalls,
                onScanQr: onScanQr,
              ),
            ],
            if (secondary != null) ...[
              SizedBox(height: touch ? 12 : 16),
              Divider(height: 1, thickness: 1, color: heroDivider),
              SizedBox(height: touch ? 10 : 14),
              Column(
                key: const ValueKey('today-hero-secondary-class'),
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    current != null ? '随后' : '之后',
                    style: AppTypography.control.copyWith(color: heroMuted),
                  ),
                  const SizedBox(height: 6),
                  Row(
                    children: [
                      Expanded(
                        child: AppTruncatedText(
                          secondary.title,
                          style: AppTypography.listTitle.copyWith(
                            color: heroInk,
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Text(
                        '${formatHm(secondary.start)}–${formatHm(secondary.end)}',
                        style: AppTypography.tabular(
                          AppTypography.control.copyWith(color: heroMuted),
                        ),
                      ),
                    ],
                  ),
                  if (secondary.room.isNotEmpty) ...[
                    const SizedBox(height: 3),
                    Text(
                      secondary.room,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppTypography.control.copyWith(
                        fontWeight: FontWeight.w400,
                        color: heroMuted,
                      ),
                    ),
                  ],
                ],
              ),
            ],
          ],
        ],
      ),
    );
  }
}

class _LiveStatusEyebrow extends StatelessWidget {
  const _LiveStatusEyebrow({
    required this.label,
    required this.trailing,
    required this.color,
    this.trailingColor,
    this.glow = false,
  });

  final String label;
  final String trailing;
  final Color color;
  final Color? trailingColor;
  final bool glow;

  @override
  Widget build(BuildContext context) {
    final p = AppPalette.of(context);
    return Wrap(
      spacing: 8,
      runSpacing: 2,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 7,
              height: 7,
              decoration: BoxDecoration(
                color: color,
                shape: BoxShape.circle,
                boxShadow: glow
                    ? [
                        BoxShadow(
                          color: color.withValues(alpha: 0.45),
                          blurRadius: 6,
                          spreadRadius: 1,
                        ),
                      ]
                    : null,
              ),
            ),
            const SizedBox(width: 6),
            Text(
              label,
              style: AppTypography.control.copyWith(
                fontWeight: FontWeight.w600,
                color: color,
              ),
            ),
          ],
        ),
        Text(
          trailing,
          style: AppTypography.tabular(
            AppTypography.control.copyWith(
              color:
                  trailingColor ??
                  (glow ? color.withValues(alpha: 0.85) : p.muted),
            ),
          ),
        ),
      ],
    );
  }
}

class _HeroCalmMessage extends StatelessWidget {
  const _HeroCalmMessage({required this.title, required this.detail});

  final String title;
  final String detail;

  @override
  Widget build(BuildContext context) {
    final p = AppPalette.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          title,
          style: AppTypography.cardTitle.copyWith(
            height: 1.25,
            fontWeight: FontWeight.w700,
            letterSpacing: -0.3,
            color: p.ink,
          ),
        ),
        const SizedBox(height: 6),
        Text(
          detail,
          style: AppTypography.control.copyWith(
            fontWeight: FontWeight.w400,
            color: p.muted,
          ),
        ),
      ],
    );
  }
}

class _MetaChip extends StatelessWidget {
  const _MetaChip({
    required this.icon,
    required this.label,
    this.highlight = false,
    this.tabular = false,
    this.onDark = false,
  });

  final IconData icon;
  final String label;
  final bool highlight;
  final bool tabular;
  final bool onDark;

  @override
  Widget build(BuildContext context) {
    final p = AppPalette.of(context);
    final fg = onDark
        ? (highlight
              ? const Color(0xFF93C5FD)
              : Colors.white.withValues(alpha: 0.72))
        : (highlight ? p.primary : p.muted);
    final textColor = onDark
        ? (highlight
              ? const Color(0xFFDBEAFE)
              : Colors.white.withValues(alpha: 0.88))
        : (highlight ? p.primary : p.inkBody);
    final style = AppTypography.control.copyWith(
      fontWeight: highlight ? FontWeight.w600 : FontWeight.w500,
      color: textColor,
    );
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: 14, color: fg),
        const SizedBox(width: 5),
        Flexible(
          child: Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: tabular ? AppTypography.tabular(style) : style,
          ),
        ),
      ],
    );
  }
}
