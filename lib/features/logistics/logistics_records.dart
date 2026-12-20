import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:xmu_hub/app/app_dialogs.dart';
import 'package:xmu_hub/app/app_page_routes.dart';
import 'package:xmu_hub/app/chrome.dart';
import 'package:xmu_hub/app/pull_to_refresh.dart';
import 'package:xmu_hub/core/cache/feature_session_cache.dart';
import 'package:xmu_hub/core/theme/app_tokens.dart';
import 'logistics_form_models.dart';
import 'logistics_form_widgets.dart';
import 'logistics_forms.dart';
import 'logistics_provider.dart';

class LogisticsMessagesPage extends ConsumerStatefulWidget {
  const LogisticsMessagesPage({super.key});
  @override
  ConsumerState<LogisticsMessagesPage> createState() =>
      _LogisticsMessagesPageState();
}

class _LogisticsMessagesPageState extends ConsumerState<LogisticsMessagesPage>
    with LogisticsIdentityPage<LogisticsMessagesPage> {
  static const _cacheKey = 'logistics:messages';
  static const _ttl = Duration(minutes: 5);

  final rows = <LogisticsMessage>[];
  int page = 0, total = 0;
  @override
  void initState() {
    super.initState();
    final cache = ref.read(featureSessionCacheProvider);
    final cached =
        cache.get<({List<LogisticsMessage> rows, int page, int total})>(
          _cacheKey,
        );
    if (cached != null) {
      rows.addAll(cached.data.rows);
      page = cached.data.page;
      total = cached.data.total;
      if (!cache.isFresh(_cacheKey, _ttl)) {
        unawaited(_revalidate());
      }
    } else {
      unawaited(load());
    }
  }

  Future<void> _revalidate() async {
    try {
      final result = await ref
          .read(logisticsProvider.notifier)
          .run((c) => c.messagePage(1));
      final parsed = (result['rows'] as List)
          .map((v) => LogisticsMessage(v as Map<String, dynamic>))
          .toList();
      if (!current) return;
      final nextTotal = (result['total'] as num).toInt();
      ref.read(featureSessionCacheProvider).put(_cacheKey, (
        rows: List<LogisticsMessage>.of(parsed),
        page: 1,
        total: nextTotal,
      ));
      setState(() {
        rows
          ..clear()
          ..addAll(parsed);
        page = 1;
        total = nextTotal;
      });
    } catch (_) {
      // Keep cached messages on background refresh failure.
    }
  }

  Future<void> load({bool more = false}) => perform(() async {
    final next = more ? page + 1 : 1;
    final result = await ref
        .read(logisticsProvider.notifier)
        .run((c) => c.messagePage(next));
    final parsed = (result['rows'] as List)
        .map((v) => LogisticsMessage(v as Map<String, dynamic>))
        .toList();
    if (!current) return;
    if (!more) rows.clear();
    rows.addAll(parsed);
    page = next;
    total = (result['total'] as num).toInt();
    ref.read(featureSessionCacheProvider).put(_cacheKey, (
      rows: List<LogisticsMessage>.of(rows),
      page: page,
      total: total,
    ));
  });
  @override
  Widget build(BuildContext context) {
    watchIdentity();
    final p = AppPalette.of(context);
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
          if (rows.isEmpty && busy) const AppSkeletonList(),
          if (rows.isEmpty && !busy && error == null)
            const EmptyHint(icon: AppIcons.notification, title: '暂无后勤消息'),
          if (rows.isNotEmpty)
            SettingsSection(
              padTop: false,
              hasLeading: false,
              children: [
                for (final row in rows)
                  SettingsRow(
                    title: row.title,
                    subtitle: row.time,
                    trailing: row.unread
                        ? const AppStatusBadge(
                            '未读',
                            tone: AppStatusTone.accent,
                          )
                        : Icon(AppIcons.right, size: 14, color: p.subtle),
                    onTap: () async {
                      await AppPageRoutes.push<void>(
                        context,
                        LogisticsMessagePage(message: row),
                      );
                      if (current) await load();
                    },
                  ),
              ],
            ),
          if (rows.length < total)
            AppButton(
              label: '加载更多消息',
              kind: AppButtonKind.quiet,
              busy: busy,
              onPressed: () => load(more: true),
            ),
        ],
      ),
    );
    return SubpageScaffold(
      title: '后勤消息',
      actions: [if (!useTouch) AppRefreshButton(busy: busy, onRefresh: load)],
      body: useTouch
          ? AppPullToRefresh(
              color: AppPalette.of(context).primary,
              onRefresh: load,
              child: viewport,
            )
          : viewport,
    );
  }
}

