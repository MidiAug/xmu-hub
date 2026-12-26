import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:xmu_hub/core/cache/cache_invalidation.dart';
import 'package:xmu_hub/core/cache/cache_policy.dart';
import 'package:xmu_hub/core/cache/cache_registry.dart';
import 'package:xmu_hub/core/identity/identity_scope.dart';

/// Cached snapshot returned by [ScopedSwrNotifier.readCache].
class ScopedCacheHit<T> {
  const ScopedCacheHit({
    required this.value,
    required this.fetchedAt,
    this.contentHash,
    this.forceRevalidate = false,
  });

  final T value;
  final DateTime fetchedAt;
  final String? contentHash;

  /// When true, background revalidation runs even if [fetchedAt] is fresh
  /// (e.g., partial room coverage).
  final bool forceRevalidate;
}

/// Shared identity-scoped Stale-While-Revalidate (SWR) base notifier.
///
/// Centralizes:
/// - `IdentityScope` generation guards across async boundaries
/// - Singleflight in-flight request coalescing (including cold `build()`)
/// - 15s manual refresh throttle (bypassable after local mutations)
/// - Session-persistent exponential automatic failure backoff (5m -> 15m -> 30m)
/// - Session-persistent unchanged content-hash backoff
/// - Cross-domain [CacheInvalidationBus] subscriptions & [CacheTelemetry]
abstract class ScopedSwrNotifier<T> extends AutoDisposeAsyncNotifier<T> {
  ScopedSwrNotifier(this.identityScopeProvider);

  final Provider<IdentityScope> identityScopeProvider;
  DateTime? fetchedAt;
  bool updating = false;
  String? warning;

  late IdentityScope _identity;
  int _revision = 0;
  int _refreshSeq = 0;
  int _epoch = RemoteCacheBarrier.clearEpoch;
  Future<void>? _writing;
  bool _cold = false;
  int _mutationVersion = 0;
  Future<void>? _flight;
  StreamSubscription<CacheInvalidationEvent>? _busSub;

  DateTime? get _attempt => _runtimeOrNull()?.lastAttemptAt;
  set _attempt(DateTime? value) {
    _runtimeOrNull()?.lastAttemptAt = value;
  }

  @protected
  IdentityScope get identity => _identity;

  @protected
  int get currentRevision => _revision;

  @protected
  DateTime? get lastMutationAt => _runtimeOrNull()?.lastMutationAt;

  CacheRuntimeState? _runtimeOrNull() {
    final userId = _identity.userId;
    if (userId == null) return null;
    return ref
        .read(cacheTelemetryProvider)
        .runtimeStateFor(domain, ownerId: _identity.ownerId, userId: userId);
  }

  @protected
  bool isCurrent(int revision) =>
      revision == _revision &&
      RemoteCacheBarrier.current(_epoch) &&
      ref.read(identityScopeProvider) == _identity;

  @protected
  DateTime now() => ref.read(cacheClockProvider)();

  @protected
  void clearThrottle() => _attempt = null;

  CacheDomain get domain;

  @protected
  bool get keepAliveOnBuild => true;

  @protected
  Duration get manualThrottle => CachePolicy.manualThrottle;

  @protected
  String get throttleWarning => '请间隔15秒再更新';

  @protected
  bool get emitThrottleWarning => true;

  @protected
  bool get returnValueWhenUnauthenticated => false;

  @protected
  Object unauthenticatedError() => const FormatException('请先登录');

  @protected
  T? unauthenticatedValue() => null;

  @protected
  bool get showLoadingDuringRefresh => true;

  @protected
  void watchExtraDependencies() {}

  @protected
  void onIdentityReset(IdentityScope next) {}

  @protected
  void onDisposeResources() {}

  static int _manualOutcomeGen = 0;
  static ({bool isError, String? message})? _lastManualOutcome;

  /// Monotonic counter incremented whenever any [ScopedSwrNotifier] completes a
  /// manual refresh or hits manual throttle.
  static int get manualOutcomeGeneration => _manualOutcomeGen;

  /// Outcome of the most recent manual refresh across all SWR notifiers.
  static ({bool isError, String? message})? get lastManualOutcome =>
      _lastManualOutcome;

