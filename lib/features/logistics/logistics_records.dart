import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:xmu_hub/app/app_dialogs.dart';
import 'package:xmu_hub/app/app_page_routes.dart';
import 'package:xmu_hub/app/app_settings_glyph.dart';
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
  bool _loadingMore = false;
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
    _loadingMore = more;
    final next = more ? page + 1 : 1;
    final result = await ref
        .read(logisticsProvider.notifier)
        .run((c) => c.messagePage(next));
    final parsed = (result['rows'] as List)
        .map((v) => LogisticsMessage(v as Map<String, dynamic>))
        .toList();
    if (!current) return;
    if (!more) {
      rows
        ..clear()
        ..addAll(parsed);
    } else {
      final seen = rows.map((r) => r.id).where((id) => id.isNotEmpty).toSet();
      for (final item in parsed) {
        if (item.id.isEmpty || seen.add(item.id)) {
          rows.add(item);
        }
      }
    }
    page = next;
    total = (result['total'] as num).toInt();
    _loadingMore = false;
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
    final desktop = !AppDensity.isTouch(context);
    final useTouch = AppMobileUi.useTouchChrome(context);
    final unreadCount = rows.where((r) => r.unread).length;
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
                onRetry: () => load(more: _loadingMore),
              ),
            ),
          if (rows.isEmpty && busy) const AppSkeletonList(),
          if (rows.isEmpty && !busy && error == null)
            const EmptyHint(icon: AppIcons.notification, title: '暂无后勤消息'),
          if (rows.isNotEmpty) ...[
            if (total > 0 || unreadCount > 0)
              Padding(
                padding: const EdgeInsets.only(bottom: AppSpace.sm),
                child: Row(
                  children: [
                    Text(
                      '全部通知',
                      style: AppTypography.sectionTitle.copyWith(color: p.ink),
                    ),
                    const SizedBox(width: AppSpace.xs),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 2,
                      ),
                      decoration: BoxDecoration(
                        color: p.pillMuted,
                        borderRadius: BorderRadius.circular(AppRadii.pill),
                        border: Border.all(color: p.badgeRim),
                      ),
                      child: Text(
                        rows.length < total
                            ? '${rows.length}/$total'
                            : '$total',
                        style: AppTypography.tabular(
                          AppTypography.caption.copyWith(
                            color: p.muted,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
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
            for (var i = 0; i < rows.length; i++) ...[
              if (i > 0) const SizedBox(height: AppSpace.sm),
              _MessageRecordCard(
                message: rows[i],
                onTap: () async {
                  await AppPageRoutes.push<void>(
                    context,
                    LogisticsMessagePage(message: rows[i]),
                  );
                  if (current) await load();
                },
              ),
            ],
          ],
          if (rows.length < total)
            Padding(
              padding: const EdgeInsets.only(top: AppSpace.md),
              child: Align(
                alignment: Alignment.center,
                child: AppButton(
                  label: '加载更多消息',
                  kind: AppButtonKind.secondary,
                  compact: desktop,
                  busy: busy,
                  onPressed: () => load(more: true),
                ),
              ),
            ),
        ],
      ),
    );
    return SubpageScaffold(
      title: '后勤消息',
      actions: [if (!useTouch) AppRefreshButton(busy: busy, onRefresh: load)],
      body: useTouch
          ? AppPullToRefresh(
              color: p.primary,
              onRefresh: load,
              child: viewport,
            )
          : viewport,
    );
  }
}

