import 'package:shared_preferences/shared_preferences.dart';
import 'package:xmu_hub/core/cache/cache_registry.dart';
import 'package:xmu_hub/core/network/campus_failure.dart';
import 'package:xmu_hub/core/storage/scoped_snapshot_store.dart';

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

  static ScopedSnapshotStore<DiskCacheSnapshot> _store(String suffix) =>
      ScopedSnapshotStore(
        key(suffix),
        decode: (json) {
          final map = json as Map<String, dynamic>;
          return DiskCacheSnapshot(
            fetchedAt: DateTime.parse(map['fetchedAt'] as String),
            items: List<Map<String, dynamic>>.from(map['items'] as List),
          );
        },
        encode: (snap) => {
          'fetchedAt': snap.fetchedAt.toIso8601String(),
          'items': snap.items,
        },
      );

  static Future<DiskCacheSnapshot?> readList(String suffix) =>
      _store(suffix).read();

  static int captureWriteEpoch() => ScopedSnapshotStore.captureWriteEpoch();

  /// Pass the epoch captured before fetching when the request outlives a clear.
  static Future<bool> writeList(
    String suffix,
    List<Map<String, dynamic>> items, {
    DateTime? fetchedAt,
    int? clearEpoch,
  }) async {
    try {
      return await _store(suffix).write(
        DiskCacheSnapshot(fetchedAt: fetchedAt ?? DateTime.now(), items: items),
        clearEpoch: clearEpoch ?? captureWriteEpoch(),
      );
    } on CampusStorageFailure {
      throw StateError('Cannot persist list cache');
    }
  }

  static Future<void> remove(String suffix) async {
    await _store(suffix).remove(clearEpoch: captureWriteEpoch());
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