  static void _recordManualOutcome({required bool isError, String? message}) {
    _manualOutcomeGen++;
    _lastManualOutcome = (isError: isError, message: message);
  }

  @protected
  void onRefreshStarted() {}

  /// Supersedes operations using the previous snapshot (e.g. pagination).
  @protected
  void advanceRevision() => _revision++;

  @protected
  Future<void>? get refreshFlight => _flight;

  @protected
  Future<ScopedCacheHit<T>?> readCache(IdentityScope identity);

  @protected
  Future<T?> prepareBeforeColdFetch(
    int revision,
    IdentityScope identity,
  ) async => null;

  @protected
  Future<T> fetchRemote(int revision, IdentityScope identity);

  @protected
  Future<void> writeCache(
    int revision,
    IdentityScope identity,
    T value,
    DateTime fetchedAt,
  );

  @protected
  void onCacheWritten(IdentityScope identity, T value, DateTime fetchedAt) {}

  @protected
  Duration freshFor(T value, DateTime now);

  @protected
  String? computeContentHash(T value) => null;

  @protected
  String formatError(Object error) =>
      error is FormatException ? error.message : '更新失败，请稍后重试';

  @override
  Future<T> build() async {
    final revision = ++_revision;
    _cold = false;
    _epoch = RemoteCacheBarrier.clearEpoch;
    unawaited(_busSub?.cancel());
    _busSub = null;

    _flight = null;
    fetchedAt = null;
    updating = false;
    warning = null;

    if (keepAliveOnBuild) {
      ref.keepAlive();
    }
    _identity = ref.watch(identityScopeProvider);
    watchExtraDependencies();
    onIdentityReset(_identity);

    final bus = ref.read(cacheInvalidationBusProvider);
    _busSub = bus.streamFor(domain).listen((event) {
      if (!event.refreshActive) {
        _revision++;
        _flight = null;
        fetchedAt = null;
        updating = false;
        warning = null;
        ref.read(cacheTelemetryProvider).clearRuntimeStateFor(domain);
        state = AsyncLoading<T>();
        ref.invalidateSelf();
        return;
      }
      if (ref.read(identityScopeProvider) != _identity) return;
      unawaited(
        refresh(
          automatic: !event.bypassThrottle,
          afterMutation: event.bypassThrottle,
        ),
      );
    });

    ref.onDispose(() {
      _revision++;
      unawaited(_busSub?.cancel());
      _busSub = null;
      onDisposeResources();
    });

    if (_identity.userId == null) {
      if (returnValueWhenUnauthenticated) {
        return unauthenticatedValue() as T;
      }
      throw unauthenticatedError();
    }

    final telemetry = ref.read(cacheTelemetryProvider);
    final runtime = _runtimeOrNull();
    if (!RemoteCacheBarrier.current(_epoch)) {
      await RemoteCacheBarrier.ready();
      if (revision != _revision) throw StateError('账号已切换');
      _epoch = RemoteCacheBarrier.clearEpoch;
    }
    final hit = await readCache(_identity);
    if (!isCurrent(revision)) throw StateError('账号已切换');

    if (hit != null) {
      fetchedAt = hit.fetchedAt;
      if (runtime != null) {
        runtime.lastContentHash =
            hit.contentHash ?? computeContentHash(hit.value);
      }
      final currentNow = now();
      final effectiveTtl = CachePolicy.applyUnchangedBackoff(
        freshFor(hit.value, currentNow),
        runtime?.unchangedStreak ?? 0,
      );
      final isFresh =
          !hit.forceRevalidate &&
          currentNow.difference(hit.fetchedAt) < effectiveTtl;
      if (isFresh) {
        telemetry.recordHit(domain);
        return hit.value;
      }

      telemetry.recordStaleHit(domain);
      final backoffUntil = runtime?.backoffUntil;
      if (backoffUntil != null && currentNow.isBefore(backoffUntil)) {
        telemetry.recordBackoffSkip(domain);
      } else {
        final seq = _refreshSeq;
        unawaited(
          Future<void>(() async {
            if (isCurrent(revision) && _refreshSeq == seq) {
              await refresh(automatic: true);
            }
          }),
        );
      }
      return hit.value;
    }

    final prepared = await prepareBeforeColdFetch(revision, _identity);
    if (!isCurrent(revision)) throw StateError('账号已切换');
    if (prepared != null) {
      return prepared;
    }

    _attempt = now();
    final completer = Completer<void>();
    _cold = true;
    _flight = completer.future;
    try {
      // Riverpod publishes build's return value. Retry inside that same
      // build so a superseded cold result cannot replace a newer refresh.
      while (true) {
        final version = _mutationVersion;
        try {
          final value = await _fetchAndPersist(revision, version);
          if (version == _mutationVersion) return value;
        } catch (_) {
          if (!isCurrent(revision) || version == _mutationVersion) rethrow;
        }
      }
    } catch (e) {
      if (isCurrent(revision)) {
        DateTime? nextBackoff;
        final runtime = _runtimeOrNull();
        if (runtime != null) {
          runtime.consecutiveAutoFailures++;
          final delay = CachePolicy.autoFailureBackoff(
            runtime.consecutiveAutoFailures,
          );
          if (delay > Duration.zero) {
            nextBackoff = now().add(delay);
            runtime.backoffUntil = nextBackoff;
          }
        }
        ref
            .read(cacheTelemetryProvider)
            .recordFetchFailure(domain, at: now(), backoffUntil: nextBackoff);
      }
      rethrow;
    } finally {
      if (revision == _revision) _cold = false;
      if (!completer.isCompleted) {
        completer.complete();
      }
      if (isCurrent(revision) && identical(_flight, completer.future)) {
        _flight = null;
      }
    }
  }

