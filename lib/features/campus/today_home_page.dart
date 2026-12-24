import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:xmu_hub/app/app_page_routes.dart';
import 'package:xmu_hub/app/app_service_symbol.dart';
import 'package:xmu_hub/app/chrome.dart';
import 'package:xmu_hub/core/theme/app_tokens.dart';
import 'package:xmu_hub/core/widgets/app_animated_metric.dart';
import 'package:xmu_hub/core/widgets/app_tactile_surface.dart';
import 'package:xmu_hub/features/agenda/agenda_models.dart';
import 'package:xmu_hub/features/agenda/agenda_page.dart';
import 'package:xmu_hub/features/agenda/agenda_providers.dart';
import 'package:xmu_hub/features/auth/auth_controller.dart';
import 'package:xmu_hub/features/auth/login_page.dart';
import 'package:xmu_hub/features/campus/campus_search_page.dart';
import 'package:xmu_hub/features/campus/campus_summary.dart';
import 'package:xmu_hub/features/campus/campus_summary_providers.dart';
import 'package:xmu_hub/features/campus/today_copywriting.dart';
import 'package:xmu_hub/features/campus/today_shortcuts.dart';
import 'package:xmu_hub/features/campus/today_shortcuts_editor_sheet.dart';
import 'package:xmu_hub/features/classrooms/classroom_page.dart';
import 'package:xmu_hub/features/courseware/courseware_models.dart';
import 'package:xmu_hub/features/courseware/courseware_page.dart';
import 'package:xmu_hub/features/grades/gpa_page.dart';
import 'package:xmu_hub/features/homework/homework_badge.dart';
import 'package:xmu_hub/features/homework/homework_cache.dart';
import 'package:xmu_hub/features/homework/homework_detail_page.dart';
import 'package:xmu_hub/features/homework/homework_hub_page.dart';
import 'package:xmu_hub/features/homework/homework_models.dart';
import 'package:xmu_hub/features/lifestyle/life_services_page.dart';
import 'package:xmu_hub/features/location/account_campus_atlas_page.dart';
import 'package:xmu_hub/features/logistics/logistics_page.dart';
import 'package:xmu_hub/features/rollcall/rollcall_account.dart';
import 'package:xmu_hub/features/rollcall/rollcall_hub_page.dart';
import 'package:xmu_hub/features/schedule/academic_providers.dart';
import 'package:xmu_hub/features/schedule/academic_schedule.dart';
import 'package:xmu_hub/features/settings/courses_page.dart';
import 'package:xmu_hub/features/settings/settings_page.dart';
import 'package:xmu_hub/features/shuttle/shuttle_page.dart';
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
    final auth = ref.watch(
      authControllerProvider.select(
        (s) => (
          isSignedIn: s.isSignedIn,
          uid: s.profile?.id,
          name: s.profile?.name,
        ),
      ),
    );
    final scope = ref.watch(selectedRollcallAccountProvider);
    final uid = scope ?? auth.uid;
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

    final shortcuts = ref.watch(todayShortcutsProvider);
    final cachedValue = cached.valueOrNull;

    final openTimetable =
        onTimetable ??
        () => AppPageRoutes.push(context, CoursesPage(assistUserId: scope));
    final openHomework =
        onHomework ??
        () => AppPageRoutes.push(context, const HomeworkHubPage());
    final openAgenda =
        onAgenda ?? () => AppPageRoutes.push(context, const AgendaPage());
    final openRollcall =
        onRollcall ??
        () => AppPageRoutes.push(context, const RollcallHubPage());
    final openClassrooms =
        onClassrooms ??
        () => AppPageRoutes.push(context, const ClassroomsPage());
    final openCampusMap =
        onCampusMap ??
        () => AppPageRoutes.push(context, const AccountCampusAtlasPage());

    void openShortcut(TodayShortcutId id) {
      switch (id) {
        case TodayShortcutId.rollcall:
          openRollcall();
        case TodayShortcutId.classrooms:
          openClassrooms();
        case TodayShortcutId.campusMap:
          openCampusMap();
        case TodayShortcutId.lifeServices:
          AppPageRoutes.push(context, const LifeServicesPage());
        case TodayShortcutId.timetable:
          openTimetable();
        case TodayShortcutId.homework:
          openHomework();
        case TodayShortcutId.shuttle:
          AppPageRoutes.push(context, const ShuttlePage());
        case TodayShortcutId.courseware:
          AppPageRoutes.push(
            context,
            const CoursewarePage(initialTab: CoursewareTab.materials),
          );
        case TodayShortcutId.gpa:
          AppPageRoutes.push(context, const GpaPage());
        case TodayShortcutId.logistics:
          AppPageRoutes.push(context, const LogisticsPage());
        case TodayShortcutId.agenda:
          openAgenda();
      }
    }

    return TodayHomeView(
      data: cachedValue ?? const CampusCachedData(),
      now: now,
      upcomingExams: upcomingExams,
      signedIn: auth.isSignedIn,
      loading: auth.isSignedIn && cached.isLoading && !cached.hasValue,
      scheduleSyncing: scheduleSyncing,
      accountName: auth.name,
      hasUpdate: hasUpdate,
      shortcuts: shortcuts,
      onOpenShortcut: openShortcut,
      onEditShortcuts: () => showTodayShortcutsEditor(context),
      onSettings: () => AppPageRoutes.push(context, const SettingsPage()),
      onSignIn: onSignIn ?? () => showLoginDialog(context),
      onTimetable: openTimetable,
      onHomework: openHomework,
      onOpenHomework:
          onOpenHomework ??
          (item) => AppPageRoutes.push(context, HomeworkDetailPage(seed: item)),
      onAgenda: openAgenda,
      onRollcall: openRollcall,
      onClassrooms: openClassrooms,
      onCampusMap: openCampusMap,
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
    this.shortcuts = defaultTodayShortcuts,
    this.onOpenShortcut,
    this.onEditShortcuts,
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
  final List<TodayShortcutId> shortcuts;
  final ValueChanged<TodayShortcutId>? onOpenShortcut;
  final VoidCallback? onEditShortcuts;

  VoidCallback? _resolveShortcutTap(TodayShortcutId id) {
    if (onOpenShortcut != null) {
      return () => onOpenShortcut!(id);
    }
    return switch (id) {
      TodayShortcutId.rollcall => onRollcall,
      TodayShortcutId.classrooms => onClassrooms,
      TodayShortcutId.campusMap => onCampusMap,
      TodayShortcutId.timetable => onTimetable,
      TodayShortcutId.homework => onHomework,
      TodayShortcutId.agenda => onAgenda,
      _ => null,
    };
  }

  static const double _wideBreakpoint = 840.0;
  static const int _maxHomeworkPreview = 3;
  static const int _maxExamPreview = 3;
  static const ScrollPhysics _scrollPhysics =
      _ScrollOnlyWhenOverflowingPhysics();

  @override
  Widget build(BuildContext context) {
    final padX = AppSpace.pageXOf(context);
    final touch = AppMobileUi.useTouchChrome(context);
    final subtitle = formatTodayDateHeader(now, schedule: data.schedule);
    final siblingGap = touch ? AppSpace.sm : AppSpace.md;
    final sectionGap = touch ? AppSpace.md : AppSpace.lg;

    return PageScaffold(
      title: '今日',
      subtitle: subtitle,
      showHeader: !touch,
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
            final bottomGap = touch
                ? (contentInsets.bottom > 0 ? AppSpace.xs : AppSpace.lg)
                : AppSpace.lg;
            final pagePadding =
                contentInsets +
                EdgeInsets.fromLTRB(padX, AppSpace.sm, padX, bottomGap);

            if (!signedIn) {
              return SingleChildScrollView(
                physics: _scrollPhysics,
                padding: pagePadding,
                child: Column(
                  key: const ValueKey('today-signed-out'),
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (touch) ...[
                      _MobileEditorialDateHeader(subtitle: subtitle),
                      const SizedBox(height: AppSpace.sm),
                    ],
                    _SignedOutHeroCard(onSignIn: onSignIn),
                    SizedBox(height: sectionGap),
                    _QuickActionsStrip(
                      shortcuts: shortcuts,
                      resolveTap: _resolveShortcutTap,
                      onEdit: onEditShortcuts,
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
              shortcuts: shortcuts,
              resolveTap: _resolveShortcutTap,
              onEdit: onEditShortcuts,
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
                  SizedBox(height: siblingGap),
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
                SizedBox(height: siblingGap),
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
                physics: _scrollPhysics,
                padding: pagePadding,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (touch) ...[
                      _MobileEditorialDateHeader(subtitle: subtitle),
                      const SizedBox(height: AppSpace.sm),
                    ],
                    Row(
                      key: const ValueKey('today-wide-layout'),
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(
                          flex: 11,
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              courseHero,
                              SizedBox(height: sectionGap),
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
                  ],
                ),
              );
            }

            return SingleChildScrollView(
              physics: _scrollPhysics,
              padding: pagePadding,
              child: Column(
                key: const ValueKey('today-compact-layout'),
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (touch) ...[
                    _MobileEditorialDateHeader(subtitle: subtitle),
                    const SizedBox(height: AppSpace.sm),
                  ],
                  courseHero,
                  SizedBox(height: sectionGap),
                  ...taskWidgets,
                  SizedBox(height: sectionGap),
                  quickActions,
                ],
              ),
            );
          },
        ),
      ),
    );
  }
}

