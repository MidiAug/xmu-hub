import 'package:flutter/material.dart';
import 'package:xmu_hub/app/chrome.dart';
import 'package:xmu_hub/core/theme/app_tokens.dart';
import 'package:xmu_hub/core/widgets/app_animated_metric.dart';
import 'package:xmu_hub/features/agenda/agenda_models.dart';
import 'package:xmu_hub/features/campus/campus_summary_providers.dart';
import 'package:xmu_hub/features/campus/today_card_surface.dart';
import 'package:xmu_hub/features/campus/today_home_logic.dart';
import 'package:xmu_hub/features/homework/homework_badge.dart';
import 'package:xmu_hub/features/homework/homework_cache.dart';
import 'package:xmu_hub/features/homework/homework_models.dart';

List<Widget> buildTodayAcademicCards({
  required CampusCachedData data,
  required DateTime now,
  required List<AgendaItem> upcomingExams,
  required bool loading,
  required VoidCallback onHomework,
  required ValueChanged<HomeworkItem> onOpenHomework,
  required VoidCallback? onAgenda,
  required double siblingGap,
}) {
  const maxItems = 3;
  final pendingHomework = selectPendingHomeworkTodos(data.homework, now);
  final hasHomework = pendingHomework.isNotEmpty;
  final hasExams = upcomingExams.isNotEmpty;
  final allClear = !loading && !hasHomework && !hasExams;

  if (allClear) {
    return [
      _AllClearStrip(
        coverage: data.homeworkCoverage,
        onHomework: onHomework,
        onAgenda: onAgenda,
      ),
    ];
  }
  return [
    if (loading || hasHomework)
      _PendingHomeworkCard(
        data: data,
        pending: pendingHomework,
        now: now,
        loading: loading,
        maxItems: maxItems,
        onHomework: onHomework,
        onOpenHomework: onOpenHomework,
      )
    else
      _MinimalEmptyLinkStrip(
        key: const ValueKey('today-homework-empty'),
        message: homeworkEmptyMessage(data.homeworkCoverage),
        linkLabel: '查看作业',
        linkKey: const ValueKey('today-open-homework'),
        onPressed: onHomework,
      ),
    if (!loading || hasExams) SizedBox(height: siblingGap),
    if (hasExams)
      _UpcomingExamsCard(
        exams: upcomingExams,
        now: now,
        maxItems: maxItems,
        onAgenda: onAgenda,
      )
    else if (!loading)
      _MinimalEmptyLinkStrip(
        key: const ValueKey('today-exams-empty'),
        message: '近期暂无考试安排',
        linkLabel: '查看日程',
        linkKey: const ValueKey('today-open-agenda'),
        onPressed: onAgenda,
      ),
  ];
}

class _AllClearStrip extends StatelessWidget {
  const _AllClearStrip({
    required this.coverage,
    required this.onHomework,
    this.onAgenda,
  });

  final HomeworkCacheCoverage coverage;
  final VoidCallback onHomework;
  final VoidCallback? onAgenda;

  @override
  Widget build(BuildContext context) {
    final p = AppPalette.of(context);
    final complete = coverage == HomeworkCacheCoverage.complete;
    final message = allClearMessage(coverage);
    return TodayCardSurface(
      key: const ValueKey('today-all-clear'),
      radius: 20,
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      child: Row(
        children: [
          Container(
            width: 30,
            height: 30,
            decoration: BoxDecoration(
              color: complete ? p.successSurface : p.insetSurface,
              shape: BoxShape.circle,
            ),
            child: Icon(
              AppIcons.checkCircle,
              size: 16,
              color: complete ? p.success : p.muted,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              message,
              style: AppTypography.control.copyWith(color: p.inkBody),
            ),
          ),
          const SizedBox(width: 8),
          AppTextLink(
            '作业',
            key: const ValueKey('today-open-homework'),
            onPressed: onHomework,
          ),
          if (onAgenda != null) ...[
            const SizedBox(width: AppSpace.sm),
            AppTextLink(
              '日程',
              key: const ValueKey('today-open-agenda'),
              onPressed: onAgenda!,
            ),
          ],
        ],
      ),
    );
  }
}

class _MinimalEmptyLinkStrip extends StatelessWidget {
  const _MinimalEmptyLinkStrip({
    super.key,
    required this.message,
    required this.linkLabel,
    required this.linkKey,
    this.onPressed,
  });

  final String message;
  final String linkLabel;
  final Key linkKey;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final p = AppPalette.of(context);
    final highContrast = MediaQuery.highContrastOf(context);
    return DecoratedBox(
      decoration: BoxDecoration(
        color: p.insetSurface,
        borderRadius: BorderRadius.circular(AppRadii.card),
        border: highContrast ? Border.all(color: p.borderStrong) : null,
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        child: Row(
          children: [
            Expanded(
              child: Text(
                message,
                style: AppTypography.control.copyWith(
                  fontWeight: FontWeight.w400,
                  color: p.muted,
                ),
              ),
            ),
            if (onPressed != null)
              AppTextLink(linkLabel, key: linkKey, onPressed: onPressed!),
          ],
        ),
      ),
    );
  }
}

