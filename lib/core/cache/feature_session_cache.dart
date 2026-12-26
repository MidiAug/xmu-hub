import 'dart:async';
import 'dart:collection';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:xmu_hub/core/cache/cache_invalidation.dart';
import 'package:xmu_hub/core/cache/cache_policy.dart';
import 'package:xmu_hub/core/cache/cache_registry.dart';
import 'package:xmu_hub/core/identity/identity_scope.dart';

class FeatureCacheEntry<T> {
  const FeatureCacheEntry(this.data, this.fetchedAt);

  final T data;
  final DateTime fetchedAt;
}

/// Identity-scoped in-memory SWR + LRU + Singleflight cache for feature
/// subpages and directories.
class FeatureSessionCache {
  FeatureSessionCache({
    this.maxEntries = 128,
    DateTime Function()? now,
    this.telemetry,
  }) : _now = now ?? DateTime.now;

  final int maxEntries;
  final DateTime Function() _now;
  final CacheTelemetry? telemetry;

  // LinkedHashMap preserves insertion order so re-inserting on read implements LRU.
  final LinkedHashMap<String, FeatureCacheEntry<Object?>> _entries =
      LinkedHashMap<String, FeatureCacheEntry<Object?>>();
  final Map<String, Future<Object?>> _inFlight = {};
  int _epoch = RemoteCacheBarrier.clearEpoch;

  void _syncEpoch() {
    if (!RemoteCacheBarrier.current(_epoch)) {
      clear();
      _epoch = RemoteCacheBarrier.clearEpoch;
    }
  }

  int get length {
    _syncEpoch();
    return _entries.length;
  }

  FeatureCacheEntry<T>? get<T>(String key) {
    _syncEpoch();
    final entry = _entries[key];
    if (entry == null) return null;
    final data = entry.data;
    if (data is T) {
      // Touch key to mark most recently used.
      _entries.remove(key);
      _entries[key] = entry;
      return FeatureCacheEntry<T>(data, entry.fetchedAt);
    }
    return null;
  }

  bool isFresh(String key, Duration ttl) {
    _syncEpoch();
    final entry = _entries[key];
    if (entry == null) return false;
    final age = _now().difference(entry.fetchedAt);
    if (age.isNegative) return true;
    return age < ttl;
  }

  void put<T>(String key, T data) {
    _syncEpoch();
    if (RemoteCacheBarrier.clearing) return;
    _entries.remove(key);
    _entries[key] = FeatureCacheEntry<Object?>(data, _now());
    while (_entries.length > maxEntries && _entries.isNotEmpty) {
      _entries.remove(_entries.keys.first);
    }
  }

  /// Coalesces concurrent fetches for [key], serves fresh cached values, and
  /// throttles repeated [forceRefresh] calls within [manualCooldown]
  /// (default [CachePolicy.manualThrottle], 15s) unless [bypassThrottle] is
  /// true.
  Future<T> getOrFetch<T>(
    String key, {
    required Duration ttl,
    required Future<T> Function() fetch,
    bool forceRefresh = false,
    bool bypassThrottle = false,
    Duration manualCooldown = CachePolicy.manualThrottle,
  }) {
    if (RemoteCacheBarrier.clearing) return Future<T>.sync(fetch);
    _syncEpoch();
    if (!forceRefresh && isFresh(key, ttl)) {
      final hit = get<T>(key);
      if (hit != null) {
        telemetry?.recordHit(CacheDomain.subpageSession);
        return Future<T>.value(hit.data);
      }
    }

    if (forceRefresh &&
        !bypassThrottle &&
        manualCooldown > Duration.zero &&
        isFresh(key, manualCooldown)) {
      final hit = get<T>(key);
      if (hit != null) {
        telemetry?.recordThrottled(CacheDomain.subpageSession);
        return Future<T>.value(hit.data);
      }
    }

    final existing = _inFlight[key];
    if (existing != null) {
      telemetry?.recordCoalesced(CacheDomain.subpageSession);
      return existing.then((v) => v as T);
    }

    // The unique future is the key's version. Detaching it revokes only
    // that writer, even if the same key is fetched again immediately.
    final epoch = _epoch;
    final resultFuture = Completer<T>();
    final future = resultFuture.future;
    _inFlight[key] = future;
    bool current() =>
        identical(_inFlight[key], future) && RemoteCacheBarrier.current(epoch);
    resultFuture.complete(() async {
      final startedAt = _now();
      try {
        final result = await fetch();
        if (current()) {
          put<T>(key, result);
          final stamp = _now();
          final ms = stamp.difference(startedAt).inMilliseconds;
          telemetry?.recordFetchSuccess(
            CacheDomain.subpageSession,
            at: stamp,
            latencyMs: ms < 0 ? 0 : ms,
          );
        }
        return result;
      } catch (e) {
        if (current()) {
          telemetry?.recordFetchFailure(CacheDomain.subpageSession, at: _now());
        }
        rethrow;
      } finally {
        if (identical(_inFlight[key], future)) {
          final _ = _inFlight.remove(key);
        }
      }
    }());
    return future;
  }

  void invalidate(String key) {
    _entries.remove(key);
    final _ = _inFlight.remove(key);
  }

  void invalidatePrefix(String prefix) {
    _inFlight.removeWhere((k, _) => k.startsWith(prefix));
    _entries.removeWhere((k, _) => k.startsWith(prefix));
  }

  void clear() {
    _entries.clear();
    _inFlight.clear();
  }
}

Provider<FeatureSessionCache> createFeatureSessionCacheProvider(
  Provider<IdentityScope> identityScopeProvider,
) => Provider<FeatureSessionCache>((ref) {
  ref.watch(identityScopeProvider);
  final cache = FeatureSessionCache(
    now: ref.read(cacheClockProvider),
    telemetry: ref.read(cacheTelemetryProvider),
  );
  final bus = ref.read(cacheInvalidationBusProvider);
  final sub = bus.streamFor(CacheDomain.subpageSession).listen((event) {
    if (!event.refreshActive) {
      cache.clear();
    } else if (event.scopeKey != null) {
      cache.invalidatePrefix(event.scopeKey!);
    }
  });
  ref.onDispose(() {
    unawaited(sub.cancel());
    cache.clear();
  });
  return cache;
});