  /// Ensures a currently loaded (`keepAlive: true`) snapshot is still fresh
  /// when a page becomes visible again; triggers background revalidation only
  /// if stale and not in automatic failure backoff.
  Future<void> ensureFresh() {
    final value = state.valueOrNull;
    final stamp = fetchedAt;
    if (value == null || stamp == null) return Future.value();
    if (_identity.userId == null) return Future.value();

    final telemetry = ref.read(cacheTelemetryProvider);
    final runtime = _runtimeOrNull();
    final currentNow = now();
    final effectiveTtl = CachePolicy.applyUnchangedBackoff(
      freshFor(value, currentNow),
      runtime?.unchangedStreak ?? 0,
    );
    if (currentNow.difference(stamp) < effectiveTtl) {
      telemetry.recordHit(domain);
      return Future.value();
    }
    telemetry.recordStaleHit(domain);
    return refresh(automatic: true);
  }

  Future<void> refresh({bool automatic = false, bool afterMutation = false}) {
    if (_identity.userId == null) return Future.value();

    final telemetry = ref.read(cacheTelemetryProvider);
    if (!RemoteCacheBarrier.current(_epoch)) {
      if (RemoteCacheBarrier.clearing) {
        return Future.value();
      }
      _epoch = RemoteCacheBarrier.clearEpoch;
      _revision++;
      _flight = null;
      _attempt = null;
    }
    if (afterMutation) {
      _mutationVersion++;
      final runtime = _runtimeOrNull();
      runtime?.resetBackoffAndStreak();
      runtime?.lastMutationAt = now();
      _attempt = null;
      if (_cold && _flight != null) return _flight!;
      _revision++;
      _flight = null;
    }
    if (_flight != null) {
      telemetry.recordCoalesced(domain);
      return _flight!;
    }

    final runtime = _runtimeOrNull();
    final currentNow = now();
    final backoffUntil = runtime?.backoffUntil;
    if (automatic &&
        !afterMutation &&
        backoffUntil != null &&
        currentNow.isBefore(backoffUntil)) {
      telemetry.recordBackoffSkip(domain);
      return Future.value();
    }

    if (!automatic &&
        !afterMutation &&
        _attempt != null &&
        currentNow.difference(_attempt!) < manualThrottle) {
      telemetry.recordThrottled(domain);
      if (emitThrottleWarning) {
        warning = throttleWarning;
        if (state.valueOrNull != null) {
          state = AsyncData(state.requireValue);
        }
      }
      _recordManualOutcome(isError: false, message: throttleWarning);
      return Future.value();
    }

    _refreshSeq++;
    onRefreshStarted();
    final revision = _revision;
    return _flight = _runRefresh(revision, automatic: automatic).whenComplete(
      () {
        if (isCurrent(revision)) _flight = null;
      },
    );
  }