class _PendingHomeworkCard extends StatelessWidget {
  const _PendingHomeworkCard({
    required this.data,
    required this.pending,
    required this.now,
    required this.loading,
    required this.maxItems,
    required this.onHomework,
    required this.onOpenHomework,
  });

  final CampusCachedData data;
  final List<HomeworkItem> pending;
  final DateTime now;
  final bool loading;
  final int maxItems;
  final VoidCallback onHomework;
  final ValueChanged<HomeworkItem> onOpenHomework;

  @override
  Widget build(BuildContext context) {
    final p = AppPalette.of(context);
    final touch = AppMobileUi.useTouchChrome(context);
    final activeCount = countActiveHomeworkTodos(pending, now);
    final notice = partialHomeworkNotice(
      coverage: data.homeworkCoverage,
      cachedCourses: data.homeworkCachedCourses,
      totalCourses: data.homeworkTotalCourses,
    );
    final visible = pending.take(maxItems).toList(growable: false);

    return TodayCardSurface(
      key: const ValueKey('today-homework-card'),
      padding: touch
          ? const EdgeInsets.fromLTRB(16, 14, 16, 10)
          : const EdgeInsets.fromLTRB(18, 16, 18, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Row(
                  children: [
                    Text(
                      '作业',
                      style: AppTypography.listTitle.copyWith(color: p.ink),
                    ),
                    if (!loading && pending.isNotEmpty) ...[
                      const SizedBox(width: 6),
                      AppAnimatedMetric(
                        value: activeCount > 0
                            ? '$activeCount'
                            : '${pending.length} 逾期',
                        style: AppTypography.listTitle.copyWith(
                          fontWeight: FontWeight.w600,
                          color: activeCount > 0 ? p.muted : p.warning,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              AppTextLink(
                '查看全部',
                key: const ValueKey('today-open-homework'),
                onPressed: onHomework,
              ),
            ],
          ),
          const SizedBox(height: 6),
          if (loading)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 6),
              child: TodaySkeleton(lines: 2),
            )
          else if (pending.isEmpty)
            Padding(
              padding: const EdgeInsets.only(bottom: 4),
              child: Text(
                homeworkEmptyMessage(data.homeworkCoverage),
                key: const ValueKey('today-homework-empty'),
                style: AppTypography.control.copyWith(
                  fontWeight: FontWeight.w400,
                  color: p.muted,
                ),
              ),
            )
          else ...[
            for (var i = 0; i < visible.length; i++) ...[
              if (i > 0) Divider(height: 1, thickness: 1, color: p.divider),
              _HomeworkTodoTile(
                item: visible[i],
                now: now,
                onTap: () => onOpenHomework(visible[i]),
              ),
            ],
            if (pending.length > visible.length) ...[
              Divider(height: 1, thickness: 1, color: p.divider),
              Padding(
                padding: const EdgeInsets.only(top: 10, bottom: 2),
                child: Text(
                  '还有 ${pending.length - visible.length} 项未交作业',
                  style: AppTypography.control.copyWith(
                    fontWeight: FontWeight.w400,
                    color: p.muted,
                  ),
                ),
              ),
            ],
          ],
          if (!loading && pending.isNotEmpty && notice != null) ...[
            const SizedBox(height: 6),
            Text(
              notice,
              key: const ValueKey('today-homework-partial-notice'),
              style: AppTypography.control.copyWith(
                fontWeight: FontWeight.w400,
                color: p.muted,
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _HomeworkTodoTile extends StatelessWidget {
  const _HomeworkTodoTile({
    required this.item,
    required this.now,
    required this.onTap,
  });

  final HomeworkItem item;
  final DateTime now;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final p = AppPalette.of(context);

    final deadline = formatHomeworkDue(item, now);
    final deadlineColor = switch (homeworkDeadline(item, now)) {
      TodayDeadline.overdue => p.danger,
      TodayDeadline.urgent => p.warning,
      TodayDeadline.soon => p.primary,
      TodayDeadline.normal => p.muted,
    };

    return AppHoverSurface(
      key: ValueKey('today-homework-item-${item.id}'),
      onTap: onTap,
      outlined: false,
      backgroundColor: Colors.transparent,
      hoverColor: p.hover,
      pressedColor: p.cardHover,
      borderRadius: BorderRadius.circular(AppRadii.subWell),
      padding: const EdgeInsets.symmetric(horizontal: 2, vertical: 9),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                AppTruncatedText(
                  item.title.trim().isEmpty ? '未命名作业' : item.title,
                  style: AppTypography.listTitle.copyWith(color: p.ink),
                ),
                const SizedBox(height: 3),
                AppTruncatedText(
                  item.courseName.trim().isEmpty ? '课程作业' : item.courseName,
                  style: AppTypography.control.copyWith(
                    fontWeight: FontWeight.w400,
                    color: p.muted,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 12),
          Text(
            deadline,
            style: AppTypography.tabular(
              AppTypography.control.copyWith(color: deadlineColor),
            ),
          ),
        ],
      ),
    );
  }
}

class _UpcomingExamsCard extends StatelessWidget {
  const _UpcomingExamsCard({
    required this.exams,
    required this.now,
    required this.maxItems,
    this.onAgenda,
  });

  final List<AgendaItem> exams;
  final DateTime now;
  final int maxItems;
  final VoidCallback? onAgenda;

  @override
  Widget build(BuildContext context) {
    final p = AppPalette.of(context);
    final touch = AppMobileUi.useTouchChrome(context);
    final visible = exams.take(maxItems).toList(growable: false);

    return TodayCardSurface(
      key: const ValueKey('today-exams-card'),
      padding: touch
          ? const EdgeInsets.fromLTRB(16, 14, 16, 10)
          : const EdgeInsets.fromLTRB(18, 16, 18, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  '近期考试',
                  style: AppTypography.listTitle.copyWith(color: p.ink),
                ),
              ),
              if (onAgenda != null)
                AppTextLink(
                  '查看日程',
                  key: const ValueKey('today-open-agenda'),
                  onPressed: onAgenda!,
                ),
            ],
          ),
          const SizedBox(height: 6),
          if (visible.isEmpty)
            Padding(
              padding: const EdgeInsets.only(bottom: 4),
              child: Text(
                '近期暂无考试安排',
                key: const ValueKey('today-exams-empty'),
                style: AppTypography.control.copyWith(
                  fontWeight: FontWeight.w400,
                  color: p.muted,
                ),
              ),
            )
          else
            for (var i = 0; i < visible.length; i++) ...[
              if (i > 0) Divider(height: 1, thickness: 1, color: p.divider),
              _ExamAgendaTile(item: visible[i], now: now, onTap: onAgenda),
            ],
        ],
      ),
    );
  }
}

class _ExamAgendaTile extends StatelessWidget {
  const _ExamAgendaTile({required this.item, required this.now, this.onTap});

