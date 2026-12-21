import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:xmu_hub/app/app_dialogs.dart';
import 'package:xmu_hub/app/app_page_routes.dart';
import 'package:xmu_hub/app/app_service_symbol.dart';
import 'package:xmu_hub/app/app_settings_glyph.dart';
import 'package:xmu_hub/app/chrome.dart';
import 'package:xmu_hub/app/pull_to_refresh.dart';
import 'package:xmu_hub/core/theme/app_tokens.dart';
import 'package:xmu_hub/core/widgets/app_animated_metric.dart';
import 'package:xmu_hub/core/widgets/app_tactile_surface.dart';
import 'package:xmu_hub/features/browser/browser_session.dart';
import 'logistics_form_models.dart';
import 'logistics_form_widgets.dart';
import 'logistics_forms.dart';
import 'logistics_provider.dart';
import 'logistics_records.dart';

part 'logistics_repair_detail_page.dart';

enum _RepairFilter {
  all('全部'),
  active('处理中'),
  pendingEval('待评价'),
  completed('已完工');

  const _RepairFilter(this.label);
  final String label;

  bool matches(LogisticsRepair repair) => switch (this) {
    _RepairFilter.all => true,
    _RepairFilter.active => !repair.completed,
    _RepairFilter.pendingEval => repair.completed && !repair.evaluated,
    _RepairFilter.completed => repair.completed && repair.evaluated,
  };
}

class LogisticsPage extends ConsumerStatefulWidget {
  const LogisticsPage({super.key, this.embedded = false});

  final bool embedded;

  @override
  ConsumerState<LogisticsPage> createState() => _LogisticsPageState();
}

