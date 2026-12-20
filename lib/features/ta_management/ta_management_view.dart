import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:xmu_hub/app/chrome.dart';
import 'package:xmu_hub/app/pull_to_refresh.dart';
import 'package:xmu_hub/core/theme/app_tokens.dart';
import 'package:xmu_hub/features/browser/browser_session.dart';
import 'package:xmu_hub/features/browser/campus_website.dart';

import 'ta_management_providers.dart';

enum _ManagementTab { applications, assessments, classes }

class TaManagementView extends ConsumerStatefulWidget {
  const TaManagementView({super.key});

  @override
  ConsumerState<TaManagementView> createState() => _TaManagementViewState();
}

class _TaManagementViewState extends ConsumerState<TaManagementView> {
  _ManagementTab _tab = _ManagementTab.applications;
  final _keyword = TextEditingController();

  @override
  void dispose() {
    _keyword.dispose();
    super.dispose();
  }

  Future<void> _openOfficial() =>
      openCampusWebsite(context, title: '研究生助教管理', url: taManagementWebUri);

  Future<void> _search(TaManagementSnapshot snapshot) => ref
      .read(taTeachingClassesProvider.notifier)
      .search(
        batchWid: snapshot.activeBatch?.wid,
        keyword: _keyword.text.trim(),
      );

  @override
  Widget build(BuildContext context) {
    final identity = ref.watch(browserIdentityProvider);
    final state = ref.watch(taManagementProvider);
    // Keep loaded pages while moving between the three local sections.
    final search = ref.watch(taTeachingClassesProvider);
    final notifier = ref.read(taManagementProvider.notifier);
    if (identity.userId == null) {
      return const EmptyHint(
        icon: AppIcons.login,
        title: '请先登录',
        detail: '登录后可查看助教申请与考核记录',
      );
    }
    final snapshot = state.valueOrNull;
    final useTouch = AppMobileUi.useTouchChrome(context);
    return AppPageViewport(
      maxWidth: AppLayout.workspaceMaxWidth,
      builder: (context, insets) {
        final list = ListView(
          physics: useTouch ? const AlwaysScrollableScrollPhysics() : null,
          padding: insets + EdgeInsets.all(AppSpace.pageXOf(context)),
          children: [
            if (snapshot == null)
              if (state.hasError)
                _failure(state.error)
              else
                const AppSkeletonList(count: 3)
            else ...[
              if (notifier.warning case final warning?) ...[
                AppPartialWarningBanner(
                  message: warning,
                  onRetry: () => notifier.refresh(),
                ),
                const SizedBox(height: AppSpace.md),
              ],
              _overview(snapshot),
              const SizedBox(height: AppSpace.md),
              AppTabBar<_ManagementTab>.inline(
                value: _tab,
                items: const [
                  AppTabBarItem(
                    value: _ManagementTab.applications,
                    label: '我的申请',
                  ),
                  AppTabBarItem(
                    value: _ManagementTab.assessments,
                    label: '考核与学分',
                  ),
                  AppTabBarItem(
                    value: _ManagementTab.classes,
                    label: '可申请教学班',
                  ),
                ],
                onChanged: (next) {
                  setState(() => _tab = next);
                  if (next == _ManagementTab.classes &&
                      !search.initialized &&
                      !search.loading) {
                    _search(snapshot);
                  }
                },
              ),
              const SizedBox(height: AppSpace.md),
              switch (_tab) {
                _ManagementTab.applications => _applications(snapshot),
                _ManagementTab.assessments => _assessments(snapshot),
                _ManagementTab.classes => _classes(snapshot, search),
              },
            ],
          ],
        );
        if (!useTouch) return list;
        return AppPullToRefresh(
          onRefresh: () => notifier.refresh(),
          child: list,
        );
      },
    );
  }

