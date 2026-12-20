import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:xmu_hub/app/app_page_routes.dart';
import 'package:xmu_hub/app/app_service_symbol.dart';
import 'package:xmu_hub/app/chrome.dart';
import 'package:xmu_hub/app/destinations.dart';
import 'package:xmu_hub/app/shell_navigation.dart';
import 'package:xmu_hub/core/theme/app_tokens.dart';
import 'package:xmu_hub/features/agenda/agenda_models.dart';
import 'package:xmu_hub/features/agenda/agenda_page.dart';
import 'package:xmu_hub/features/agenda/agenda_providers.dart';
import 'package:xmu_hub/features/auth/auth_controller.dart';
import 'package:xmu_hub/features/campus/campus_search_page.dart';
import 'package:xmu_hub/features/campus/campus_summary.dart';
import 'package:xmu_hub/features/campus/campus_summary_providers.dart';
import 'package:xmu_hub/features/campus/today_copywriting.dart';
import 'package:xmu_hub/features/classrooms/classroom_page.dart';
import 'package:xmu_hub/features/homework/homework_badge.dart';
import 'package:xmu_hub/features/homework/homework_cache.dart';
import 'package:xmu_hub/features/homework/homework_detail_page.dart';
import 'package:xmu_hub/features/homework/homework_hub_page.dart';
import 'package:xmu_hub/features/homework/homework_models.dart';
import 'package:xmu_hub/features/location/account_campus_atlas_page.dart';
import 'package:xmu_hub/features/rollcall/rollcall_account.dart';
import 'package:xmu_hub/features/rollcall/rollcall_hub_page.dart';
import 'package:xmu_hub/features/schedule/academic_providers.dart';
import 'package:xmu_hub/features/schedule/academic_schedule.dart';
import 'package:xmu_hub/features/settings/courses_page.dart';
import 'package:xmu_hub/features/settings/settings_page.dart';
import 'package:xmu_hub/features/update/app_update_controller.dart';

/// Primary daily dashboard answering:
/// 1. Current / next class & room
/// 2. Pending homework / DDL with truthful cache coverage
/// 3. Upcoming exams & agenda items
/// 4. Quick jumps to daily campus services
///
/// Reads local/cached providers only (zero new network requests).
class TodayHomePage extends ConsumerWidget {
  const TodayHomePage({
    super.key,
    this.onTimetable,
    this.onHomework,
    this.onOpenHomework,
    this.onAgenda,
    this.onRollcall,
    this.onClassrooms,
    this.onCampusMap,
    this.onSearch,
    this.onSignIn,
  });

  final VoidCallback? onTimetable;
  final VoidCallback? onHomework;
  final ValueChanged<HomeworkItem>? onOpenHomework;
  final VoidCallback? onAgenda;
  final VoidCallback? onRollcall;
  final VoidCallback? onClassrooms;
  final VoidCallback? onCampusMap;
  final VoidCallback? onSearch;
  final VoidCallback? onSignIn;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final auth = ref.watch(authControllerProvider);
    final scope = ref.watch(selectedRollcallAccountProvider);
    final uid = scope ?? auth.profile?.id;
    final scheduleSyncing =
        auth.isSignedIn &&
        uid != null &&
        ref.watch(academicSyncingUidsProvider.select((s) => s.contains(uid)));
    final cached = ref.watch(campusCachedDataProvider);
    final now = ref.watch(campusTimeProvider);
    final hasUpdate = ref.watch(
      appUpdateControllerProvider.select((c) => c.update != null),
    );
    final agendaAsync = ref.watch(agendaItemsProvider);
    final upcomingExams = (agendaAsync.valueOrNull ?? const <AgendaItem>[])
        .where(
          (item) =>
              item.kind == AgendaItemKind.exam &&
              !item.effectiveEndAt.isBefore(now),
        )
        .toList(growable: false);

