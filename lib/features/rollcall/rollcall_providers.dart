import 'dart:async';
import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:xmu_hub/core/cache/session_memory.dart';
import 'package:xmu_hub/core/logging/app_log.dart';
import 'package:xmu_hub/core/network/request_failure.dart';
import 'package:xmu_hub/core/storage/json_disk_cache.dart';
import 'package:xmu_hub/features/auth/auth_controller.dart';
import 'package:xmu_hub/features/monitor/detection_window.dart';
import 'package:xmu_hub/features/monitor/detection_window_provider.dart';
import 'package:xmu_hub/features/monitor/detection_window_store.dart';
import 'package:xmu_hub/features/rollcall/active_rollcall_cache.dart';
import 'package:xmu_hub/features/rollcall/course_history_provider.dart';
import 'package:xmu_hub/features/rollcall/rollcall_account.dart';
import 'package:xmu_hub/features/rollcall/rollcall_models.dart';
import 'package:xmu_hub/features/rollcall/rollcall_repository_providers.dart';
import 'package:xmu_hub/features/schedule/academic_schedule.dart';
import 'package:xmu_hub/features/schedule/schedule_detection.dart';

export 'package:xmu_hub/core/cache/session_memory.dart'
    show seenInProgressCourseIdsProvider;
export 'package:xmu_hub/features/rollcall/rollcall_repository_providers.dart';
export 'course_history_provider.dart';
export 'session_prior_provider.dart';

final activeRollcallClockProvider = Provider<DateTime Function()>(
  (ref) => DateTime.now,
);

enum RollcallRefreshResult { fetched, throttled, failed }

/// Family: `null` = owner active list; otherwise that assist userId.
final activeRollcallsProvider =
    AsyncNotifierProvider.family<
      ActiveRollcallsNotifier,
      List<RollcallItem>,
      int?
    >(ActiveRollcallsNotifier.new);