class _LogisticsPageState extends ConsumerState<LogisticsPage>
    with WidgetsBindingObserver {
  void _ensureFresh() {
    if (!mounted) return;
    ref.read(logisticsProvider.notifier).ensureFresh();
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

  _RepairFilter _filter = _RepairFilter.all;

  @override
  Widget build(BuildContext context) {
    final identity = ref.watch(browserIdentityProvider);
    final data = identity.userId == null ? null : ref.watch(logisticsProvider);
    final notifier = identity.userId == null
        ? null
        : ref.read(logisticsProvider.notifier);

    Future<void> openForm({
      required String title,
      required WidgetBuilder builder,
    }) async {
      final changed = await showAppAdaptiveModal<bool>(
        context: context,
        title: title,
        desktopMaxWidth: 580,
        expandBody: true,
        builder: builder,
      );
      if (context.mounted && changed == true) {
        await ref.read(logisticsProvider.notifier).afterMutation();
      }
    }

    void openRepairForm() => openForm(
      title: '我要报修',
      builder: (_) => const LogisticsRepairForm(embedded: true),
    );

    void openFeedbackForm() => openForm(
      title: '意见反馈',
      builder: (_) => const LogisticsFeedbackForm(embedded: true),
    );

    void openMessages() => AppPageRoutes.push<void>(
      context,
      const LogisticsMessagesPage(),
    );

    void openFeedbacks() => AppPageRoutes.push<void>(
      context,
      const LogisticsFeedbackPage(),
    );

    final p = AppPalette.of(context);
    final desktop = !AppDensity.isTouch(context);

    Widget fallbackActionBar({bool compactTouch = false}) => desktop
        ? Wrap(
            spacing: AppSpace.sm,
            runSpacing: AppSpace.sm,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              AppButton(
                label: '我要报修',
                icon: AppIcons.add,
                compact: true,
                onPressed: openRepairForm,
              ),
              AppButton(
                label: '意见反馈',
                kind: AppButtonKind.secondary,
                compact: true,
                onPressed: openFeedbackForm,
              ),
              AppButton(
                label: '全部消息',
                kind: AppButtonKind.quiet,
                compact: true,
                onPressed: openMessages,
              ),
              AppButton(
                label: '我的反馈',
                kind: AppButtonKind.quiet,
                compact: true,
                onPressed: openFeedbacks,
              ),
            ],
          )
        : Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(
                    child: AppButton(
                      label: '我要报修',
                      icon: AppIcons.add,
                      compact: compactTouch,
                      onPressed: openRepairForm,
                    ),
                  ),
                  const SizedBox(width: AppSpace.sm),
                  Expanded(
                    child: AppButton(
                      label: '意见反馈',
                      kind: AppButtonKind.secondary,
                      compact: compactTouch,
                      onPressed: openFeedbackForm,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: AppSpace.xs),
              Row(
                children: [
                  Expanded(
                    child: AppButton(
                      label: '全部消息',
                      kind: AppButtonKind.quiet,
                      compact: true,
                      onPressed: openMessages,
                    ),
                  ),
                  const SizedBox(width: AppSpace.sm),
                  Expanded(
                    child: AppButton(
                      label: '我的反馈',
                      kind: AppButtonKind.quiet,
                      compact: true,
                      onPressed: openFeedbacks,
                    ),
                  ),
                ],
              ),
            ],
          );

    final useTouch = AppMobileUi.useTouchChrome(context);
    final refreshAction = !useTouch && notifier != null
        ? AppRefreshButton(
            tooltip: '更新报修与消息',
            busy: notifier.updating,
            onRefresh: () => notifier.refresh(),
          )
        : null;
    final body = identity.userId == null
        ? const EmptyHint(
            icon: AppIcons.person,
            title: '请先登录',
            detail: '查看本人的报修与后勤消息',
          )
        : AppPageViewport(
            maxWidth: desktop
                ? AppLayout.workspaceMaxWidth
                : AppLayout.readingMaxWidth,
            builder: (context, insets) => LayoutBuilder(
              builder: (context, bounds) {
                final wide = desktop && bounds.maxWidth >= 820;
                final narrow = bounds.maxWidth < 360;
                return ListView(
                  padding: insets + EdgeInsets.all(AppSpace.pageXOf(context)),
                  children: [
                    if (widget.embedded && refreshAction != null) ...[
                      Align(
                        alignment: Alignment.centerRight,
                        child: refreshAction,
                      ),
                      const SizedBox(height: AppSpace.xs),
                    ],
                    data!.when(
                      skipLoadingOnReload: data.hasValue,
                      loading: () => Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          fallbackActionBar(compactTouch: narrow),
                          const SizedBox(height: AppSpace.lg),
                          const AppSkeletonList(),
                        ],
                      ),
                      error: (error, _) => Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          fallbackActionBar(compactTouch: narrow),
                          const SizedBox(height: AppSpace.lg),
                          Panel(
                            lifted: true,
                            outlined: true,
                            padding: const EdgeInsets.all(AppSpace.lg),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  children: [
                                    Container(
                                      width: 36,
                                      height: 36,
                                      alignment: Alignment.center,
                                      decoration: BoxDecoration(
                                        color: p.dangerSoft,
                                        borderRadius: BorderRadius.circular(
                                          AppRadii.control,
                                        ),
                                        border: Border.all(color: p.dangerRim),
                                      ),
                                      child: Icon(
                                        AppIcons.error,
                                        size: 18,
                                        color: p.danger,
                                      ),
                                    ),
                                    const SizedBox(width: AppSpace.sm),
                                    Expanded(
                                      child: Text(
                                        '暂时无法读取后勤数据',
                                        style: AppTypography.sectionTitle
                                            .copyWith(color: p.ink),
                                      ),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: AppSpace.sm),
                                Text(
                                  error is FormatException
                                      ? error.message
                                      : '请稍后重试，或重新登录所选账号',
                                  style: AppTypography.body.copyWith(
                                    color: p.muted,
                                  ),
                                ),
                                const SizedBox(height: AppSpace.md),
                                AppButton(
                                  label: '重试',
                                  kind: AppButtonKind.secondary,
                                  compact: desktop,
                                  onPressed: () => notifier!.refresh(),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                      data: (snapshot) {
                        final activeCount = snapshot.repairs
                            .where((r) => !r.completed)
                            .length;
                        final pendingEvalCount = snapshot.repairs
                            .where((r) => r.completed && !r.evaluated)
                            .length;
                        final unreadCount = snapshot.messages
                            .where((m) => m.unread)
                            .length;
                        final stale =
                            DateTime.now().difference(snapshot.fetchedAt) >=
                            const Duration(minutes: 5);
                        final canFilter = snapshot.repairs.length > 1;
                        final filteredRepairs = snapshot.repairs
                            .where(_filter.matches)
                            .toList();

                        final heroHeadline = pendingEvalCount > 0
                            ? '有 $pendingEvalCount 条报修待评价'
                            : activeCount > 0
                            ? '$activeCount 条报修正在处理'
                            : snapshot.total > 0
                            ? '报修均已处理完成'
                            : '宿舍与校园报修';
                        final heroSubtitle = notifier!.warning != null
                            ? '${notifier.warning}，显示上次读取的数据'
                            : stale
                            ? '上次更新 ${_date(snapshot.fetchedAt)}'
                            : unreadCount > 0
                            ? '$unreadCount 条未读后勤消息'
                            : '在线提交报修、追踪进度与意见反馈';

                        void toggleFilter(_RepairFilter target) {
                          if (!canFilter) return;
                          setState(() {
                            _filter = _filter == target
                                ? _RepairFilter.all
                                : target;
                          });
                        }

                        final heroCard = AppGlassSurface(
                          hero: true,
                          blur: 0,
                          opacity: 1,
                          padding: EdgeInsets.all(
                            narrow
                                ? AppSpace.md
                                : desktop
                                ? AppSpace.lg
                                : AppSpace.md,
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              Row(
                                crossAxisAlignment: CrossAxisAlignment.center,
                                children: [
                                  AppServiceSymbol(
                                    icon: AppIcons.serviceLogistics,
                                    tone: AppServiceTone.amber,
                                    size: narrow ? 40 : 44,
                                  ),
                                  const SizedBox(width: AppSpace.sm),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          heroHeadline,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style:
                                              (narrow
                                                      ? AppTypography.listTitle
                                                      : AppTypography
                                                            .sheetTitle)
                                                  .copyWith(color: p.ink),
                                        ),
                                        const SizedBox(height: 2),
                                        Text(
                                          heroSubtitle,
                                          maxLines: 2,
                                          overflow: TextOverflow.ellipsis,
                                          style: AppTypography.caption.copyWith(
                                            color: notifier.warning != null
                                                ? p.warning
                                                : p.muted,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                  if (wide) ...[
                                    const SizedBox(width: AppSpace.md),
                                    AppButton(
                                      label: '我要报修',
                                      icon: AppIcons.add,
                                      compact: true,
                                      onPressed: openRepairForm,
                                    ),
                                    const SizedBox(width: AppSpace.xs),
                                    AppButton(
                                      label: '意见反馈',
                                      kind: AppButtonKind.secondary,
                                      compact: true,
                                      onPressed: openFeedbackForm,
                                    ),
                                  ],
                                ],
                              ),
                              const SizedBox(height: AppSpace.md),
                              Row(
                                children: [
                                  Expanded(
                                    child: _LogisticsMetricTile(
                                      label: '处理中',
                                      value: '$activeCount',
                                      compact: narrow,
                                      selected:
                                          canFilter &&
                                          _filter == _RepairFilter.active,
                                      valueColor: activeCount > 0
                                          ? p.warning
                                          : p.ink,
                                      accentDot: activeCount > 0
                                          ? p.warning
                                          : null,
                                      onTap: canFilter
                                          ? () =>
                                                toggleFilter(_RepairFilter.active)
                                          : null,
                                    ),
                                  ),
                                  SizedBox(
                                    width: narrow ? AppSpace.xs : AppSpace.sm,
                                  ),
                                  Expanded(
                                    child: _LogisticsMetricTile(
                                      label: '待评价',
                                      value: '$pendingEvalCount',
                                      compact: narrow,
                                      selected:
                                          canFilter &&
                                          _filter == _RepairFilter.pendingEval,
                                      valueColor: pendingEvalCount > 0
                                          ? p.primary
                                          : p.ink,
                                      accentDot: pendingEvalCount > 0
                                          ? p.primary
                                          : null,
                                      onTap: canFilter
                                          ? () => toggleFilter(
                                              _RepairFilter.pendingEval,
                                            )
                                          : null,
                                    ),
                                  ),
                                  SizedBox(
                                    width: narrow ? AppSpace.xs : AppSpace.sm,
                                  ),
                                  Expanded(
                                    child: _LogisticsMetricTile(
                                      label: '总报修',
                                      value: '${snapshot.total}',
                                      compact: narrow,
                                      onTap:
                                          canFilter &&
                                              _filter != _RepairFilter.all
                                          ? () => setState(
                                              () => _filter = _RepairFilter.all,
                                            )
                                          : null,
                                    ),
                                  ),
                                ],
                              ),
                              if (!wide) ...[
                                const SizedBox(height: AppSpace.sm),
                                Row(
                                  children: [
                                    Expanded(
                                      child: AppButton(
                                        label: '我要报修',
                                        icon: AppIcons.add,
                                        compact: narrow,
                                        onPressed: openRepairForm,
                                      ),
                                    ),
                                    const SizedBox(width: AppSpace.sm),
                                    Expanded(
                                      child: AppButton(
                                        label: '意见反馈',
                                        kind: AppButtonKind.secondary,
                                        compact: narrow,
                                        onPressed: openFeedbackForm,
                                      ),
                                    ),
                                  ],
                                ),
                              ],
                            ],
                          ),
                        );

                        final quickServiceTiles = narrow
                            ? Column(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: [
                                  _LogisticsQuickTile(
                                    glyph: AppSettingsGlyphKind.bell,
                                    title: '全部消息',
                                    subtitle: unreadCount > 0
                                        ? '$unreadCount 条未读'
                                        : '进度提醒',
                                    highlight: unreadCount > 0,
                                    onTap: openMessages,
                                  ),
                                  const SizedBox(height: AppSpace.xs),
                                  _LogisticsQuickTile(
                                    glyph: AppSettingsGlyphKind.fileText,
                                    title: '我的反馈',
                                    subtitle: '建议与回复',
                                    onTap: openFeedbacks,
                                  ),
                                ],
                              )
                            : Row(
                                children: [
                                  Expanded(
                                    child: _LogisticsQuickTile(
                                      glyph: AppSettingsGlyphKind.bell,
                                      title: '全部消息',
                                      subtitle: unreadCount > 0
                                          ? '$unreadCount 条未读'
                                          : '进度提醒',
                                      highlight: unreadCount > 0,
                                      onTap: openMessages,
                                    ),
                                  ),
                                  const SizedBox(width: AppSpace.sm),
                                  Expanded(
                                    child: _LogisticsQuickTile(
                                      glyph: AppSettingsGlyphKind.fileText,
                                      title: '我的反馈',
                                      subtitle: '建议与回复',
                                      onTap: openFeedbacks,
                                    ),
                                  ),
                                ],
                              );

                        final filterControl = canFilter
                            ? AppSegmentedControl<_RepairFilter>(
                                value: _filter,
                                compact: desktop,
                                expanded: !desktop,
                                trackOnTouch: true,
                                onChanged: (next) =>
                                    setState(() => _filter = next),
                                segments: [
                                  for (final f in _RepairFilter.values)
                                    AppSegment(value: f, label: f.label),
                                ],
                              )
                            : null;

                        final repairsSection = Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Padding(
                              padding: const EdgeInsets.only(
                                bottom: AppSpace.sm,
                              ),
                              child: desktop
                                  ? ConstrainedBox(
                                      constraints: const BoxConstraints(
                                        minHeight: 36,
                                      ),
                                      child: Wrap(
                                        spacing: AppSpace.sm,
                                        runSpacing: AppSpace.xs,
                                        alignment: WrapAlignment.spaceBetween,
                                        crossAxisAlignment:
                                            WrapCrossAlignment.center,
                                        children: [
                                          _SectionTitleWithCount(
                                            title: '我的报修',
                                            countLabel: snapshot.total > 0
                                                ? (snapshot.repairs.length <
                                                          snapshot.total
                                                      ? '${snapshot.repairs.length}/${snapshot.total}'
                                                      : '${snapshot.total}')
                                                : null,
                                          ),
                                          ?filterControl,
                                        ],
                                      ),
                                    )
                                  : Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.stretch,
                                      children: [
                                        _SectionTitleWithCount(
                                          title: '我的报修',
                                          countLabel: snapshot.total > 0
                                              ? (snapshot.repairs.length <
                                                        snapshot.total
                                                    ? '${snapshot.repairs.length}/${snapshot.total}'
                                                    : '${snapshot.total}')
                                              : null,
                                        ),
                                        if (filterControl != null) ...[
                                          const SizedBox(height: AppSpace.sm),
                                          filterControl,
                                        ],
                                      ],
                                    ),
                            ),
                            if (snapshot.repairs.isEmpty)
                              _LogisticsEmptyCard(
                                glyph: AppSettingsGlyphKind.wrench,
                                title: '暂无报修记录',
                                subtitle: '点击上方「我要报修」提交新工单',
                              )
                            else if (filteredRepairs.isEmpty)
                              _LogisticsEmptyCard(
                                glyph: AppSettingsGlyphKind.wrench,
                                title: '当前筛选下无报修',
                                subtitle: '切换筛选或查看全部报修记录',
                                action: AppButton(
                                  label: '查看全部',
                                  kind: AppButtonKind.secondary,
                                  compact: true,
                                  onPressed: () => setState(
                                    () => _filter = _RepairFilter.all,
                                  ),
                                ),
                              )
                            else
                              Column(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: [
                                  for (
                                    var i = 0;
                                    i < filteredRepairs.length;
                                    i++
                                  ) ...[
                                    if (i > 0)
                                      const SizedBox(height: AppSpace.sm),
                                    _RepairOrderCard(
                                      key: ValueKey(
                                        'repair-${filteredRepairs[i].id}',
                                      ),
                                      repair: filteredRepairs[i],
                                      narrow: narrow,
                                      onTap: () => AppPageRoutes.push(
                                        context,
                                        LogisticsRepairPage(
                                          repair: filteredRepairs[i],
                                        ),
                                      ),
                                    ),
                                  ],
                                ],
                              ),
                            if (snapshot.repairs.length < snapshot.total)
                              Padding(
                                padding: const EdgeInsets.only(
                                  top: AppSpace.md,
                                ),
                                child: Align(
                                  alignment: Alignment.center,
                                  child: AppButton(
                                    label: '加载更多报修',
                                    kind: AppButtonKind.secondary,
                                    compact: desktop,
                                    busy: notifier.updating,
                                    onPressed: () =>
                                        notifier.refresh(more: true),
                                  ),
                                ),
                              ),
                          ],
                        );

                        final messagesSection = Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Padding(
                              padding: const EdgeInsets.only(
                                bottom: AppSpace.sm,
                              ),
                              child: ConstrainedBox(
                                constraints: const BoxConstraints(
                                  minHeight: 36,
                                ),
                                child: Row(
                                  children: [
                                    Text(
                                      '最近消息',
                                      style: AppTypography.sectionTitle
                                          .copyWith(color: p.ink),
                                    ),
                                    if (unreadCount > 0) ...[
                                      const SizedBox(width: AppSpace.xs),
                                      AppStatusBadge(
                                        '$unreadCount 条未读',
                                        tone: AppStatusTone.accent,
                                        pill: true,
                                      ),
                                    ],
                                  ],
                                ),
                              ),
                            ),
                            if (snapshot.messages.isEmpty)
                              const _LogisticsEmptyCard(
                                glyph: AppSettingsGlyphKind.bell,
                                title: '暂无后勤消息',
                                subtitle: '报修进度与系统通知会显示在这里',
                              )
                            else
                              Column(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: [
                                  for (
                                    var i = 0;
                                    i < snapshot.messages.length;
                                    i++
                                  ) ...[
                                    if (i > 0)
                                      const SizedBox(height: AppSpace.sm),
                                    _LogisticsMessageCard(
                                      message: snapshot.messages[i],
                                      onTap: () => AppPageRoutes.push<void>(
                                        context,
                                        LogisticsMessagePage(
                                          message: snapshot.messages[i],
                                        ),
                                      ),
                                    ),
                                  ],
                                ],
                              ),
                          ],
                        );

                        return Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            heroCard,
                            SizedBox(
                              height: desktop ? AppSpace.lg : AppSpace.sm,
                            ),
                            if (wide)
                              Row(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Expanded(flex: 3, child: repairsSection),
                                  const SizedBox(width: AppSpace.lg),
                                  Expanded(
                                    flex: 2,
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.stretch,
                                      children: [
                                        quickServiceTiles,
                                        const SizedBox(height: AppSpace.lg),
                                        messagesSection,
                                      ],
                                    ),
                                  ),
                                ],
                              )
                            else ...[
                              quickServiceTiles,
                              const SizedBox(height: AppSpace.md),
                              repairsSection,
                              const SizedBox(height: AppSpace.lg),
                              messagesSection,
                            ],
                          ],
                        );
                      },
                    ),
                  ],
                );
              },
            ),
          );
    final refreshableBody =
        useTouch && notifier != null && identity.userId != null
        ? AppPullToRefresh(
            color: p.primary,
            onRefresh: () => notifier.refresh(),
            child: body,
          )
        : body;
    if (widget.embedded) return refreshableBody;
    return SubpageScaffold(
      title: '后勤报修',
      actions: [?refreshAction],
      body: refreshableBody,
    );
  }
}

