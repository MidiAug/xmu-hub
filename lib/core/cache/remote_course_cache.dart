import 'package:shared_preferences/shared_preferences.dart';
import 'package:xmu_rollcall/core/cache/cache_registry.dart';
import 'package:xmu_rollcall/core/storage/json_disk_cache.dart';

/// Remote snapshots only. Hand-entered meetings, term dates and places survive.
Future<void> clearRemoteCourseCache() async {
  await JsonDiskCache.clearAll();
  final prefs = await SharedPreferences.getInstance();
  final prefixes = CacheRegistry.allRemoteDiskPrefixes;
  final keys =
      prefs.getKeys().where((key) => prefixes.any(key.startsWith)).toList()
        ..sort();
  for (final key in keys) {
    await prefs.remove(key);
  }
}
