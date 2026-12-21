part of 'logistics_page.dart';

class LogisticsRepairPage extends ConsumerStatefulWidget {
  const LogisticsRepairPage({super.key, required this.repair});
  final LogisticsRepair repair;
  @override
  ConsumerState<LogisticsRepairPage> createState() =>
      _LogisticsRepairPageState();
}

class _LogisticsRepairPageState extends ConsumerState<LogisticsRepairPage>
    with LogisticsIdentityPage<LogisticsRepairPage> {
  Map<String, dynamic>? detail;
  LogisticsRepair? latest;
  bool withdrawable = false;
  @override
  void initState() {
    super.initState();
    load();
  }

  Future<void> load() => perform(() async {
    final data = await ref
        .read(logisticsProvider.notifier)
        .run(
          (c) async => (
            detail: await c.repairDetail(widget.repair.id),
            canWithdraw: await c.canWithdraw(widget.repair.id),
          ),
        );
    final parsed = LogisticsRepair({
      ...data.detail,
      'logs': data.detail['logVOS'] ?? [],
      'workerName':
          ((data.detail['finishedInfo'] as Map?)?['workerList'] as List? ?? [])
              .map((w) => w['workerName'])
              .join('、'),
      'repairDeptName':
          data.detail['acceptDeptName'] ?? data.detail['repairDeptName'],
    });
    if (current) {
      detail = data.detail;
      latest = parsed;
      withdrawable = data.canWithdraw;
    }
  });

  @override
  Widget build(BuildContext context) {
    watchIdentity();
    final p = AppPalette.of(context);
    final desktop = !AppDensity.isTouch(context);
    final repair = latest ?? widget.repair;
    final finished = detail?['finishedInfo'] as Map?;
    final images = [
      for (final item in detail?['resourcesVOS'] as List? ?? [])
        if (item is Map && item['fileUrl'] is String) item['fileUrl'] as String,
    ];
    final canEvaluate = repair.completed && !repair.evaluated;
    final useTouch = AppMobileUi.useTouchChrome(context);
    final viewport = AppPageViewport(
      maxWidth: AppLayout.readingMaxWidth,
      builder: (context, insets) => ListView(
        padding: insets + EdgeInsets.all(AppSpace.pageXOf(context)),
        children: [
          if (error != null)
            Padding(
              padding: const EdgeInsets.only(bottom: AppSpace.md),
              child: AppErrorState(
                message: error!,
                busy: busy,
                onRetry: load,
              ),
            ),
          AppGlassSurface(
            hero: true,
            blur: 0,
            opacity: 1,
            padding: EdgeInsets.all(desktop ? AppSpace.lg : AppSpace.md),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: [
                    _RepairStatusGlyph(repair: repair),
                    const SizedBox(width: AppSpace.sm),
                    Expanded(
                      child: Text(
                        repair.projectTitle,
                        style: AppTypography.sheetTitle.copyWith(color: p.ink),
                      ),
                    ),
                    const SizedBox(width: AppSpace.sm),
                    AppStatusBadge(
                      repair.status,
                      tone: _repairTone(repair),
                      pill: true,
                    ),
                  ],
                ),
                const SizedBox(height: AppSpace.md),
                Divider(height: 1, color: p.divider),
                const SizedBox(height: AppSpace.md),
                SelectableText(
                  repair.content,
                  style: AppTypography.body.copyWith(
                    color: p.inkBody,
                    height: 1.6,
                  ),
                ),
                if (canEvaluate || withdrawable) ...[
                  const SizedBox(height: AppSpace.md),
                  Wrap(
                    spacing: AppSpace.sm,
                    runSpacing: AppSpace.sm,
                    children: [
                      if (canEvaluate)
                        AppButton(
                          label: '评价维修',
                          compact: desktop,
                          onPressed: busy
                              ? null
                              : () async {
                                  final changed =
                                      await AppPageRoutes.push<bool>(
                                        context,
                                        LogisticsEvaluationPage(
                                          repairId: repair.id,
                                        ),
                                      );
                                  if (current && changed == true) {
                                    await ref
                                        .read(logisticsProvider.notifier)
                                        .afterMutation();
                                    await load();
                                  }
                                },
                        ),
                      if (withdrawable)
                        AppButton(
                          label: '撤销报修',
                          kind: AppButtonKind.secondary,
                          compact: desktop,
                          busy: busy,
                          onPressed: () async {
                            final ok = await showAppConfirmDialog(
                              context,
                              title: '撤销这条报修？',
                              message: '撤销后服务部门将不再按此单继续处理。',
                              confirmLabel: '撤销报修',
                              destructive: true,
                            );
                            if (!current || !ok) return;
                            await perform(() async {
                              await ref
                                  .read(logisticsProvider.notifier)
                                  .run((c) => c.withdraw(repair.id));
                              if (current) {
                                await ref
                                    .read(logisticsProvider.notifier)
                                    .afterMutation();
                              }
                            });
                            if (current) await load();
                          },
                        ),
                    ],
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(height: AppSpace.lg),
          SettingsSection(
            header: '报修信息',
            padTop: false,
            hasLeading: true,
            children: [
              SettingsRow(
                leading: const AppSettingsGlyph(AppSettingsGlyphKind.mapPin),
                title: '故障地点',
                subtitle: repair.address.isEmpty
                    ? repair.areaLabel
                    : '${repair.areaLabel}\n${repair.address}',
              ),
              if (repair.department.isNotEmpty)
                SettingsRow(
                  leading: const AppSettingsGlyph(
                    AppSettingsGlyphKind.building,
                  ),
                  title: '服务单位',
                  subtitle: repair.department,
                ),
              if (repair.worker.isNotEmpty)
                SettingsRow(
                  leading: const AppSettingsGlyph(AppSettingsGlyphKind.user),
                  title: '维修人员',
                  subtitle: repair.worker,
                ),
              if (finished?['paymentTypeName'] is String)
                SettingsRow(
                  leading: const AppSettingsGlyph(AppSettingsGlyphKind.wallet),
                  title: '收费类型',
                  subtitle: finished!['paymentTypeName'] as String,
                ),
              if (finished?['totalCost'] is num &&
                  (finished!['totalCost'] as num) > 0)
                SettingsRow(
                  leading: const AppSettingsGlyph(AppSettingsGlyphKind.wallet),
                  title: '维修费用',
                  subtitle: '${finished['totalCost']}元',
                ),
              AppDisclosure(
                title: '报修单号',
                children: [
                  SelectableText(
                    repair.number,
                    style: AppTypography.tabular(
                      AppTypography.body.copyWith(color: p.inkBody),
                    ),
                  ),
                ],
              ),
            ],
          ),
          if (images.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: AppSpace.md),
              child: LogisticsImages(paths: images),
            ),
          for (final kind in ['beforeImg', 'afterImg'])
            if (finished?[kind] is String &&
                (finished![kind] as String).isNotEmpty)
              SettingsSection(
                header: kind == 'beforeImg' ? '维修前' : '维修后',
                hasLeading: false,
                children: [
                  Padding(
                    padding: const EdgeInsets.all(AppSpace.md),
                    child: LogisticsImages(
                      paths: (finished[kind] as String).split(','),
                    ),
                  ),
                ],
              ),
          const SizedBox(height: AppSpace.lg),
          const AppSectionHeading(child: Text('工单进度')),
          Panel(
            lifted: true,
            outlined: true,
            padding: const EdgeInsets.all(AppSpace.lg),
            child: repair.logs.isEmpty
                ? Text(
                    '暂无进度记录',
                    style: AppTypography.body.copyWith(color: p.muted),
                  )
                : Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      for (var i = 0; i < repair.logs.length; i++)
                        _TimelineStep(
                          log: repair.logs[i],
                          active: i == 0,
                          last: i == repair.logs.length - 1,
                        ),
                    ],
                  ),
          ),
        ],
      ),
    );
    return SubpageScaffold(
      title: '报修详情',
      isBusy: () => busy,
      actions: [if (!useTouch) AppRefreshButton(busy: busy, onRefresh: load)],
      body: useTouch
          ? AppPullToRefresh(color: p.primary, onRefresh: load, child: viewport)
          : viewport,
    );
  }
}