    final cachedValue = cached.valueOrNull;
    return TodayHomeView(
      data: cachedValue ?? const CampusCachedData(),
      now: now,
      upcomingExams: upcomingExams,
      signedIn: auth.isSignedIn,
      loading: auth.isSignedIn && cached.isLoading && !cached.hasValue,
      scheduleSyncing: scheduleSyncing,
      accountName: auth.profile?.name,
      hasUpdate: hasUpdate,
      onSettings: () => AppPageRoutes.push(context, const SettingsPage()),
      onSignIn:
          onSignIn ??
          () => AppMobileUi.useTouchChrome(context)
              ? AppPageRoutes.push(context, const SettingsPage())
              : ShellNavigation.instance.open(AppDestination.settings),
      onTimetable:
          onTimetable ??
          () => AppPageRoutes.push(context, CoursesPage(assistUserId: scope)),
      onHomework:
          onHomework ??
          () => AppPageRoutes.push(context, const HomeworkHubPage()),
      onOpenHomework:
          onOpenHomework ??
          (item) => AppPageRoutes.push(context, HomeworkDetailPage(seed: item)),
      onAgenda:
          onAgenda ?? () => AppPageRoutes.push(context, const AgendaPage()),
      onRollcall:
          onRollcall ??
          () => AppPageRoutes.push(context, const RollcallHubPage()),
      onClassrooms:
          onClassrooms ??
          () => AppPageRoutes.push(context, const ClassroomsPage()),
      onCampusMap:
          onCampusMap ??
          () => AppPageRoutes.push(context, const AccountCampusAtlasPage()),
      onSearch:
          onSearch ??
          () => AppPageRoutes.push(context, const CampusSearchPage()),
    );
  }
}

/// Pure, deterministic view for [TodayHomePage], suitable for widget tests.
class TodayHomeView extends StatelessWidget {
  const TodayHomeView({
    super.key,
    required this.data,
    required this.now,
    this.upcomingExams = const [],
    this.signedIn = true,
    this.loading = false,
    this.scheduleSyncing = false,
    this.accountName,
    this.onSignIn,
    required this.onTimetable,
    required this.onHomework,
    required this.onOpenHomework,
    this.onAgenda,
    this.onRollcall,
    this.onClassrooms,
    this.onCampusMap,
    this.onSearch,
    this.onSettings,
    this.hasUpdate = false,
  });

  final CampusCachedData data;
  final DateTime now;
  final List<AgendaItem> upcomingExams;
  final bool signedIn;
  final bool loading;
  final bool scheduleSyncing;
  final String? accountName;
  final VoidCallback? onSignIn;
  final VoidCallback onTimetable;
  final VoidCallback onHomework;
  final ValueChanged<HomeworkItem> onOpenHomework;
  final VoidCallback? onAgenda;
  final VoidCallback? onRollcall;
  final VoidCallback? onClassrooms;
  final VoidCallback? onCampusMap;
  final VoidCallback? onSearch;
  final VoidCallback? onSettings;
  final bool hasUpdate;

  static const double _wideBreakpoint = 840.0;
  static const int _maxHomeworkPreview = 3;
  static const int _maxExamPreview = 3;