  Future<void> _runRefresh(int revision, {required bool automatic}) async {
    final previous = state.valueOrNull;
    _attempt = now();
    updating = true;
    warning = null;
    if (showLoadingDuringRefresh) {
      state = AsyncLoading<T>().copyWithPrevious(state);
    }
    try {
      final next = await _fetchAndPersist(revision, _mutationVersion);
      if (isCurrent(revision)) {
        updating = false;
        state = AsyncData(next);
        if (!automatic) {
          _recordManualOutcome(isError: false, message: null);
        }
      }
    } catch (e, st) {
      if (!isCurrent(revision)) return;
      updating = false;
      warning = formatError(e);
      if (!automatic) {
        _recordManualOutcome(isError: true, message: warning ?? '刷新失败，请稍后重试');
      }
      DateTime? nextBackoff;
      final runtime = _runtimeOrNull();
      if (automatic && runtime != null) {
        runtime.consecutiveAutoFailures++;
        final delay = CachePolicy.autoFailureBackoff(
          runtime.consecutiveAutoFailures,
        );
        if (delay > Duration.zero) {
          nextBackoff = now().add(delay);
          runtime.backoffUntil = nextBackoff;
        }
      }
      ref
          .read(cacheTelemetryProvider)
          .recordFetchFailure(domain, at: now(), backoffUntil: nextBackoff);
      state = previous == null ? AsyncError(e, st) : AsyncData(previous);
    }
  }

  Future<void> _commit(
    int revision,
    int version,
    IdentityScope owner,
    T value,
    DateTime stamp,
  ) async {
    final previous = _writing;
    if (previous != null) await previous;
    if (!isCurrent(revision) || version != _mutationVersion) {
      throw StateError('缓存已失效');
    }
    final write = RemoteCacheBarrier.commit(
      _epoch,
      () => writeCache(revision, owner, value, stamp),
    );
    final tail = _writing = write.catchError((Object _) {});
    try {
      await write;
    } finally {
      if (identical(_writing, tail)) _writing = null;
    }
    if (!isCurrent(revision) || version != _mutationVersion) {
      throw StateError('缓存已失效');
    }
  }

  Future<T> _fetchAndPersist(int revision, int version) async {
    final startedAt = now();
    final currentIdentity = _identity;
    final next = await fetchRemote(revision, currentIdentity);
    if (!isCurrent(revision)) throw StateError('账号已切换');

    final stamp = now();
    await _commit(revision, version, currentIdentity, next, stamp);
    if (!isCurrent(revision)) throw StateError('账号已切换');

    fetchedAt = stamp;
    final runtime = _runtimeOrNull();
    final newHash = CacheRuntimeState.normalizeHash(computeContentHash(next));
    final prevHash = runtime?.lastContentHash;
    final unchanged =
        newHash != null && prevHash != null && newHash == prevHash;
    if (runtime != null) {
      runtime.lastContentHash = newHash;
      if (unchanged) {
        runtime.unchangedStreak++;
      } else {
        runtime.unchangedStreak = 0;
      }
      runtime.consecutiveAutoFailures = 0;
      runtime.backoffUntil = null;
    }

    final latencyMs = stamp.difference(startedAt).inMilliseconds;
    ref
        .read(cacheTelemetryProvider)
        .recordFetchSuccess(
          domain,
          at: stamp,
          latencyMs: latencyMs < 0 ? 0 : latencyMs,
          unchanged: unchanged,
        );
    onCacheWritten(currentIdentity, next, stamp);
    return next;
  }

  /// Persists and publishes an updated snapshot produced outside [refresh]
  /// (e.g., pagination load-more).
  @protected
  Future<void> publishUpdatedSnapshot(
    int revision,
    T value,
    DateTime stamp,
  ) async {
    if (!isCurrent(revision)) throw StateError('账号已切换');
    await _commit(revision, _mutationVersion, _identity, value, stamp);
    if (!isCurrent(revision)) throw StateError('账号已切换');
    fetchedAt = stamp;
    _runtimeOrNull()?.lastContentHash = computeContentHash(value);
    onCacheWritten(_identity, value, stamp);
    state = AsyncData(value);
  }
}
