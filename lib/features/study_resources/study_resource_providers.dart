import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:xmu_hub/core/cache/cache_invalidation.dart';
import 'package:xmu_hub/core/cache/cache_policy.dart';
import 'package:xmu_hub/core/cache/cache_registry.dart';
import 'package:xmu_hub/core/cache/feature_session_cache.dart';
import 'package:xmu_hub/core/logging/app_log.dart';
import 'package:xmu_hub/features/github_auth/github_auth_controller.dart';

import 'study_resource_catalog.dart';
import 'study_resource_github_client.dart';
import 'study_resource_models.dart';

/// User preferences prefix — intentionally excluded from remote cache clearing.
const studyResourcePrefsPrefix = 'study_resources_prefs_v1_';
const _favoritesKey = '${studyResourcePrefsPrefix}favorites';
const _mirrorModeKey = '${studyResourcePrefsPrefix}mirror_mode';
const _customMirrorKey = '${studyResourcePrefsPrefix}custom_mirror';

/// Remote disk cache prefix — registered under [CacheDomain.studyResources].
const studyResourceCachePrefix = 'study_resources_v1_';

String studyRepoMetaCacheKey(String repoId) =>
    '${studyResourceCachePrefix}meta_$repoId';

String studyDirectoryCacheKey(String repoId, String branch, String path) {
  final encoded = base64Url.encode(utf8.encode('$branch::$path'));
  return '${studyResourceCachePrefix}tree_${repoId}_$encoded';
}

final studyResourceGithubClientProvider = Provider<StudyResourceGithubClient>((
  ref,
) {
  final client = StudyResourceGithubClient(
    now: ref.watch(cacheClockProvider),
    tokenProvider: () => ref.read(githubAuthControllerProvider).token,
  );
  ref.onDispose(client.close);
  return client;
});

/// Manages persisted favorites and mirror acceleration settings.
final studyResourcePrefsProvider =
    StateNotifierProvider<StudyResourcePrefsController, StudyResourcePrefs>(
      (ref) => StudyResourcePrefsController(),
    );

class StudyResourcePrefsController extends StateNotifier<StudyResourcePrefs> {
  StudyResourcePrefsController() : super(const StudyResourcePrefs()) {
    unawaited(_load());
  }

  Future<void> _load() async {
    final prefs = await SharedPreferences.getInstance();
    final favs = prefs.getStringList(_favoritesKey)?.toSet() ?? <String>{};
    final modeName = prefs.getString(_mirrorModeKey);
    final mode = StudyMirrorMode.values.firstWhere(
      (m) => m.name == modeName,
      orElse: () => StudyMirrorMode.autoMirror,
    );
    final custom = prefs.getString(_customMirrorKey) ?? '';
    if (!mounted) return;
    state = StudyResourcePrefs(
      favoriteIds: favs,
      mirrorMode: mode,
      customMirrorPrefix: custom,
    );
  }

  Future<void> toggleFavorite(String id) async {
    final next = Set<String>.from(state.favoriteIds);
    if (!next.add(id)) {
      next.remove(id);
    }
    state = state.copyWith(favoriteIds: next);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setStringList(_favoritesKey, next.toList()..sort());
  }

  Future<void> setMirrorMode(StudyMirrorMode mode) async {
    state = state.copyWith(mirrorMode: mode);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_mirrorModeKey, mode.name);
  }

  Future<void> setCustomMirrorPrefix(String prefix) async {
    final trimmed = prefix.trim();
    state = state.copyWith(customMirrorPrefix: trimmed);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_customMirrorKey, trimmed);
  }
}

/// Holds cached repository metadata keyed by [StudyResourceItem.id].
@immutable
class StudyRepoMetaState {
  const StudyRepoMetaState({
    this.items = const <String, StudyRepoMeta>{},
    this.rateLimitedUntil,
    this.refreshing = false,
  });

  final Map<String, StudyRepoMeta> items;
  final DateTime? rateLimitedUntil;
  final bool refreshing;

  StudyRepoMetaState copyWith({
    Map<String, StudyRepoMeta>? items,
    DateTime? rateLimitedUntil,
    bool clearRateLimit = false,
    bool? refreshing,
  }) => StudyRepoMetaState(
    items: items ?? this.items,
    rateLimitedUntil: clearRateLimit
        ? null
        : (rateLimitedUntil ?? this.rateLimitedUntil),
    refreshing: refreshing ?? this.refreshing,
  );
}

