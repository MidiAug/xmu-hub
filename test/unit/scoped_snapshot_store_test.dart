import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_platform_interface.dart';
import 'package:xmu_hub/core/network/campus_failure.dart';
import 'package:xmu_hub/core/cache/course_catalog_store.dart';
import 'package:xmu_hub/core/cache/course_rollcalls_store.dart';
import 'package:xmu_hub/core/cache/remote_course_cache.dart';
import 'package:xmu_hub/core/storage/json_disk_cache.dart';
import 'package:xmu_hub/core/storage/scoped_snapshot_store.dart';

class _PausedFailure extends InMemorySharedPreferencesStore {
  _PausedFailure() : super.withData({});
  final entered = Completer<void>();
  final resume = Completer<void>();

  @override
  Future<bool> setValue(String valueType, String key, Object value) async {
    entered.complete();
    await resume.future;
    return false;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => SharedPreferences.setMockInitialValues({}));

  ScopedSnapshotStore<List<String>> store({int? limit}) => ScopedSnapshotStore(
    JsonDiskCache.key('list_1'),
    decode: (json) => List<String>.from(json as List),
    encode: (items) => items,
    maxBytes: limit,
  );

  test(
    'read waits for pending persistence and never sees rejected data',
    () async {
      final backend = _PausedFailure();
      SharedPreferencesStorePlatform.instance = backend;
      final write = store().write([
        'pending',
      ], clearEpoch: ScopedSnapshotStore.captureWriteEpoch());
      await backend.entered.future;
      final read = store().read();
      await Future<void>.delayed(Duration.zero);
      backend.resume.complete();
      await expectLater(write, throwsA(isA<CampusStorageFailure>()));
      expect(await read, isNull);
    },
  );

  test('object and list snapshots round-trip in independent scopes', () async {
    final epoch = ScopedSnapshotStore.captureWriteEpoch();
    final snap = CourseCatalogSnapshot(
      fetchedAt: DateTime(2026),
      courses: [const CatalogCourse(id: 'A', title: '课程')],
    );
    await CourseCatalogStore.write(1, snap, clearEpoch: epoch);
    expect((await CourseCatalogStore.read(1))!.toJson(), snap.toJson());
    expect(await CourseCatalogStore.read(2), isNull);
    expect(await store().write(['签到'], clearEpoch: epoch), isTrue);
    expect(await store().read(), ['签到']);
    expect(await store().remove(clearEpoch: epoch), isTrue);
    expect(await store().read(), isNull);
  });

  test(
    'broken JSON, invalid rows and wrong preference types miss safely',
    () async {
      final prefs = await SharedPreferences.getInstance();
      for (final raw in ['{', '{}', '["a",7]']) {
        await prefs.setString(store().key, raw);
        expect(await store().read(), isNull);
      }
      await prefs.setInt(store().key, 1);
      expect(await store().read(), isNull);
      await prefs.setString(
        JsonDiskCache.key(CourseRollcallsStore.suffix(1, 'A')),
        '{"courseId":"A","records":[null]}',
      );
      expect(await CourseRollcallsStore.read(1, 'A'), isNull);
    },
  );

  test(
    'UTF-8 limit includes JSON framing and preserves previous data',
    () async {
      final epoch = ScopedSnapshotStore.captureWriteEpoch();
      final small = store(limit: 7);
      expect(await small.write(['课'], clearEpoch: epoch), isTrue);
      expect(await small.write(['课程'], clearEpoch: epoch), isFalse);
      expect(await small.read(), ['课']);
      expect(await store(limit: 6).read(), isNull);
    },
  );

  test(
    'clear rejects old and mid-clear requests, including failed history',
    () async {
      final old = ScopedSnapshotStore.captureWriteEpoch();
      final pending = CourseRollcallsStore.writeSuccess(
        userId: 1,
        courseId: 'A',
        courseTitle: '课',
        records: [],
      );
      final resume = Completer<void>();
      final clearing = clearRemoteCourseCache(
        beforeDelete: () => resume.future,
      );
      final during = ScopedSnapshotStore.captureWriteEpoch();
      expect(await store().write([], clearEpoch: during), isFalse);
      resume.complete();
      await clearing;
      await pending;
      final fresh = ScopedSnapshotStore.captureWriteEpoch();
      await store().write(['new'], clearEpoch: fresh);
      for (final epoch in [old, during]) {
        expect(await store().remove(clearEpoch: epoch), isFalse);
        await CourseCatalogStore.write(
          1,
          CourseCatalogSnapshot(fetchedAt: DateTime.now(), courses: []),
          clearEpoch: epoch,
        );
        await CourseRollcallsStore.writeSuccess(
          userId: 1,
          courseId: 'A',
          courseTitle: '课',
          records: [],
          clearEpoch: epoch,
        );
        await CourseRollcallsStore.writeFailure(
          userId: 1,
          courseId: 'B',
          courseTitle: '课',
          error: 'late',
          clearEpoch: epoch,
        );
      }
      expect(await store().read(), ['new']);
      expect(await CourseCatalogStore.read(1), isNull);
      expect(await CourseRollcallsStore.read(1, 'A'), isNull);
      expect(await CourseRollcallsStore.read(1, 'B'), isNull);
    },
  );
}