  @override
  Widget build(BuildContext context) {
    final padX = AppSpace.pageXOf(context);
    final stackGap = AppSpace.stackOf(context);
    final touch = AppMobileUi.useTouchChrome(context);
    final subtitle = formatTodayDateHeader(now, schedule: data.schedule);

    return PageScaffold(
      title: '今日',
      subtitle: subtitle,
      compactHeader: touch,
      trailing: touch
          ? null
          : (onSearch == null
                ? null
                : AppIconButton(
                    key: const ValueKey('today-header-search'),
                    tooltip: '全局搜索',
                    icon: const Icon(AppIcons.search, size: 18),
                    onPressed: onSearch,
                  )),
      child: AppPageViewport(
        maxWidth: AppLayout.workspaceMaxWidth,
        builder: (context, contentInsets) => LayoutBuilder(
          builder: (context, constraints) {
            final wide = constraints.maxWidth >= _wideBreakpoint;
            final pagePadding =
                contentInsets +
                EdgeInsets.fromLTRB(padX, AppSpace.sm, padX, AppSpace.xxl);

            if (!signedIn) {
              return SingleChildScrollView(
                padding: pagePadding,
                child: Column(
                  key: const ValueKey('today-signed-out'),
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    _SignedOutHeroCard(onSignIn: onSignIn),
                    SizedBox(height: stackGap),
                    _QuickActionsStrip(
                      onRollcall: onRollcall,
                      onClassrooms: onClassrooms,
                      onCampusMap: onCampusMap,
                      onSearch: onSearch,
                    ),
                  ],
                ),
              );
            }

            final pendingHomework = selectPendingHomeworkTodos(
              data.homework,
              now,
            );
            final hasHomework = pendingHomework.isNotEmpty;
            final hasExams = upcomingExams.isNotEmpty;
            final allClear = !loading && !hasHomework && !hasExams;

            final courseHero = _TodayClassHeroCard(
              schedule: data.schedule,
              now: now,
              loading: loading,
              scheduleSyncing: scheduleSyncing,
              onTimetable: onTimetable,
            );
            final quickActions = _QuickActionsStrip(
              onRollcall: onRollcall,
              onClassrooms: onClassrooms,
              onCampusMap: onCampusMap,
              onSearch: onSearch,
            );

            final taskWidgets = <Widget>[
              if (allClear)
                _AllClearStrip(
                  coverage: data.homeworkCoverage,
                  onHomework: onHomework,
                  onAgenda: onAgenda,
                )
              else if (loading) ...[
                _PendingHomeworkCard(
                  data: data,
                  pending: pendingHomework,
                  now: now,
                  loading: true,
                  maxItems: _maxHomeworkPreview,
                  onHomework: onHomework,
                  onOpenHomework: onOpenHomework,
                ),
                if (hasExams) ...[
                  SizedBox(height: stackGap),
                  _UpcomingExamsCard(
                    exams: upcomingExams,
                    now: now,
                    maxItems: _maxExamPreview,
                    onAgenda: onAgenda,
                  ),
                ],
              ] else ...[
                if (hasHomework)
                  _PendingHomeworkCard(
                    data: data,
                    pending: pendingHomework,
                    now: now,
                    loading: false,
                    maxItems: _maxHomeworkPreview,
                    onHomework: onHomework,
                    onOpenHomework: onOpenHomework,
                  )
                else
                  _MinimalEmptyLinkStrip(
                    key: const ValueKey('today-homework-empty'),
                    message: _homeworkEmptyMessage(data.homeworkCoverage),
                    linkLabel: '查看作业',
                    linkKey: const ValueKey('today-open-homework'),
                    onPressed: onHomework,
                  ),
                SizedBox(height: stackGap),
                if (hasExams)
                  _UpcomingExamsCard(
                    exams: upcomingExams,
                    now: now,
                    maxItems: _maxExamPreview,
                    onAgenda: onAgenda,
                  )
                else
                  _MinimalEmptyLinkStrip(
                    key: const ValueKey('today-exams-empty'),
                    message: '近期暂无考试安排',
                    linkLabel: '查看日程',
                    linkKey: const ValueKey('today-open-agenda'),
                    onPressed: onAgenda,
                  ),
              ],
            ];

            if (wide) {
              return SingleChildScrollView(
                padding: pagePadding,
                child: Row(
                  key: const ValueKey('today-wide-layout'),
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      flex: 11,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          courseHero,
                          SizedBox(height: stackGap),
                          quickActions,
                        ],
                      ),
                    ),
                    const SizedBox(width: AppSpace.xl),
                    Expanded(
                      flex: 10,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: taskWidgets,
                      ),
                    ),
                  ],
                ),
              );
            }

            return SingleChildScrollView(
              padding: pagePadding,
              child: Column(
                key: const ValueKey('today-compact-layout'),
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  courseHero,
                  SizedBox(height: stackGap),
                  quickActions,
                  SizedBox(height: stackGap),
                  ...taskWidgets,
                ],
              ),
            );
          },
        ),
      ),
    );
  }
}