class _MessageRecordCard extends StatelessWidget {
  const _MessageRecordCard({required this.message, required this.onTap});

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
              Container(
                width: 32,
                height: 32,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: message.unread ? p.accentSoft : p.insetSurface,
                  borderRadius: BorderRadius.circular(AppRadii.control),
                  border: Border.all(
                    color: message.unread ? p.accentRim : p.border,
                  ),
                ),
                child: AppSettingsGlyph(
                  AppSettingsGlyphKind.bell,
                  size: 16,
                  color: message.unread ? p.primary : p.muted,
                ),
              ),
              const SizedBox(width: AppSpace.sm),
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
            const SizedBox(height: AppSpace.sm),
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
    final isUnread = m.unread && !read;
    return SubpageScaffold(
      title: '消息详情',
      body: AppPageViewport(
        maxWidth: AppLayout.readingMaxWidth,
        builder: (context, insets) => ListView(
          padding: insets + EdgeInsets.all(AppSpace.pageXOf(context)),
          children: [
            Panel(
              lifted: true,
              outlined: true,
              padding: const EdgeInsets.all(AppSpace.lg),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Container(
                        width: 36,
                        height: 36,
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          color: isUnread ? p.accentSoft : p.insetSurface,
                          borderRadius: BorderRadius.circular(AppRadii.control),
                          border: Border.all(
                            color: isUnread ? p.accentRim : p.border,
                          ),
                        ),
                        child: AppSettingsGlyph(
                          AppSettingsGlyphKind.bell,
                          size: 17,
                          color: isUnread ? p.primary : p.muted,
                        ),
                      ),
                      const SizedBox(width: AppSpace.sm),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              m.title,
                              style: AppTypography.sheetTitle.copyWith(
                                color: p.ink,
                              ),
                            ),
                            if (m.time.isNotEmpty) ...[
                              const SizedBox(height: AppSpace.xxs),
                              Text(
                                m.time,
                                style: AppTypography.tabular(
                                  AppTypography.caption.copyWith(
                                    color: p.muted,
                                  ),
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                      const SizedBox(width: AppSpace.sm),
                      if (read)
                        const AppStatusBadge(
                          '已读',
                          tone: AppStatusTone.success,
                          pill: true,
                        )
                      else if (m.unread)
                        const AppStatusBadge(
                          '未读',
                          tone: AppStatusTone.accent,
                          pill: true,
                        ),
                    ],
                  ),
                  const SizedBox(height: AppSpace.md),
                  Divider(height: 1, color: p.divider),
                  const SizedBox(height: AppSpace.md),
                  SelectableText(
                    logisticsPlainText(m.content),
                    style: AppTypography.body.copyWith(
                      color: p.inkBody,
                      height: 1.65,
                    ),
                  ),
                ],
              ),
            ),
            if (isUnread && m.id.isNotEmpty) ...[
              const SizedBox(height: AppSpace.lg),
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
            ],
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
  bool _loadingMore = false;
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
    _loadingMore = more;
    final next = more ? page + 1 : 1;
    final result = await ref
        .read(logisticsProvider.notifier)
        .run((c) => c.feedbackPosts(next));
    final parsed = (result['rows'] as List)
        .map((v) => LogisticsFeedback(v as Map<String, dynamic>))
        .toList();
    if (!current) return;
    if (!more) {
      rows
        ..clear()
        ..addAll(parsed);
    } else {
      final seen = rows.map((r) => r.id).where((id) => id.isNotEmpty).toSet();
      for (final item in parsed) {
        if (item.id.isEmpty || seen.add(item.id)) {
          rows.add(item);
        }
      }
    }
    page = next;
    total = (result['total'] as num).toInt();
    _loadingMore = false;
    ref.read(featureSessionCacheProvider).put(_cacheKey, (
      rows: List<LogisticsFeedback>.of(rows),
      page: page,
      total: total,
    ));
  });

  @override
  Widget build(BuildContext context) {
    watchIdentity();
    final p = AppPalette.of(context);
    final desktop = !AppDensity.isTouch(context);
    final useTouch = AppMobileUi.useTouchChrome(context);
    final viewport = AppPageViewport(
      maxWidth: AppLayout.readingMaxWidth,
      builder: (context, insets) => ListView(
        padding: insets + EdgeInsets.all(AppSpace.pageXOf(context)),
        children: [
          Row(
            children: [
              AppButton(
                label: '新建反馈',
                icon: AppIcons.add,
                compact: desktop,
                onPressed: () async {
                  await AppPageRoutes.push<bool>(
                    context,
                    const LogisticsFeedbackForm(),
                  );
                  if (current) await load();
                },
              ),
              const Spacer(),
              if (total > 0)
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 3,
                  ),
                  decoration: BoxDecoration(
                    color: p.pillMuted,
                    borderRadius: BorderRadius.circular(AppRadii.pill),
                    border: Border.all(color: p.badgeRim),
                  ),
                  child: Text(
                    rows.length < total
                        ? '已加载 ${rows.length}/$total'
                        : '共 $total 条',
                    style: AppTypography.tabular(
                      AppTypography.caption.copyWith(
                        color: p.muted,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: AppSpace.lg),
          if (error != null)
            Padding(
              padding: const EdgeInsets.only(bottom: AppSpace.md),
              child: AppErrorState(
                message: error!,
                busy: busy,
                onRetry: () => load(more: _loadingMore),
              ),
            ),
          if (rows.isEmpty && busy) const AppSkeletonList(),
          if (rows.isEmpty && !busy && error == null)
            const EmptyHint(icon: AppIcons.document, title: '暂无反馈记录'),
          if (rows.isNotEmpty)
            for (var i = 0; i < rows.length; i++) ...[
              if (i > 0) const SizedBox(height: AppSpace.sm),
              _FeedbackRecordCard(
                feedback: rows[i],
                onTap: () async {
                  await AppPageRoutes.push<void>(
                    context,
                    LogisticsFeedbackDetailPage(feedback: rows[i]),
                  );
                  if (current) await load();
                },
              ),
            ],
          if (rows.length < total)
            Padding(
              padding: const EdgeInsets.only(top: AppSpace.md),
              child: Align(
                alignment: Alignment.center,
                child: AppButton(
                  label: '加载更多反馈',
                  kind: AppButtonKind.secondary,
                  compact: desktop,
                  busy: busy,
                  onPressed: () => load(more: true),
                ),
              ),
            ),
        ],
      ),
    );
    return SubpageScaffold(
      title: '我的反馈',
      actions: [if (!useTouch) AppRefreshButton(busy: busy, onRefresh: load)],
      body: useTouch
          ? AppPullToRefresh(
              color: p.primary,
              onRefresh: load,
              child: viewport,
            )
          : viewport,
    );
  }
}

class _FeedbackRecordCard extends StatelessWidget {
  const _FeedbackRecordCard({required this.feedback, required this.onTap});

  final LogisticsFeedback feedback;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final p = AppPalette.of(context);
    return AppHoverSurface(
      onTap: onTap,
      backgroundColor: p.surface,
      borderColor: p.surfaceBorder,
      borderRadius: BorderRadius.circular(AppRadii.card),
      padding: const EdgeInsets.all(AppSpace.md),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Expanded(
                child: AppTruncatedText(
                  feedback.title,
                  style: AppTypography.listTitle.copyWith(color: p.ink),
                ),
              ),
              const SizedBox(width: AppSpace.xs),
              if (feedback.deleted)
                const AppStatusBadge(
                  '已删除',
                  tone: AppStatusTone.neutral,
                  pill: true,
                )
              else if (feedback.replies > 0)
                AppStatusBadge(
                  '${feedback.replies}条回复',
                  tone: AppStatusTone.success,
                  pill: true,
                ),
              const SizedBox(width: AppSpace.xxs),
              Icon(AppIcons.right, size: 14, color: p.subtle),
            ],
          ),
          if (feedback.content.isNotEmpty) ...[
            const SizedBox(height: AppSpace.xs),
            Text(
              feedback.content,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: AppTypography.control.copyWith(
                color: p.muted,
                fontWeight: FontWeight.w400,
                height: 1.45,
              ),
            ),
          ],
          const SizedBox(height: AppSpace.sm),
          Container(
            padding: const EdgeInsets.only(top: AppSpace.xs),
            decoration: BoxDecoration(
              border: Border(top: BorderSide(color: p.divider)),
            ),
            child: Wrap(
              spacing: AppSpace.sm,
              runSpacing: AppSpace.xxs,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                if (feedback.type.isNotEmpty)
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 7,
                      vertical: 2,
                    ),
                    decoration: BoxDecoration(
                      color: p.insetSurface,
                      borderRadius: BorderRadius.circular(AppRadii.xs),
                      border: Border.all(color: p.border),
                    ),
                    child: Text(
                      feedback.type,
                      style: AppTypography.caption.copyWith(
                        color: p.muted,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ),
                if (feedback.scope.isNotEmpty)
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      AppSettingsGlyph(
                        AppSettingsGlyphKind.building,
                        size: 13,
                        color: p.subtle,
                      ),
                      const SizedBox(width: 4),
                      Text(
                        feedback.scope,
                        style: AppTypography.caption.copyWith(color: p.muted),
                      ),
                    ],
                  ),
                if (feedback.time.isNotEmpty)
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      AppSettingsGlyph(
                        AppSettingsGlyphKind.clock,
                        size: 12,
                        color: p.subtle,
                      ),
                      const SizedBox(width: 4),
                      Text(
                        feedback.time,
                        style: AppTypography.tabular(
                          AppTypography.caption.copyWith(color: p.subtle),
                        ),
                      ),
                    ],
                  ),
              ],
            ),
          ),
        ],
      ),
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
              lifted: true,
              outlined: true,
              padding: const EdgeInsets.all(AppSpace.lg),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        child: Text(
                          f.title,
                          style: AppTypography.sheetTitle.copyWith(
                            color: p.ink,
                          ),
                        ),
                      ),
                      if (f.deleted) ...[
                        const SizedBox(width: AppSpace.sm),
                        const AppStatusBadge(
                          '已删除',
                          tone: AppStatusTone.neutral,
                          pill: true,
                        ),
                      ],
                    ],
                  ),
                  if (!f.deleted &&
                      (f.type.isNotEmpty ||
                          f.scope.isNotEmpty ||
                          f.time.isNotEmpty)) ...[
                    const SizedBox(height: AppSpace.sm),
                    Wrap(
                      spacing: AppSpace.sm,
                      runSpacing: AppSpace.xxs,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        if (f.type.isNotEmpty)
                          AppStatusBadge(
                            f.type,
                            tone: AppStatusTone.accent,
                            pill: true,
                          ),
                        if (f.scope.isNotEmpty)
                          Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              AppSettingsGlyph(
                                AppSettingsGlyphKind.building,
                                size: 13,
                                color: p.subtle,
                              ),
                              const SizedBox(width: 4),
                              Text(
                                f.scope,
                                style: AppTypography.caption.copyWith(
                                  color: p.muted,
                                ),
                              ),
                            ],
                          ),
                        if (f.time.isNotEmpty)
                          Text(
                            f.time,
                            style: AppTypography.tabular(
                              AppTypography.caption.copyWith(color: p.subtle),
                            ),
                          ),
                      ],
                    ),
                  ],
                  const SizedBox(height: AppSpace.md),
                  Divider(height: 1, color: p.divider),
                  const SizedBox(height: AppSpace.md),
                  SelectableText(
                    f.content,
                    style: AppTypography.body.copyWith(
                      color: p.inkBody,
                      height: 1.65,
                    ),
                  ),
                  if (f.images.isNotEmpty) ...[
                    const SizedBox(height: AppSpace.md),
                    LogisticsImages(paths: f.images),
                  ],
                ],
              ),
            ),
            if (replies.isNotEmpty) ...[
              const SizedBox(height: AppSpace.lg),
              const AppSectionHeading(child: Text('部门回复')),
              for (var i = 0; i < replies.length; i++) ...[
                if (i > 0) const SizedBox(height: AppSpace.sm),
                Panel(
                  lifted: true,
                  outlined: true,
                  padding: const EdgeInsets.all(AppSpace.md),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Container(
                            width: 28,
                            height: 28,
                            alignment: Alignment.center,
                            decoration: BoxDecoration(
                              color: p.successSurface,
                              borderRadius: BorderRadius.circular(AppRadii.sm),
                              border: Border.all(color: p.successRim),
                            ),
                            child: AppSettingsGlyph(
                              AppSettingsGlyphKind.shieldCheck,
                              size: 15,
                              color: p.success,
                            ),
                          ),
                          const SizedBox(width: AppSpace.xs),
                          Expanded(
                            child: Text(
                              logisticsPlainText(
                                replies[i]['replyUserName'] ?? '服务部门',
                              ),
                              style: AppTypography.listTitle.copyWith(
                                color: p.ink,
                              ),
                            ),
                          ),
                          if ('${replies[i]['createTime'] ?? ''}'
                              .trim()
                              .isNotEmpty)
                            Text(
                              '${replies[i]['createTime'] ?? ''}'.trim(),
                              style: AppTypography.tabular(
                                AppTypography.caption.copyWith(color: p.subtle),
                              ),
                            ),
                        ],
                      ),
                      const SizedBox(height: AppSpace.sm),
                      SelectableText(
                        logisticsPlainText(replies[i]['content']),
                        style: AppTypography.body.copyWith(
                          color: p.inkBody,
                          height: 1.6,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ],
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