final studyRepoMetaProvider =
    StateNotifierProvider<StudyRepoMetaController, StudyRepoMetaState>(
      (ref) => StudyRepoMetaController(ref),
    );

// Public GitHub data deliberately has no academic-account dependency. The shared
// session cache owns singleflight/LRU; the bus owns request generations.
final _studySessionCacheProvider = Provider<FeatureSessionCache>((ref) {
  final cache = FeatureSessionCache(
    now: ref.watch(cacheClockProvider),
    telemetry: ref.read(cacheTelemetryProvider),
  );
  final sub = ref
      .read(cacheInvalidationBusProvider)
      .streamFor(CacheDomain.studyResources)
      .listen((_) {
        cache.clear();
        ref
            .read(cacheTelemetryProvider)
            .clearRuntimeStateFor(CacheDomain.studyResources);
      });
  ref.onDispose(() {
    unawaited(sub.cancel());
    cache.clear();
  });
  return cache;
});

CacheRuntimeState _studyRuntime(CacheTelemetry telemetry) => telemetry
    .runtimeStateFor(CacheDomain.studyResources, ownerId: null, userId: null);

/// Rate limits apply to both metadata and directory requests, including manual
/// attempts. Automatic transport failures use the global failure policy.
Future<T> _fetchStudyResource<T>({
  required FeatureSessionCache cache,
  required CacheTelemetry telemetry,
  required DateTime Function() clock,
  required String key,
  required bool automatic,
  required bool Function() isCurrent,
  required Future<T> Function() fetch,
}) => cache.getOrFetch<T>(
  key,
  ttl: Duration.zero,
  fetch: () async {
    if (!isCurrent()) throw _StudyCacheInvalidated();
    final runtime = _studyRuntime(telemetry);
    final until = runtime.backoffUntil;
    if (until != null && clock().isBefore(until)) {
      telemetry.recordBackoffSkip(CacheDomain.studyResources);
      throw StudyRateLimitException(resetAt: until);
    }
    final started = clock();
    try {
      final result = await fetch();
      if (!isCurrent()) throw _StudyCacheInvalidated();
      runtime.resetBackoffAndStreak();
      telemetry.recordFetchSuccess(
        CacheDomain.studyResources,
        at: clock(),
        latencyMs: clock().difference(started).inMilliseconds.clamp(0, 1 << 31),
      );
      return result;
    } catch (e) {
      if (!isCurrent()) throw _StudyCacheInvalidated();
      if (e is _StudyCacheInvalidated) rethrow;
      if (e is StudyRateLimitException) {
        runtime.backoffUntil =
            e.resetAt ?? clock().add(const Duration(minutes: 15));
      } else if (automatic) {
        runtime.consecutiveAutoFailures++;
        runtime.backoffUntil = clock().add(
          CachePolicy.autoFailureBackoff(runtime.consecutiveAutoFailures),
        );
      }
      telemetry.recordFetchFailure(
        CacheDomain.studyResources,
        at: clock(),
        backoffUntil: runtime.backoffUntil,
      );
      rethrow;
    }
  },
);

class _StudyCacheInvalidated implements Exception {}

class StudyRepoMetaController extends StateNotifier<StudyRepoMetaState> {
  StudyRepoMetaController(this._ref) : super(const StudyRepoMetaState()) {
    _cache = _ref.read(_studySessionCacheProvider);
    _bus = _ref.read(cacheInvalidationBusProvider);
    _sub = _bus.streamFor(CacheDomain.studyResources).listen((_) {
      if (mounted) state = const StudyRepoMetaState();
    });
    _loaded = _loadFromDisk();
  }

  final Ref _ref;
  late final FeatureSessionCache _cache;
  late final CacheInvalidationBus _bus;
  late final Future<void> _loaded;
  StreamSubscription<CacheInvalidationEvent>? _sub;
  int get _revision => _bus.revisionFor(CacheDomain.studyResources);
  bool _current(int revision) => mounted && revision == _revision;

  @override
  void dispose() {
    unawaited(_sub?.cancel());
    super.dispose();
  }

  Future<void> _loadFromDisk() async {
    final revision = _revision;
    final prefs = await SharedPreferences.getInstance();
    final loaded = <String, StudyRepoMeta>{};
    for (final item in studyResourceCatalog) {
      final raw = prefs.getString(studyRepoMetaCacheKey(item.id));
      if (raw == null || raw.isEmpty) continue;
      try {
        final decoded = jsonDecode(raw);
        if (decoded is Map) {
          final meta = StudyRepoMeta.fromJson(
            Map<String, dynamic>.from(decoded),
          );
          if (meta != null) loaded[item.id] = meta;
        }
      } catch (e) {
        AppLog.w(
          'Failed to decode cached study repo meta for ${item.id}: $e',
          tag: 'study_resources',
        );
      }
    }
    if (!_current(revision) || loaded.isEmpty) return;
    state = state.copyWith(items: {...loaded, ...state.items});
  }