class _TimelineStep extends StatelessWidget {
  const _TimelineStep({
    required this.log,
    required this.active,
    required this.last,
  });

  final LogisticsRepairLog log;
  final bool active, last;

  @override
  Widget build(BuildContext context) {
    final p = AppPalette.of(context);
    return IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(
            width: 22,
            child: Column(
              children: [
                const SizedBox(height: 5),
                Container(
                  width: active ? 12 : 8,
                  height: active ? 12 : 8,
                  decoration: BoxDecoration(
                    color: active ? p.primary : p.borderStrong,
                    shape: BoxShape.circle,
                    border: active
                        ? Border.all(color: p.accentSoft, width: 2.5)
                        : null,
                  ),
                ),
                if (!last)
                  Expanded(
                    child: Container(
                      width: 1.5,
                      margin: const EdgeInsets.symmetric(vertical: 4),
                      color: p.divider,
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(width: AppSpace.sm),
          Expanded(
            child: Padding(
              padding: EdgeInsets.only(bottom: last ? 0 : AppSpace.md),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Wrap(
                    spacing: AppSpace.xs,
                    runSpacing: AppSpace.xxs,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      Text(
                        log.title,
                        style: AppTypography.body.copyWith(
                          fontWeight: active
                              ? FontWeight.w600
                              : FontWeight.w500,
                          color: active ? p.ink : p.inkBody,
                        ),
                      ),
                      if (log.time.isNotEmpty)
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 7,
                            vertical: 1,
                          ),
                          decoration: BoxDecoration(
                            color: p.insetSurface,
                            borderRadius: BorderRadius.circular(AppRadii.xs),
                            border: Border.all(color: p.border),
                          ),
                          child: Text(
                            log.time,
                            style: AppTypography.tabular(
                              AppTypography.caption.copyWith(color: p.subtle),
                            ),
                          ),
                        ),
                    ],
                  ),
                  if (log.content.isNotEmpty) ...[
                    const SizedBox(height: AppSpace.xxs),
                    Text(
                      log.content,
                      style: AppTypography.control.copyWith(
                        color: p.muted,
                        fontWeight: FontWeight.w400,
                        height: 1.5,
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
