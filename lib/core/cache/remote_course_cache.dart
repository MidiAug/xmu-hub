import 'package:shared_preferences/shared_preferences.dart';
import 'package:xmu_hub/core/cache/cache_registry.dart';
import 'package:xmu_hub/core/storage/json_disk_cache.dart';

/// Remote snapshots only. Hand-entered meetings, term dates and places survive.
Future<void> clearRemoteCourseCache({Future<void> Function()? beforeDelete}) =>
    RemoteCacheBarrier.clear(() async {
      await beforeDelete?.call();
      final prefs = await SharedPreferences.getInstance();
      final prefixes = {
        ...CacheRegistry.allRemoteDiskPrefixes,
        JsonDiskCache.keyPrefix,
      };
      // Legacy list writers do not all participate in the SWR commit queue.
      // Re-enumerate after asynchronous removals to catch newly inserted keys.
      while (true) {
        final keys = prefs
            .getKeys()
            .where((key) => prefixes.any(key.startsWith))
            .toList();
        if (keys.isEmpty) return;
        for (final key in keys) {
          if (!await prefs.remove(key)) throw StateError('缓存删除失败');
        }
      }
    });