/// Prevents phantom drag/bounce when all Today content fits inside the viewport,
/// while preserving native platform scroll physics whenever content overflows.
class _ScrollOnlyWhenOverflowingPhysics extends ScrollPhysics {
  const _ScrollOnlyWhenOverflowingPhysics({super.parent});

  @override
  _ScrollOnlyWhenOverflowingPhysics applyTo(ScrollPhysics? ancestor) {
    return _ScrollOnlyWhenOverflowingPhysics(parent: buildParent(ancestor));
  }

  @override
  bool shouldAcceptUserOffset(ScrollMetrics position) {
    return position.maxScrollExtent > position.minScrollExtent;
  }
}

/// Editorial mobile date header: bold date beside a crisp hairline metadata pill.
class _MobileEditorialDateHeader extends StatelessWidget {
  const _MobileEditorialDateHeader({required this.subtitle});

  final String subtitle;

  @override
  Widget build(BuildContext context) {
    final p = AppPalette.of(context);
    final splitAt = subtitle.indexOf(' ');
    final datePart = splitAt > 0 ? subtitle.substring(0, splitAt) : subtitle;
    final metaPart = splitAt > 0 ? subtitle.substring(splitAt).trim() : '';

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 2),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Flexible(
            child: Text(
              datePart,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: AppTypography.cardTitle.copyWith(
                fontSize: 24,
                height: 1.15,
                fontWeight: FontWeight.w700,
                letterSpacing: -0.2,
                color: p.ink,
              ),
            ),
          ),
          if (metaPart.isNotEmpty) ...[
            const SizedBox(width: 10),
            Flexible(
              child: Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 4,
                ),
                decoration: BoxDecoration(
                  color: p.surface.withValues(alpha: p.isDark ? 0.8 : 0.92),
                  borderRadius: BorderRadius.circular(AppRadii.pill),
                  border: Border.all(
                    color: p.divider.withValues(alpha: p.isDark ? 0.9 : 0.85),
                  ),
                ),
                child: Text(
                  metaPart,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppTypography.caption.copyWith(
                    fontWeight: FontWeight.w600,
                    color: p.muted,
                  ),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// Unified surface for Today dashboard cards: hairline border, soft ambient
/// shadow, optional porcelain tint, or high-contrast obsidian spotlight anchor.
class _TodayCardSurface extends StatelessWidget {
  const _TodayCardSurface({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(18),
    this.radius = 20,
    this.accentTint = false,
    this.spotlight = false,
  });

  final Widget child;
  final EdgeInsetsGeometry padding;
  final double radius;
  final bool accentTint;
  final bool spotlight;

  @override
  Widget build(BuildContext context) {
    final p = AppPalette.of(context);
    final highContrast = MediaQuery.highContrastOf(context);
    final borderRadius = BorderRadius.circular(radius);
    final useSpotlight = spotlight && !highContrast;

    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: borderRadius,
        color: highContrast || (!accentTint && !useSpotlight)
            ? p.surface
            : null,
        gradient: useSpotlight
            ? LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: p.isDark
                    ? const [
                        Color(0xFF1E325C),
                        Color(0xFF162440),
                        Color(0xFF111827),
                      ]
                    : const [
                        Color(0xFF131D33),
                        Color(0xFF1B2D52),
                        Color(0xFF14213D),
                      ],
              )
            : !highContrast && accentTint
            ? LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: p.isDark
                    ? const [Color(0xFF232A38), Color(0xFF1D2432)]
                    : const [Color(0xFFFFFFFF), Color(0xFFF6F9FF)],
              )
            : null,
        border: Border.all(
          color: highContrast
              ? p.borderStrong
              : useSpotlight
              ? Colors.white.withValues(alpha: 0.14)
              : accentTint
              ? p.heroRim
              : p.divider.withValues(alpha: 0.65),
        ),
        boxShadow: highContrast
            ? null
            : useSpotlight
            ? [
                BoxShadow(
                  color: const Color(0xFF112244).withValues(
                    alpha: p.isDark ? 0.42 : 0.22,
                  ),
                  blurRadius: 24,
                  offset: const Offset(0, 10),
                ),
              ]
            : [
                BoxShadow(
                  color: Colors.black.withValues(
                    alpha: p.isDark ? 0.22 : 0.035,
                  ),
                  blurRadius: 16,
                  offset: const Offset(0, 4),
                ),
              ],
      ),
      child: Padding(padding: padding, child: child),
    );
  }
}