class LogisticsMessagePage extends ConsumerStatefulWidget {
  const LogisticsMessagePage({super.key, required this.message});
  final LogisticsMessage message;
  @override
  ConsumerState<LogisticsMessagePage> createState() =>
      _LogisticsMessagePageState();
}

class _LogisticsMessagePageState extends ConsumerState<LogisticsMessagePage>
    with LogisticsIdentityPage<LogisticsMessagePage> {
  bool read = false;
  @override
  Widget build(BuildContext context) {
    watchIdentity();
    final p = AppPalette.of(context);
    final m = widget.message;
    return SubpageScaffold(
      title: '消息详情',
      body: AppPageViewport(
        maxWidth: AppLayout.readingMaxWidth,
        builder: (context, insets) => ListView(
          padding: insets + EdgeInsets.all(AppSpace.pageXOf(context)),
          children: [
            Panel(
              outlined: true,
              padding: const EdgeInsets.all(AppSpace.lg),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    m.title,
                    style: Theme.of(context).textTheme.titleMedium?.copyWith(
                      color: p.ink,
                      height: 1.35,
                    ),
                  ),
                  const SizedBox(height: AppSpace.sm),
                  Text(
                    m.time,
                    style: AppTypography.tabular(
                      AppTypography.caption.copyWith(color: p.muted),
                    ),
                  ),
                  const SizedBox(height: AppSpace.md),
                  Divider(height: 1, color: p.divider),
                  const SizedBox(height: AppSpace.md),
                  SelectableText(
                    logisticsPlainText(m.content),
                    style: AppTypography.body.copyWith(
                      color: p.inkBody,
                      height: 1.6,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: AppSpace.lg),
            if (m.unread && !read && m.id.isNotEmpty)
              Align(
                alignment: Alignment.centerLeft,
                child: AppButton(
                  label: '标为已读',
                  busy: busy,
                  onPressed: () => perform(() async {
                    await ref
                        .read(logisticsProvider.notifier)
                        .run((c) => c.markMessageRead(m.id));
                    if (current) {
                      setState(() => read = true);
                      await ref
                          .read(logisticsProvider.notifier)
                          .afterMutation();
                    }
                  }),
                ),
              ),
            if (read)
              const Align(
                alignment: Alignment.centerLeft,
                child: AppStatusBadge('已读', tone: AppStatusTone.success),
              ),
            if (error != null)
              Padding(
                padding: const EdgeInsets.only(top: AppSpace.sm),
                child: Text(
                  error!,
                  style: AppTypography.caption.copyWith(color: p.danger),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class LogisticsFeedbackPage extends ConsumerStatefulWidget {
  const LogisticsFeedbackPage({super.key});
  @override
  ConsumerState<LogisticsFeedbackPage> createState() =>
      _LogisticsFeedbackPageState();
}

class _LogisticsFeedbackPageState extends ConsumerState<LogisticsFeedbackPage>
    with LogisticsIdentityPage<LogisticsFeedbackPage> {
  static const _cacheKey = 'logistics:feedback';
  static const _ttl = Duration(minutes: 5);

  final rows = <LogisticsFeedback>[];
  int page = 0, total = 0;
  @override
  void initState() {
    super.initState();
    final cache = ref.read(featureSessionCacheProvider);
    final cached =
        cache.get<({List<LogisticsFeedback> rows, int page, int total})>(
          _cacheKey,
        );
    if (cached != null) {
      rows.addAll(cached.data.rows);
      page = cached.data.page;
      total = cached.data.total;
      if (!cache.isFresh(_cacheKey, _ttl)) {
        unawaited(_revalidate());
      }
    } else {
      unawaited(load());
    }
  }

  Future<void> _revalidate() async {
    try {
      final result = await ref
          .read(logisticsProvider.notifier)
          .run((c) => c.feedbackPosts(1));
      final parsed = (result['rows'] as List)
          .map((v) => LogisticsFeedback(v as Map<String, dynamic>))
          .toList();
      if (!current) return;
      final nextTotal = (result['total'] as num).toInt();
      ref.read(featureSessionCacheProvider).put(_cacheKey, (
        rows: List<LogisticsFeedback>.of(parsed),
        page: 1,
        total: nextTotal,
      ));
      setState(() {
        rows
          ..clear()
          ..addAll(parsed);
        page = 1;
        total = nextTotal;
      });
    } catch (_) {
      // Keep cached feedback records on background refresh failure.
    }
  }

  Future<void> load({bool more = false}) => perform(() async {
    final next = more ? page + 1 : 1;
    final result = await ref
        .read(logisticsProvider.notifier)
        .run((c) => c.feedbackPosts(next));
    final parsed = (result['rows'] as List)
        .map((v) => LogisticsFeedback(v as Map<String, dynamic>))
        .toList();
    if (!current) return;
    if (!more) rows.clear();
    rows.addAll(parsed);
    page = next;
    total = (result['total'] as num).toInt();
    ref.read(featureSessionCacheProvider).put(_cacheKey, (
      rows: List<LogisticsFeedback>.of(rows),
      page: page,
      total: total,
    ));
  });
  @override
  Widget build(BuildContext context) {
    watchIdentity();
    final useTouch = AppMobileUi.useTouchChrome(context);
    final viewport = AppPageViewport(
      maxWidth: AppLayout.readingMaxWidth,
      builder: (context, insets) => ListView(
        padding: insets + EdgeInsets.all(AppSpace.pageXOf(context)),
        children: [
          Align(
            alignment: Alignment.centerLeft,
            child: AppButton(
              label: '新建反馈',
              icon: AppIcons.add,
              onPressed: () async {
                await AppPageRoutes.push<bool>(
                  context,
                  const LogisticsFeedbackForm(),
                );
                if (current) await load();
              },
            ),
          ),
          const SizedBox(height: AppSpace.lg),
          if (error != null)
            Padding(
              padding: const EdgeInsets.only(bottom: AppSpace.md),
              child: AppErrorState(
                message: error!,
                busy: busy,
                onRetry: load,
              ),
            ),
          if (rows.isEmpty && busy) const AppSkeletonList(),
          if (rows.isEmpty && !busy && error == null)
            const EmptyHint(icon: AppIcons.document, title: '暂无反馈记录'),
          if (rows.isNotEmpty)
            SettingsSection(
              padTop: false,
              hasLeading: false,
              children: [
                for (final row in rows)
                  SettingsRow(
                    title: row.title,
                    subtitle: '${row.type}\n${row.scope}',
                    trailing: row.deleted
                        ? const AppStatusBadge('已删除')
                        : row.replies > 0
                        ? AppStatusBadge('${row.replies}条回复')
                        : null,
                    onTap: () async {
                      await AppPageRoutes.push<void>(
                        context,
                        LogisticsFeedbackDetailPage(feedback: row),
                      );
                      if (current) await load();
                    },
                  ),
              ],
            ),
          if (rows.length < total)
            AppButton(
              label: '加载更多反馈',
              kind: AppButtonKind.quiet,
              busy: busy,
              onPressed: () => load(more: true),
            ),
        ],
      ),
    );
    return SubpageScaffold(
      title: '我的反馈',
      actions: [if (!useTouch) AppRefreshButton(busy: busy, onRefresh: load)],
      body: useTouch
          ? AppPullToRefresh(
              color: AppPalette.of(context).primary,
              onRefresh: load,
              child: viewport,
            )
          : viewport,
    );
  }
}

class LogisticsFeedbackDetailPage extends ConsumerStatefulWidget {
  const LogisticsFeedbackDetailPage({super.key, required this.feedback});
  final LogisticsFeedback feedback;
  @override
  ConsumerState<LogisticsFeedbackDetailPage> createState() =>
      _LogisticsFeedbackDetailPageState();
}

class _LogisticsFeedbackDetailPageState
    extends ConsumerState<LogisticsFeedbackDetailPage>
    with LogisticsIdentityPage<LogisticsFeedbackDetailPage> {
  List<Map<String, dynamic>> replies = [];
  LogisticsFeedback? latest;
  bool deleteAllowed = true;
  @override
  void initState() {
    super.initState();
    if (!widget.feedback.deleted) unawaited(load());
  }

  Future<void> load() => perform(() async {
    final data = await ref
        .read(logisticsProvider.notifier)
        .run(
          (c) async => (
            detail: await c.feedbackDetail(widget.feedback.id),
            replies: await c.feedbackReplies(widget.feedback.id),
          ),
        );
    final result = data.replies;
    if (result is! Map || result['rows'] is! List) {
      throw const FormatException('回复数据格式异常');
    }
    if (current) {
      latest = LogisticsFeedback(data.detail);
      final deadline = DateTime.tryParse(
        '${data.detail['allowDeleteTime'] ?? ''}',
      );
      deleteAllowed = deadline == null || deadline.isAfter(DateTime.now());
      replies = (result['rows'] as List)
          .where((e) => e['ifOfficial'] == 1 && '${e['status']}' != '2')
          .map((e) => Map<String, dynamic>.from(e as Map))
          .toList();
    }
  });
  Future<void> remove() async {
    final reason = await showAppPromptDialog(
      context,
      title: '删除这条反馈',
      labelText: '删除原因',
      confirmLabel: '删除反馈',
      validator: (value) => value.trim().isEmpty ? '请填写删除原因' : null,
    );
    if (!current || reason == null) return;
    await perform(() async {
      await ref
          .read(logisticsProvider.notifier)
          .run((c) => c.deleteFeedback(widget.feedback.id, reason));
      if (current) {
        ref.read(featureSessionCacheProvider).invalidate('logistics:feedback');
      }
      if (mounted && current) Navigator.of(context).pop();
    });
  }

  @override
  Widget build(BuildContext context) {
    watchIdentity();
    final p = AppPalette.of(context);
    final f = latest ?? widget.feedback;
    return SubpageScaffold(
      title: '反馈详情',
      isBusy: () => busy,
      body: AppPageViewport(
        maxWidth: AppLayout.readingMaxWidth,
        builder: (context, insets) => ListView(
          padding: insets + EdgeInsets.all(AppSpace.pageXOf(context)),
          children: [
            Panel(
              outlined: true,
              padding: const EdgeInsets.all(AppSpace.lg),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    f.title,
                    style: Theme.of(context).textTheme.titleMedium?.copyWith(
                      color: p.ink,
                      height: 1.35,
                    ),
                  ),
                  const SizedBox(height: AppSpace.sm),
                  if (f.deleted)
                    const AppStatusBadge('已删除', tone: AppStatusTone.neutral)
                  else
                    Text(
                      '${f.type}\n${f.scope}',
                      style: AppTypography.caption.copyWith(
                        color: p.muted,
                        height: 1.45,
                      ),
                    ),
                  const SizedBox(height: AppSpace.md),
                  Divider(height: 1, color: p.divider),
                  const SizedBox(height: AppSpace.md),
                  SelectableText(
                    f.content,
                    style: AppTypography.body.copyWith(
                      color: p.inkBody,
                      height: 1.6,
                    ),
                  ),
                  if (f.images.isNotEmpty) ...[
                    const SizedBox(height: AppSpace.md),
                    LogisticsImages(paths: f.images),
                  ],
                ],
              ),
            ),
            if (replies.isNotEmpty)
              SettingsSection(
                header: '部门回复',
                hasLeading: false,
                children: [
                  for (final r in replies)
                    SettingsRow(
                      title: logisticsPlainText(r['replyUserName'] ?? '服务部门'),
                      subtitleWidget: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          SelectableText(
                            logisticsPlainText(r['content']),
                            style: AppTypography.body.copyWith(
                              color: p.inkBody,
                              height: 1.55,
                            ),
                          ),
                          if ('${r['createTime'] ?? ''}'.trim().isNotEmpty) ...[
                            const SizedBox(height: AppSpace.xs),
                            Text(
                              '${r['createTime'] ?? ''}'.trim(),
                              style: AppTypography.tabular(
                                AppTypography.caption.copyWith(color: p.muted),
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                ],
              ),
            if (busy)
              const Padding(
                padding: EdgeInsets.only(top: AppSpace.md),
                child: AppSkeletonList(count: 2),
              ),
            if (error != null)
              Padding(
                padding: const EdgeInsets.only(top: AppSpace.md),
                child: AppErrorState(
                  message: error!,
                  busy: busy,
                  onRetry: load,
                ),
              ),
            if (!f.deleted)
              Padding(
                padding: const EdgeInsets.only(top: AppSpace.lg),
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: AppButton(
                    label: '删除反馈',
                    kind: AppButtonKind.secondary,
                    busy: busy,
                    onPressed: deleteAllowed ? remove : null,
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
