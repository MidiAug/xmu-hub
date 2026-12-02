import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:xmu_rollcall/app/chrome.dart';
import 'package:xmu_rollcall/core/theme/app_tokens.dart';
import 'package:xmu_rollcall/features/browser/browser_session.dart';
import 'package:xmu_rollcall/features/browser/campus_website.dart';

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
    return AppPageViewport(
      maxWidth: AppLayout.workspaceMaxWidth,
      builder: (context, insets) => ListView(
        padding: insets + EdgeInsets.all(AppSpace.pageXOf(context)),
        children: [
          if (snapshot == null)
            if (state.hasError)
              _failure(state.error)
            else
              const Padding(
                padding: EdgeInsets.symmetric(vertical: AppSpace.xxl),
                child: Center(child: CircularProgressIndicator()),
              )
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
            AppSegmentedControl<_ManagementTab>(
              value: _tab,
              expanded: true,
              trackOnTouch: true,
              segments: const [
                AppSegment(value: _ManagementTab.applications, label: '我的申请'),
                AppSegment(value: _ManagementTab.assessments, label: '考核与学分'),
                AppSegment(value: _ManagementTab.classes, label: '可申请教学班'),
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
      ),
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
    final batch = snapshot.activeBatch;
    final at = snapshot.fetchedAt.toLocal();
    return Panel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            batch == null ? '当前无开放批次' : _text(batch.termLabel, batch.termCode),
            style: Theme.of(context).textTheme.titleSmall,
          ),
          if (batch != null) ...[
            const SizedBox(height: AppSpace.sm),
            Text('申请开始 ${_text(batch.applyStart)}'),
            Text('申请截止 ${_text(batch.applyEnd)}'),
            Text('考核开始 ${_text(batch.assessStart)}'),
            Text('考核截止 ${_text(batch.assessEnd)}'),
          ],
          const SizedBox(height: AppSpace.sm),
          Text(
            '最后同步 ${at.year}-${at.month.toString().padLeft(2, '0')}-${at.day.toString().padLeft(2, '0')} ${at.hour.toString().padLeft(2, '0')}:${at.minute.toString().padLeft(2, '0')}',
            style: AppTypography.caption.copyWith(
              color: AppPalette.of(context).muted,
            ),
          ),
          const SizedBox(height: AppSpace.sm),
          AppButton(
            label: '前往官方系统办理',
            kind: AppButtonKind.secondary,
            icon: AppIcons.externalLink,
            onPressed: _openOfficial,
          ),
        ],
      ),
    );
  }

  String _text(String value, [String fallback = '暂无']) =>
      value.isEmpty ? (fallback.isEmpty ? '暂无' : fallback) : value;

  Widget _empty(String title) => Panel(
    child: Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: AppSpace.lg),
        child: Text(title),
      ),
    ),
  );

  Widget _records(List<Widget> records) => Panel(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (var i = 0; i < records.length; i++) ...[
          if (i > 0)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: AppSpace.sm),
              child: Divider(height: 1),
            ),
          records[i],
        ],
      ],
    ),
  );

  Widget _record(String course, List<Widget> details) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      AppTruncatedText(
        _text(course),
        style: Theme.of(context).textTheme.titleSmall,
      ),
      const SizedBox(height: AppSpace.sm),
      ...details,
    ],
  );

  Widget _applications(TaManagementSnapshot snapshot) =>
      snapshot.applications.isEmpty
      ? _empty('暂无助教申请记录')
      : _records([
          for (final item in snapshot.applications)
            _record(item.courseName, [
              Wrap(
                spacing: AppSpace.md,
                runSpacing: AppSpace.xs,
                children: [
                  Text('班级 ${_text(item.className, item.classCode)}'),
                  Text(_text(item.termLabel, item.termCode)),
                  AppStatusBadge(_text(item.statusLabel, item.statusCode)),
                ],
              ),
              Text('申请时间 ${_text(item.appliedAt)}'),
            ]),
        ]);

  Widget _assessments(TaManagementSnapshot snapshot) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      if (snapshot.assessments.isEmpty)
        _empty('暂无考核记录')
      else
        _records([
          for (final item in snapshot.assessments)
            _record(item.courseName, [
              Text('任课教师 ${_text(item.teacher)}'),
              Wrap(
                spacing: AppSpace.md,
                runSpacing: AppSpace.xs,
                children: [
                  AppStatusBadge(_text(item.statusLabel, item.statusCode)),
                  Text('考核结果 ${_text(item.resultLabel, item.resultCode)}'),
                  Text('实际学时 ${item.actualHours ?? '暂无'}'),
                  Text('认定学分 ${item.recognizedCredits ?? '暂无'}'),
                ],
              ),
              Text('评语 ${_text(item.teacherComment)}'),
            ]),
        ]),
      const SizedBox(height: AppSpace.md),
      Text('学分认定', style: Theme.of(context).textTheme.titleSmall),
      const SizedBox(height: AppSpace.sm),
      if (snapshot.creditRecognitions.isEmpty)
        _empty('暂无学分认定记录')
      else
        _records([
          for (final item in snapshot.creditRecognitions)
            _record(item.courseName, [
              Text(_text(item.termLabel)),
              Text('认定学分 ${item.recognizedCredits ?? '暂无'}'),
              AppStatusBadge(_text(item.statusLabel)),
            ]),
        ]),
    ],
  );

  Widget _classes(
    TaManagementSnapshot snapshot,
    TaTeachingClassSearchState search,
  ) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Text('课程名', style: Theme.of(context).textTheme.labelLarge),
      const SizedBox(height: AppSpace.xs),
      Row(
        children: [
          Expanded(
            child: AppSearchField(hintText: '输入课程名', controller: _keyword),
          ),
          const SizedBox(width: AppSpace.sm),
          AppButton(label: '搜索', onPressed: () => _search(snapshot)),
        ],
      ),
      const SizedBox(height: AppSpace.sm),
      Text(
        '已加载 ${search.items.length} 条${search.totalSize >= 0 ? '，共 ${search.totalSize} 条' : ''}',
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
        const Center(child: CircularProgressIndicator())
      else if (search.items.isEmpty && search.error == null)
        _empty('暂无可申请教学班')
      else if (search.items.isNotEmpty)
        _records([
          for (final item in search.items)
            _record(item.courseName, [
              Text('开课单位 ${_text(item.department)}'),
              Text('教师 ${_text(item.teacher)}'),
              Wrap(
                spacing: AppSpace.md,
                runSpacing: AppSpace.xs,
                children: [
                  Text('学分 ${item.credits ?? '暂无'}'),
                  Text('学时 ${item.totalHours ?? '暂无'}'),
                  Text('选课人数 ${item.enrolledCount ?? '暂无'}'),
                  AppStatusBadge(item.applied ? '已申请' : '未申请'),
                ],
              ),
            ]),
        ]),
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
