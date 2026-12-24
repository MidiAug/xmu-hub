import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:xmu_hub/app/app_page_routes.dart';
import 'package:xmu_hub/app/app_service_symbol.dart';
import 'package:xmu_hub/app/app_service_tile.dart';
import 'package:xmu_hub/app/chrome.dart';
import 'package:xmu_hub/app/destinations.dart';
import 'package:xmu_hub/app/shell_tab_scope.dart';
import 'package:xmu_hub/app/shell_destination_scope.dart';
import 'package:xmu_hub/core/theme/app_tokens.dart';
import 'package:xmu_hub/core/widgets/app_animated_metric.dart';
import 'package:xmu_hub/core/widgets/app_tactile_surface.dart';
import 'package:xmu_hub/features/academic/academic_progress_page.dart';
import 'package:xmu_hub/features/browser/campus_website.dart';
import 'package:xmu_hub/features/campus/campus_alert_provider.dart';
import 'package:xmu_hub/features/campus_card/campus_card_power_page.dart';
import 'package:xmu_hub/features/campus_card/campus_card_providers.dart';
import 'package:xmu_hub/features/campus_card/electricity_provider.dart';
import 'package:xmu_hub/features/classrooms/classroom_page.dart';
import 'package:xmu_hub/features/finance/finance_page.dart';
import 'package:xmu_hub/features/lifestyle/life_services_page.dart';
import 'package:xmu_hub/features/location/account_campus_atlas_page.dart';
import 'package:xmu_hub/features/logistics/logistics_page.dart';
import 'package:xmu_hub/features/rollcall/rollcall_hub_page.dart';
import 'package:xmu_hub/features/shuttle/shuttle_page.dart';
import 'package:xmu_hub/features/student_affairs/student_affairs_page.dart';
import 'package:xmu_hub/features/ta_management/ta_center_page.dart';
import 'campus_calendar_page.dart';
import 'campus_guides_page.dart';
import 'hubs/campus_academic_hub_page.dart';
import 'hubs/campus_notices_hub_page.dart';
import 'hubs/campus_schedule_hub_page.dart';
import 'hubs/campus_study_hub_page.dart';

/// Extensible semantic domains for the Campus Tools directory.
enum CampusToolGroup {
  academic('学业与日程'),
  campus('生活与校园'),
  teaching('助教');

  const CampusToolGroup(this.label);
  final String label;
}

/// Built-in unified capability hub descriptors for the Campus Tools directory.
class CampusTool {
  const CampusTool({
    required this.id,
    required this.title,
    required this.description,
    required this.icon,
    required this.page,
    required this.group,
    this.tone = AppServiceTone.primary,
    this.trailing,
  });
  final String id, title, description;
  final IconData icon;
  final WidgetBuilder page;
  final CampusToolGroup group;
  final AppServiceTone tone;

  /// 列表条目右侧的摘要（如财务与生活的余额、学业档案的学分进度）。
  final Widget? trailing;
}

/// The hub still uses its original tab identity to suspend work when hidden.
Widget classroomRollcallPage(BuildContext context) {
  final host = ShellTabDestination.maybeOf(context);
  if (host == null) return const RollcallHubPage();
  return Builder(
    builder: (context) {
      final shell = ShellTabScope.of(context);
      return ShellTabScope(
        current: shell.isActive(host) ? AppDestination.rollcall : shell.current,
        hasGlobalIdentityControl: shell.hasGlobalIdentityControl,
        retapEpoch: shell.retapEpoch,
        retapDestination: null,
        child: const RollcallHubPage(),
      );
    },
  );
}

