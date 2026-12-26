import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';
import 'package:xmu_hub/core/cache/cache_registry.dart';
import 'package:xmu_hub/core/network/campus_failure.dart';

/// A complete snapshot occupies one account-scoped preference key.
/// Capture the epoch before starting remote work, including any read/merge.
final class ScopedSnapshotStore<T extends Object> {
  const ScopedSnapshotStore(
    this.key, {
    required this.decode,
    required this.encode,
    this.maxBytes,
  });

  static ScopedSnapshotStore<Map<String, dynamic>> jsonObject(String key) =>
      ScopedSnapshotStore(
        key,
        decode: (raw) => raw as Map<String, dynamic>,
        encode: (map) => map,
      );

  final String key;
  final T Function(Object? json) decode;
  final Object Function(T value) encode;
  final int? maxBytes;

  static int captureWriteEpoch() =>
      RemoteCacheBarrier.clearing ? -1 : RemoteCacheBarrier.clearEpoch;

  bool _fits(String raw) {
    final limit = maxBytes;
    return limit == null ||
        (raw.length <= limit && utf8.encode(raw).length <= limit);
  }

  // SharedPreferences exposes optimistic writes immediately. Serialize per
  // key across store instances so readers never observe a pending mutation.
  static final _tails = <String, Future<void>>{};

  Future<R> _serial<R>(Future<R> Function() action) {
    final previous = _tails[key] ?? Future<void>.value();
    final result = previous.then((_) => action());
    final tail = result.then<void>((_) {}, onError: (Object _) {});
    _tails[key] = tail;
    return result.whenComplete(() {
      if (identical(_tails[key], tail)) _tails.remove(key);
    });
  }

  Future<T?> read() {
    final epoch = captureWriteEpoch();
    return _serial<T?>(() async {
      final prefs = await _preferences();
      if (!RemoteCacheBarrier.current(epoch)) return null;
      final raw = prefs.get(key);
      if (raw is! String || raw.isEmpty || !_fits(raw)) return null;
      try {
        return decode(jsonDecode(raw));
      } catch (_) {
        // Invalid syntax, type or schema is a miss. Never delete a newer value.
        return null;
      }
    });
  }

  Future<bool> write(
    T value, {
    required int clearEpoch,
    bool Function()? isCurrent,
  }) async {
    if (!RemoteCacheBarrier.current(clearEpoch)) return false;
    final raw = jsonEncode(encode(value));
    if (!_fits(raw)) return false;
    return _commit(clearEpoch, (prefs) => prefs.setString(key, raw), isCurrent);
  }

  Future<bool> remove({required int clearEpoch}) =>
      _commit(clearEpoch, (prefs) => prefs.remove(key));

  Future<SharedPreferences> _preferences() async {
    try {
      return await SharedPreferences.getInstance();
    } catch (_) {
      throw const CampusStorageFailure();
    }
  }

  Future<bool> _commit(
    int epoch,
    Future<bool> Function(SharedPreferences) mutate, [
    bool Function()? isCurrent,
  ]) => _serial(() async {
    if (!RemoteCacheBarrier.current(epoch)) return false;
    final prefs = await _preferences();
    if (!RemoteCacheBarrier.current(epoch)) return false;
    if (isCurrent != null && !isCurrent()) return false;
    await RemoteCacheBarrier.commit(epoch, () async {
      try {
        if (await mutate(prefs)) return;
      } catch (_) {
        // Preferences updates its in-memory copy before persistence succeeds.
      }
      try {
        await prefs.reload();
      } catch (_) {
        // Preserve the storage failure even if the backend is unavailable.
      }
      throw const CampusStorageFailure();
    });
    return RemoteCacheBarrier.current(epoch);
  });
}