class _SignedOutHeroCard extends StatelessWidget {
  const _SignedOutHeroCard({this.onSignIn});

  final VoidCallback? onSignIn;

  @override
  Widget build(BuildContext context) {
    final p = AppPalette.of(context);
    final touch = AppMobileUi.useTouchChrome(context);
    return _TodayCardSurface(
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
    final touch = AppMobileUi.useTouchChrome(context);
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

    double? ongoingProgress;
    if (current != null) {
      final totalSeconds = current.end.difference(current.start).inSeconds;
      if (totalSeconds > 0) {
        final elapsed = now.difference(current.start).inSeconds;
        ongoingProgress = (elapsed / totalSeconds).clamp(0.04, 1.0);
      }
    }

    final spotlight =
        !loading && primary != null && !MediaQuery.highContrastOf(context);
    final heroInk = spotlight ? Colors.white : p.ink;
    final heroMuted = spotlight
        ? Colors.white.withValues(alpha: 0.72)
        : p.muted;
    final heroDivider = spotlight
        ? Colors.white.withValues(alpha: 0.14)
        : p.divider;

    return _TodayCardSurface(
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
                          trailing: _formatOngoingRemaining(
                            current.end.difference(now),
                          ),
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
                              '${formatRelativeCountdown(next.start.difference(now))}上课',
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
            const _TodaySkeleton(lines: 3)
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
                  label:
                      '${_formatHm(primary.start)}–${_formatHm(primary.end)}',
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
                        '${_formatHm(secondary.start)}–${_formatHm(secondary.end)}',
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

class _QuickActionsStrip extends StatelessWidget {
  const _QuickActionsStrip({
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
    final message = switch (coverage) {
      HomeworkCacheCoverage.complete => '近期无未交作业与考试',
      HomeworkCacheCoverage.partial => '部分课程尚未同步，近期暂无已知考试',
      HomeworkCacheCoverage.unknown => '前往同步作业，近期暂无考试',
    };
    return _TodayCardSurface(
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

String _homeworkEmptyMessage(HomeworkCacheCoverage coverage) =>
    switch (coverage) {
      HomeworkCacheCoverage.complete => '暂无未交作业',
      HomeworkCacheCoverage.partial => '部分课程尚未同步',
      HomeworkCacheCoverage.unknown => '前往查看作业',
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
    final touch = AppMobileUi.useTouchChrome(context);
    final activeCount = countActiveHomeworkTodos(pending, now);
    final overdueOnlyCount = pending.length - activeCount;
    final visible = pending.take(maxItems).toList(growable: false);

    return _TodayCardSurface(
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
                            : '$overdueOnlyCount 逾期',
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
              child: _TodaySkeleton(lines: 2),
            )
          else if (pending.isEmpty)
            Padding(
              padding: const EdgeInsets.only(bottom: 4),
              child: Text(
                switch (data.homeworkCoverage) {
                  HomeworkCacheCoverage.complete => '暂无未交作业',
                  HomeworkCacheCoverage.partial => '部分课程尚未同步',
                  HomeworkCacheCoverage.unknown => '前往查看作业',
                },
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
          if (!loading &&
              pending.isNotEmpty &&
              data.homeworkCoverage == HomeworkCacheCoverage.partial) ...[
            const SizedBox(height: 6),
            Text(
              data.homeworkTotalCourses > 0
                  ? '部分课程尚未同步（已同步 ${data.homeworkCachedCourses}/${data.homeworkTotalCourses} 门）'
                  : '部分课程尚未同步',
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
    final due = item.dueAt?.toLocal();
    final overdue = due != null && due.isBefore(now);
    final urgent =
        due != null &&
        !overdue &&
        due.difference(now) <= const Duration(hours: 24);
    final soon =
        due != null &&
        !overdue &&
        !urgent &&
        due.difference(now) <= const Duration(hours: 72);
    final deadline = _formatHomeworkDue(item, now);
    final deadlineColor = overdue
        ? p.danger
        : urgent
        ? p.warning
        : soon
        ? p.primary
        : p.muted;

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

    return _TodayCardSurface(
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
    final emphasize = item.urgent || isSoon;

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
                color: emphasize ? p.dangerRim : p.divider.withValues(alpha: 0.65),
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
                  '${_formatHm(start)}–${_formatHm(end)}',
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
                borderRadius: BorderRadius.circular(AppRadii.xs),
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