// A getter lets hot reload pick up newly added built-in tools as well.
List<CampusTool> get campusTools => <CampusTool>[
  CampusTool(
    id: 'schedule-hub',
    title: '日程与时间',
    description: '日程 DDL、考试安排与学年校历',
    icon: AppIcons.serviceAgenda,
    group: CampusToolGroup.academic,
    tone: AppServiceTone.primary,
    page: (_) => const CampusScheduleHubPage(),
  ),
  CampusTool(
    id: 'academic-hub',
    title: '学业档案',
    description: '成绩 GPA、培养进度与学术讲座',
    icon: AppIcons.serviceProgress,
    group: CampusToolGroup.academic,
    tone: AppServiceTone.indigo,
    page: (_) => const CampusAcademicHubPage(),
    trailing: const AcademicProgressCreditsTrailing(),
  ),
  CampusTool(
    id: 'study-hub',
    title: '课程与资料',
    description: '畅课课件讲义与开源学习资料',
    icon: AppIcons.serviceCourseware,
    group: CampusToolGroup.academic,
    tone: AppServiceTone.teal,
    page: (_) => const CampusStudyHubPage(),
  ),
  CampusTool(
    id: 'notices-hub',
    title: '通知与公告',
    description: '校院公开通知与畅课课程公告',
    icon: AppIcons.serviceNotices,
    group: CampusToolGroup.academic,
    tone: AppServiceTone.amber,
    page: (_) => const CampusNoticesHubPage(),
  ),
  CampusTool(
    id: 'classroom-rollcall',
    title: '课堂签到',
    description: '本人课堂数字、二维码与雷达签到',
    icon: AppIcons.rollcallSelected,
    group: CampusToolGroup.academic,
    page: classroomRollcallPage,
  ),
  CampusTool(
    id: 'life-services',
    title: '生活服务',
    description: '校园卡、账单与宿舍电费',
    icon: AppIcons.serviceCard,
    group: CampusToolGroup.campus,
    tone: AppServiceTone.emerald,
    page: (_) => const LifeServicesPage(),
    trailing: const LifeServiceBalancesTrailing(),
  ),
  CampusTool(
    id: 'finance',
    title: '财务缴费',
    description: '学宿费待缴、已缴记录与银行流水',
    icon: AppIcons.serviceFinance,
    group: CampusToolGroup.campus,
    tone: AppServiceTone.primary,
    page: (_) => const FinancePage(),
  ),
  CampusTool(
    id: 'classrooms',
    title: '厦大教室',
    description: '自习教室、座位预约与研讨室',
    icon: AppIcons.serviceClassrooms,
    group: CampusToolGroup.campus,
    tone: AppServiceTone.teal,
    page: (_) => const ClassroomsPage(),
  ),
  CampusTool(
    id: 'shuttle',
    title: '跨校区班车',
    description: '思明与翔安校区班车时刻与倒计时',
    icon: AppIcons.serviceShuttle,
    group: CampusToolGroup.campus,
    tone: AppServiceTone.indigo,
    page: (_) => const ShuttlePage(),
  ),
  CampusTool(
    id: 'campus-atlas',
    title: '校园地图',
    description: '三校区楼宇分布、搜索与导览',
    icon: AppIcons.serviceMap,
    group: CampusToolGroup.campus,
    tone: AppServiceTone.emerald,
    page: (_) => const AccountCampusAtlasPage(),
  ),
  CampusTool(
    id: 'logistics',
    title: '后勤报修',
    description: '宿舍报修、处理进度与意见反馈',
    icon: AppIcons.serviceLogistics,
    group: CampusToolGroup.campus,
    tone: AppServiceTone.amber,
    page: (_) => const LogisticsPage(),
  ),
  CampusTool(
    id: 'student-affairs',
    title: '学工办事',
    description: '我的申请进度、待办与快捷服务',
    icon: AppIcons.serviceStudentAffairs,
    group: CampusToolGroup.campus,
    tone: AppServiceTone.primary,
    page: (_) => const StudentAffairsPage(),
  ),
  CampusTool(
    id: 'ta-grading',
    title: '助教中心',
    description: '作业批改、助教申请、考核与教学班检索',
    icon: AppIcons.serviceGrading,
    group: CampusToolGroup.teaching,
    tone: AppServiceTone.amber,
    page: (_) => const TaCenterPage(),
  ),
];

class CampusToolsPage extends ConsumerStatefulWidget {
  const CampusToolsPage({super.key});
  @override
  ConsumerState<CampusToolsPage> createState() => _CampusToolsPageState();
}

