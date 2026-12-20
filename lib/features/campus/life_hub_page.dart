import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:xmu_hub/app/app_page_routes.dart';
import 'package:xmu_hub/app/app_service_symbol.dart';
import 'package:xmu_hub/app/app_service_tile.dart';
import 'package:xmu_hub/app/app_settings_glyph.dart';
import 'package:xmu_hub/app/chrome.dart';
import 'package:xmu_hub/app/destinations.dart';
import 'package:xmu_hub/app/shell_tab_scope.dart';
import 'package:xmu_hub/core/theme/app_tokens.dart';
import 'package:xmu_hub/features/campus_card/campus_card_power_page.dart';
import 'package:xmu_hub/features/classrooms/classroom_page.dart';
import 'package:xmu_hub/features/lifestyle/life_services_page.dart';
import 'package:xmu_hub/features/location/account_campus_atlas_page.dart';
import 'package:xmu_hub/features/logistics/logistics_page.dart';
import 'package:xmu_hub/features/settings/settings_page.dart';
import 'package:xmu_hub/features/shuttle/shuttle_page.dart';
import 'package:xmu_hub/features/update/app_update_controller.dart';

class _LifeEntry {
  const _LifeEntry({
    required this.id,
    required this.title,
    required this.description,
    required this.icon,
    required this.glyph,
    required this.tone,
    required this.page,
    this.trailing,
  });

  final String id;
  final String title;
  final String description;
  final IconData icon;
  final AppSettingsGlyphKind glyph;
  final AppServiceTone tone;
  final WidgetBuilder page;
  final Widget? trailing;
}

/// 「生活」Tab 首页：整合校园卡、宿舍电费、智慧后勤、教室预约、班车与校园地图。
class LifeHubPage extends ConsumerStatefulWidget {
  const LifeHubPage({super.key});

  @override
  ConsumerState<LifeHubPage> createState() => _LifeHubPageState();
}

