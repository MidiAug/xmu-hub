import 'dart:async';
import 'dart:convert';
import 'package:xmu_hub/core/cache/cache_registry.dart';
import 'package:xmu_hub/core/cache/remote_course_cache.dart';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_platform_interface.dart';
import 'package:xmu_hub/core/storage/json_disk_cache.dart';
import 'package:xmu_hub/features/homework/homework_models.dart';
import 'package:xmu_hub/features/rollcall/rollcall_models.dart';

class _PausedWrites extends InMemorySharedPreferencesStore {
  _PausedWrites() : super.withData({});
  final entered = Completer<void>();
  final resume = Completer<void>();

  @override
  Future<bool> setValue(String valueType, String key, Object value) async {
    entered.complete();
    await resume.future;
    return super.setValue(valueType, key, value);
  }
}

class _RejectWrites extends InMemorySharedPreferencesStore {
  _RejectWrites() : super.withData({});
  @override
  Future<bool> setValue(String valueType, String key, Object value) async =>
      false;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  test('rejects pending, mid-clear and stale fetch writes', () async {
    final epoch = RemoteCacheBarrier.clearEpoch;
    final pending = JsonDiskCache.writeList('pending', []);
    final resume = Completer<void>();
    final clear = clearRemoteCourseCache(beforeDelete: () => resume.future);
    expect(await pending, isFalse);
    final during = JsonDiskCache.captureWriteEpoch();
    expect(await JsonDiskCache.writeList('during', []), isFalse);
    resume.complete();
    await clear;
    expect(
      await JsonDiskCache.writeList('late', [], clearEpoch: epoch),
      isFalse,
    );
    expect(
      await JsonDiskCache.writeList('during', [], clearEpoch: during),
      isFalse,
    );
    for (final suffix in ['pending', 'during', 'late']) {
      expect(await JsonDiskCache.readList(suffix), isNull);
    }
    expect(await JsonDiskCache.writeList('late', []), isTrue);
  });

  test('clear drains a paused disk write and revokes its result', () async {
    final store = _PausedWrites();
    SharedPreferencesStorePlatform.instance = store;
    final write = JsonDiskCache.writeList('paused', [
      {'id': 1},
    ]);
    await store.entered.future;
    final clear = clearRemoteCourseCache();
    store.resume.complete();
    expect(await write, isFalse);
    await clear;
    await (await SharedPreferences.getInstance()).reload();
    expect(await JsonDiskCache.readList('paused'), isNull);
  });

  test('JsonDiskCache round-trips list envelope', () async {
    final items = [
      const HomeworkItem(id: 1, title: 'A').toJson(),
      const HomeworkItem(id: 2, title: 'B', courseId: 9).toJson(),
    ];
    final at = DateTime.now().subtract(const Duration(hours: 2));
    await JsonDiskCache.writeList('homework_todos_1', items, fetchedAt: at);

    final snap = await JsonDiskCache.readList('homework_todos_1');
    expect(snap, isNotNull);
    expect(snap!.fetchedAt.difference(at).inSeconds.abs(), lessThan(2));
    expect(snap.items.length, 2);
    expect(HomeworkItem.fromJson(snap.items[0]).title, 'A');
    expect(snap.isFresh(const Duration(minutes: 10)), isFalse);
    expect(snap.isFresh(const Duration(hours: 3)), isTrue);
  });

  test(
    'invalid envelope rows are a miss rather than a partial successful list',
    () async {
      final prefs = await SharedPreferences.getInstance();
      for (final rows in [
        [
          {'id': 1},
          null,
        ],
        [
          {'id': 1},
          7,
        ],
        ['bad'],
      ]) {
        await prefs.setString(
          JsonDiskCache.key('damaged'),
          jsonEncode({
            'fetchedAt': DateTime(2026, 11, 5).toIso8601String(),
            'items': rows,
          }),
        );
        expect(await JsonDiskCache.readList('damaged'), isNull);
      }
      await prefs.setInt(JsonDiskCache.key('damaged'), 7);
      expect(await JsonDiskCache.readList('damaged'), isNull);
      await JsonDiskCache.writeList(
        'damaged',
        [],
        fetchedAt: DateTime(2026, 11, 5),
      );
      expect((await JsonDiskCache.readList('damaged'))!.items, isEmpty);
    },
  );

  test('JsonDiskCache clearAll drops swr keys only', () async {
    await JsonDiskCache.writeList('course_history_1', [
      const CourseRollcallRecord(
        courseId: 'c1',
        courseTitle: '课',
        rollcallId: 'r1',
        rollcallTime: null,
        typeLabel: '数字',
        signedStatus: '已签',
        platformStatus: '',
      ).toJson(),
    ]);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('other_key', 'keep');

    await JsonDiskCache.clearAll();
    expect(await JsonDiskCache.readList('course_history_1'), isNull);
    expect(prefs.getString('other_key'), 'keep');
  });
  test(
    'rejected persistent write reports failure instead of a successful cache save',
    () async {
      SharedPreferencesStorePlatform.instance = _RejectWrites();
      await expectLater(
        JsonDiskCache.writeList('rejected', [
          {'id': 7},
        ]),
        throwsStateError,
      );
      await (await SharedPreferences.getInstance()).reload();
      expect(await JsonDiskCache.readList('rejected'), isNull);
    },
  );

  test('CourseRollcallRecord toJson/fromJson', () {
    const r = CourseRollcallRecord(
      courseId: '10',
      courseTitle: '高等数学',
      rollcallId: '99',
      rollcallTime: null,
      typeLabel: '雷达',
      signedStatus: '未签到',
      platformStatus: 'on',
      detail: 'x',
    );
    final back = CourseRollcallRecord.fromJson(r.toJson());
    expect(back.courseTitle, '高等数学');
    expect(back.rollcallId, '99');
    expect(back.detail, 'x');
  });
}