class ActiveRollcallsNotifier
    extends FamilyAsyncNotifier<List<RollcallItem>, int?> {
  static const manualRefreshCooldown = Duration(seconds: 2);

  int? _boundOwnerUserId;
  int _revision = 0;
  CancelToken? _requestToken;
  Future<RollcallRefreshResult>? _refreshing;
  String? _codeCacheKey;
  final _numberCodes = <int, String>{};
  final _observedActivityStates = <int, String>{};
  int _codeRevision = 0;
  int _queuedCodeRevision = 0;
  Future<void> _codeWrites = Future.value();
  Future<void> _activeWrites = Future.value();
  DateTime? _lastAppearCheckAt;
  DateTime? _lastManualRefreshAt;
  DateTime? lastUpdatedAt;
  String? get _activeCacheKey => _boundOwnerUserId == null
      ? null
      : 'active_rollcalls_${_boundOwnerUserId}_${arg ?? _boundOwnerUserId}';

  @override
  Future<List<RollcallItem>> build(int? assistUserId) async {
    final epoch = JsonDiskCache.captureWriteEpoch();
    final revision = ++_revision;
    ref.onDispose(() {
      _revision++;
      _requestToken?.cancel('页面已关闭');
    });
    ref.watch(
      authControllerProvider.select((s) => (s.isSignedIn, s.profile?.id)),
    );
    final auth = ref.read(authControllerProvider);
    if (_boundOwnerUserId != auth.profile?.id || !auth.isSignedIn) {
      _observedActivityStates.clear();
    }
    if (!auth.isSignedIn || auth.profile == null || auth.profile!.id == 0) {
      _boundOwnerUserId = null;
      _codeCacheKey = null;
      _numberCodes.clear();
      _queuedCodeRevision = ++_codeRevision;
      lastUpdatedAt = null;
      _lastAppearCheckAt = null;
      _lastManualRefreshAt = null;
      return const [];
    }
    final previous = _boundOwnerUserId == auth.profile!.id
        ? state.valueOrNull ?? const <RollcallItem>[]
        : const <RollcallItem>[];
    _boundOwnerUserId = auth.profile!.id;
    final now = ref.read(activeRollcallClockProvider)();
    final disk = await JsonDiskCache.readList(_activeCacheKey!);
    if (revision != _revision) return state.valueOrNull ?? const [];
    final cached = restoreActiveRollcalls(disk, now);
    final cacheKey =
        'number_codes_${auth.profile!.id}_${assistUserId ?? auth.profile!.id}';
    Future<void>? restoreCodes;
    if (_codeCacheKey != cacheKey) {
      _codeCacheKey = cacheKey;
      _numberCodes.clear();
      _queuedCodeRevision = ++_codeRevision;
      restoreCodes = _restoreNumberCodes(cacheKey);
    }
    // Restore before enrichment so signed activities can reuse persisted codes
    // without querying their details again on every launch or refresh.
    await restoreCodes;
    if (revision != _revision) return state.valueOrNull ?? const [];
    await ref.read(detectionWindowProvider.notifier).ready;
    if (revision != _revision) return state.valueOrNull ?? const [];
    final window =
        ref.read(detectionWindowProvider) ??
        await DetectionWindowStore.read(
          uid: arg ?? _boundOwnerUserId,
          ownerId: _boundOwnerUserId,
        );
    if (revision != _revision) return state.valueOrNull ?? const [];
    if (!window.allows(ref.read(activeRollcallClockProvider)())) {
      lastUpdatedAt = disk?.fetchedAt;
      return _retainNumberCodes(cached.isNotEmpty ? cached : previous, epoch);
    }
    final scheduleWindow = await readScheduleDetectionWindow(
      arg ?? _boundOwnerUserId,
    );
    if (revision != _revision) return state.valueOrNull ?? const [];
    if (scheduleWindow.intervals != null) {
      lastUpdatedAt = disk?.fetchedAt;
      return _retainNumberCodes(cached.isNotEmpty ? cached : previous, epoch);
    }
    _lastAppearCheckAt = now;
    if (cached.isNotEmpty) {
      lastUpdatedAt = disk!.fetchedAt;
      unawaited(
        Future<void>(() async {
          if (revision == _revision) await refresh(manual: false);
        }),
      );
      return _retainNumberCodes(cached, epoch);
    }
    final token = _requestToken = CancelToken();
    try {
      final items = await ref
          .read(rollcallRepositoryForProvider(assistUserId))
          .fetchActiveEnriched(
            cancelToken: token,
            cachedNumberCodes: Map.unmodifiable(_numberCodes),
          );
      if (revision != _revision) return state.valueOrNull ?? const [];
      lastUpdatedAt = ref.read(activeRollcallClockProvider)();
      _noteSeenCourses(items);
      final merged = mergeActiveRollcalls(
        previous,
        _retainNumberCodes(items, epoch),
      );
      _persistActive(merged, epoch);
      return merged;
    } on DetectionWindowClosed {
      if (revision != _revision) return state.valueOrNull ?? const [];
      return previous;
    } catch (_) {
      if (revision != _revision) return state.valueOrNull ?? const [];
      rethrow;
    }
  }

  void _persistActive(List<RollcallItem> items, int epoch) {
    final key = _activeCacheKey;
    final uid = arg ?? _boundOwnerUserId;
    final revision = _revision;
    final at = lastUpdatedAt ?? ref.read(activeRollcallClockProvider)();
    if (key == null || uid == null) return;
    _activeWrites = _activeWrites
        .then((_) async {
          final catalog = await readAcademicCatalog(uid);
          if (revision != _revision) return;
          await JsonDiskCache.writeList(
            key,
            cacheActiveRollcalls(items, catalog, at),
            fetchedAt: at,
            clearEpoch: epoch,
          );
        })
        .catchError((Object error) {
          AppLog.d(
            'persist active rollcalls failed: ${error.runtimeType}',
            tag: 'rollcall.active_cache',
          );
        });
  }

  /// Short entry cooldown; a cached form is shown only in its original class.
  Future<void> ensureFreshOnAppear() async {
    try {
      await future;
    } catch (error) {
      // Initial build failure is already surfaced via provider state; still
      // allow appear-triggered recovery refresh below.
      AppLog.d(
        'ensureFreshOnAppear ignored initial build error: ${error.runtimeType}',
        tag: 'rollcall.active',
      );
    }
    if (_boundOwnerUserId == null) return;
    final now = ref.read(activeRollcallClockProvider)();
    if (_lastAppearCheckAt != null &&
        now.difference(_lastAppearCheckAt!) < const Duration(seconds: 30)) {
      return;
    }
    _lastAppearCheckAt = now;
    final revision = _revision;
    final previous = state.valueOrNull;
    if (previous != null && lastUpdatedAt != null) {
      final catalog = await readAcademicCatalog(arg ?? _boundOwnerUserId!);
      if (revision != _revision) return;
      state = AsyncData(
        restoreActiveRollcalls(
          DiskCacheSnapshot(
            fetchedAt: lastUpdatedAt!,
            items: cacheActiveRollcalls(previous, catalog, lastUpdatedAt!),
          ),
          now,
        ),
      );
    }
    final window = await readScheduleDetectionWindow(arg ?? _boundOwnerUserId);
    if (revision != _revision || window.intervals != null) return;
    await refresh(manual: false);
  }

  Future<void> _restoreNumberCodes(String key) async {
    try {
      final cached = await JsonDiskCache.readList(key);
      if (key != _codeCacheKey ||
          cached == null ||
          !cached.isFresh(const Duration(days: 7))) {
        AppLog.event(
          'rollcall.code_cache.restore',
          fields: {
            'cacheKey': key,
            'count': 0,
            'reason': cached == null ? 'missing' : 'expired_or_superseded',
          },
        );
        return;
      }
      for (final entry in cached.items) {
        final id = entry['id'];
        final code = entry['code'];
        if (id is int && code is String && code.isNotEmpty) {
          _numberCodes.putIfAbsent(id, () => code);
        }
      }
      AppLog.event(
        'rollcall.code_cache.restore',
        fields: {
          'cacheKey': key,
          'count': _numberCodes.length,
          'reason': 'restored',
        },
      );
    } catch (error) {
      AppLog.event(
        'rollcall.code_cache.error',
        level: 'W',
        fields: {
          'cacheKey': key,
          'operation': 'read',
          'errorType': error.runtimeType.toString(),
        },
      );
      // Cache failures must not prevent fetching the current activities.
    }
  }

  List<RollcallItem> _retainNumberCodes(List<RollcallItem> items, int epoch) {
    var changed = false;
    final result = [
      for (final item in items)
        if (item.isNumber &&
            item.numberCode?.isNotEmpty != true &&
            _numberCodes.containsKey(item.rollcallId))
          item.copyWith(
            numberCode: _numberCodes[item.rollcallId],
            clearNumberCodeError: true,
          )
        else
          item,
    ];
    for (final item in result) {
      final code = item.numberCode;
      if (item.isNumber &&
          code != null &&
          code.isNotEmpty &&
          _numberCodes[item.rollcallId] != code) {
        _numberCodes.remove(item.rollcallId);
        _numberCodes[item.rollcallId] = code;
        changed = true;
      }
    }
    while (_numberCodes.length > 100) {
      _numberCodes.remove(_numberCodes.keys.first);
    }
    final key = _codeCacheKey;
    if (changed) _codeRevision++;
    if (_codeRevision != _queuedCodeRevision && key != null) {
      final version = _queuedCodeRevision = _codeRevision;
      final entries = [
        for (final e in _numberCodes.entries) {'id': e.key, 'code': e.value},
      ];
      _codeWrites = _codeWrites
          .then((_) async {
            final saved = await JsonDiskCache.writeList(
              key,
              entries,
              clearEpoch: epoch,
            );
            if (!saved) return;
            AppLog.event(
              'rollcall.code_cache.write',
              fields: {
                'cacheKey': key,
                'count': entries.length,
                'rollcallIds': entries.take(20).map((e) => e['id']).toList(),
              },
            );
          })
          .catchError((Object error) {
            // A later refresh can retry a failed disk write even when the
            // number itself is unchanged. Do not overwrite a newer queue gate.
            if (_codeCacheKey == key && _queuedCodeRevision == version) {
              _queuedCodeRevision = version - 1;
            }
            AppLog.event(
              'rollcall.code_cache.error',
              level: 'W',
              fields: {
                'cacheKey': key,
                'operation': 'write',
                'errorType': error.runtimeType.toString(),
              },
            );
          });
    }
    return result;
  }

  void _noteSeenCourses(List<RollcallItem> items) {
    final ids = <String>{
      for (final i in items)
        if ((i.courseId ?? '').trim().isNotEmpty &&
            _observedActivityStates[i.rollcallId] !=
                '${i.courseId}:${i.status}:${i.isExpired}')
          i.courseId!.trim(),
    };
    for (final item in items) {
      _observedActivityStates[item.rollcallId] =
          '${item.courseId}:${item.status}:${item.isExpired}';
    }
    if (ids.isEmpty) return;
    final prev = ref.read(
      (arg == null
          ? seenInProgressCourseIdsProvider
          : importedSeenCourseIdsProvider(arg!)),
    );
    ref
        .read(
          (arg == null
                  ? seenInProgressCourseIdsProvider
                  : importedSeenCourseIdsProvider(arg!))
              .notifier,
        )
        .state = {
      ...prev,
      ...ids,
    };
  }

  Future<void> refresh({bool manual = true}) async {
    if (manual) {
      await refreshManual();
      return;
    }
    if (_refreshing != null) {
      await _refreshing!;
      return;
    }
    final future = _refresh(manual: false);
    _refreshing = future;
    await future.whenComplete(() {
      if (identical(_refreshing, future)) _refreshing = null;
    });
  }

  /// Manual user-triggered refresh: bypasses detection & schedule windows,
  /// deduplicates in-flight requests, and enforces a short anti-spam cooldown.
  Future<RollcallRefreshResult> refreshManual() {
    if (_refreshing != null) return _refreshing!;
    final now = ref.read(activeRollcallClockProvider)();
    final lastManual = _lastManualRefreshAt;
    if (lastManual != null) {
      final elapsed = now.difference(lastManual);
      if (!elapsed.isNegative && elapsed < manualRefreshCooldown) {
        return Future.value(RollcallRefreshResult.throttled);
      }
    }
    final future = _refresh(manual: true);
    _refreshing = future;
    return future.whenComplete(() {
      if (identical(_refreshing, future)) _refreshing = null;
    });
  }

  Future<RollcallRefreshResult> _refresh({required bool manual}) async {
    final epoch = JsonDiskCache.captureWriteEpoch();
    final beforeLoad = _revision;
    if (!manual) {
      await ref.read(detectionWindowProvider.notifier).ready;
      if (beforeLoad != _revision) return RollcallRefreshResult.throttled;
      final window =
          ref.read(detectionWindowProvider) ??
          await DetectionWindowStore.read(
            uid: arg ?? _boundOwnerUserId,
            ownerId: _boundOwnerUserId,
          );
      if (beforeLoad != _revision) return RollcallRefreshResult.throttled;
      if (!window.allows(ref.read(activeRollcallClockProvider)())) {
        return RollcallRefreshResult.throttled;
      }
    }
    final revision = ++_revision;
    _requestToken?.cancel('刷新已替换');
    final token = _requestToken = CancelToken();
    final previous = state.valueOrNull;
    _lastAppearCheckAt = ref.read(activeRollcallClockProvider)();
    if (previous != null) {
      state = const AsyncLoading<List<RollcallItem>>().copyWithPrevious(
        AsyncData(previous),
      );
    }
    final started = DateTime.now();
    final ownerUid = _boundOwnerUserId;
    AppLog.event(
      'rollcall.list.refresh',
      fields: {
        'session': arg == null ? 'owner' : 'assist',
        if (arg != null) 'assistUserId': arg,
      },
    );
    final next = await AsyncValue.guard(
      () => ref
          .read(rollcallRepositoryForProvider(arg))
          .fetchActiveEnriched(
            manual: manual,
            cancelToken: token,
            cachedNumberCodes: Map.unmodifiable(_numberCodes),
          ),
    );
    if (revision != _revision) return RollcallRefreshResult.failed;
    // Write-back guard for owner live list.
    if (arg == null &&
        ownerUid != null &&
        ref.read(authControllerProvider).profile?.id != ownerUid) {
      return RollcallRefreshResult.failed;
    }
    final ms = DateTime.now().difference(started).inMilliseconds;
    if (next.error is DetectionWindowClosed) {
      state = AsyncData(previous ?? const []);
      return RollcallRefreshResult.throttled;
    }
    if (!next.hasValue) {
      AppLog.event(
        'rollcall.list.refresh',
        level: 'W',
        fields: {
          'ok': false,
          'durationMs': ms,
          'errorType': next.error?.runtimeType.toString() ?? 'unknown',
          'session': arg == null ? 'owner' : 'assist',
        },
      );
      state = previous == null
          ? next
          : next.copyWithPrevious(AsyncData(previous));
      if (arg == null && isSessionExpired(next.error)) {
        ref.read(authControllerProvider.notifier).expireSession();
      }
      return RollcallRefreshResult.failed;
    }
    final incoming = _retainNumberCodes(next.requireValue, epoch);
    final completedAt = ref.read(activeRollcallClockProvider)();
    lastUpdatedAt = completedAt;
    if (manual) {
      _lastManualRefreshAt = completedAt;
    }
    _noteSeenCourses(incoming);
    final typeCounts = <String, int>{};
    final statusCounts = <String, int>{};
    final ids = <int>[];
    for (final item in incoming) {
      final t = item.type.name;
      typeCounts[t] = (typeCounts[t] ?? 0) + 1;
      final st = item.status.isEmpty ? '(empty)' : item.status;
      statusCounts[st] = (statusCounts[st] ?? 0) + 1;
      if (ids.length < 20) ids.add(item.rollcallId);
    }
    final hasUnknown = (typeCounts['unknown'] ?? 0) > 0;
    AppLog.event(
      'rollcall.list.refresh',
      level: hasUnknown ? 'W' : 'I',
      fields: {
        'ok': true,
        'count': incoming.length,
        'durationMs': ms,
        'session': arg == null ? 'owner' : 'assist',
        'typeCounts': typeCounts,
        'statusCounts': statusCounts,
        'ids': ids,
        if (hasUnknown) 'hasUnknownType': true,
      },
    );
    if (previous == null) {
      state = AsyncData(incoming);
      _persistActive(incoming, epoch);
      return RollcallRefreshResult.fetched;
    }
    state = AsyncData(mergeActiveRollcalls(previous, incoming));
    _persistActive(state.requireValue, epoch);
    return RollcallRefreshResult.fetched;
  }

  /// Publish discovery or local answer results; only a fetched snapshot advances
  /// the server-check timestamp. Attendance updates must not look like discovery.
  void applyMonitorItems(List<RollcallItem> items, {DateTime? fetchedAt}) {
    final epoch = JsonDiskCache.captureWriteEpoch();
    final revision = ++_revision;
    final ownerUid = _boundOwnerUserId;
    _requestToken?.cancel('已收到更新的检测结果');
    final token = _requestToken = CancelToken();
    final incoming = mergeActiveRollcalls(
      state.valueOrNull ?? const [],
      _retainNumberCodes(items, epoch),
    );
    if (fetchedAt != null) {
      lastUpdatedAt = fetchedAt;
      _lastAppearCheckAt = fetchedAt;
    }
    _noteSeenCourses(incoming);
    state = AsyncData(
      mergeActiveRollcalls(state.valueOrNull ?? const [], incoming),
    );
    AppLog.event(
      'rollcall.monitor_snapshot.applied',
      fields: {
        'session': arg == null ? 'owner' : 'assist',
        'count': incoming.length,
        'numberCodes': incoming
            .where((i) => i.isNumber && i.numberCode?.isNotEmpty == true)
            .length,
        'source': fetchedAt == null ? 'answer_feedback' : 'discovery',
        'rollcallIds': incoming.take(20).map((i) => i.rollcallId).toList(),
        if (fetchedAt != null) 'fetchedAt': fetchedAt.toUtc().toIso8601String(),
      },
    );
    _persistActive(state.requireValue, epoch);
    if (!incoming.any(
      (i) => i.isNumber && !i.isExpired && i.numberCode?.isNotEmpty != true,
    )) {
      return;
    }
    unawaited(() async {
      try {
        final enriched = await ref
            .read(rollcallRepositoryForProvider(arg))
            .enrichActive(incoming, cancelToken: token);
        if (revision != _revision ||
            ref.read(authControllerProvider).profile?.id != ownerUid) {
          return;
        }
        state = AsyncData(
          mergeActiveRollcalls(
            state.valueOrNull ?? const [],
            _retainNumberCodes(enriched, epoch),
          ),
        );
        _persistActive(state.requireValue, epoch);
      } catch (_) {
        // A superseding snapshot cancels enrichment without replacing newer data.
      }
    }());
  }

  void patchItem(RollcallItem updated) {
    final epoch = JsonDiskCache.captureWriteEpoch();
    final current = state.valueOrNull;
    if (current == null) return;
    _noteSeenCourses([updated]);
    state = AsyncData(
      _retainNumberCodes([
        for (final item in current)
          if (item.rollcallId == updated.rollcallId) updated else item,
      ], epoch),
    );
    _persistActive(state.requireValue, epoch);
  }

  /// Debug-only: replace owner active list without hitting the network.
  void debugSeed(List<RollcallItem> items) {
    assert(kDebugMode, 'debugSeed is debug-only');
    if (!kDebugMode) return;
    state = AsyncData(List<RollcallItem>.of(items));
  }
}