class _SectionTitleWithCount extends StatelessWidget {
  const _SectionTitleWithCount({required this.title, this.countLabel});

  final String title;
  final String? countLabel;

  @override
  Widget build(BuildContext context) {
    final p = AppPalette.of(context);
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(title, style: AppTypography.sectionTitle.copyWith(color: p.ink)),
        if (countLabel != null) ...[
          const SizedBox(width: AppSpace.xs),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
            decoration: BoxDecoration(
              color: p.pillMuted,
              borderRadius: BorderRadius.circular(AppRadii.pill),
              border: Border.all(color: p.badgeRim),
            ),
            child: Text(
              countLabel!,
              style: AppTypography.tabular(
                AppTypography.caption.copyWith(
                  color: p.muted,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ),
        ],
      ],
    );
  }
}

class _LogisticsMetricTile extends StatelessWidget {
  const _LogisticsMetricTile({
    required this.label,
    required this.value,
    this.compact = false,
    this.selected = false,
    this.valueColor,
    this.accentDot,
    this.onTap,
  });

  final String label, value;
  final bool compact;
  final bool selected;
  final Color? valueColor;
  final Color? accentDot;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final p = AppPalette.of(context);
    final child = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: AppTypography.caption.copyWith(
                  color: selected ? p.primary : p.muted,
                  fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
                ),
              ),
            ),
            if (accentDot != null)
              Container(
                width: 6,
                height: 6,
                decoration: BoxDecoration(
                  color: accentDot,
                  shape: BoxShape.circle,
                ),
              ),
          ],
        ),
        const SizedBox(height: AppSpace.xxs),
        AppAnimatedMetric(
          value: value,
          style: (compact ? AppTypography.sheetTitle : AppTypography.cardTitle)
              .copyWith(color: valueColor ?? p.ink),
        ),
      ],
    );
    return AppTactileSurface(
      haptic: AppHapticTier.selection,
      enabled: onTap != null,
      child: AppHoverSurface(
        onTap: onTap,
        borderRadius: BorderRadius.circular(AppRadii.subWell),
        backgroundColor: selected ? p.accentSoft : p.subWell,
        borderColor: selected ? p.accentRim : p.subWellRim,
        padding: EdgeInsets.symmetric(
          horizontal: compact ? 10 : 14,
          vertical: compact ? 10 : 12,
        ),
        child: child,
      ),
    );
  }
}

