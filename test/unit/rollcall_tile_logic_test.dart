import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:xmu_hub/features/campus/campus_summary.dart';
import 'package:xmu_hub/features/location/location_models.dart';
import 'package:xmu_hub/features/rollcall/rollcall_models.dart';
import 'package:xmu_hub/features/rollcall/rollcall_tile_logic.dart';

void main() {
  const item = RollcallItem(
    rollcallId: 1,
    courseTitle: '物理',
    createdByName: '教师',
    type: RollcallType.radar,
    status: '',
    rollcallStatus: '',
    isExpired: false,
    scored: false,
    raw: {'course_id': 42},
  );
  final start = DateTime(2026, 9, 1, 10);
  final classroom = CampusMeeting(
    id: '1',
    title: '物理',
    room: '实验教学中心',
    start: start,
    end: start.add(const Duration(hours: 1)),
  );
  final place = SavedLocation(
    id: 'lab',
    note: classroom.room,
    latitude: 24.4,
    longitude: 118.1,
    createdAt: start,
  );
  const preferred = CourseRadarPref(
    courseTitle: '物理',
    latitude: 24.5,
    longitude: 118.2,
  );
  CourseRadarPref? preference;
  var loaded = 0;
  var rejected = false;
  var places = [place];
  setUp(() {
    preference = null;
    loaded = 0;
    rejected = false;
    places = [place];
  });
  RadarTaskResolver resolver([int minutes = 0]) => RadarTaskResolver(
    item: item,
    at: start.add(Duration(minutes: minutes)),
    classroom: () => classroom,
    readMeeting: () async => 'meeting',
    readPreference: (key) async {
      expect(key, 'meeting');
      return preference;
    },
    ready: () async {
      loaded++;
    },
    places: () => places,
    rejected: (_) async => rejected,
    requireCurrent: () {},
  );

  test(
    'preference takes priority and a changed point blocks submission',
    () async {
      preference = preferred;
      final r = resolver();
      final result = await r.resolve();
      expect(result.fromPreference, isTrue);
      expect(result.point, same(preferred));
      expect(loaded, 0);
      await r.beforeSend(result, () => true);
      preference = null;
      await expectLater(r.beforeSend(result, () => true), throwsStateError);
    },
  );

  test('classroom match includes both 30 minute boundaries', () async {
    for (final offset in [-31, 91]) {
      expect((await resolver(offset).resolve()).point, isNull);
    }
    expect(loaded, 0);
    for (final offset in [-30, 90]) {
      final result = await resolver(offset).resolve();
      expect(result.point!.placeId, place.id);
      expect(result.point!.meetingKey, 'meeting');
      expect(result.fromPreference, isFalse);
    }
  });
  test('rejected classroom and preferred points cannot be used', () async {
    rejected = true;
    expect((await resolver().resolve()).point, isNull);
    preference = preferred;
    expect((await resolver().resolve()).point, isNull);
  });
  test('expired task or deleted classroom blocks sending', () async {
    final r = resolver();
    final result = await r.resolve();
    await expectLater(r.beforeSend(result, () => false), throwsStateError);
    places = [];
    await expectLater(r.beforeSend(result, () => true), throwsStateError);
  });
  test(
    'display reuses a pending lookup and ignores a stale account response',
    () async {
      final cache = RadarDisplayCache();
      final pending = Completer<RadarTaskLocation>();
      var calls = 0;
      void update(int owner) => cache.update(
        owner: owner,
        assistUserId: null,
        item: item,
        classroom: classroom,
        preferences: null,
        places: places,
        issues: null,
        resolve: (id) {
          calls++;
          return id == 1 ? pending.future : resolver().resolve();
        },
      );
      update(1);
      update(1);
      expect(calls, 1);
      final first = cache.future;
      update(2);
      await cache.future;
      pending.complete((point: preferred, meeting: null, fromPreference: true));
      await first;
      expect(cache.last!.point!.placeId, place.id);
      update(3);
      expect(cache.last, isNull);
      await cache.future;
    },
  );
  test('radar rejection opens the picker instead of resubmitting', () {
    expect(
      rollcallAction(
        item,
        directNumber: true,
        numberFailed: false,
        locationRejected: true,
      ),
      RollcallAction.picker,
    );
  });
}
