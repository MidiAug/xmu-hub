import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:xmu_hub/app/app_page_routes.dart';
import 'package:xmu_hub/app/app_settings_glyph.dart';
import 'package:xmu_hub/app/chrome.dart';
import 'package:xmu_hub/app/pull_to_refresh.dart';
import 'package:xmu_hub/core/cache/feature_session_cache.dart';
import 'package:xmu_hub/core/theme/app_tokens.dart';
import 'campus_card_providers.dart';
import 'campus_card_page_session.dart';

class CampusCardRecordsPage extends ConsumerStatefulWidget {
  const CampusCardRecordsPage({super.key, required this.kind});
  final CardRecordKind kind;
  @override
  ConsumerState<CampusCardRecordsPage> createState() =>
      _CampusCardRecordsPageState();
}

class _CampusCardRecordsPageState extends ConsumerState<CampusCardRecordsPage>
    with CampusCardPageSession<CampusCardRecordsPage> {
  static const _recordsTtl = Duration(minutes: 5);
  String get _cacheKey => 'card:records:${widget.kind.name}';

  final rows = <CardRecord>[];
  int? nextPage = 1;
  bool loaded = false;
  bool _loadingMore = false;
  int _generation = 0;
  String get title => switch (widget.kind) {
    CardRecordKind.transactions => '使用记录',
    CardRecordKind.bills => '全部账单',
    CardRecordKind.rice => '免费米饭账单',
  };
  @override
  void initState() {
    super.initState();
    final cache = ref.read(featureSessionCacheProvider);
    final cached = cache.get<({List<CardRecord> rows, int? nextPage})>(
      _cacheKey,
    );
    if (cached != null) {
      rows.addAll(cached.data.rows);
      nextPage = cached.data.nextPage;
      loaded = true;
      if (!cache.isFresh(_cacheKey, _recordsTtl)) {
        unawaited(_revalidate());
      }
    } else {
      unawaited(load());
    }
  }

  Future<void> _revalidate() async {
    final generation = ++_generation;
    try {
      final result = await ref
          .read(campusCardInfoProvider.notifier)
          .run((client) => client.records(widget.kind, 1));
      if (!current || generation != _generation) return;
      ref.read(featureSessionCacheProvider).put(_cacheKey, (
        rows: List<CardRecord>.of(result.rows),
        nextPage: result.nextPage,
      ));
      setState(() {
        rows
          ..clear()
          ..addAll(result.rows);
        nextPage = result.nextPage;
        loaded = true;
      });
    } catch (_) {
      // Keep cached records on background refresh failure.
    }
  }

  String _recordKey(CardRecord row) => row.number.isNotEmpty
      ? '${row.kind}|${row.number}|${row.time}|${row.amount}'
      : '${row.kind}|${row.time}|${row.title}|${row.amount}|${row.balance ?? ''}|${row.note}';

  Future<void> load({bool more = false}) => perform(() async {
    if (more && nextPage == null) return;
    _loadingMore = more;
    // A user load supersedes the cached homepage revalidation, including when
    // the user appends a page before that background response arrives.
    final generation = ++_generation;
    final result = await ref
        .read(campusCardInfoProvider.notifier)
        .run((client) => client.records(widget.kind, more ? nextPage! : 1));
    if (!current || generation != _generation) return;
    if (!more) {
      rows
        ..clear()
        ..addAll(result.rows);
    } else {
      final seen = rows.map(_recordKey).toSet();
      for (final row in result.rows) {
        if (seen.add(_recordKey(row))) {
          rows.add(row);
        }
      }
    }
    nextPage = result.nextPage;
    loaded = true;
    ref.read(featureSessionCacheProvider).put(_cacheKey, (
      rows: List<CardRecord>.of(rows),
      nextPage: nextPage,
    ));
  });
  @override
  Widget build(BuildContext context) {
    watchSession();
    final groups = <String, List<CardRecord>>{};
    for (final row in rows) {
      groups.putIfAbsent(row.day, () => []).add(row);
    }
    final useTouch = AppMobileUi.useTouchChrome(context);
    return SubpageScaffold(
      title: title,
      actions: [if (!useTouch) AppRefreshButton(busy: busy, onRefresh: load)],
      body: AppPageViewport(
        maxWidth: AppLayout.readingMaxWidth,
        builder: (context, insets) {
          final list = ListView(
            padding: insets + EdgeInsets.all(AppSpace.pageXOf(context)),
            children: [
              if (error != null && !_loadingMore)
                Padding(
                  padding: const EdgeInsets.only(bottom: AppSpace.md),
                  child: AppErrorState(
                    message: error!,
                    onRetry: load,
                    busy: busy,
                  ),
                ),
              if (!loaded && busy) const AppSkeletonList(),
              if (loaded && rows.isEmpty && error == null)
              const EmptyHint(icon: AppIcons.history, title: '暂无记录'),
            for (final group in groups.entries)
              SettingsSection(
                header: group.key,
                padTop: group.key != groups.keys.first,
                hasLeading: false,
                children: [
                  for (final row in group.value)
                    SettingsRow(
                      title: row.title.isEmpty ? row.kind : row.title,
                      truncateTitle: true,
                      subtitle: row.clock,
                      trailing: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            '¥${row.amount.toStringAsFixed(2)}',
                            style: AppTypography.tabular(
                              AppTypography.body.copyWith(
                                fontWeight: FontWeight.w600,
                                color: row.amount > 0 &&
                                        (row.kind.contains('充值') ||
                                            row.kind.contains('补助') ||
                                            row.kind.contains('退'))
                                    ? AppPalette.of(context).success
                                    : AppPalette.of(context).ink,
                              ),
                            ),
                          ),
                          const SizedBox(width: AppSpace.xs),
                          Icon(
                            AppIcons.right,
                            size: 14,
                            color: AppPalette.of(context).subtle,
                          ),
                        ],
                      ),
                      onTap: () => AppPageRoutes.push<void>(
                        context,
                        CampusCardRecordPage(record: row),
                      ),
                    ),
                ],
              ),
            if (error != null && _loadingMore)
              AppErrorState(
                message: error!,
                onRetry: () => load(more: true),
                busy: busy,
              )
            else if (loaded && nextPage != null)
              Padding(
                padding: const EdgeInsets.only(top: AppSpace.md),
                child: AppButton(
                  label: '加载更多',
                  kind: AppButtonKind.quiet,
                  busy: busy,
                  onPressed: () => load(more: true),
                ),
              ),
          ],
          );
          if (!useTouch) return list;
          return AppPullToRefresh(
            color: AppPalette.of(context).primary,
            onRefresh: load,
            child: list,
          );
        },
      ),
    );
  }
}