  final AgendaItem item;
  final DateTime now;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final p = AppPalette.of(context);
    final start = item.startAt.toLocal();
    final end = item.effectiveEndAt.toLocal();
    final countdown = formatExamCountdown(start, now);
    final emphasize = emphasizeExam(item, now);

    return AppHoverSurface(
      key: ValueKey('today-exam-item-${item.id}'),
      onTap: onTap,
      outlined: false,
      backgroundColor: Colors.transparent,
      hoverColor: p.hover,
      pressedColor: p.cardHover,
      borderRadius: BorderRadius.circular(AppRadii.subWell),
      padding: const EdgeInsets.symmetric(horizontal: 2, vertical: 9),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Container(
            width: 44,
            height: 44,
            decoration: BoxDecoration(
              color: emphasize ? p.dangerSoft : p.insetSurface,
              borderRadius: BorderRadius.circular(AppRadii.subWell),
              border: Border.all(
                color: emphasize
                    ? p.dangerRim
                    : p.divider.withValues(alpha: 0.65),
              ),
            ),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Text(
                  '${start.month}月',
                  style: AppTypography.control.copyWith(
                    height: 1.1,
                    color: emphasize ? p.danger : p.muted,
                  ),
                ),
                const SizedBox(height: 1),
                Text(
                  '${start.day}',
                  style: AppTypography.tabular(
                    AppTypography.listTitle.copyWith(
                      height: 1.1,
                      fontWeight: FontWeight.w700,
                      color: p.ink,
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                AppTruncatedText(
                  item.title,
                  style: AppTypography.listTitle.copyWith(color: p.ink),
                ),
                const SizedBox(height: 3),
                Text(
                  '${formatHm(start)}–${formatHm(end)}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppTypography.tabular(
                    AppTypography.control.copyWith(
                      fontWeight: FontWeight.w400,
                      color: p.muted,
                    ),
                  ),
                ),
                if (item.location.trim().isNotEmpty) ...[
                  const SizedBox(height: 2),
                  Row(
                    children: [
                      Icon(AppIcons.location, size: 13, color: p.subtle),
                      const SizedBox(width: 4),
                      Expanded(
                        child: AppTruncatedText(
                          item.location,
                          style: AppTypography.control.copyWith(
                            fontWeight: FontWeight.w400,
                            color: p.muted,
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(width: 12),
          Text(
            countdown,
            style: AppTypography.tabular(
              AppTypography.control.copyWith(
                color: emphasize ? p.warning : p.muted,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
