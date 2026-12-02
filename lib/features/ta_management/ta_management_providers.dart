import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:xmu_rollcall/core/cache/cache_policy.dart';
import 'package:xmu_rollcall/core/cache/cache_registry.dart';
import 'package:xmu_rollcall/core/cache/scoped_swr_notifier.dart';
import 'package:xmu_rollcall/features/academic/academic_access.dart';
import 'package:xmu_rollcall/features/academic/academic_session.dart';
import 'package:xmu_rollcall/features/browser/browser_session.dart';

import 'ta_management_client.dart';
import 'ta_management_models.dart';
export 'ta_management_client.dart';
export 'ta_management_models.dart';

String taManagementCacheKey(BrowserIdentity v) =>
    'ta_management_v1_${v.ownerId}_${v.userId}';

final taManagementClientFactoryProvider =
    Provider<TaManagementClient Function()>((ref) {
      final sessionFactory = ref.watch(academicSessionFactoryProvider);
      return () => TaManagementClient(sessionFactory());
    });

bool isTaManagementPermissionDenied(Object? error) =>
    error is AcademicApplicationDenied;

String _formatError(Object error) {
  if (isTaManagementPermissionDenied(error)) {
    return '当前账号暂无研究生助教管理权限';
  }
  if (error is AcademicLoginRequired) {
    return '请重新登录所选账号以连接研究生助教管理';
  }
  return error is FormatException ? error.message : '助教管理信息更新失败，请稍后重试';
}

final taManagementProvider =
    AsyncNotifierProvider.autoDispose<
      TaManagementNotifier,
      TaManagementSnapshot
    >(TaManagementNotifier.new);

class TaManagementNotifier extends ScopedSwrNotifier<TaManagementSnapshot> {
  TaManagementClient? _client;
  @override
  CacheDomain get domain => CacheDomain.taManagement;
  @override
  String formatError(Object error) => _formatError(error);
  @override
  void onIdentityReset(BrowserIdentity next) => onDisposeResources();
  @override
  void onDisposeResources() {
    _client?.session.close();
    _client = null;
  }

  @override
  Future<ScopedCacheHit<TaManagementSnapshot>?> readCache(
    BrowserIdentity identity,
  ) async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(taManagementCacheKey(identity));
    if (raw == null || raw.isEmpty) return null;
    try {
      final snapshot = TaManagementSnapshot.fromJson(
        jsonDecode(raw) as Map<String, dynamic>,
      );
      return ScopedCacheHit(value: snapshot, fetchedAt: snapshot.fetchedAt);
    } on FormatException {
      return null;
    } on TypeError {
      return null;
    }
  }

  @override
  Future<void> writeCache(
    int revision,
    BrowserIdentity identity,
    TaManagementSnapshot value,
    DateTime fetchedAt,
  ) async {
    final prefs = await SharedPreferences.getInstance();
    if (!isCurrent(revision)) throw StateError('账号已切换');
    await prefs.setString(
      taManagementCacheKey(identity),
      jsonEncode({
        ...value.toJson(),
        'fetchedAt': fetchedAt.toIso8601String(),
      }),
    );
  }

  @override
  Duration freshFor(TaManagementSnapshot value, DateTime now) =>
      CachePolicy.taManagementFreshFor(
        hasActiveBatch: value.activeBatch != null,
      );

  @override
  String computeContentHash(TaManagementSnapshot value) =>
      jsonEncode({...value.toJson()}..remove('fetchedAt'));

  @override
  Future<TaManagementSnapshot> fetchRemote(
    int revision,
    BrowserIdentity identity,
  ) async {
    final access = await ref.read(academicIdentityResolverProvider)(
      identity.userId!,
    );
    if (!isCurrent(revision)) throw StateError('账号已切换');
    if (access == null) throw const AcademicLoginRequired();
    final valid = await access.isCurrent();
    if (!isCurrent(revision) || !valid) throw StateError('账号已切换');
    final client = _client ??= ref.read(taManagementClientFactoryProvider)();
    client.session.identityGuard = () async =>
        isCurrent(revision) && await access.isCurrent();
    final value = await client.fetchOverview(
      uid: identity.userId!,
      sso: access.sso,
      username: access.username,
      password: access.password,
      now: ref.read(cacheClockProvider)(),
    );
    if (!isCurrent(revision)) throw StateError('账号已切换');
    return value;
  }
}