@visibleForTesting
List<RollcallItem> mergeActiveRollcalls(
  List<RollcallItem> previous,
  List<RollcallItem> incoming,
) {
  bool same(RollcallItem a, RollcallItem b) =>
      a.rollcallId == b.rollcallId &&
      a.courseTitle == b.courseTitle &&
      a.createdByName == b.createdByName &&
      a.departmentName == b.departmentName &&
      a.type == b.type &&
      a.status == b.status &&
      a.rollcallStatus == b.rollcallStatus &&
      a.isExpired == b.isExpired &&
      a.scored == b.scored &&
      a.numberCode == b.numberCode &&
      a.numberCodeError == b.numberCodeError;

  final prevById = {for (final r in previous) r.rollcallId: r};
  RollcallItem retainCode(RollcallItem item) {
    final old = prevById[item.rollcallId];
    if (item.isNumber &&
        old?.isNumber == true &&
        item.numberCode?.isNotEmpty != true &&
        old!.numberCode?.isNotEmpty == true) {
      return item.copyWith(numberCode: old.numberCode);
    }
    return item;
  }

  final merged = <RollcallItem>[
    for (final r in incoming.map(retainCode))
      if (prevById[r.rollcallId] != null && same(prevById[r.rollcallId]!, r))
        prevById[r.rollcallId]!
      else
        r,
  ];

  if (merged.length == previous.length) {
    var allSame = true;
    for (var i = 0; i < merged.length; i++) {
      if (!identical(merged[i], previous[i])) {
        allSame = false;
        break;
      }
    }
    if (allSame) return previous;
  }
  return merged;
}