class CampusCardRecordPage extends ConsumerStatefulWidget {
  const CampusCardRecordPage({super.key, required this.record});
  final CardRecord record;
  @override
  ConsumerState<CampusCardRecordPage> createState() =>
      _CampusCardRecordPageState();
}

class _CampusCardRecordPageState extends ConsumerState<CampusCardRecordPage>
    with CampusCardPageSession<CampusCardRecordPage> {
  @override
  Widget build(BuildContext context) {
    watchSession();
    final row = widget.record;
    final p = AppPalette.of(context);
    final isTopUp =
        row.kind.contains('充值') ||
        row.kind.contains('补助') ||
        row.kind.contains('退');
    final displayTitle = row.title.isEmpty ? row.kind : row.title;

    Widget detailItem(String label, String value, {bool strong = false}) =>
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 12),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                label,
                style: AppTypography.caption.copyWith(
                  color: p.muted,
                  fontWeight: FontWeight.w500,
                ),
              ),
              const SizedBox(width: AppSpace.md),
              Expanded(
                child: Text(
                  value,
                  textAlign: TextAlign.end,
                  style: AppTypography.body.copyWith(
                    color: p.ink,
                    fontWeight: strong ? FontWeight.w600 : FontWeight.w500,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ),
            ],
          ),
        );

    final detailRows = <Widget>[
      if (row.kind.isNotEmpty) detailItem('交易类型', row.kind),
      if (row.balance != null)
        detailItem(
          '交易后余额',
          '¥${row.balance!.toStringAsFixed(2)}',
          strong: true,
        ),
      if (row.note.isNotEmpty && row.note != row.title && row.note != row.kind)
        detailItem('备注', row.note),
    ];

    return SubpageScaffold(
      title: '交易详情',
      body: AppPageViewport(
        maxWidth: AppLayout.readingMaxWidth,
        builder: (context, insets) => ListView(
          padding: insets + EdgeInsets.all(AppSpace.pageXOf(context)),
          children: [
            Container(
              padding: const EdgeInsets.symmetric(
                horizontal: AppSpace.lg,
                vertical: AppSpace.xl,
              ),
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: [p.heroColors.first, p.heroColors.last],
                ),
                borderRadius: BorderRadius.circular(AppMobileUi.panelRadius),
                border: Border.all(color: p.heroRim),
              ),
              child: Column(
                children: [
                  Container(
                    width: 44,
                    height: 44,
                    decoration: BoxDecoration(
                      color: isTopUp ? p.successSurface : p.accentSoft,
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(
                        color: isTopUp ? p.successRim : p.accentRim,
                      ),
                    ),
                    child: Center(
                      child: AppSettingsGlyph(
                        isTopUp
                            ? AppSettingsGlyphKind.wallet
                            : AppSettingsGlyphKind.fileText,
                        size: 20,
                        color: isTopUp ? p.success : p.primary,
                      ),
                    ),
                  ),
                  const SizedBox(height: AppSpace.md),
                  Text(
                    displayTitle,
                    textAlign: TextAlign.center,
                    style: AppTypography.cardTitle.copyWith(color: p.ink),
                  ),
                  const SizedBox(height: AppSpace.sm),
                  Text(
                    '¥${row.amount.toStringAsFixed(2)}',
                    style: TextStyle(
                      fontSize: 34,
                      height: 1.1,
                      fontWeight: FontWeight.w700,
                      letterSpacing: -0.8,
                      color: isTopUp ? p.success : p.ink,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                  if (row.time.isNotEmpty) ...[
                    const SizedBox(height: AppSpace.sm),
                    Text(
                      row.time,
                      style: AppTypography.caption.copyWith(
                        color: p.muted,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                  ],
                ],
              ),
            ),
            if (detailRows.isNotEmpty) ...[
              const SizedBox(height: AppSpace.md),
              Panel(
                outlined: true,
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 4,
                ),
                child: Column(
                  children: [
                    for (var i = 0; i < detailRows.length; i++) ...[
                      if (i > 0)
                        Divider(height: 1, thickness: 1, color: p.divider),
                      detailRows[i],
                    ],
                  ],
                ),
              ),
            ],
            if (row.number.isNotEmpty) ...[
              const SizedBox(height: AppSpace.md),
              Panel(
                outlined: true,
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
                child: AppDisclosure(
                  title: '交易编号',
                  children: [
                    Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: SelectableText(
                        row.number,
                        style: AppTypography.caption.copyWith(
                          color: p.muted,
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class CampusCardBillsPage extends ConsumerStatefulWidget {
  const CampusCardBillsPage({super.key});
  @override
  ConsumerState<CampusCardBillsPage> createState() =>
      _CampusCardBillsPageState();
}

class _CampusCardBillsPageState extends ConsumerState<CampusCardBillsPage>
    with CampusCardPageSession<CampusCardBillsPage> {
  late final months = List.generate(24, (i) {
    final d = DateTime(DateTime.now().year, DateTime.now().month - i);
    return '${d.year}-${d.month.toString().padLeft(2, '0')}';
  });
  late String month = months.first;
  List<CardBillCategory>? categories;
  String _billsKey(String m) => 'card:bills:$m';
  Duration _billsTtl(String m) => m == months.first
      ? const Duration(minutes: 5)
      : const Duration(hours: 24);

  @override
  void initState() {
    super.initState();
    final cache = ref.read(featureSessionCacheProvider);
    final key = _billsKey(month);
    final cached = cache.get<List<CardBillCategory>>(key);
    if (cached != null) {
      categories = cached.data;
      if (!cache.isFresh(key, _billsTtl(month))) {
        unawaited(_revalidate(month));
      }
    } else {
      unawaited(load());
    }
  }

  Future<void> _revalidate(String selected) async {
    try {
      final result = await ref
          .read(campusCardInfoProvider.notifier)
          .run((c) => c.billCategories(selected));
      if (!current) return;
      ref.read(featureSessionCacheProvider).put(_billsKey(selected), result);
      if (month == selected) setState(() => categories = result);
    } catch (_) {
      // Keep cached monthly bills on background refresh failure.
    }
  }

  Future<void> load() => perform(() async {
    final selected = month;
    final result = await ref
        .read(campusCardInfoProvider.notifier)
        .run((c) => c.billCategories(selected));
    if (!current) return;
    ref.read(featureSessionCacheProvider).put(_billsKey(selected), result);
    if (month == selected) categories = result;
  });
  @override
  Widget build(BuildContext context) {
    watchSession();
    final useTouch = AppMobileUi.useTouchChrome(context);
    return SubpageScaffold(
      title: '我的账单',
      actions: [if (!useTouch) AppRefreshButton(busy: busy, onRefresh: load)],
      body: AppPageViewport(
        maxWidth: AppLayout.readingMaxWidth,
        builder: (context, insets) {
          final list = ListView(
            padding: insets + EdgeInsets.all(AppSpace.pageXOf(context)),
            children: [
            Align(
              alignment: Alignment.centerLeft,
              child: AppShellSelect<String>(
                value: month,
                items: months,
                labelOf: (v) => v,
                onChanged: busy
                    ? null
                    : (v) {
                        final cache = ref.read(featureSessionCacheProvider);
                        final key = _billsKey(v);
                        final cached = cache.get<List<CardBillCategory>>(key);
                        if (cached != null) {
                          setState(() {
                            month = v;
                            categories = cached.data;
                            error = null;
                          });
                          if (!cache.isFresh(key, _billsTtl(v))) {
                            unawaited(_revalidate(v));
                          }
                        } else {
                          setState(() {
                            month = v;
                            categories = null;
                          });
                          unawaited(load());
                        }
                      },
              ),
            ),
            const SizedBox(height: AppSpace.lg),
            if (busy && categories == null) const AppSkeletonList(),
            if (error != null)
              AppErrorState(message: error!, onRetry: load, busy: busy),
            if (error == null && categories != null && categories!.isEmpty)
              const EmptyHint(icon: AppIcons.document, title: '本月暂无账单'),
            if (categories?.isNotEmpty == true) ...[
              Panel(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '本月合计',
                      style: TextStyle(color: AppPalette.of(context).muted),
                    ),
                    const SizedBox(height: AppSpace.sm),
                    Text(
                      '¥${categories!.fold<double>(0, (sum, r) => sum + r.amount).toStringAsFixed(2)}',
                      style: AppTypography.tabular(
                        (Theme.of(context).textTheme.headlineMedium ??
                                AppTypography.body)
                            .copyWith(fontWeight: FontWeight.w600),
                      ),
                    ),
                    if (categories!.length > 1) ...[
                      const SizedBox(height: AppSpace.md),
                      Builder(
                        builder: (context) {
                          final p = AppPalette.of(context);
                          final colors = [
                            p.dataAccent,
                            p.success,
                            p.warning,
                            p.primary,
                            p.muted,
                          ];
                          return AppStackedBar(
                            segments: [
                              for (final (i, c) in categories!.indexed)
                                AppStackedSegment(
                                  label: c.name,
                                  value: c.amount,
                                  color: colors[i % colors.length],
                                ),
                            ],
                          );
                        },
                      ),
                    ],
                  ],
                ),
              ),
              SettingsSection(
                header: '分类',
                hasLeading: false,
                children: [
                  for (final category in categories!)
                    SettingsRow(
                      title: category.name,
                      trailing: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            '¥${category.amount.toStringAsFixed(2)}',
                            style: AppTypography.tabular(
                              AppTypography.body.copyWith(
                                fontWeight: FontWeight.w600,
                                color: AppPalette.of(context).ink,
                              ),
                            ),
                          ),
                          const SizedBox(width: AppSpace.xs),
                          Icon(
                            AppIcons.right,
                            size: 14,
                            color: AppPalette.of(context).subtle,
                          ),
                        ],
                      ),
                      onTap: () => AppPageRoutes.push<void>(
                        context,
                        CampusCardCategoryPage(
                          month: month,
                          category: category,
                        ),
                      ),
                    ),
                ],
              ),
            ],
            SettingsSection(
              hasLeading: false,
              children: [
                SettingsRow(
                  title: '全部账单',
                  trailing: Icon(
                    AppIcons.right,
                    size: 14,
                    color: AppPalette.of(context).subtle,
                  ),
                  onTap: () => AppPageRoutes.push<void>(
                    context,
                    const CampusCardRecordsPage(kind: CardRecordKind.bills),
                  ),
                ),
              ],
            ),
          ],
          );
          if (!useTouch) return list;
          return AppPullToRefresh(
            color: AppPalette.of(context).primary,
            onRefresh: load,
            child: list,
          );
        },
      ),
    );
  }
}

class CampusCardCategoryPage extends ConsumerStatefulWidget {
  const CampusCardCategoryPage({
    super.key,
    required this.month,
    required this.category,
  });
  final String month;
  final CardBillCategory category;
  @override
  ConsumerState<CampusCardCategoryPage> createState() =>
      _CampusCardCategoryPageState();
}

class _CampusCardCategoryPageState extends ConsumerState<CampusCardCategoryPage>
    with CampusCardPageSession<CampusCardCategoryPage> {
  String get _cacheKey =>
      'card:category:${widget.month}:${widget.category.code}';
  Duration get _ttl {
    final now = DateTime.now();
    final currentMonth = '${now.year}-${now.month.toString().padLeft(2, '0')}';
    return widget.month == currentMonth
        ? const Duration(minutes: 5)
        : const Duration(hours: 24);
  }

  List<CardRecord>? rows;
  @override
  void initState() {
    super.initState();
    final cache = ref.read(featureSessionCacheProvider);
    final cached = cache.get<List<CardRecord>>(_cacheKey);
    if (cached != null) {
      rows = cached.data;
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
          .read(campusCardInfoProvider.notifier)
          .run((c) => c.categoryRecords(widget.month, widget.category.code));
      if (!current) return;
      ref.read(featureSessionCacheProvider).put(_cacheKey, result);
      setState(() => rows = result);
    } catch (_) {
      // Keep cached category records on background refresh failure.
    }
  }

  Future<void> load() => perform(() async {
    final result = await ref
        .read(campusCardInfoProvider.notifier)
        .run((c) => c.categoryRecords(widget.month, widget.category.code));
    if (!current) return;
    ref.read(featureSessionCacheProvider).put(_cacheKey, result);
    rows = result;
  });
  @override
  Widget build(BuildContext context) {
    watchSession();
    final useTouch = AppMobileUi.useTouchChrome(context);
    return SubpageScaffold(
      title: widget.category.name,
      actions: [if (!useTouch) AppRefreshButton(busy: busy, onRefresh: load)],
      body: AppPageViewport(
        maxWidth: AppLayout.readingMaxWidth,
        builder: (context, insets) {
          final list = ListView(
            padding: insets + EdgeInsets.all(AppSpace.pageXOf(context)),
            children: [
            Text(
              widget.month,
              style: TextStyle(color: AppPalette.of(context).muted),
            ),
            const SizedBox(height: AppSpace.md),
            if (busy && rows == null) const AppSkeletonList(),
            if (error != null)
              AppErrorState(message: error!, onRetry: load, busy: busy),
            if (error == null && rows?.isEmpty == true)
              const EmptyHint(icon: AppIcons.document, title: '暂无记录'),
            if (rows?.isNotEmpty == true)
              SettingsSection(
                padTop: false,
                hasLeading: false,
                children: [
                  for (final row in rows!)
                    SettingsRow(
                      title: row.title.isEmpty ? row.kind : row.title,
                      truncateTitle: true,
                      subtitle: row.time,
                      trailing: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            '¥${row.amount.toStringAsFixed(2)}',
                            style: AppTypography.tabular(
                              AppTypography.body.copyWith(
                                fontWeight: FontWeight.w600,
                                color: row.amount > 0 &&
                                        (row.kind.contains('充值') ||
                                            row.kind.contains('补助') ||
                                            row.kind.contains('退'))
                                    ? AppPalette.of(context).success
                                    : AppPalette.of(context).ink,
                              ),
                            ),
                          ),
                          const SizedBox(width: AppSpace.xs),
                          Icon(
                            AppIcons.right,
                            size: 14,
                            color: AppPalette.of(context).subtle,
                          ),
                        ],
                      ),
                      onTap: () => AppPageRoutes.push<void>(
                        context,
                        CampusCardRecordPage(record: row),
                      ),
                    ),
                ],
              ),
          ],
          );
          if (!useTouch) return list;
          return AppPullToRefresh(
            color: AppPalette.of(context).primary,
            onRefresh: load,
            child: list,
          );
        },
      ),
    );
  }
}