class _LogisticsQuickTile extends StatelessWidget {
  const _LogisticsQuickTile({
    required this.glyph,
    required this.title,
    required this.subtitle,
    required this.onTap,
    this.highlight = false,
  });

  final AppSettingsGlyphKind glyph;
  final String title;
  final String subtitle;
  final VoidCallback onTap;
  final bool highlight;

  @override
  Widget build(BuildContext context) {
    final p = AppPalette.of(context);
    return AppHoverSurface(
      onTap: onTap,
      backgroundColor: p.surface,
      borderColor: highlight ? p.accentRim : p.surfaceBorder,
      borderRadius: BorderRadius.circular(AppRadii.card),
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpace.sm,
        vertical: AppSpace.sm,
      ),
      child: Row(
        children: [
          Container(
            width: 32,
            height: 32,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: highlight ? p.accentSoft : p.insetSurface,
              borderRadius: BorderRadius.circular(AppRadii.control),
              border: Border.all(color: highlight ? p.accentRim : p.border),
            ),
            child: AppSettingsGlyph(
              glyph,
              size: 16,
              color: highlight ? p.primary : p.muted,
            ),
          ),
          const SizedBox(width: AppSpace.xs),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppTypography.listTitle.copyWith(color: p.ink),
                ),
                const SizedBox(height: 2),
                Text(
                  subtitle,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppTypography.caption.copyWith(
                    color: highlight ? p.primary : p.muted,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: AppSpace.xs),
          Icon(AppIcons.right, size: 14, color: p.subtle),
        ],
      ),
    );
  }
}