  Widget _failure(Object? error) {
    final denied = isTaManagementPermissionDenied(error);
    return Panel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            denied ? '当前账号暂无研究生助教管理权限' : '暂时无法读取助教管理信息',
            style: Theme.of(context).textTheme.titleSmall,
          ),
          const SizedBox(height: AppSpace.sm),
          Text(denied ? '仍可切回作业批改，或前往官方页面核对权限。' : '请稍后重试，或前往官方页面查看。'),
          const SizedBox(height: AppSpace.md),
          Wrap(
            spacing: AppSpace.sm,
            runSpacing: AppSpace.sm,
            children: [
              AppButton(
                label: '重试',
                onPressed: () =>
                    ref.read(taManagementProvider.notifier).refresh(),
              ),
              AppButton(
                label: '打开官方页面',
                kind: AppButtonKind.secondary,
                onPressed: _openOfficial,
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _overview(TaManagementSnapshot snapshot) {
    final p = AppPalette.of(context);
    final batch = snapshot.activeBatch;
    final at = snapshot.fetchedAt.toLocal();
    final syncTime =
        '最后同步 ${at.year}-${at.month.toString().padLeft(2, '0')}-${at.day.toString().padLeft(2, '0')} ${at.hour.toString().padLeft(2, '0')}:${at.minute.toString().padLeft(2, '0')}';
    return AppGlassSurface(
      hero: true,
      padding: const EdgeInsets.all(AppSpace.lg),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  batch == null
                      ? '当前无开放批次'
                      : _text(batch.termLabel, batch.termCode),
                  style: AppTypography.sectionTitle.copyWith(color: p.ink),
                ),
              ),
              const SizedBox(width: AppSpace.sm),
              AppStatusBadge(
                batch == null
                    ? '未开放'
                    : batch.active
                    ? '开放中'
                    : '已结束',
                tone: batch != null && batch.active
                    ? AppStatusTone.success
                    : AppStatusTone.neutral,
                pill: true,
              ),
            ],
          ),
          if (batch != null) ...[
            const SizedBox(height: AppSpace.md),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: _dateWindow(
                    label: '申请起止',
                    start: '申请开始 ${_text(batch.applyStart)}',
                    end: '申请截止 ${_text(batch.applyEnd)}',
                  ),
                ),
                const SizedBox(width: AppSpace.sm),
                Expanded(
                  child: _dateWindow(
                    label: '考核起止',
                    start: '考核开始 ${_text(batch.assessStart)}',
                    end: '考核截止 ${_text(batch.assessEnd)}',
                  ),
                ),
              ],
            ),
          ],
          const SizedBox(height: AppSpace.sm),
          Text(
            syncTime,
            style: AppTypography.tabular(
              AppTypography.caption.copyWith(color: p.muted),
            ),
          ),
        ],
      ),
    );
  }

  Widget _dateWindow({
    required String label,
    required String start,
    required String end,
  }) {
    final p = AppPalette.of(context);
    final valueStyle = AppTypography.tabular(
      AppTypography.caption.copyWith(color: p.inkBody),
    );
    return Container(
      padding: const EdgeInsets.all(AppSpace.sm),
      decoration: BoxDecoration(
        color: p.insetSurface,
        borderRadius: BorderRadius.circular(AppRadii.control),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: AppTypography.micro.copyWith(color: p.muted)),
          const SizedBox(height: AppSpace.xs),
          Text(start, style: valueStyle),
          const SizedBox(height: 2),
          Text(end, style: valueStyle),
        ],
      ),
    );
  }

  String _text(String value, [String fallback = '暂无']) =>
      value.isEmpty ? (fallback.isEmpty ? '暂无' : fallback) : value;

  AppStatusTone _statusTone(String label) {
    if (label.contains('通过') ||
        label.contains('完成') ||
        label.contains('已申请') ||
        label.contains('优秀')) {
      return AppStatusTone.success;
    }
    if (label.contains('驳回') ||
        label.contains('拒绝') ||
        label.contains('不通过')) {
      return AppStatusTone.danger;
    }
    if (label.contains('待') || label.contains('审核中')) {
      return AppStatusTone.warning;
    }
    return AppStatusTone.neutral;
  }

  Widget _empty(String title, {IconData icon = AppIcons.document}) =>
      EmptyHint(icon: icon, title: title);

  Widget _metaText(String text, {bool tabular = false}) {
    final style = AppTypography.caption.copyWith(
      color: AppPalette.of(context).muted,
    );
    return Text(text, style: tabular ? AppTypography.tabular(style) : style);
  }

  Widget _recordRow({
    required String course,
    required String badgeLabel,
    AppStatusTone? badgeTone,
    required Widget details,
  }) => SettingsRow(
    title: _text(course),
    truncateTitle: true,
    subtitleWidget: details,
    trailing: AppStatusBadge(
      badgeLabel,
      tone: badgeTone ?? _statusTone(badgeLabel),
      pill: true,
    ),
  );

  Widget _applications(TaManagementSnapshot snapshot) =>
      snapshot.applications.isEmpty
      ? _empty('暂无助教申请记录')
      : SettingsSection(
          padTop: false,
          hasLeading: false,
          children: [
            for (final item in snapshot.applications)
              _recordRow(
                course: item.courseName,
                badgeLabel: _text(item.statusLabel, item.statusCode),
                details: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Wrap(
                      spacing: AppSpace.md,
                      runSpacing: AppSpace.xs,
                      children: [
                        _metaText('班级 ${_text(item.className, item.classCode)}'),
                        _metaText(_text(item.termLabel, item.termCode)),
                      ],
                    ),
                    const SizedBox(height: 2),
                    _metaText('申请时间 ${_text(item.appliedAt)}', tabular: true),
                  ],
                ),
              ),
          ],
        );

  Widget _assessments(TaManagementSnapshot snapshot) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      if (snapshot.assessments.isEmpty)
        _empty('暂无考核记录')
      else
        SettingsSection(
          padTop: false,
          hasLeading: false,
          children: [
            for (final item in snapshot.assessments)
              _recordRow(
                course: item.courseName,
                badgeLabel: _text(item.statusLabel, item.statusCode),
                details: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Wrap(
                      spacing: AppSpace.md,
                      runSpacing: AppSpace.xs,
                      children: [
                        _metaText('任课教师 ${_text(item.teacher)}'),
                        _metaText(
                          '考核结果 ${_text(item.resultLabel, item.resultCode)}',
                        ),
                      ],
                    ),
                    const SizedBox(height: 2),
                    Wrap(
                      spacing: AppSpace.md,
                      runSpacing: AppSpace.xs,
                      children: [
                        _metaText(
                          '实际学时 ${item.actualHours ?? '暂无'}',
                          tabular: true,
                        ),
                        _metaText(
                          '认定学分 ${item.recognizedCredits ?? '暂无'}',
                          tabular: true,
                        ),
                      ],
                    ),
                    const SizedBox(height: 2),
                    _metaText('评语 ${_text(item.teacherComment)}'),
                  ],
                ),
              ),
          ],
        ),
      if (snapshot.creditRecognitions.isEmpty) ...[
        const SizedBox(height: AppSpace.md),
        const AppSectionHeading(child: Text('学分认定')),
        _empty('暂无学分认定记录'),
      ] else
        SettingsSection(
          header: '学分认定',
          hasLeading: false,
          children: [
            for (final item in snapshot.creditRecognitions)
              _recordRow(
                course: item.courseName,
                badgeLabel: _text(item.statusLabel),
                details: Wrap(
                  spacing: AppSpace.md,
                  runSpacing: AppSpace.xs,
                  children: [
                    _metaText(_text(item.termLabel)),
                    _metaText(
                      '认定学分 ${item.recognizedCredits ?? '暂无'}',
                      tabular: true,
                    ),
                  ],
                ),
              ),
          ],
        ),
    ],
  );

  Widget _classes(
    TaManagementSnapshot snapshot,
    TaTeachingClassSearchState search,
  ) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Row(
        children: [
          Expanded(
            child: AppSearchField(hintText: '搜索课程名', controller: _keyword),
          ),
          const SizedBox(width: AppSpace.sm),
          AppButton(label: '搜索', onPressed: () => _search(snapshot)),
        ],
      ),
      const SizedBox(height: AppSpace.sm),
      Text(
        '已加载 ${search.items.length} 条${search.totalSize >= 0 ? '，共 ${search.totalSize} 条' : ''}',
        style: AppTypography.tabular(
          AppTypography.caption.copyWith(color: AppPalette.of(context).muted),
        ),
      ),
      const SizedBox(height: AppSpace.sm),
      if (search.error case final error?) ...[
        Panel(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(error),
              const SizedBox(height: AppSpace.sm),
              AppButton(
                label: '重试',
                onPressed: search.loading || search.loadingMore
                    ? null
                    : () => search.initialized
                          ? ref
                                .read(taTeachingClassesProvider.notifier)
                                .loadMore()
                          : _search(snapshot),
              ),
            ],
          ),
        ),
        const SizedBox(height: AppSpace.sm),
      ],
      if (search.loading)
        const AppSkeletonList(count: 4)
      else if (search.items.isEmpty && search.error == null)
        _empty('暂无可申请教学班', icon: AppIcons.search)
      else if (search.items.isNotEmpty)
        SettingsSection(
          padTop: false,
          hasLeading: false,
          children: [
            for (final item in search.items)
              _recordRow(
                course: item.courseName,
                badgeLabel: item.applied ? '已申请' : '未申请',
                badgeTone: item.applied
                    ? AppStatusTone.success
                    : AppStatusTone.neutral,
                details: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Wrap(
                      spacing: AppSpace.md,
                      runSpacing: AppSpace.xs,
                      children: [
                        _metaText('开课单位 ${_text(item.department)}'),
                        _metaText('教师 ${_text(item.teacher)}'),
                      ],
                    ),
                    const SizedBox(height: 2),
                    Wrap(
                      spacing: AppSpace.md,
                      runSpacing: AppSpace.xs,
                      children: [
                        _metaText('学分 ${item.credits ?? '暂无'}', tabular: true),
                        _metaText(
                          '学时 ${item.totalHours ?? '暂无'}',
                          tabular: true,
                        ),
                        _metaText(
                          '选课人数 ${item.enrolledCount ?? '暂无'}',
                          tabular: true,
                        ),
                      ],
                    ),
                  ],
                ),
              ),
          ],
        ),
      if (search.hasMore) ...[
        const SizedBox(height: AppSpace.md),
        AppButton(
          label: '加载更多',
          kind: AppButtonKind.secondary,
          busy: search.loadingMore,
          onPressed: search.loading || search.loadingMore
              ? null
              : () => ref.read(taTeachingClassesProvider.notifier).loadMore(),
        ),
      ],
    ],
  );
}