class _LifeHubPageState extends ConsumerState<LifeHubPage>
    with ShellTabAware<LifeHubPage> {
  final _scroll = ScrollController();

  @override
  AppDestination get shellTab => AppDestination.life;

  @override
  ScrollController get shellScrollController => _scroll;

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final p = AppPalette.of(context);
    final touch = AppMobileUi.useTouchChrome(context);
    final topPadding = touch ? AppSpace.sm : 20.0;
    final hasUpdate = ref.watch(
      appUpdateControllerProvider.select((c) => c.update != null),
    );

    final campusCardEntry = _LifeEntry(
      id: 'life-campus-card',
      title: '校园卡与账单',
      description: '校园卡余额、充值与消费流水',
      icon: AppIcons.serviceCard,
      glyph: AppSettingsGlyphKind.wallet,
      tone: AppServiceTone.emerald,
      page: (_) => const LifeServicesPage(),
      trailing: const LifeServiceBalancesTrailing(),
    );

    final dormEntries = <_LifeEntry>[
      _LifeEntry(
        id: 'life-dorm-power',
        title: '宿舍电费',
        description: '个人与公共房间电费查询及购电管理',
        icon: AppIcons.battery,
        glyph: AppSettingsGlyphKind.power,
        tone: AppServiceTone.amber,
        page: (_) => const CampusCardPowerPage(),
      ),
      _LifeEntry(
        id: 'life-logistics',
        title: '智慧后勤',
        description: '宿舍报修、处理进度与意见反馈',
        icon: AppIcons.serviceLogistics,
        glyph: AppSettingsGlyphKind.wrench,
        tone: AppServiceTone.amber,
        page: (_) => const LogisticsPage(),
      ),
    ];

    final mobilityEntries = <_LifeEntry>[
      _LifeEntry(
        id: 'life-classrooms',
        title: '厦大教室',
        description: '自习教室、座位预约与研讨室',
        icon: AppIcons.serviceClassrooms,
        glyph: AppSettingsGlyphKind.building,
        tone: AppServiceTone.teal,
        page: (_) => const ClassroomsPage(),
      ),
      _LifeEntry(
        id: 'life-shuttle',
        title: '跨校区班车',
        description: '思明与翔安校区班车时刻与倒计时',
        icon: AppIcons.serviceShuttle,
        glyph: AppSettingsGlyphKind.bus,
        tone: AppServiceTone.indigo,
        page: (_) => const ShuttlePage(),
      ),
      _LifeEntry(
        id: 'life-campus-atlas',
        title: '校园地图',
        description: '三校区楼宇分布、搜索与导览',
        icon: AppIcons.serviceMap,
        glyph: AppSettingsGlyphKind.mapPin,
        tone: AppServiceTone.emerald,
        page: (_) => const AccountCampusAtlasPage(),
      ),
    ];

    return PageScaffold(
      title: '生活',
      subtitle: '卡务、宿舍与校园出行',
      showHeader: touch,
      compactHeader: touch,
      trailing: touch
          ? AppSettingsActionButton(
              hasUpdate: hasUpdate,
              onPressed: () => AppPageRoutes.push(context, const SettingsPage()),
            )
          : null,
      child: ColoredBox(
        color: p.pageBackground(context),
        child: AppPageViewport(
          maxWidth: AppLayout.workspaceMaxWidth,
          builder: (context, contentInsets) => SingleChildScrollView(
            controller: _scroll,
            padding:
                contentInsets +
                EdgeInsets.fromLTRB(
                  AppSpace.pageXOf(context),
                  topPadding,
                  AppSpace.pageXOf(context),
                  32,
                ),
            child: LayoutBuilder(
              builder: (context, bounds) {
                if (touch) {
                  SettingsRow buildMobileRow(_LifeEntry entry) {
                    final trailingWidget = entry.trailing == null
                        ? const Icon(AppIcons.right, size: 15)
                        : Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              entry.trailing!,
                              const SizedBox(width: 6),
                              const Icon(AppIcons.right, size: 15),
                            ],
                          );
                    return SettingsRow(
                      key: ValueKey(entry.id),
                      leading: AppSettingsGlyph(entry.glyph),
                      title: entry.title,
                      trailing: trailingWidget,
                      onTap: () =>
                          AppPageRoutes.push(context, entry.page(context)),
                    );
                  }

                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      AppServiceTile(
                        key: ValueKey(campusCardEntry.id),
                        title: campusCardEntry.title,
                        description: campusCardEntry.description,
                        icon: campusCardEntry.icon,
                        tone: campusCardEntry.tone,
                        trailing: campusCardEntry.trailing,
                        compact: false,
                        showDescription: false,
                        onPressed: () => AppPageRoutes.push(
                          context,
                          campusCardEntry.page(context),
                        ),
                      ),
                      SettingsSection(
                        header: '宿舍与后勤',
                        hasLeading: true,
                        children: [
                          for (final entry in dormEntries)
                            buildMobileRow(entry),
                        ],
                      ),
                      SettingsSection(
                        header: '教室与出行',
                        hasLeading: true,
                        children: [
                          for (final entry in mobilityEntries)
                            buildMobileRow(entry),
                        ],
                      ),
                    ],
                  );
                }

                final columns = bounds.maxWidth >= 760
                    ? 3
                    : bounds.maxWidth >= 520
                    ? 2
                    : 1;
                const gap = AppSpace.sm;
                final tileWidth =
                    (bounds.maxWidth - gap * (columns - 1)) / columns;

                Widget group(String title, List<_LifeEntry> entries) => Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Padding(
                      padding: const EdgeInsets.only(bottom: AppSpace.xs),
                      child: Text(
                        title,
                        style: Theme.of(context).textTheme.titleSmall?.copyWith(
                          fontWeight: FontWeight.w600,
                          color: p.muted,
                        ),
                      ),
                    ),
                    Wrap(
                      spacing: gap,
                      runSpacing: gap,
                      children: [
                        for (final entry in entries)
                          SizedBox(
                            width: tileWidth,
                            child: AppServiceTile(
                              key: ValueKey(entry.id),
                              title: entry.title,
                              description: entry.description,
                              icon: entry.icon,
                              tone: entry.tone,
                              trailing: entry.trailing,
                              compact: false,
                              showDescription: entry.description.isNotEmpty,
                              onPressed: () => AppPageRoutes.push(
                                context,
                                entry.page(context),
                              ),
                            ),
                          ),
                      ],
                    ),
                  ],
                );

                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    group('卡务与宿舍', [campusCardEntry, ...dormEntries]),
                    const SizedBox(height: AppSpace.md),
                    group('教室与出行', mobilityEntries),
                  ],
                );
              },
            ),
          ),
        ),
      ),
    );
  }
}