  Future<StudyRepoMeta?> ensureRepoMeta(
    StudyResourceItem item, {
    bool force = false,
  }) async {
    final revision = _revision;
    await _loaded;
    if (!_current(revision)) return null;
    final clock = _ref.read(cacheClockProvider);
    final telemetry = _ref.read(cacheTelemetryProvider);
    final existing = state.items[item.id];
    if (!force &&
        existing != null &&
        clock().difference(existing.fetchedAt) <
            CachePolicy.studyResourcesFreshFor) {
      telemetry.recordHit(CacheDomain.studyResources);
      return existing;
    }
    if (existing != null) telemetry.recordStaleHit(CacheDomain.studyResources);
    try {
      return await _fetchStudyResource<StudyRepoMeta>(
        cache: _cache,
        telemetry: telemetry,
        clock: clock,
        key: 'meta:$revision:${item.id}',
        automatic: !force,
        isCurrent: () => _current(revision),
        fetch: () async {
          final fetched = await _ref
              .read(studyResourceGithubClientProvider)
              .fetchRepoMeta(item.owner, item.repo, etag: existing?.etag);
          if (!_current(revision)) throw _StudyCacheInvalidated();
          final resolved =
              fetched ??
              (existing == null
                  ? null
                  : StudyRepoMeta(
                      stars: existing.stars,
                      pushedAt: existing.pushedAt,
                      defaultBranch: existing.defaultBranch,
                      etag: existing.etag,
                      fetchedAt: clock(),
                    ));
          if (resolved == null) throw StateError('无法读取仓库元数据');
          final prefs = await SharedPreferences.getInstance();
          if (!_current(revision)) throw _StudyCacheInvalidated();
          await prefs.setString(
            studyRepoMetaCacheKey(item.id),
            jsonEncode(resolved.toJson()),
          );
          if (!_current(revision)) throw _StudyCacheInvalidated();
          state = state.copyWith(
            items: {...state.items, item.id: resolved},
            clearRateLimit: true,
          );
          return resolved;
        },
      );
    } on StudyRateLimitException catch (e) {
      if (!_current(revision)) return null;
      state = state.copyWith(
        rateLimitedUntil: e.resetAt ?? _studyRuntime(telemetry).backoffUntil,
      );
      return existing;
    } catch (_) {
      return _current(revision) ? existing : null;
    }
  }

  /// The explicit clear entry point also calls this before awaiting disk I/O.
  void clearRemoteMemory() {
    _cache.clear();
    state = const StudyRepoMetaState();
  }

  Future<void> ensureFresh() => refreshCatalog();

  Future<void> refreshCatalog({bool manual = false}) async {
    final revision = _revision;
    await _loaded;
    if (!_current(revision)) return;
    await _cache.getOrFetch<bool>(
      'catalog:$revision',
      ttl: Duration.zero,
      fetch: () async {
        final telemetry = _ref.read(cacheTelemetryProvider);
        const attemptKey = 'study:manual';
        if (manual && _cache.isFresh(attemptKey, CachePolicy.manualThrottle)) {
          telemetry.recordThrottled(CacheDomain.studyResources);
          return false;
        }
        if (manual) _cache.put(attemptKey, true);
        state = state.copyWith(refreshing: true);
        try {
          if (studyResourceCatalog.isNotEmpty) {
            // Probe the first repository before fanning out so offline / rate-limited
            // sessions trip global backoff after 1 attempt instead of 3.
            await ensureRepoMeta(studyResourceCatalog.first, force: manual);
          }
          var nextIdx = 1;
          const maxWorkers = 3;
          Future<void> worker() async {
            while (nextIdx < studyResourceCatalog.length) {
              if (!_current(revision)) break;
              final until = _studyRuntime(telemetry).backoffUntil;
              if (until != null &&
                  _ref.read(cacheClockProvider)().isBefore(until)) {
                break;
              }
              final item = studyResourceCatalog[nextIdx++];
              await ensureRepoMeta(item, force: manual);
            }
          }

          final remaining = studyResourceCatalog.length - nextIdx;
          if (remaining > 0) {
            final workerCount = remaining < maxWorkers ? remaining : maxWorkers;
            await Future.wait([
              for (var i = 0; i < workerCount; i++) worker(),
            ]);
          }
        } finally {
          if (_current(revision)) state = state.copyWith(refreshing: false);
        }
        return true;
      },
    );
  }
}