final historyProvider =
    StateNotifierProvider<HistoryController, List<RollcallHistoryEntry>>((ref) {
      final uid = ref.watch(
        authControllerProvider.select((s) => s.profile?.id),
      );
      return HistoryController(userId: uid);
    });

class HistoryController extends StateNotifier<List<RollcallHistoryEntry>> {
  HistoryController({this.userId, this.migrateLegacy = true})
    : super(const []) {
    _loaded = _load();
  }

  final int? userId;
  final bool migrateLegacy;
  late final Future<void> _loaded;

  static const _legacyKey = 'local_rollcall_history';

  String? get _key {
    final id = userId;
    if (id == null || id == 0) return null;
    return 'local_rollcall_history_$id';
  }

  Future<void> _load() async {
    final key = _key;
    if (key == null) {
      state = const [];
      return;
    }
    final prefs = await SharedPreferences.getInstance();
    if (!mounted) return;
    var raw = prefs.getString(key);
    if (migrateLegacy && (raw == null || raw.isEmpty)) {
      // Migrate legacy global key once.
      final legacy = prefs.getString(_legacyKey);
      if (legacy != null && legacy.isNotEmpty) {
        await prefs.setString(key, legacy);
        await prefs.remove(_legacyKey);
        raw = legacy;
      }
    }
    if (!mounted) return;
    if (raw == null || raw.isEmpty) {
      state = const [];
      return;
    }
    try {
      final list = jsonDecode(raw) as List<dynamic>;
      state = list
          .whereType<Map>()
          .map(
            (e) => RollcallHistoryEntry.fromJson(Map<String, dynamic>.from(e)),
          )
          .toList();
    } catch (error) {
      AppLog.d(
        'failed to decode local rollcall history: ${error.runtimeType}',
        tag: 'rollcall.local_history',
      );
      state = const [];
    }
  }

  Future<void> add(RollcallHistoryEntry entry) async {
    await _loaded;
    if (!mounted) return;
    final key = _key;
    if (key == null) return;
    state = [entry, ...state].take(100).toList();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
      key,
      jsonEncode(state.map((e) => e.toJson()).toList()),
    );
  }

  Future<void> clear() async {
    await _loaded;
    if (!mounted) return;
    state = const [];
    final key = _key;
    if (key == null) return;
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(key);
  }
}

final localHistoryForProvider =
    Provider.family<
      StateNotifierProvider<HistoryController, List<RollcallHistoryEntry>>,
      int?
    >((ref, id) {
      if (id == null) return historyProvider;
      return StateNotifierProvider<
        HistoryController,
        List<RollcallHistoryEntry>
      >((ref) => HistoryController(userId: id, migrateLegacy: false));
    });

final currentLocalHistoryProvider = Provider<List<RollcallHistoryEntry>>((ref) {
  return ref.watch(
    ref.watch(
      localHistoryForProvider(ref.watch(selectedRollcallAccountProvider)),
    ),
  );
});