class _SignedOutHeroCard extends StatelessWidget {
  const _SignedOutHeroCard({this.onSignIn});

  final VoidCallback? onSignIn;

  @override
  Widget build(BuildContext context) {
    final p = AppPalette.of(context);
    return AppGlassSurface(
      hero: true,
      padding: const EdgeInsets.all(AppSpace.lg),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const AppStatusBadge('未登录', tone: AppStatusTone.neutral, pill: true),
          const SizedBox(height: AppSpace.md),
          Text(
            '登录厦大账号，开启今日概览',
            style: AppTypography.cardTitle.copyWith(color: p.ink),
          ),
          const SizedBox(height: AppSpace.xs),
          Text(
            '自动汇总今日课程、教室位置、待办作业与近期考试安排',
            style: AppTypography.body.copyWith(color: p.muted),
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

class _TodayClassHeroCard extends StatelessWidget {
  const _TodayClassHeroCard({
    required this.schedule,
    required this.now,
    required this.loading,
    required this.scheduleSyncing,
    required this.onTimetable,
  });

  final AcademicSchedule? schedule;
  final DateTime now;
  final bool loading;
  final bool scheduleSyncing;
  final VoidCallback onTimetable;

  @override
  Widget build(BuildContext context) {
    final p = AppPalette.of(context);
    final currentSchedule = schedule;
    final summary = currentSchedule == null
        ? const CampusCourseSummary()
        : selectCampusCourses(currentSchedule, now);
    final current = summary.current;
    final next = summary.next;
    final primary = current ?? next;
    final secondary = current != null ? next : summary.afterNext;
    final calmCopy = !loading && primary == null
        ? resolveTodayCalmCopy(
            now: now,
            schedule: currentSchedule,
            summary: summary,
            scheduleSyncing: scheduleSyncing,
          )
        : null;

    return AppGlassSurface(
      key: const ValueKey('today-class-hero'),
      hero: true,
      padding: const EdgeInsets.all(AppSpace.lg),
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
                      ? const AppStatusBadge(
                          '正在上课',
                          tone: AppStatusTone.accent,
                          pill: true,
                        )
                      : next != null
                      ? const AppStatusBadge(
                          '下一节',
                          tone: AppStatusTone.success,
                          pill: true,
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
                onPressed: onTimetable,
              ),
            ],
          ),
          const SizedBox(height: AppSpace.md),
          if (loading)
            const _TodaySkeleton(lines: 3)
          else if (calmCopy != null)
            _HeroCalmMessage(title: calmCopy.title, detail: calmCopy.subtitle)
          else ...[
            AppTruncatedText(
              primary!.title,
              key: const ValueKey('today-hero-course-title'),
              style: AppTypography.cardTitle.copyWith(color: p.ink),
            ),
            const SizedBox(height: AppSpace.sm),
            Wrap(
              spacing: AppSpace.md,
              runSpacing: AppSpace.xs,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                _MetaChip(
                  icon: AppIcons.clock,
                  label: '${_formatHm(primary.start)} - ${_formatHm(primary.end)}',
                  highlight: current != null,
                ),
                _MetaChip(
                  icon: AppIcons.location,
                  label: primary.room.isEmpty ? '教室未提供' : primary.room,
                ),
                _MetaChip(
                  icon: AppIcons.calendar,
                  label: current != null
                      ? _formatOngoingRemaining(primary.end.difference(now))
                      : '${formatRelativeCountdown(primary.start.difference(now))}上课',
                  highlight: current != null,
                ),
              ],
            ),
            if (secondary != null) ...[
              const SizedBox(height: AppSpace.md),
              Container(
                key: const ValueKey('today-hero-secondary-class'),
                padding: const EdgeInsets.symmetric(
                  horizontal: AppSpace.sm,
                  vertical: 10,
                ),
                decoration: BoxDecoration(
                  color: p.subWell,
                  borderRadius: BorderRadius.circular(AppRadii.subWell),
                  border: Border.all(color: p.subWellRim),
                ),
                child: Row(
                  children: [
                    AppStatusBadge(
                      current != null ? '随后' : '之后',
                      tone: AppStatusTone.neutral,
                    ),
                    const SizedBox(width: AppSpace.sm),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          AppTruncatedText(
                            secondary.title,
                            style: AppTypography.body.copyWith(
                              fontWeight: FontWeight.w600,
                              color: p.ink,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            '${_formatHm(secondary.start)} - ${_formatHm(secondary.end)}  ${secondary.room.isEmpty ? '教室未提供' : secondary.room}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: AppTypography.caption.copyWith(
                              color: p.muted,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ],
        ],
      ),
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
          style: AppTypography.cardTitle.copyWith(fontSize: 18, color: p.ink),
        ),
        const SizedBox(height: 6),
        Text(detail, style: AppTypography.body.copyWith(color: p.muted)),
      ],
    );
  }
}

class _MetaChip extends StatelessWidget {
  const _MetaChip({
    required this.icon,
    required this.label,
    this.highlight = false,
  });

  final IconData icon;
  final String label;
  final bool highlight;

  @override
  Widget build(BuildContext context) {
    final p = AppPalette.of(context);
    final fg = highlight ? p.primary : p.muted;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: 14, color: fg),
        const SizedBox(width: 5),
        Text(
          label,
          style: AppTypography.body.copyWith(
            fontSize: 13,
            fontWeight: highlight ? FontWeight.w600 : FontWeight.w500,
            color: highlight ? p.primary : p.inkBody,
          ),
        ),
      ],
    );
  }
}

