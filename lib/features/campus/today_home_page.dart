import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:xmu_hub/app/app_page_routes.dart';
import 'package:xmu_hub/app/chrome.dart';
import 'package:xmu_hub/app/destinations.dart';
import 'package:xmu_hub/app/shell_tab_scope.dart';
import 'package:xmu_hub/app/startup_prewarm.dart';
import 'package:xmu_hub/core/theme/app_tokens.dart';
import 'package:xmu_hub/features/agenda/agenda_models.dart';
import 'package:xmu_hub/features/agenda/agenda_page.dart';
import 'package:xmu_hub/features/agenda/agenda_providers.dart';
import 'package:xmu_hub/features/auth/auth_controller.dart';
import 'package:xmu_hub/features/auth/login_page.dart';
import 'package:xmu_hub/features/campus/campus_search_page.dart';
import 'package:xmu_hub/features/campus/campus_summary_providers.dart';
import 'package:xmu_hub/features/campus/today_academic_cards.dart';
import 'package:xmu_hub/features/campus/today_copywriting.dart';
import 'package:xmu_hub/features/campus/today_hero_card.dart';
import 'package:xmu_hub/features/campus/today_home_logic.dart';
import 'package:xmu_hub/features/campus/today_quick_actions.dart';
import 'package:xmu_hub/features/campus/today_rollcall_widgets.dart';
import 'package:xmu_hub/features/campus/today_shortcuts.dart';
import 'package:xmu_hub/features/campus/today_shortcuts_editor_sheet.dart';
import 'package:xmu_hub/features/classrooms/classroom_page.dart';
import 'package:xmu_hub/features/courseware/courseware_models.dart';
import 'package:xmu_hub/features/courseware/courseware_page.dart';
import 'package:xmu_hub/features/grades/gpa_page.dart';
import 'package:xmu_hub/features/homework/homework_detail_page.dart';
import 'package:xmu_hub/features/homework/homework_hub_page.dart';
import 'package:xmu_hub/features/homework/homework_models.dart';
import 'package:xmu_hub/features/lifestyle/life_services_page.dart';
import 'package:xmu_hub/features/location/account_campus_atlas_page.dart';
import 'package:xmu_hub/features/logistics/logistics_page.dart';
import 'package:xmu_hub/features/monitor/monitor_controller.dart';
import 'package:xmu_hub/features/rollcall/qr_answer_page.dart';
import 'package:xmu_hub/features/rollcall/rollcall_account.dart';
import 'package:xmu_hub/features/rollcall/rollcall_answer_page.dart';
import 'package:xmu_hub/features/rollcall/rollcall_hub_page.dart';
import 'package:xmu_hub/features/rollcall/rollcall_models.dart';
import 'package:xmu_hub/features/rollcall/rollcall_providers.dart';
import 'package:xmu_hub/features/schedule/academic_providers.dart';
import 'package:xmu_hub/features/schedule/courses_page.dart';
import 'package:xmu_hub/features/settings/settings_page.dart';
import 'package:xmu_hub/features/shuttle/shuttle_page.dart';
import 'package:xmu_hub/features/update/app_update_controller.dart';

export 'package:xmu_hub/features/campus/today_home_logic.dart'
    show TodayRollcallFeedback, TodayRollcallFeedbackTone;

const Duration _todayFeedbackDuration = Duration(seconds: 4);

/// Primary daily dashboard answering:
/// 1. Current / next class & room + live rollcall entry
/// 2. Pending homework / DDL with truthful cache coverage
/// 3. Upcoming exams & agenda items
/// 4. Quick jumps to daily campus services
class TodayHomePage extends ConsumerStatefulWidget {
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
  ConsumerState<TodayHomePage> createState() => _TodayHomePageState();
}