/// Request key for browsing a repository directory.
@immutable
class StudyDirectoryRequest {
  const StudyDirectoryRequest({
    required this.item,
    required this.branch,
    required this.path,
  });

  final StudyResourceItem item;
  final String branch;
  final String path;

  @override
  bool operator ==(Object other) =>
      other is StudyDirectoryRequest &&
      other.item.id == item.id &&
      other.branch == branch &&
      other.path == path;

  @override
  int get hashCode => Object.hash(item.id, branch, path);
}

/// Snapshot returned to the repository browser page.
@immutable
class StudyDirectoryState {
  const StudyDirectoryState({
    required this.listing,
    this.fromCache = false,
    this.warning,
    this.rateLimited = false,
  });

  final StudyDirectoryListing listing;
  final bool fromCache;
  final String? warning;
  final bool rateLimited;
}

/// Loads a GitHub directory using [FeatureSessionCache] + disk SWR fallback.
Future<StudyDirectoryState> loadStudyDirectory(
  WidgetRef ref,
  StudyDirectoryRequest req, {
  bool forceRefresh = false,
}) async {
  final clock = ref.read(cacheClockProvider);
  final now = clock();
  final cacheKey = studyDirectoryCacheKey(req.item.id, req.branch, req.path);
  final sessionCache = ref.read(_studySessionCacheProvider);
  final bus = ref.read(cacheInvalidationBusProvider);
  final revision = bus.revisionFor(CacheDomain.studyResources);
  final telemetry = ref.read(cacheTelemetryProvider);
  bool current() => bus.revisionFor(CacheDomain.studyResources) == revision;
  void checkCurrent() {
    if (!current()) throw _StudyCacheInvalidated();
  }

  final disk = await _readDirectoryDisk(cacheKey);
  checkCurrent();

  if (!forceRefresh &&
      disk != null &&
      now.difference(disk.fetchedAt) < CachePolicy.studyRepoTreeFreshFor) {
    telemetry.recordHit(CacheDomain.studyResources);
    return StudyDirectoryState(listing: disk, fromCache: true);
  }

  try {
    final listing = await _fetchStudyResource<StudyDirectoryListing>(
      cache: sessionCache,
      telemetry: telemetry,
      clock: clock,
      key: "$cacheKey:$revision",
      automatic: !forceRefresh,
      isCurrent: current,
      fetch: () async {
        final client = ref.read(studyResourceGithubClientProvider);
        final fetched = await client.fetchDirectory(
          req.item.owner,
          req.item.repo,
          path: req.path,
          branch: req.branch,
          etag: disk?.etag,
        );
        checkCurrent();
        final resolved =
            fetched ??
            (disk == null
                ? null
                : StudyDirectoryListing(
                    entries: disk.entries,
                    etag: disk.etag,
                    fetchedAt: clock(),
                  ));
        if (resolved == null) {
          throw StateError('无法读取目录内容');
        }
        final prefs = await SharedPreferences.getInstance();
        checkCurrent();
        await prefs.setString(cacheKey, jsonEncode(resolved.toJson()));
        checkCurrent();
        return resolved;
      },
    );
    checkCurrent();
    return StudyDirectoryState(listing: listing);
  } on StudyRateLimitException catch (e) {
    checkCurrent();
    if (disk != null) {
      return StudyDirectoryState(
        listing: disk,
        fromCache: true,
        rateLimited: true,
        warning: e.toString(),
      );
    }
    rethrow;
  } catch (e) {
    checkCurrent();
    if (disk != null) {
      return StudyDirectoryState(
        listing: disk,
        fromCache: true,
        warning: '暂时无法连接 GitHub，已显示上次缓存的目录',
      );
    }
    rethrow;
  }
}

Future<StudyDirectoryListing?> _readDirectoryDisk(String key) async {
  final prefs = await SharedPreferences.getInstance();
  final raw = prefs.getString(key);
  if (raw == null || raw.isEmpty) return null;
  try {
    final decoded = jsonDecode(raw);
    if (decoded is Map) {
      return StudyDirectoryListing.fromJson(Map<String, dynamic>.from(decoded));
    }
  } catch (e) {
    AppLog.w(
      'Failed to decode cached study directory ($key): $e',
      tag: 'study_resources',
    );
  }
  return null;
}
