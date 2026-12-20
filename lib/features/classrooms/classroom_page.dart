import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:xmu_hub/app/app_page_routes.dart';
import 'package:xmu_hub/app/app_service_symbol.dart';
import 'package:xmu_hub/app/app_service_tile.dart';
import 'package:xmu_hub/app/app_settings_glyph.dart';
import 'package:xmu_hub/app/chrome.dart';
import 'package:xmu_hub/app/pull_to_refresh.dart';
import 'package:xmu_hub/core/theme/app_tokens.dart';
import 'classroom_providers.dart';
import 'classroom_catalog_page.dart';
import 'classroom_booking_pages.dart';
import 'classroom_feedback_page.dart';
import 'classroom_scan_page.dart';

class ClassroomsPage extends ConsumerStatefulWidget {
  const ClassroomsPage({super.key, this.embedded = false});

  final bool embedded;

  @override
  ConsumerState<ClassroomsPage> createState() => _ClassroomsPageState();
}

class _ClassroomsPageState extends ConsumerState<ClassroomsPage>
    with WidgetsBindingObserver {
  void _ensureFresh() {
    if (!mounted) return;
    ref.read(classroomProvider.notifier).ensureFresh();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _ensureFresh();
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    WidgetsBinding.instance.addPostFrameCallback((_) => _ensureFresh());
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(classroomProvider),
        notifier = ref.read(classroomProvider.notifier);
    final prefs = ref.watch(classroomPrefsProvider);
    final desktop = !AppDensity.isTouch(context);
    void open(Widget page) => AppPageRoutes.push<void>(context, page);

    final bookingEntries =
        <
          ({
            String title,
            String description,
            IconData icon,
            AppServiceTone tone,
            ClassroomFeature feature,
            Widget page,
          })
        >[
          (
            title: '自习教室',
            description: '按楼栋查看自习时段',
            icon: AppIcons.document,
            tone: AppServiceTone.teal,
            feature: ClassroomFeature.study,
            page: const ClassroomCatalogPage(feature: ClassroomFeature.study),
          ),
          (
            title: '座位预约',
            description: '选择教室、时段和座位',
            icon: AppIcons.people,
            tone: AppServiceTone.primary,
            feature: ClassroomFeature.seats,
            page: const ClassroomCatalogPage(feature: ClassroomFeature.seats),
          ),
          (
            title: '研讨室预约',
            description: '可预约空间与使用时段',
            icon: AppIcons.calendar,
            tone: AppServiceTone.indigo,
            feature: ClassroomFeature.seminars,
            page: const ClassroomCatalogPage(
              feature: ClassroomFeature.seminars,
            ),
          ),
        ];

    final shortcutEntry = prefs.lastFeatureName == null
        ? null
        : bookingEntries
              .where((e) => e.feature.name == prefs.lastFeatureName)
              .firstOrNull;
    final shortcutPlace = [
      if (prefs.campusName != null && prefs.campusName!.isNotEmpty)
        prefs.campusName!,
      if (prefs.buildingName != null && prefs.buildingName!.isNotEmpty)
        prefs.buildingName!,
    ].join(' ');

    final serviceEntries =
        <
          ({
            String title,
            String description,
            AppSettingsGlyphKind glyph,
            Widget page,
          })
        >[
          (
            title: '教室介绍',
            description: '容量、设施与教室照片',
            glyph: AppSettingsGlyphKind.info,
            page: const ClassroomCatalogPage(feature: ClassroomFeature.rooms),
          ),
          (
            title: '楼层索引',
            description: '楼层分布与当前使用情况',
            glyph: AppSettingsGlyphKind.mapPin,
            page: const ClassroomCatalogPage(feature: ClassroomFeature.floors),
          ),
          (
            title: '讲座活动',
            description: '时间、地点与主讲人',
            glyph: AppSettingsGlyphKind.calendar,
            page: const ClassroomCatalogPage(
              feature: ClassroomFeature.lectures,
            ),
          ),
          (
            title: '失物招领',
            description: '查找物品与发现地点',
            glyph: AppSettingsGlyphKind.info,
            page: const ClassroomCatalogPage(feature: ClassroomFeature.lost),
          ),
          (
            title: '扫一扫',
            description: '识别教室码并查看教室',
            glyph: AppSettingsGlyphKind.window,
            page: const ClassroomScanPage(),
          ),
          (
            title: '意见与建议',
            description: '提交反馈、查看处理记录',
            glyph: AppSettingsGlyphKind.fileText,
            page: const ClassroomFeedbackPage(),
          ),
        ];

    Widget buildBookingGrid(String header) => Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        AppSectionHeading(child: Text(header)),
        LayoutBuilder(
          builder: (context, bounds) {
            final columns = bounds.maxWidth >= 680 ? 3 : 1;
            const gap = AppSpace.md;
            return Wrap(
              spacing: gap,
              runSpacing: gap,
              children: [
                for (final entry in bookingEntries)
                  SizedBox(
                    width: (bounds.maxWidth - gap * (columns - 1)) / columns,
                    child: AppServiceTile(
                      title: entry.title,
                      compact: columns == 1,
                      description: entry.description,
                      icon: entry.icon,
                      tone: entry.tone,
                      onPressed: () => open(entry.page),
                    ),
                  ),
              ],
            );
          },
        ),
      ],
    );

    Widget buildServiceList(String header) => SettingsSection(
      header: header,
      hasLeading: true,
      children: [
        for (final entry in serviceEntries)
          SettingsRow(
            leading: AppSettingsGlyph(entry.glyph),
            title: entry.title,
            subtitle: entry.description,
            trailing: const Icon(AppIcons.right, size: 14),
            onTap: () => open(entry.page),
          ),
      ],
    );

    final isUnauthenticated =
        !state.hasValue && state.hasError && isLoginRequiredError(state.error);
    final body = isUnauthenticated
        ? const EmptyHint(
            icon: AppIcons.login,
            title: '请先登录',
            detail: '登录后可查看自习教室与预约记录',
          )
        : AppPageViewport(
            maxWidth: desktop
                ? AppLayout.workspaceMaxWidth
                : AppLayout.readingMaxWidth,
            builder: (context, insets) => ListView(
              padding: insets + EdgeInsets.all(AppSpace.pageXOf(context)),
              children: [
                state.when(
                  skipLoadingOnReload: state.hasValue,
                  loading: () =>
                      const Center(child: CircularProgressIndicator()),
                  error: (e, _) => Panel(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(e is FormatException ? e.message : '暂时无法连接厦大教室'),
                        const SizedBox(height: AppSpace.md),
                        AppButton(label: '重试', onPressed: notifier.refresh),
                      ],
                    ),
                  ),
            data: (home) => Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (home.agendas.isNotEmpty) ...[
                  AppGlassSurface(
                    hero: true,
                    blur: 0,
                    opacity: 1,
                    padding: EdgeInsets.all(desktop ? AppSpace.lg : AppSpace.md),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                '今日日程',
                                style: AppTypography.sectionTitle.copyWith(
                                  color: AppPalette.of(context).ink,
                                ),
                              ),
                            ),
                            AppButton(
                              label: '我的预约',
                              compact: true,
                              kind: AppButtonKind.quiet,
                              onPressed: () =>
                                  open(const ClassroomBookingsPage()),
                            ),
                          ],
                        ),
                        const SizedBox(height: AppSpace.sm),
                        for (final (i, item) in home.agendas.indexed) ...[
                          if (i > 0)
                            Divider(
                              height: 14,
                              color: AppPalette.of(context).border,
                            ),
                          Text(
                            item.title,
                            style: AppTypography.body.copyWith(
                              fontWeight: FontWeight.w600,
                              color: AppPalette.of(context).ink,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            '${item.start} 至 ${item.end}',
                            style: AppTypography.caption.copyWith(
                              color: AppPalette.of(context).muted,
                              fontFeatures: const [
                                FontFeature.tabularFigures(),
                              ],
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                  const SizedBox(height: AppSpace.md),
                ],
                SettingsSection(
                  padTop: false,
                  hasLeading: false,
                  children: [
                    if (home.agendas.isEmpty)
                      SettingsRow(
                        title: '我的预约',
                        subtitle: '预约记录与使用状态',
                        trailing: const Icon(AppIcons.right, size: 14),
                        onTap: () => open(const ClassroomBookingsPage()),
                      ),
                    if (shortcutEntry != null)
                      SettingsRow(
                        title: '继续上次：${shortcutEntry.title}',
                        subtitle: shortcutPlace.isEmpty ? null : shortcutPlace,
                        trailing: const AppStatusBadge(
                          '常用',
                          tone: AppStatusTone.accent,
                        ),
                        onTap: () => open(shortcutEntry.page),
                      ),
                  ],
                ),
                const SizedBox(height: AppSpace.lg),
                buildBookingGrid('预约与自习'),
                buildServiceList('查询与服务'),
              ],
            ),
          ),
          if (notifier.warning != null)
            Padding(
              padding: const EdgeInsets.only(top: AppSpace.md),
              child: AppPartialWarningBanner(
                message: notifier.warning!,
                onRetry: notifier.refresh,
              ),
            ),
        ],
      ),
    );

    final useTouch = AppMobileUi.useTouchChrome(context);
    final refreshableBody = useTouch
        ? AppPullToRefresh(
            color: AppPalette.of(context).primary,
            onRefresh: notifier.refresh,
            child: body,
          )
        : body;

    if (widget.embedded) return refreshableBody;

    return SubpageScaffold(
      title: '厦大教室',
      actions: [
        if (!useTouch)
          AppRefreshButton(busy: notifier.updating, onRefresh: notifier.refresh),
      ],
      body: refreshableBody,
    );
  }
}
