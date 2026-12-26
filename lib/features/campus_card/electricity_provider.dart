import 'package:xmu_hub/app/app_error_state.dart';
import 'dart:async';
import 'package:xmu_hub/core/cache/cache_invalidation.dart';
import 'dart:convert';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:xmu_hub/core/cache/cache_policy.dart';
import 'package:xmu_hub/core/cache/cache_registry.dart';
import 'package:xmu_hub/core/logging/app_log.dart';
import 'package:xmu_hub/features/academic/academic_access.dart';
import 'package:xmu_hub/features/assist/identity_cache.dart';
import 'package:xmu_hub/features/browser/browser_session.dart';
import 'package:xmu_hub/features/student_affairs/student_affairs_providers.dart';
import 'campus_card_models.dart';
import 'electricity_client.dart';
export 'electricity_client.dart';

final xmuxgDormResolverProvider =
    Provider<
      Future<XmuxgDormInfo?> Function(
        int userId,
        Future<bool> Function() isCurrent,
      )
    >((ref) {
      return (userId, isCurrent) async {
        final access = await ref.read(academicIdentityResolverProvider)(userId);
        if (!await isCurrent() || access == null || access.username == null) {
          return null;
        }
        final client = ref.read(studentAffairsClientFactoryProvider)();
        client.identityGuard = () async =>
            await isCurrent() && await access.isCurrent();
        try {
          await client.connect(
            username: access.username!,
            password: access.password,
            sso: access.sso,
          );
          if (!await isCurrent()) return null;
          return await client.fetchPersonalDorm();
        } on StateError {
          rethrow;
        } catch (e) {
          AppLog.event(
            'electricity.dorm.autodetect_failed',
            level: 'W',
            fields: {'errorType': e.runtimeType.toString()},
          );
          return null;
        } finally {
          client.close();
        }
      };
    });

String electricityCacheKey(BrowserIdentity v) =>
    'campus_electricity_v1_${v.ownerId}_${v.userId}';

final electricityClientFactoryProvider = Provider<ElectricityClient Function()>(
  (ref) => ElectricityClient.new,
);

final cachedElectricityProvider =
    FutureProvider.autoDispose<Map<CardElectricRoomKind, ElectricReading>>((
      ref,
    ) async {
      final identity = ref.watch(browserIdentityProvider);
      final p = await SharedPreferences.getInstance();
      try {
        final raw = p.getString(electricityCacheKey(identity));
        if (raw == null) return {};
        final data = cardMap(raw);
        return {
          for (final kind in CardElectricRoomKind.values)
            if (data[kind.name] != null)
              kind: ElectricReading.fromJson(cardMap(data[kind.name])),
        };
      } on FormatException {
        return {};
      }
    });

final electricityProvider =
    AsyncNotifierProvider.autoDispose<
      ElectricityNotifier,
      Map<CardElectricRoomKind, ElectricReading>
    >(ElectricityNotifier.new);

/// Progressive auto-detect state retained in memory for the current session
/// (never persisted). When full auto-resolution cannot uniquely confirm a room,
/// the UI uses these resolved layers so the user only fills the missing level.
class DormAutoDetectProgress {
  const DormAutoDetectProgress({
    this.hint,
    this.areas = const [],
    this.matchedArea,
    this.buildings = const [],
    this.matchedBuilding,
    this.prefilledRoomNumber,
    this.fallbackReason,
  });

  final XmuxgDormInfo? hint;
  final List<CardChoice> areas;
  final CardChoice? matchedArea;
  final List<CardChoice> buildings;
  final CardChoice? matchedBuilding;
  final String? prefilledRoomNumber;
  final String? fallbackReason;
}