class _CampusToolsPageState extends ConsumerState<CampusToolsPage>
    with ShellTabAware<CampusToolsPage> {
  final _scroll = ScrollController();
  @override
  AppDestination get shellTab => AppDestination.campus;
  @override
  ScrollController get shellScrollController => _scroll;
  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  static const _officialWebsites = <(String, String)>[
    ('信息门户', 'https://i.xmu.edu.cn/'),
    ('教务', 'https://jw.xmu.edu.cn/'),
    ('学工', 'https://xmuxg.xmu.edu.cn/login'),
    ('图书馆', 'https://library.xmu.edu.cn/'),
    ('邮箱', 'https://mail.stu.xmu.edu.cn/'),
  ];

  @override
  Widget build(BuildContext context) {
    final p = AppPalette.of(context);
    final tools = campusTools;
    final touch = AppMobileUi.useTouchChrome(context);
    final topPadding = touch ? AppSpace.md : 20.0;

    CampusTool? byId(String id) =>
        tools.where((t) => t.id == id).firstOrNull;

    final lifeEntries = <CampusTool>[
      CampusTool(
        id: 'life-services',
        title: '校园卡与账单',
        description: '校园卡余额、充值与消费流水',
        icon: AppIcons.serviceCard,
        group: CampusToolGroup.campus,
        tone: AppServiceTone.emerald,
        page: (_) => const LifeServicesPage(),
        trailing: const LifeServiceBalancesTrailing(),
      ),
      CampusTool(
        id: 'dorm-power',
        title: '宿舍电费',
        description: '个人与公共房间电费查询及购电管理',
        icon: AppIcons.battery,
        group: CampusToolGroup.campus,
        tone: AppServiceTone.amber,
        page: (_) => const CampusCardPowerPage(),
      ),
      if (byId('classrooms') != null) byId('classrooms')!,
      if (byId('shuttle') != null) byId('shuttle')!,
      if (byId('logistics') != null) byId('logistics')!,
      if (byId('campus-atlas') != null) byId('campus-atlas')!,
    ];

    final affairsAndInfoEntries = <CampusTool>[
      if (byId('finance') != null) byId('finance')!,
      if (byId('student-affairs') != null) byId('student-affairs')!,
      if (byId('notices-hub') != null) byId('notices-hub')!,
      CampusTool(
        id: 'campus-calendar',
        title: '学年校历',
        description: '学期安排、教学周与放假日程',
        icon: AppIcons.serviceCalendar,
        group: CampusToolGroup.campus,
        tone: AppServiceTone.primary,
        page: (_) => const CampusCalendarPage(),
      ),
      CampusTool(
        id: 'campus-guides',
        title: '厦大指南',
        description: '平台知识、办事流程与官方入口',
        icon: AppIcons.serviceGuides,
        group: CampusToolGroup.campus,
        tone: AppServiceTone.teal,
        page: (_) => const CampusGuidesPage(),
      ),
    ];

    return PageScaffold(
      title: '校园',
      showHeader: false,
      child: DecoratedBox(
        decoration: touch
            ? BoxDecoration(color: p.pageBackground(context))
            : p.desktopAmbientDecoration,
        child: AppPageViewport(
          maxWidth: AppLayout.workspaceMaxWidth,
          builder: (context, contentInsets) => LayoutBuilder(
            builder: (context, viewport) => SingleChildScrollView(
              controller: _scroll,
              padding:
                  contentInsets +
                  EdgeInsets.fromLTRB(
                    AppSpace.pageXOf(context),
                    topPadding,
                    AppSpace.pageXOf(context),
                    32,
                  ),
              child: ConstrainedBox(
                constraints: BoxConstraints(
                  minHeight: (viewport.maxHeight - topPadding - 32).clamp(
                    0.0,
                    double.infinity,
                  ),
                ),
                child: LayoutBuilder(
                  builder: (context, bounds) {
                    final columns = !touch && bounds.maxWidth >= 760
                        ? 3
                        : touch || bounds.maxWidth >= 520
                        ? 2
                        : 1;
                    const gap = AppSpace.sm;
                    final tileWidth =
                        (bounds.maxWidth - gap * (columns - 1)) / columns;

                    Widget buildTile(CampusTool tool, {double? width}) {
                      final tile = AppServiceTile(
                        key: ValueKey('tool-${tool.id}'),
                        title: tool.title,
                        description: tool.description,
                        icon: tool.icon,
                        tone: tool.tone,
                        trailing: tool.trailing,
                        compact: false,
                        showDescription: !touch && tool.description.isNotEmpty,
                        onPressed: () =>
                            AppPageRoutes.push(context, tool.page(context)),
                      );
                      return width == null
                          ? tile
                          : SizedBox(width: width, child: tile);
                    }

                    Widget group(String title, Iterable<CampusTool> entries) {
                      return Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Padding(
                            padding: const EdgeInsets.only(bottom: AppSpace.xs),
                            child: Text(
                              title,
                              style: Theme.of(context).textTheme.titleSmall
                                  ?.copyWith(
                                    fontWeight: FontWeight.w600,
                                    color: p.muted,
                                  ),
                            ),
                          ),
                          Wrap(
                            spacing: gap,
                            runSpacing: gap,
                            children: [
                              for (final tool in entries)
                                buildTile(tool, width: tileWidth),
                            ],
                          ),
                        ],
                      );
                    }

                    SettingsRow buildMobileRow(CampusTool tool) {
                      final trailingWidget = tool.trailing == null
                          ? const Icon(AppIcons.right, size: 15)
                          : Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                tool.trailing!,
                                const SizedBox(width: 6),
                                const Icon(AppIcons.right, size: 15),
                              ],
                            );
                      return SettingsRow(
                        key: ValueKey('tool-${tool.id}'),
                        leading: AppServiceSymbol(
                          icon: tool.icon,
                          size: 30,
                          tone: tool.tone,
                        ),
                        title: tool.title,
                        trailing: trailingWidget,
                        onTap: () =>
                            AppPageRoutes.push(context, tool.page(context)),
                      );
                    }

                    if (touch) {
                      final mobileLifeEntries = lifeEntries.where(
                        (t) => t.id != 'life-services' && t.id != 'dorm-power',
                      );
                      return Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          const _CampusLifeQuickRow(),
                          SettingsSection(
                            header: '校园生活',
                            hasLeading: true,
                            children: [
                              for (final tool in mobileLifeEntries)
                                buildMobileRow(tool),
                            ],
                          ),
                          SettingsSection(
                            header: '校务与资讯',
                            hasLeading: true,
                            children: [
                              for (final tool in affairsAndInfoEntries)
                                buildMobileRow(tool),
                            ],
                          ),
                          SettingsSection(
                            header: '常用网站',
                            hasLeading: true,
                            children: [
                              for (final link in _officialWebsites)
                                SettingsRow(
                                  leading: const AppServiceSymbol(
                                    icon: AppIcons.serviceGuides,
                                    size: 30,
                                    tone: AppServiceTone.primary,
                                  ),
                                  title: link.$1,
                                  trailing: const Icon(
                                    AppIcons.externalLink,
                                    size: 15,
                                  ),
                                  onTap: () => openCampusWebsite(
                                    context,
                                    title: link.$1,
                                    url: Uri.parse(link.$2),
                                  ),
                                ),
                            ],
                          ),
                        ],
                      );
                    }

                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            const _CampusLifeQuickRow(),
                            const SizedBox(height: AppSpace.md),
                            group('校园生活', lifeEntries),
                            const SizedBox(height: AppSpace.md),
                            group('校务与资讯', affairsAndInfoEntries),
                          ],
                        ),
                        Padding(
                          padding: const EdgeInsets.only(top: 20),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              Divider(color: p.border, height: 1),
                              const SizedBox(height: 12),
                              SingleChildScrollView(
                                key: const ValueKey('campus-websites-row'),
                                scrollDirection: Axis.horizontal,
                                child: Row(
                                  children: [
                                    Text(
                                      '常用网站',
                                      style: Theme.of(context)
                                          .textTheme
                                          .bodySmall
                                          ?.copyWith(color: p.muted),
                                    ),
                                    for (final link in _officialWebsites) ...[
                                      const SizedBox(width: 24),
                                      AppTextLink(
                                        link.$1,
                                        icon: null,
                                        padding: const EdgeInsets.symmetric(
                                          vertical: 6,
                                        ),
                                        textStyle: Theme.of(context)
                                            .textTheme
                                            .bodySmall
                                            ?.copyWith(fontSize: 13),
                                        onPressed: () => openCampusWebsite(
                                          context,
                                          title: link.$1,
                                          url: Uri.parse(link.$2),
                                        ),
                                      ),
                                    ],
                                  ],
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    );
                  },
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Top 2-column read-only cached summary cards for Campus Card and Dorm Power.
class _CampusLifeQuickRow extends ConsumerWidget {
  const _CampusLifeQuickRow();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final card = ref.watch(campusCardCachedInfoProvider).valueOrNull;
    final electricity = ref.watch(cachedElectricityProvider).valueOrNull;
    final personal = electricity?[CardElectricRoomKind.personal];
    final shared = electricity?[CardElectricRoomKind.shared];
    final primaryPower = personal ?? shared;
    final primaryIsShared = personal == null && shared != null;
    final primaryLow =
        primaryPower != null && isElectricReadingLow(primaryPower);
    final sharedLow = shared != null && isElectricReadingLow(shared);
    final cardLow = card != null && card.balanceYuan < kLowCampusCardBalanceYuan;
    final powerBadge = primaryPower?.estimatedDays != null
        ? (primaryPower!.kwh > 0 && primaryPower.estimatedDays! < 1.0)
              ? '不足 1 天'
              : '可用 ${primaryPower.estimatedDaysWhole} 天'
        : primaryLow
        ? '余额偏低'
        : null;

    final sharedBadge = shared?.estimatedDays != null
        ? (shared!.kwh > 0 && shared.estimatedDays! < 1.0)
              ? '不足 1 天'
              : '可用 ${shared.estimatedDaysWhole} 天'
        : sharedLow
        ? '余额偏低'
        : null;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        IntrinsicHeight(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(
                child: _CampusBalanceCard(
                  key: const ValueKey('campus-quick-card'),
                  icon: AppIcons.serviceCard,
                  tone: AppServiceTone.emerald,
                  title: '校园卡余额',
                  value: card == null
                      ? '—'
                      : '¥${card.balanceYuan.toStringAsFixed(2)}',
                  badge: cardLow ? '余额偏低' : null,
                  badgeWarn: cardLow,
                  hasValue: card != null,
                  onPressed: () =>
                      AppPageRoutes.push(context, const LifeServicesPage()),
                ),
              ),
              const SizedBox(width: AppSpace.sm),
              Expanded(
                child: _CampusBalanceCard(
                  key: const ValueKey('campus-quick-power'),
                  icon: AppIcons.battery,
                  tone: AppServiceTone.amber,
                  title: primaryIsShared ? '客厅电费' : '宿舍电费',
                  value: primaryPower == null
                      ? '—'
                      : '¥${primaryPower.balance.toStringAsFixed(2)}',
                  badge: powerBadge,
                  badgeWarn: primaryLow,
                  hasValue: primaryPower != null,
                  onPressed: () => AppPageRoutes.push(
                    context,
                    CampusCardPowerPage(
                      initialKind: primaryIsShared
                          ? CardElectricRoomKind.shared
                          : CardElectricRoomKind.personal,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
        if (!primaryIsShared && shared != null) ...[
          const SizedBox(height: AppSpace.sm),
          _SharedPowerStrip(
            balance: shared.balance,
            badge: sharedBadge,
            warn: sharedLow,
            onPressed: () => AppPageRoutes.push(
              context,
              const CampusCardPowerPage(
                initialKind: CardElectricRoomKind.shared,
              ),
            ),
          ),
        ],
      ],
    );
  }
}

class _SharedPowerStrip extends StatelessWidget {
  const _SharedPowerStrip({
    required this.balance,
    required this.warn,
    required this.onPressed,
    this.badge,
  });

  final double balance;
  final bool warn;
  final VoidCallback onPressed;
  final String? badge;

  @override
  Widget build(BuildContext context) {
    final p = AppPalette.of(context);
    final radius = BorderRadius.circular(AppMobileUi.panelRadius);
    return Semantics(
      button: true,
      child: Panel(
        key: const ValueKey('campus-quick-power-shared'),
        padding: EdgeInsets.zero,
        child: AppHoverSurface(
          outlined: false,
          backgroundColor: Colors.transparent,
          borderRadius: radius,
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
          onTap: onPressed,
          child: Row(
            children: [
              const AppServiceSymbol(
                icon: AppIcons.battery,
                size: 26,
                tone: AppServiceTone.amber,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  '公共客厅电费',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                    fontSize: 13,
                    fontWeight: FontWeight.w500,
                    color: p.inkBody,
                  ),
                ),
              ),
              Text(
                '¥${balance.toStringAsFixed(2)}',
                style: TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w600,
                  color: warn ? p.danger : p.ink,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
              if (badge != null) ...[
                const SizedBox(width: 8),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 7,
                    vertical: 2,
                  ),
                  decoration: BoxDecoration(
                    color: warn
                        ? p.danger.withValues(alpha: p.isDark ? 0.22 : 0.12)
                        : p.pillMuted,
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: Text(
                    badge!,
                    maxLines: 1,
                    style: AppTypography.caption.copyWith(
                      fontSize: 11,
                      fontWeight: warn ? FontWeight.w600 : FontWeight.w500,
                      color: warn ? p.danger : p.muted,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                ),
              ],
              const SizedBox(width: 6),
              ExcludeSemantics(
                child: Icon(AppIcons.right, size: 14, color: p.subtle),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _CampusBalanceCard extends StatelessWidget {
  const _CampusBalanceCard({
    super.key,
    required this.icon,
    required this.tone,
    required this.title,
    required this.value,
    required this.hasValue,
    required this.onPressed,
    this.badge,
    this.badgeWarn = false,
  });

  final IconData icon;
  final AppServiceTone tone;
  final String title;
  final String value;
  final bool hasValue;
  final VoidCallback onPressed;
  final String? badge;
  final bool badgeWarn;

  @override
  Widget build(BuildContext context) {
    final p = AppPalette.of(context);
    final radius = BorderRadius.circular(AppMobileUi.panelRadius);
    return Semantics(
      button: true,
      child: AppTactileSurface(
        haptic: AppHapticTier.light,
        child: DecoratedBox(
          decoration: BoxDecoration(
            borderRadius: radius,
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: p.heroColors,
            ),
            border: Border.all(color: p.heroRim),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: p.isDark ? 0.24 : 0.04),
                blurRadius: 16,
                offset: const Offset(0, 6),
              ),
            ],
          ),
          child: AppHoverSurface(
            outlined: false,
            backgroundColor: Colors.transparent,
            borderRadius: radius,
            padding: const EdgeInsets.all(14),
            onTap: onPressed,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(
                  children: [
                    AppServiceSymbol(icon: icon, size: 34, tone: tone),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Align(
                        alignment: Alignment.centerRight,
                        child: badge != null
                            ? Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 7,
                                  vertical: 2,
                                ),
                                decoration: BoxDecoration(
                                  color: badgeWarn
                                      ? p.warning.withValues(
                                          alpha: p.isDark ? 0.22 : 0.14,
                                        )
                                      : p.pillMuted,
                                  borderRadius: BorderRadius.circular(999),
                                ),
                                child: Text(
                                  badge!,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: AppTypography.caption.copyWith(
                                    fontSize: 11,
                                    fontWeight: badgeWarn
                                        ? FontWeight.w600
                                        : FontWeight.w500,
                                    color: badgeWarn ? p.warning : p.muted,
                                    fontFeatures: const [
                                      FontFeature.tabularFigures(),
                                    ],
                                  ),
                                ),
                              )
                            : const SizedBox.shrink(),
                      ),
                    ),
                    const SizedBox(width: 4),
                    ExcludeSemantics(
                      child: Icon(AppIcons.right, size: 14, color: p.subtle),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerLeft,
                  child: AppAnimatedMetric(
                    value: value,
                    shrinkDecimal: hasValue,
                    style: AppTypography.cardTitle.copyWith(
                      height: 1.15,
                      fontWeight: hasValue ? FontWeight.w700 : FontWeight.w400,
                      color: hasValue ? p.ink : p.subtle,
                    ),
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    fontSize: 13,
                    fontWeight: FontWeight.w500,
                    color: p.muted,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