class _QuickActionsStrip extends StatelessWidget {
  const _QuickActionsStrip({
    this.onRollcall,
    this.onClassrooms,
    this.onCampusMap,
    this.onSearch,
  });

  final VoidCallback? onRollcall;
  final VoidCallback? onClassrooms;
  final VoidCallback? onCampusMap;
  final VoidCallback? onSearch;

  @override
  Widget build(BuildContext context) {
    return Row(
      key: const ValueKey('today-quick-actions'),
      children: [
        Expanded(
          child: _QuickActionPill(
            key: const ValueKey('today-action-rollcall'),
            label: '课堂签到',
            icon: AppIcons.rollcallSelected,
            tone: AppServiceTone.primary,
            onTap: onRollcall,
          ),
        ),
        const SizedBox(width: AppSpace.xs),
        Expanded(
          child: _QuickActionPill(
            key: const ValueKey('today-action-classrooms'),
            label: '空教室',
            icon: AppIcons.serviceClassrooms,
            tone: AppServiceTone.teal,
            onTap: onClassrooms,
          ),
        ),
        const SizedBox(width: AppSpace.xs),
        Expanded(
          child: _QuickActionPill(
            key: const ValueKey('today-action-map'),
            label: '校园地图',
            icon: AppIcons.serviceMap,
            tone: AppServiceTone.emerald,
            onTap: onCampusMap,
          ),
        ),
        const SizedBox(width: AppSpace.xs),
        Expanded(
          child: _QuickActionPill(
            key: const ValueKey('today-action-search'),
            label: '全局搜索',
            icon: AppIcons.search,
            tone: AppServiceTone.indigo,
            onTap: onSearch,
          ),
        ),
      ],
    );
  }
}

class _QuickActionPill extends StatelessWidget {
  const _QuickActionPill({
    super.key,
    required this.label,
    required this.icon,
    required this.tone,
    this.onTap,
  });