class _TodayHomePageState extends ConsumerState<TodayHomePage>
    with WidgetsBindingObserver, ShellTabAware<TodayHomePage> {
  Timer? _feedbackTimer;
  TodayRollcallFeedback? _rollcallFeedback;
  bool _manualRefreshing = false;

  @override
  AppDestination get shellTab => AppDestination.today;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _maybeCheckOnAppear();
    });
  }

  @override
  void dispose() {
    _feedbackTimer?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _maybeCheckOnAppear();
    }
  }

  @override
  void onShellTabVisible() {
    super.onShellTabVisible();
    _maybeCheckOnAppear();
  }

  void _maybeCheckOnAppear() {
    if (!mounted) return;
    final auth = ref.read(authControllerProvider);
    if (!auth.isSignedIn || auth.profile == null) return;
    final monitorRunning = ref.read(
      monitorControllerProvider.select((s) => s.running),
    );
    if (monitorRunning) return;
    final schedule = ref.read(campusCachedDataProvider).valueOrNull?.schedule;
    if (schedule == null) return;
    final now = ref.read(campusTimeProvider);
    if (!isWithinTodayClassWindow(schedule, now)) return;
    final scope = ref.read(selectedRollcallAccountProvider);
    unawaited(
      ref.read(activeRollcallsProvider(scope).notifier).ensureFreshOnAppear(),
    );
  }

  void _showFeedback(TodayRollcallFeedback feedback) {
    _feedbackTimer?.cancel();
    if (!mounted) return;
    setState(() => _rollcallFeedback = feedback);
    _feedbackTimer = Timer(_todayFeedbackDuration, () {
      if (!mounted) return;
      setState(() => _rollcallFeedback = null);
    });
  }

  Future<void> _refreshRollcalls(int? scope) async {
    if (!mounted) return;
    setState(() => _manualRefreshing = true);
    try {
      final result = await ref
          .read(activeRollcallsProvider(scope).notifier)
          .refreshManual();
      if (!mounted) return;
      _showFeedback(switch (result) {
        RollcallRefreshResult.throttled => TodayRollcallFeedback.throttled,
        RollcallRefreshResult.failed => TodayRollcallFeedback.failed,
        RollcallRefreshResult.fetched => summarizeRollcallRefresh(
          ref.read(activeRollcallsProvider(scope)).valueOrNull ?? const [],
        ),
      });
    } finally {
      if (mounted) {
        setState(() => _manualRefreshing = false);
      }
    }
  }

  void _openRollcallItem(RollcallItem item, int? scope) {
    if (item.isQrcode) {
      AppPageRoutes.push(
        context,
        QrAnswerPage(
          item: item,
          assistUserId: scope,
          enableAssistMulti: scope == null,
        ),
      );
      return;
    }
    AppPageRoutes.push(
      context,
      RollcallAnswerPage(
        item: item,
        assistUserId: scope,
        initialNumberCode: item.isNumber ? item.numberCode : null,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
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
    final initialSyncing =
        auth.isSignedIn && ref.watch(startupInitialSyncingProvider);
    final cached = ref.watch(campusCachedDataProvider);
    final now = ref.watch(campusTimeProvider);
    final hasUpdate = ref.watch(
      appUpdateControllerProvider.select((c) => c.update != null),
    );
    final agendaAsync = ref.watch(agendaItemsProvider);
    final upcomingExams = selectTodayExams(
      agendaAsync.valueOrNull ?? const [],
      now,
    );

    final rollcallsAsync = auth.isSignedIn
        ? ref.watch(activeRollcallsProvider(scope))
        : null;
    final activeRollcalls =
        rollcallsAsync?.valueOrNull ?? const <RollcallItem>[];
    final rollcallRefreshing =
        _manualRefreshing || (rollcallsAsync?.isLoading ?? false);

    final shortcuts = ref.watch(todayShortcutsProvider);
    final cachedValue = cached.valueOrNull;

    final openTimetable =
        widget.onTimetable ??
        () => AppPageRoutes.push(context, CoursesPage(assistUserId: scope));
    final openHomework =
        widget.onHomework ??
        () => AppPageRoutes.push(context, const HomeworkHubPage());
    final openAgenda =
        widget.onAgenda ??
        () => AppPageRoutes.push(context, const AgendaPage());
    final openRollcall =
        widget.onRollcall ??
        () => AppPageRoutes.push(context, const RollcallHubPage());
    final openClassrooms =
        widget.onClassrooms ??
        () => AppPageRoutes.push(context, const ClassroomsPage());
    final openCampusMap =
        widget.onCampusMap ??
        () => AppPageRoutes.push(context, const AccountCampusAtlasPage());

    void openScanQr() {
      final qrItem = firstPendingQr(activeRollcalls);
      if (qrItem != null) {
        _openRollcallItem(qrItem, scope);
      } else {
        openRollcall();
      }
    }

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
      initialSyncing: initialSyncing,
      accountName: auth.name,
      hasUpdate: hasUpdate,
      shortcuts: shortcuts,
      activeRollcalls: activeRollcalls,
      rollcallRefreshing: rollcallRefreshing,
      rollcallFeedback: auth.isSignedIn ? _rollcallFeedback : null,
      onRefreshRollcalls: auth.isSignedIn
          ? () => _refreshRollcalls(scope)
          : null,
      onOpenRollcallItem: auth.isSignedIn
          ? (item) => _openRollcallItem(item, scope)
          : null,
      onScanQr: auth.isSignedIn ? openScanQr : null,
      onOpenShortcut: openShortcut,
      onEditShortcuts: () => showTodayShortcutsEditor(context),
      onSettings: () => AppPageRoutes.push(context, const SettingsPage()),
      onSignIn: widget.onSignIn ?? () => showLoginDialog(context),
      onTimetable: openTimetable,
      onHomework: openHomework,
      onOpenHomework:
          widget.onOpenHomework ??
          (item) => AppPageRoutes.push(context, HomeworkDetailPage(seed: item)),
      onAgenda: openAgenda,
      onRollcall: openRollcall,
      onClassrooms: openClassrooms,
      onCampusMap: openCampusMap,
      onSearch:
          widget.onSearch ??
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
    this.initialSyncing = false,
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
    this.activeRollcalls = const [],
    this.rollcallRefreshing = false,
    this.rollcallFeedback,
    this.onRefreshRollcalls,
    this.onOpenRollcallItem,
    this.onScanQr,
  });

  final CampusCachedData data;
  final DateTime now;
  final List<AgendaItem> upcomingExams;
  final bool signedIn;
  final bool loading;
  final bool scheduleSyncing;
  final bool initialSyncing;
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
  final List<RollcallItem> activeRollcalls;
  final bool rollcallRefreshing;
  final TodayRollcallFeedback? rollcallFeedback;
  final Future<void> Function()? onRefreshRollcalls;
  final ValueChanged<RollcallItem>? onOpenRollcallItem;
  final VoidCallback? onScanQr;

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
  static const ScrollPhysics _scrollPhysics =
      _ScrollOnlyWhenOverflowingPhysics();

  @override
  Widget build(BuildContext context) {
    final padX = AppSpace.pageXOf(context);
    final touch = AppMobileUi.useTouchChrome(context);
    final p = AppPalette.of(context);
    final subtitle = formatTodayDateHeader(now, schedule: data.schedule);
    final siblingGap = touch ? AppSpace.sm : AppSpace.md;
    final sectionGap = touch ? AppSpace.md : AppSpace.lg;
    final enablePullToRefresh = signedIn && touch && onRefreshRollcalls != null;
    final signedInScrollPhysics = enablePullToRefresh
        ? const AlwaysScrollableScrollPhysics()
        : _scrollPhysics;

    Widget? desktopTrailing;
    if (!touch) {
      final actions = <Widget>[
        if (signedIn && onRefreshRollcalls != null)
          AppIconButton(
            key: const ValueKey('today-header-refresh-rollcall'),
            tooltip: rollcallRefreshing ? '正在检测签到' : '检测课堂签到',
            icon: rollcallRefreshing
                ? SizedBox(
                    width: 16,
                    height: 16,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: p.primary,
                    ),
                  )
                : const Icon(AppIcons.refresh, size: 18),
            onPressed: rollcallRefreshing
                ? null
                : () {
                    unawaited(onRefreshRollcalls!());
                  },
          ),
        if (onSearch != null)
          AppIconButton(
            key: const ValueKey('today-header-search'),
            tooltip: '全局搜索',
            icon: const Icon(AppIcons.search, size: 18),
            onPressed: onSearch,
          ),
      ];
      if (actions.length == 1) {
        desktopTrailing = actions.single;
      } else if (actions.length > 1) {
        desktopTrailing = Row(
          mainAxisSize: MainAxisSize.min,
          children: [actions[0], const SizedBox(width: 4), actions[1]],
        );
      }
    }

    return PageScaffold(
      title: '今日',
      subtitle: subtitle,
      showHeader: !touch,
      trailing: desktopTrailing,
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
                    SignedOutHeroCard(onSignIn: onSignIn),
                    SizedBox(height: sectionGap),
                    QuickActionsStrip(
                      shortcuts: shortcuts,
                      resolveTap: _resolveShortcutTap,
                      onEdit: onEditShortcuts,
                    ),
                  ],
                ),
              );
            }

            final hero = TodayHeroSummary(
              schedule: data.schedule,
              now: now,
              loading: loading,
              scheduleSyncing: scheduleSyncing,
              activeRollcalls: activeRollcalls,
            );
            final otherPendingRollcalls = hero.otherPending;
            final courseHero = TodayClassHeroCard(
              hero: hero,
              onTimetable: onTimetable,
              rollcallRefreshing: rollcallRefreshing,
              onRefreshRollcalls: onRefreshRollcalls,
              onOpenRollcallItem: onOpenRollcallItem,
              onScanQr: onScanQr,
            );
            final initialSyncBanner = initialSyncing
                ? const InitialSyncStatusPill()
                : null;
            final feedbackBanner = rollcallFeedback == null
                ? null
                : RollcallFeedbackPill(feedback: rollcallFeedback!);
            final otherRollcallsStrip = otherPendingRollcalls.isEmpty
                ? null
                : OtherPendingRollcallsStrip(
                    items: otherPendingRollcalls,
                    onOpenRollcallItem: onOpenRollcallItem,
                  );
            final quickActions = QuickActionsStrip(
              shortcuts: shortcuts,
              resolveTap: _resolveShortcutTap,
              onEdit: onEditShortcuts,
            );

            final taskWidgets = buildTodayAcademicCards(
              data: data,
              now: now,
              upcomingExams: upcomingExams,
              loading: loading,
              onHomework: onHomework,
              onOpenHomework: onOpenHomework,
              onAgenda: onAgenda,
              siblingGap: siblingGap,
            );

            Widget wrapRefresh(Widget scrollView) {
              if (!enablePullToRefresh) return scrollView;
              return RefreshIndicator(
                key: const ValueKey('today-pull-to-refresh'),
                onRefresh: onRefreshRollcalls!,
                color: p.primary,
                child: scrollView,
              );
            }

            if (wide) {
              return wrapRefresh(
                SingleChildScrollView(
                  physics: signedInScrollPhysics,
                  padding: pagePadding,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      if (touch) ...[
                        _MobileEditorialDateHeader(subtitle: subtitle),
                        const SizedBox(height: AppSpace.sm),
                      ],
                      if (feedbackBanner != null) ...[
                        feedbackBanner,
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
                                if (initialSyncBanner != null) ...[
                                  initialSyncBanner,
                                  const SizedBox(height: AppSpace.sm),
                                ],
                                courseHero,
                                if (otherRollcallsStrip != null) ...[
                                  SizedBox(height: siblingGap),
                                  otherRollcallsStrip,
                                ],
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
                ),
              );
            }

            return wrapRefresh(
              SingleChildScrollView(
                physics: signedInScrollPhysics,
                padding: pagePadding,
                child: Column(
                  key: const ValueKey('today-compact-layout'),
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (touch) ...[
                      _MobileEditorialDateHeader(subtitle: subtitle),
                      const SizedBox(height: AppSpace.sm),
                    ],
                    if (feedbackBanner != null) ...[
                      feedbackBanner,
                      const SizedBox(height: AppSpace.sm),
                    ],
                    if (initialSyncBanner != null) ...[
                      initialSyncBanner,
                      const SizedBox(height: AppSpace.sm),
                    ],
                    courseHero,
                    if (otherRollcallsStrip != null) ...[
                      SizedBox(height: siblingGap),
                      otherRollcallsStrip,
                    ],
                    SizedBox(height: sectionGap),
                    ...taskWidgets,
                    SizedBox(height: sectionGap),
                    quickActions,
                  ],
                ),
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