class TaTeachingClassSearchState {
  TaTeachingClassSearchState({
    List<TaTeachingClassItem> items = const [],
    this.totalSize = 0,
    this.pageNumber = 0,
    this.pageSize = 20,
    this.hasMore = false,
    this.loading = false,
    this.loadingMore = false,
    this.error,
    this.keyword,
    this.batchWid,
    this.source,
    this.department,
    this.initialized = false,
  }) : items = List.unmodifiable(items);
  final List<TaTeachingClassItem> items;
  final int totalSize, pageNumber, pageSize;
  final bool hasMore, loading, loadingMore, initialized;
  final String? error, keyword, batchWid, source, department;
}

final taTeachingClassesProvider =
    NotifierProvider.autoDispose<
      TaTeachingClassesNotifier,
      TaTeachingClassSearchState
    >(TaTeachingClassesNotifier.new);

class TaTeachingClassesNotifier
    extends AutoDisposeNotifier<TaTeachingClassSearchState> {
  int _generation = 0;
  late BrowserIdentity _identity;
  TaManagementClient? _client;

  void _close() {
    _generation++;
    _client?.session.close();
    _client = null;
  }

  @override
  TaTeachingClassSearchState build() {
    _identity = ref.watch(browserIdentityProvider);
    _close();
    ref.onDispose(_close);
    return TaTeachingClassSearchState();
  }

  bool _isCurrent(int generation, BrowserIdentity identity) =>
      generation == _generation &&
      ref.read(browserIdentityProvider) == identity;

  Future<void> search({
    String? batchWid,
    String? keyword,
    String? source,
    String? department,
    int pageSize = 20,
  }) async {
    if (pageSize < 1) throw ArgumentError.value(pageSize, 'pageSize');
    final generation = ++_generation;
    state = TaTeachingClassSearchState(
      batchWid: batchWid,
      keyword: keyword,
      source: source,
      department: department,
      pageSize: pageSize,
      loading: true,
    );
    await _fetch(generation, _identity, state, 1);
  }

  Future<void> loadMore() async {
    final previous = state;
    if (previous.loading || previous.loadingMore || !previous.hasMore) return;
    state = _withPage(previous, loadingMore: true);
    await _fetch(_generation, _identity, previous, previous.pageNumber + 1);
  }

  TaTeachingClassSearchState _withPage(
    TaTeachingClassSearchState previous, {
    TaTeachingClassPage? page,
    bool loadingMore = false,
    String? error,
  }) => TaTeachingClassSearchState(
    items: page == null
        ? previous.items
        : [if (page.pageNumber > 1) ...previous.items, ...page.items],
    totalSize: page?.totalSize ?? previous.totalSize,
    pageNumber: page?.pageNumber ?? previous.pageNumber,
    pageSize: previous.pageSize,
    hasMore: page?.hasMore ?? previous.hasMore,
    loadingMore: loadingMore,
    error: error,
    keyword: previous.keyword,
    batchWid: previous.batchWid,
    source: previous.source,
    department: previous.department,
    initialized: page != null || previous.initialized,
  );

  Future<void> _fetch(
    int generation,
    BrowserIdentity identity,
    TaTeachingClassSearchState query,
    int pageNumber,
  ) async {
    try {
      if (identity.userId == null) throw const AcademicLoginRequired();
      final access = await ref.read(academicIdentityResolverProvider)(
        identity.userId!,
      );
      if (!_isCurrent(generation, identity)) return;
      if (access == null) throw const AcademicLoginRequired();
      final valid = await access.isCurrent();
      if (!_isCurrent(generation, identity)) return;
      if (!valid) throw const AcademicLoginRequired();
      final client = _client ??= ref.read(taManagementClientFactoryProvider)();
      // The session belongs to the identity, while response publication also
      // checks the search generation so overlapping filters cannot overwrite it.
      client.session.identityGuard = () async =>
          _isCurrent(generation, identity) && await access.isCurrent();
      final page = await client.fetchTeachingClasses(
        uid: identity.userId!,
        sso: access.sso,
        username: access.username,
        password: access.password,
        batchWid: query.batchWid,
        keyword: query.keyword,
        source: query.source,
        department: query.department,
        pageNumber: pageNumber,
        pageSize: query.pageSize,
      );
      if (!_isCurrent(generation, identity)) return;
      state = _withPage(query, page: page);
    } catch (error) {
      if (!_isCurrent(generation, identity)) return;
      state = _withPage(query, error: _formatError(error));
    }
  }
}