  final String label;
  final IconData icon;
  final AppServiceTone tone;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final p = AppPalette.of(context);
    return AppHoverSurface(
      onTap: onTap,
      outlined: false,
      backgroundColor: Colors.transparent,
      hoverColor: p.hover,
      pressedColor: p.cardHover,
      borderRadius: BorderRadius.circular(AppRadii.card),
      padding: const EdgeInsets.symmetric(
        horizontal: 4,
        vertical: AppSpace.sm,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          AppServiceSymbol(icon: icon, size: 40, tone: tone),
          const SizedBox(height: 6),
          AppTruncatedText(
            label,
            textAlign: TextAlign.center,
            style: AppTypography.caption.copyWith(
              fontWeight: FontWeight.w500,
              color: p.inkBody,
            ),
          ),
        ],
      ),
    );
  }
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
    final message = switch (coverage) {
      HomeworkCacheCoverage.complete => '近期无待办作业与考试',
      HomeworkCacheCoverage.partial => '部分课程尚未同步，近期暂无已知考试',
      HomeworkCacheCoverage.unknown => '打开作业同步待办，近期暂无考试',
    };
    return Container(
      key: const ValueKey('today-all-clear'),
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpace.md,
        vertical: 12,
      ),
      decoration: BoxDecoration(
        color: p.insetSurface,
        borderRadius: BorderRadius.circular(AppRadii.card),
      ),
      child: Row(
        children: [
          Icon(
            AppIcons.checkCircle,
            size: 16,
            color: coverage == HomeworkCacheCoverage.complete
                ? p.success
                : p.muted,
          ),
          const SizedBox(width: AppSpace.sm),
          Expanded(
            child: Text(
              message,
              style: AppTypography.caption.copyWith(
                fontSize: 13,
                color: p.muted,
              ),
            ),
          ),
          const SizedBox(width: AppSpace.sm),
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
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: AppSpace.xs, vertical: 2),
      child: Row(
        children: [
          Expanded(
            child: Text(
              message,
              style: AppTypography.caption.copyWith(
                fontSize: 13,
                color: p.muted,
              ),
            ),
          ),
          if (onPressed != null)
            AppTextLink(linkLabel, key: linkKey, onPressed: onPressed!),
        ],
      ),
    );
  }
}

