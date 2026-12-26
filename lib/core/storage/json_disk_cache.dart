import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import 'package:xmu_hub/core/cache/cache_registry.dart';

/// Disk envelope for stale-while-revalidate list caches (research/28).
class DiskCacheSnapshot {
  const DiskCacheSnapshot({required this.fetchedAt, required this.items});

  final DateTime fetchedAt;
  final List<Map<String, dynamic>> items;

  bool isFresh(Duration ttl) {
    final age = DateTime.now().difference(fetchedAt);
    if (age.isNegative) return true;
    return age < ttl;
  }
}

/// Tiny JSON list cache on [SharedPreferences] — no Hive.
///
/// Keys use [keyPrefix]; explicit cache clearing removes them, logout retains them.
abstract final class JsonDiskCache {
  static const keyPrefix = 'swr_v1_';

  static String key(String suffix) => '$keyPrefix$suffix';

  static Future<DiskCacheSnapshot?> readList(String suffix) async {
    final prefs = await SharedPreferences.getInstance();
    try {
      final raw = prefs.getString(key(suffix));
      if (raw == null || raw.isEmpty) return null;
      final decoded = jsonDecode(raw);
      if (decoded is! Map) return null;
      final map = Map<String, dynamic>.from(decoded);
      final at = DateTime.tryParse(map['fetchedAt'] as String? ?? '');
      final itemsRaw = map['items'];
      if (at == null || itemsRaw is! List) return null;
      final items = <Map<String, dynamic>>[];
      for (final row in itemsRaw) {
        // A partial list must not masquerade as a complete successful mirror.
        if (row is! Map) return null;
        items.add(Map<String, dynamic>.from(row));
      }
      return DiskCacheSnapshot(fetchedAt: at, items: items);
    } catch (_) {
      return null;
    }
  }

  /// Requests started during a clear stay invalid even if they finish later.
  /// Barrier epochs are non-negative.
  static int captureWriteEpoch() =>
      RemoteCacheBarrier.clearing ? -1 : RemoteCacheBarrier.clearEpoch;

  /// Pass the epoch captured before fetching when the request outlives a clear.
  static Future<bool> writeList(
    String suffix,
    List<Map<String, dynamic>> items, {
    DateTime? fetchedAt,
    int? clearEpoch,
  }) async {
    final epoch = clearEpoch ?? captureWriteEpoch();
    if (!RemoteCacheBarrier.current(epoch)) return false;
    final prefs = await SharedPreferences.getInstance();
    if (!RemoteCacheBarrier.current(epoch)) return false;
    final envelope = <String, dynamic>{
      'fetchedAt': (fetchedAt ?? DateTime.now()).toIso8601String(),
      'items': items,
    };
    final encoded = jsonEncode(envelope);
    if (!RemoteCacheBarrier.current(epoch)) return false;
    // Clear drains registered writes before deleting keys. Never remove a key
    // after the drain, when it could already belong to the next epoch.
    await RemoteCacheBarrier.commit(epoch, () async {
      if (!await prefs.setString(key(suffix), encoded)) {
        throw StateError('Cannot persist list cache');
      }
    });
    return RemoteCacheBarrier.current(epoch);
  }

  static Future<void> remove(String suffix) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(key(suffix));
  }

  /// Drop all SWR / account-mirror entries (settings「清缓存」).
  ///
  /// Do **not** call on sign-out (R-35: disk mirrors survive logout).
  static Future<void> clearAll() => RemoteCacheBarrier.clear(() async {
    final prefs = await SharedPreferences.getInstance();
    final keys = prefs.getKeys().where((k) => k.startsWith(keyPrefix)).toList();
    for (final k in keys) {
      await prefs.remove(k);
    }
  });
}