class ElectricityNotifier
    extends ScopedSwrNotifier<Map<CardElectricRoomKind, ElectricReading>> {
  // These are user-confirmed destinations, never claimed as school dorm bindings.
  String get _roomsKey =>
      'campus_card_rooms_v1_${identity.ownerId}_${identity.userId}';
  String get _sharedProbeKey =>
      'campus_card_shared_probe_v1_${identity.ownerId}_${identity.userId}';

  Future<Map<CardElectricRoomKind, CardElectricRoom>>
  savedElectricRooms() async {
    final revision = currentRevision;
    final prefs = await SharedPreferences.getInstance();
    if (!isCurrent(revision)) throw StateError('账号已切换');
    final raw = prefs.getString(_roomsKey);
    if (raw == null) return {};
    try {
      final data = cardMap(raw);
      return {
        for (final kind in CardElectricRoomKind.values)
          if (data[kind.name] != null)
            kind: CardElectricRoom.fromJson(cardMap(data[kind.name])),
      };
    } on FormatException {
      return {};
    }
  }

  /// Last read-only dorm hint fetched from xmuxg for the current session
  /// (never persisted; shown on screen only when automatic matching falls back).
  XmuxgDormInfo? lastDormHint;

  /// Progressive partial match state from the most recent auto-detect attempt.
  DormAutoDetectProgress? lastAutoDetect;

  /// Best-effort read-only discovery of the signed-in student's dorm via
  /// xmuxg (IDS) and immediate verification against elec.xmu.edu.cn.
  /// Preserves every uniquely resolved layer on partial fallback.
  Future<CardElectricRoom?> autoDetectPersonalRoom() async {
    final revision = currentRevision;
    final uid = identity.userId;
    if (uid == null) return null;
    final existing = await savedElectricRooms();
    if (!isCurrent(revision)) return null;
    if (existing.containsKey(CardElectricRoomKind.personal)) {
      return existing[CardElectricRoomKind.personal];
    }

    lastAutoDetect = null;
    final dorm = await ref.read(xmuxgDormResolverProvider)(
      uid,
      () async => isCurrent(revision),
    );
    if (!isCurrent(revision)) return null;
    lastDormHint = dorm;
    if (dorm == null) {
      AppLog.event(
        'electricity.dorm.autodetect_skip',
        fields: {'step': 'resolver_null'},
      );
      return null;
    }
    final doorNumber = dorm.roomNumber;

    final client = ref.read(electricityClientFactoryProvider)();
    client.identityGuard = () async => isCurrent(revision);
    var step = 'areas';
    var areaChoices = const <CardChoice>[];
    CardChoice? matchedArea;
    var buildingChoices = const <CardChoice>[];
    CardChoice? matchedBuilding;
    try {
      areaChoices = await client.areas();
      if (!isCurrent(revision)) return null;
      step = 'match_area';
      matchedArea = ElectricityClient.matchAreaHint(
        areaChoices,
        campus: dorm.campus,
        area: dorm.area,
        building: dorm.building,
      );
      if (matchedArea == null) {
        lastAutoDetect = DormAutoDetectProgress(
          hint: dorm,
          areas: areaChoices,
          prefilledRoomNumber: doorNumber,
          fallbackReason: '未自动对应到园区，请核对园区与楼栋',
        );
        AppLog.event(
          'electricity.dorm.autodetect_skip',
          fields: {'step': 'area_miss', 'areaCount': areaChoices.length},
        );
        return null;
      }

      step = 'buildings';
      buildingChoices = await client.buildings(matchedArea);
      if (!isCurrent(revision)) return null;
      step = 'match_building';
      try {
        matchedBuilding = ElectricityClient.matchBuilding(
          buildingChoices,
          CardChoice('', dorm.building),
        );
      } on FormatException {
        lastAutoDetect = DormAutoDetectProgress(
          hint: dorm,
          areas: areaChoices,
          matchedArea: matchedArea,
          buildings: buildingChoices,
          prefilledRoomNumber: doorNumber,
          fallbackReason: '已自动定位园区，请确认具体楼栋',
        );
        AppLog.event(
          'electricity.dorm.autodetect_skip',
          fields: {'step': 'building_miss'},
        );
        return null;
      }

      if (doorNumber == null) {
        lastAutoDetect = DormAutoDetectProgress(
          hint: dorm,
          areas: areaChoices,
          matchedArea: matchedArea,
          buildings: buildingChoices,
          matchedBuilding: matchedBuilding,
          fallbackReason: '已定位园区和楼栋，请输入 4 位房间号',
        );
        AppLog.event(
          'electricity.dorm.autodetect_skip',
          fields: {'step': 'room_number_invalid'},
        );
        return null;
      }

      step = 'read';
      final candidateIds = <String>[
        doorNumber,
        if (doorNumber.startsWith('0') && doorNumber.length == 4)
          doorNumber.substring(1),
      ];
      CardElectricRoom? resolvedRoom;
      ElectricReading? reading;
      Object? lastReadError;
      for (final candidateId in candidateIds) {
        final candidate = CardElectricRoom(
          application: ElectricityClient.directory,
          area: matchedArea,
          building: matchedBuilding,
          id: candidateId,
          name: candidateId,
        );
        try {
          reading = await client.read(candidate);
          resolvedRoom = candidate;
          break;
        } on StateError {
          rethrow;
        } catch (e) {
          lastReadError = e;
        }
      }
      if (reading == null || resolvedRoom == null) {
        lastAutoDetect = DormAutoDetectProgress(
          hint: dorm,
          areas: areaChoices,
          matchedArea: matchedArea,
          buildings: buildingChoices,
          matchedBuilding: matchedBuilding,
          prefilledRoomNumber: doorNumber,
          fallbackReason: '电费站暂未查到该房号，请核对后查询',
        );
        throw lastReadError ?? const FormatException('未查询到该宿舍电费');
      }
      if (!isCurrent(revision)) return null;
      lastAutoDetect = null;
      await rememberElectricRoom(CardElectricRoomKind.personal, reading);
      AppLog.event('electricity.dorm.autodetected');
      return resolvedRoom;
    } on StateError {
      rethrow;
    } catch (e) {
      lastAutoDetect ??= DormAutoDetectProgress(
        hint: dorm,
        areas: areaChoices,
        matchedArea: matchedArea,
        buildings: buildingChoices,
        matchedBuilding: matchedBuilding,
        prefilledRoomNumber: doorNumber,
      );
      AppLog.event(
        'electricity.dorm.autodetect_match_failed',
        level: 'W',
        fields: {'step': step, 'errorType': e.runtimeType.toString()},
      );
      return null;
    } finally {
      client.close();
    }
  }

  /// One-time read-only discovery of a suite's shared living room (e.g. `3021`
  /// -> `0302`) verified directly against `elec.xmu.edu.cn`.
  Future<CardElectricRoom?> autoDetectSharedRoom(
    CardElectricRoom personal,
  ) async {
    final revision = currentRevision;
    final sharedId = ElectricityClient.deriveSharedLivingRoomId(personal.id);
    if (sharedId == null) return null;

    final existing = await savedElectricRooms();
    if (!isCurrent(revision)) return null;
    if (existing.containsKey(CardElectricRoomKind.shared)) {
      return existing[CardElectricRoomKind.shared];
    }

    final prefs = await SharedPreferences.getInstance();
    if (!isCurrent(revision)) return null;
    final probeToken = '${personal.area.id}:${personal.building.id}:${personal.id}';
    if (prefs.getString(_sharedProbeKey) == probeToken) return null;

    final client = ref.read(electricityClientFactoryProvider)();
    client.identityGuard = () async => isCurrent(revision);
    try {
      final candidate = CardElectricRoom(
        application: ElectricityClient.directory,
        area: personal.area,
        building: personal.building,
        id: sharedId,
        name: sharedId,
      );
      final reading = await client.read(candidate);
      if (!isCurrent(revision)) return null;
      await prefs.setString(_sharedProbeKey, probeToken);
      await rememberElectricRoom(CardElectricRoomKind.shared, reading);
      AppLog.event('electricity.dorm.shared_autodetected');
      return candidate;
    } on StateError {
      rethrow;
    } catch (_) {
      if (isCurrent(revision)) {
        await prefs.setString(_sharedProbeKey, probeToken);
      }
      return null;
    } finally {
      client.close();
    }
  }

  Future<void> rememberElectricRoom(
    CardElectricRoomKind kind,
    ElectricReading reading,
  ) async {
    final room = reading.room;
    final revision = currentRevision;
    final key = _roomsKey;
    final previous = await savedElectricRooms();
    previous[kind] = room;
    final prefs = await SharedPreferences.getInstance();
    if (!isCurrent(revision)) throw StateError('账号已切换');
    if (!await prefs.setString(
      key,
      jsonEncode({
        for (final entry in previous.entries)
          entry.key.name: entry.value.toJson(),
      }),
    )) {
      throw const CampusCardException('宿舍记录未能保存，请重试');
    }
    if (isCurrent(revision)) {
      await writeCache(revision, identity, {
        ...?state.valueOrNull,
        kind: reading,
      }, reading.checkedAt);
      if (!isCurrent(revision)) return;
      ref.invalidate(cachedElectricityProvider);
      ref
          .read(cacheInvalidationBusProvider)
          .emit(CacheInvalidationEvent.dormRoomChanged());
    }
  }

  @override
  CacheDomain get domain => CacheDomain.electricity;

  @override
  bool get returnValueWhenUnauthenticated => true;

  @override
  Map<CardElectricRoomKind, ElectricReading> unauthenticatedValue() => {};

  @override
  bool get emitThrottleWarning => false;

  @override
  String formatError(Object error) =>
      campusFailureMessage(error, source: runtimeType);

  @override
  Future<ScopedCacheHit<Map<CardElectricRoomKind, ElectricReading>>?> readCache(
    BrowserIdentity identity,
  ) async {
    final revision = currentRevision;
    final cached = await ref.read(cachedElectricityProvider.future);
    if (!isCurrent(revision)) throw StateError('账号已切换');
    final rooms = await savedElectricRooms();
    if (!isCurrent(revision)) throw StateError('账号已切换');
    AppLog.event(
      'electricity.restore',
      fields: {'roomCount': rooms.length, 'cachedCount': cached.length},
    );
    if (rooms.isEmpty) {
      return null;
    }
    final valid = <CardElectricRoomKind, ElectricReading>{};
    for (final entry in cached.entries) {
      final room = rooms[entry.key];
      if (room != null &&
          room.id == entry.value.room.id &&
          room.building.id == entry.value.room.building.id &&
          room.area.id == entry.value.room.area.id) {
        valid[entry.key] = entry.value;
      }
    }
    if (valid.isEmpty) return null;
    final oldest = valid.values
        .map((v) => v.checkedAt)
        .reduce((a, b) => a.isBefore(b) ? a : b);
    return ScopedCacheHit(
      value: valid,
      fetchedAt: oldest,
      forceRevalidate: valid.length != rooms.length,
    );
  }

  @override
  Future<Map<CardElectricRoomKind, ElectricReading>?> prepareBeforeColdFetch(
    int revision,
    BrowserIdentity identity,
  ) async {
    final rooms = await savedElectricRooms();
    if (!isCurrent(revision)) throw StateError('账号已切换');
    if (rooms.isEmpty) {
      warning = '请先选择个人宿舍以查询电费';
      return {};
    }
    return null;
  }

  @override
  Duration freshFor(
    Map<CardElectricRoomKind, ElectricReading> value,
    DateTime now,
  ) {
    if (value.isEmpty) return const Duration(minutes: 5);
    final minBalance = value.values
        .map((v) => v.balance)
        .reduce((a, b) => a < b ? a : b);
    final minKwh = value.values
        .map((v) => v.kwh)
        .reduce((a, b) => a < b ? a : b);
    return CachePolicy.electricityFreshFor(
      minBalance: minBalance,
      minKwh: minKwh,
      lastMutationAt: lastMutationAt,
      now: now,
    );
  }

  @override
  String? computeContentHash(Map<CardElectricRoomKind, ElectricReading> value) {
    if (value.isEmpty) return '';
    final entries = value.entries.toList()
      ..sort((a, b) => a.key.name.compareTo(b.key.name));
    return entries
        .map(
          (e) =>
              '${e.key.name}:${e.value.room.id}:${e.value.balance}:${e.value.kwh}:${e.value.dailyUsage.length}:${e.value.recharges.length}',
        )
        .join('|');
  }

  @override
  Future<Map<CardElectricRoomKind, ElectricReading>> fetchRemote(
    int revision,
    BrowserIdentity identity,
  ) async {
    final rooms = await savedElectricRooms();
    if (!isCurrent(revision)) throw StateError('账号已切换');
    if (rooms.isEmpty) {
      warning = '请先选择个人宿舍以查询电费';
      AppLog.event('electricity.rooms.missing');
      return {};
    }
    final existing = state.valueOrNull ?? const {};
    final prefs = await SharedPreferences.getInstance();
    final c = ref.read(electricityClientFactoryProvider)();
    c.identityGuard = () async => isCurrent(revision);
    final result = <CardElectricRoomKind, ElectricReading>{};
    try {
      for (final entry in rooms.entries) {
        final prior = existing[entry.key];
        final sameRoom =
            prior != null &&
            prior.room.id == entry.value.id &&
            prior.room.building.id == entry.value.building.id;
        final backfillKey =
            'electricity_backfill_v1_${identity.ownerId}_${identity.userId}_'
            '${entry.value.building.id}_${entry.value.id}';
        final lastBackfill = DateTime.tryParse(
          prefs.getString(backfillKey) ?? '',
        );
        final backfilledRecently =
            lastBackfill != null &&
            DateTime.now().difference(lastBackfill) < const Duration(days: 30);
        final hasCachedHistory =
            (sameRoom && prior.recharges.isNotEmpty) || backfilledRecently;
        final fresh = await c.read(
          entry.value,
          backfillHistory: !hasCachedHistory,
        );
        if (!hasCachedHistory) {
          await prefs.setString(backfillKey, DateTime.now().toIso8601String());
        }
        if (sameRoom && prior.recharges.isNotEmpty) {
          final merged = mergeElectricRecharges(
            fresh.recharges,
            prior.recharges,
          );
          result[entry.key] = ElectricReading(
            room: fresh.room,
            balance: fresh.balance,
            kwh: fresh.kwh,
            checkedAt: fresh.checkedAt,
            reportedAt: fresh.reportedAt,
            dailyUsage: fresh.dailyUsage,
            recharges: merged,
          );
        } else {
          result[entry.key] = fresh;
        }
      }
      if (!isCurrent(revision)) throw StateError('账号已切换');
      AppLog.event(
        'electricity.query.success',
        fields: {'readingCount': result.length},
      );
      return result;
    } catch (e) {
      AppLog.event(
        'electricity.query.failed',
        level: 'W',
        fields: {
          'errorType': e.runtimeType.toString(),
          'roomCount': rooms.length,
        },
      );
      rethrow;
    } finally {
      c.close();
    }
  }

  @override
  Future<void> writeCache(
    int revision,
    BrowserIdentity identity,
    Map<CardElectricRoomKind, ElectricReading> value,
    DateTime fetchedAt,
  ) async {
    if (value.isEmpty) return;
    final p = await SharedPreferences.getInstance();
    if (!isCurrent(revision)) throw StateError('账号已切换');
    await p.setString(
      electricityCacheKey(identity),
      jsonEncode({for (final e in value.entries) e.key.name: e.value.toJson()}),
    );
  }

  @override
  void onCacheWritten(
    BrowserIdentity identity,
    Map<CardElectricRoomKind, ElectricReading> value,
    DateTime fetchedAt,
  ) {
    if (value.isEmpty) {
      warning = '请先选择个人宿舍以查询电费';
      return;
    }
    ref.invalidate(cachedElectricityProvider);
  }
}