String _homeworkEmptyMessage(HomeworkCacheCoverage coverage) =>
    switch (coverage) {
      HomeworkCacheCoverage.complete => '暂无待办作业',
      HomeworkCacheCoverage.partial => '部分课程尚未同步',
      HomeworkCacheCoverage.unknown => '打开作业查看待办',
    };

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
    final activeCount = countActiveHomeworkTodos(pending, now);
    final overdueOnlyCount = pending.length - activeCount;
    final visible = pending.take(maxItems).toList(growable: false);

    return Panel(
      key: const ValueKey('today-homework-card'),
      lifted: true,
      outlined: true,
      padding: const EdgeInsets.all(AppSpace.lg),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Row(
                  children: [
                    Text(
                      '待办作业',
                      style: AppTypography.sectionTitle.copyWith(color: p.ink),
                    ),
                    if (!loading && pending.isNotEmpty) ...[
                      const SizedBox(width: AppSpace.xs),
                      AppStatusBadge(
                        activeCount > 0
                            ? '$activeCount'
                            : '$overdueOnlyCount 逾期',
                        tone: activeCount > 0
                            ? AppStatusTone.accent
                            : AppStatusTone.warning,
                        pill: true,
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
          const SizedBox(height: AppSpace.md),
          if (loading)
            const _TodaySkeleton(lines: 2)
          else if (pending.isEmpty)
            Text(
              switch (data.homeworkCoverage) {
                HomeworkCacheCoverage.complete => '暂无待办事项',
                HomeworkCacheCoverage.partial => '部分课程尚未同步',
                HomeworkCacheCoverage.unknown => '打开作业查看待办',
              },
              key: const ValueKey('today-homework-empty'),
              style: AppTypography.body.copyWith(color: p.muted),
            )
          else ...[
            for (var i = 0; i < visible.length; i++) ...[
              if (i > 0) const SizedBox(height: AppSpace.xs),
              _HomeworkTodoTile(
                item: visible[i],
                now: now,
                onTap: () => onOpenHomework(visible[i]),
              ),
            ],
            if (pending.length > visible.length) ...[
              const SizedBox(height: AppSpace.sm),
              Text(
                '还有 ${pending.length - visible.length} 项待办作业',
                style: AppTypography.caption.copyWith(color: p.muted),
              ),
            ],
          ],
          if (!loading &&
              pending.isNotEmpty &&
              data.homeworkCoverage == HomeworkCacheCoverage.partial) ...[
            const SizedBox(height: AppSpace.sm),
            Text(
              data.homeworkTotalCourses > 0
                  ? '部分课程尚未同步（已同步 ${data.homeworkCachedCourses}/${data.homeworkTotalCourses} 门）'
                  : '部分课程尚未同步',
              key: const ValueKey('today-homework-partial-notice'),
              style: AppTypography.caption.copyWith(color: p.muted),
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
    final due = item.dueAt?.toLocal();
    final overdue = due != null && due.isBefore(now);
    final urgent =
        due != null &&
        !overdue &&
        due.difference(now) <= const Duration(hours: 24);
    final deadline = _formatHomeworkDue(item, now);

    return AppHoverSurface(
      key: ValueKey('today-homework-item-${item.id}'),
      onTap: onTap,
      backgroundColor: p.insetSurface,
      hoverColor: p.cardHover,
      pressedColor: p.hover,
      borderRadius: BorderRadius.circular(AppRadii.subWell),
      padding: const EdgeInsets.all(AppSpace.sm),
      child: Row(
        children: [
          Container(
            width: 36,
            height: 36,
            decoration: BoxDecoration(
              color: p.documentSurface,
              borderRadius: BorderRadius.circular(10),
            ),
            child: Icon(
              AppIcons.todoDocument,
              size: 20,
              color: p.documentAccent,
            ),
          ),
          const SizedBox(width: AppSpace.sm),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                AppTruncatedText(
                  item.title.trim().isEmpty ? '未命名作业' : item.title,
                  style: AppTypography.body.copyWith(
                    fontWeight: FontWeight.w600,
                    color: p.ink,
                  ),
                ),
                const SizedBox(height: 2),
                AppTruncatedText(
                  item.courseName.trim().isEmpty ? '课程作业' : item.courseName,
                  style: AppTypography.caption.copyWith(color: p.muted),
                ),
              ],
            ),
          ),
          const SizedBox(width: AppSpace.sm),
          AppStatusBadge(
            deadline,
            tone: overdue
                ? AppStatusTone.danger
                : urgent
                ? AppStatusTone.warning
                : AppStatusTone.neutral,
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
    final visible = exams.take(maxItems).toList(growable: false);

    return Panel(
      key: const ValueKey('today-exams-card'),
      lifted: true,
      outlined: true,
      padding: const EdgeInsets.all(AppSpace.lg),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  '近期考试',
                  style: AppTypography.sectionTitle.copyWith(color: p.ink),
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
          const SizedBox(height: AppSpace.md),
          if (visible.isEmpty)
            Text(
              '近期暂无考试安排',
              key: const ValueKey('today-exams-empty'),
              style: AppTypography.body.copyWith(color: p.muted),
            )
          else
            for (var i = 0; i < visible.length; i++) ...[
              if (i > 0) const SizedBox(height: AppSpace.xs),
              _ExamAgendaTile(item: visible[i], now: now, onTap: onAgenda),
            ],
        ],
      ),
    );
  }
}

class _ExamAgendaTile extends StatelessWidget {
  const _ExamAgendaTile({
    required this.item,
    required this.now,
    this.onTap,
  });

  final AgendaItem item;
  final DateTime now;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final p = AppPalette.of(context);
    final start = item.startAt.toLocal();
    final end = item.effectiveEndAt.toLocal();
    final countdown = _formatExamCountdown(start, now);
    final isSoon = start.difference(now) <= const Duration(days: 3);

    return AppHoverSurface(
      key: ValueKey('today-exam-item-${item.id}'),
      onTap: onTap,
      backgroundColor: p.insetSurface,
      hoverColor: p.cardHover,
      pressedColor: p.hover,
      borderRadius: BorderRadius.circular(AppRadii.subWell),
      padding: const EdgeInsets.all(AppSpace.sm),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const AppServiceSymbol(
            icon: AppIcons.serviceExams,
            size: 36,
            tone: AppServiceTone.amber,
          ),
          const SizedBox(width: AppSpace.sm),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                AppTruncatedText(
                  item.title,
                  style: AppTypography.body.copyWith(
                    fontWeight: FontWeight.w600,
                    color: p.ink,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  '${start.month}月${start.day}日 ${_formatHm(start)} - ${_formatHm(end)}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppTypography.caption.copyWith(color: p.muted),
                ),
                if (item.location.trim().isNotEmpty) ...[
                  const SizedBox(height: 2),
                  Row(
                    children: [
                      Icon(AppIcons.location, size: 12, color: p.subtle),
                      const SizedBox(width: 4),
                      Expanded(
                        child: AppTruncatedText(
                          item.location,
                          style: AppTypography.caption.copyWith(color: p.muted),
                        ),
                      ),
                    ],
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(width: AppSpace.sm),
          AppStatusBadge(
            countdown,
            tone: item.urgent || isSoon
                ? AppStatusTone.warning
                : AppStatusTone.neutral,
          ),
        ],
      ),
    );
  }
}

class _TodaySkeleton extends StatelessWidget {
  const _TodaySkeleton({required this.lines});

  final int lines;

  @override
  Widget build(BuildContext context) {
    final p = AppPalette.of(context);
    final widths = [0.76, 0.56, 0.64];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (var i = 0; i < lines; i++) ...[
          if (i > 0) const SizedBox(height: 10),
          FractionallySizedBox(
            widthFactor: widths[i % widths.length],
            alignment: Alignment.centerLeft,
            child: Container(
              height: i == 0 ? 16 : 11,
              decoration: BoxDecoration(
                color: p.muted.withValues(alpha: p.isDark ? 0.18 : 0.12),
                borderRadius: BorderRadius.circular(5),
              ),
            ),
          ),
        ],
      ],
    );
  }
}

String _formatHm(DateTime t) {
  final local = t.toLocal();
  return '${local.hour.toString().padLeft(2, '0')}:${local.minute.toString().padLeft(2, '0')}';
}

String _formatOngoingRemaining(Duration remaining) {
  if (remaining.inMinutes <= 1) return '即将下课';
  if (remaining.inHours >= 1) {
    final h = remaining.inHours;
    final m = remaining.inMinutes % 60;
    return m > 0 ? '还剩 $h 小时 $m 分' : '还剩 $h 小时';
  }
  return '还剩 ${remaining.inMinutes} 分钟';
}

String _formatHomeworkDue(HomeworkItem item, DateTime now) {
  final due = item.dueAt?.toLocal();
  if (due == null) return '无截止日期';
  if (due.isBefore(now)) return '已截止';
  final localNow = now.toLocal();
  final dayDiff = DateTime(due.year, due.month, due.day)
      .difference(DateTime(localNow.year, localNow.month, localNow.day))
      .inDays;
  final hm = _formatHm(due);
  if (dayDiff == 0) return '今天 $hm';
  if (dayDiff == 1) return '明天 $hm';
  return '${due.month}/${due.day} $hm';
}

String _formatExamCountdown(DateTime start, DateTime now) {
  final localNow = now.toLocal();
  if (!start.isAfter(localNow)) return '进行中';
  final dayDiff = DateTime(start.year, start.month, start.day)
      .difference(DateTime(localNow.year, localNow.month, localNow.day))
      .inDays;
  if (dayDiff <= 0) return '今天';
  if (dayDiff == 1) return '明天';
  return '$dayDiff天后';
}