class _RepairOrderCard extends StatelessWidget {
  const _RepairOrderCard({
    super.key,
    required this.repair,
    required this.narrow,
    required this.onTap,
  });

  final LogisticsRepair repair;
  final bool narrow;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final p = AppPalette.of(context);
    final time = repair.logs.isNotEmpty && repair.logs.first.time.isNotEmpty
        ? _shortTime(repair.logs.first.time)
        : '';
    final location = repair.areaLabel.isNotEmpty
        ? repair.areaLabel
        : repair.address;
    final showTime = time.isNotEmpty && (!narrow || location.isEmpty);

    return AppHoverSurface(
      onTap: onTap,
      backgroundColor: p.surface,
      borderColor: p.surfaceBorder,
      borderRadius: BorderRadius.circular(AppRadii.card),
      padding: EdgeInsets.all(narrow ? AppSpace.sm : AppSpace.md),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              _RepairStatusGlyph(repair: repair),
              const SizedBox(width: AppSpace.sm),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    AppTruncatedText(
                      repair.projectTitle,
                      style: AppTypography.listTitle.copyWith(color: p.ink),
                    ),
                    if (!narrow && repair.department.isNotEmpty) ...[
                      const SizedBox(height: 1),
                      Text(
                        repair.department,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: AppTypography.caption.copyWith(color: p.subtle),
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(width: AppSpace.xs),
              AppStatusBadge(
                repair.status,
                tone: _repairTone(repair),
                pill: true,
              ),
              const SizedBox(width: AppSpace.xxs),
              Icon(AppIcons.right, size: 14, color: p.subtle),
            ],
          ),
          if (repair.content.isNotEmpty) ...[
            const SizedBox(height: AppSpace.sm),
            Text(
              repair.content,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: AppTypography.control.copyWith(
                color: p.muted,
                fontWeight: FontWeight.w400,
                height: 1.45,
              ),
            ),
          ],
          if (location.isNotEmpty || showTime) ...[
            const SizedBox(height: AppSpace.sm),
            Container(
              padding: const EdgeInsets.only(top: AppSpace.xs),
              decoration: BoxDecoration(
                border: Border(top: BorderSide(color: p.divider)),
              ),
              child: Row(
                children: [
                  if (location.isNotEmpty) ...[
                    AppSettingsGlyph(
                      AppSettingsGlyphKind.mapPin,
                      size: 13,
                      color: p.subtle,
                    ),
                    const SizedBox(width: 5),
                    Expanded(
                      child: Text(
                        location,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: AppTypography.caption.copyWith(color: p.muted),
                      ),
                    ),
                  ],
                  if (showTime) ...[
                    if (location.isNotEmpty) const SizedBox(width: AppSpace.sm),
                    AppSettingsGlyph(
                      AppSettingsGlyphKind.clock,
                      size: 13,
                      color: p.subtle,
                    ),
                    const SizedBox(width: 4),
                    Text(
                      time,
                      style: AppTypography.tabular(
                        AppTypography.caption.copyWith(color: p.subtle),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _LogisticsMessageCard extends StatelessWidget {
  const _LogisticsMessageCard({required this.message, required this.onTap});

  final LogisticsMessage message;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final p = AppPalette.of(context);
    final preview = logisticsPlainText(message.content);
    return AppHoverSurface(
      onTap: onTap,
      backgroundColor: p.surface,
      borderColor: message.unread ? p.accentRim : p.surfaceBorder,
      borderRadius: BorderRadius.circular(AppRadii.card),
      padding: const EdgeInsets.all(AppSpace.md),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              if (message.unread) ...[
                Container(
                  width: 7,
                  height: 7,
                  decoration: BoxDecoration(
                    color: p.primary,
                    shape: BoxShape.circle,
                  ),
                ),
                const SizedBox(width: AppSpace.xs),
              ],
              Expanded(
                child: AppTruncatedText(
                  message.title,
                  style: AppTypography.listTitle.copyWith(color: p.ink),
                ),
              ),
              if (message.unread) ...[
                const SizedBox(width: AppSpace.xs),
                const AppStatusBadge(
                  '未读',
                  tone: AppStatusTone.accent,
                  pill: true,
                ),
              ],
              const SizedBox(width: AppSpace.xxs),
              Icon(AppIcons.right, size: 14, color: p.subtle),
            ],
          ),
          if (preview.isNotEmpty) ...[
            const SizedBox(height: AppSpace.xs),
            Text(
              preview,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: AppTypography.control.copyWith(
                color: p.muted,
                fontWeight: FontWeight.w400,
                height: 1.45,
              ),
            ),
          ],
          if (message.time.isNotEmpty) ...[
            const SizedBox(height: AppSpace.xs),
            Row(
              children: [
                AppSettingsGlyph(
                  AppSettingsGlyphKind.clock,
                  size: 12,
                  color: p.subtle,
                ),
                const SizedBox(width: 5),
                Expanded(
                  child: Text(
                    message.time,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AppTypography.tabular(
                      AppTypography.caption.copyWith(color: p.subtle),
                    ),
                  ),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

class _LogisticsEmptyCard extends StatelessWidget {
  const _LogisticsEmptyCard({
    required this.glyph,
    required this.title,
    this.subtitle,
    this.action,
  });

  final AppSettingsGlyphKind glyph;
  final String title;
  final String? subtitle;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    final p = AppPalette.of(context);
    return Panel(
      outlined: true,
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpace.lg,
        vertical: AppSpace.xl,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 40,
            height: 40,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: p.insetSurface,
              borderRadius: BorderRadius.circular(AppRadii.subWell),
              border: Border.all(color: p.border),
            ),
            child: AppSettingsGlyph(glyph, size: 19, color: p.muted),
          ),
          const SizedBox(height: AppSpace.sm),
          Text(
            title,
            textAlign: TextAlign.center,
            style: AppTypography.listTitle.copyWith(color: p.ink),
          ),
          if (subtitle != null) ...[
            const SizedBox(height: AppSpace.xxs),
            Text(
              subtitle!,
              textAlign: TextAlign.center,
              style: AppTypography.caption.copyWith(color: p.muted),
            ),
          ],
          if (action != null) ...[
            const SizedBox(height: AppSpace.md),
            action!,
          ],
        ],
      ),
    );
  }
}

class _RepairStatusGlyph extends StatelessWidget {
  const _RepairStatusGlyph({required this.repair});
  final LogisticsRepair repair;

  @override
  Widget build(BuildContext context) {
    final p = AppPalette.of(context);
    final ({IconData icon, Color bg, Color fg, Color rim}) style;
    if (repair.completed && repair.evaluated) {
      style = (
        icon: AppIcons.checkCircle,
        bg: p.successSurface,
        fg: p.success,
        rim: p.successRim,
      );
    } else if (repair.completed && !repair.evaluated) {
      style = (
        icon: AppIcons.clock,
        bg: p.accentSoft,
        fg: p.primary,
        rim: p.accentRim,
      );
    } else {
      style = (
        icon: AppIcons.serviceLogistics,
        bg: p.warning.withValues(alpha: p.isDark ? .14 : .09),
        fg: p.warning,
        rim: p.warning.withValues(alpha: p.isDark ? .24 : .18),
      );
    }
    return ExcludeSemantics(
      child: Container(
        width: 36,
        height: 36,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: style.bg,
          borderRadius: BorderRadius.circular(AppRadii.control),
          border: Border.all(color: style.rim),
        ),
        child: Icon(style.icon, size: 17, color: style.fg),
      ),
    );
  }
}

AppStatusTone _repairTone(LogisticsRepair repair) {
  if (repair.completed && !repair.evaluated) return AppStatusTone.accent;
  if (repair.completed) return AppStatusTone.success;
  return AppStatusTone.warning;
}

String _shortTime(String raw) {
  final trimmed = raw.trim();
  if (trimmed.length >= 16) return trimmed.substring(5, 16);
  return trimmed;
}

String _date(DateTime value) =>
    '${value.year}-${value.month.toString().padLeft(2, '0')}-${value.day.toString().padLeft(2, '0')} ${value.hour.toString().padLeft(2, '0')}:${value.minute.toString().padLeft(2, '0')}';
