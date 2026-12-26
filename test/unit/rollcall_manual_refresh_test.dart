import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:xmu_hub/core/cache/course_catalog_store.dart';
import 'package:xmu_hub/features/auth/auth_controller.dart';
import 'package:xmu_hub/features/auth/auth_models.dart';
import 'package:xmu_hub/features/auth/auth_repository.dart';
import 'package:xmu_hub/features/monitor/detection_window.dart';
import 'package:xmu_hub/features/monitor/detection_window_provider.dart';
import 'package:xmu_hub/features/rollcall/rollcall_models.dart';
import 'package:xmu_hub/features/rollcall/rollcall_providers.dart';
import 'package:xmu_hub/features/rollcall/rollcall_repository.dart';
import 'package:xmu_hub/features/rollcall/session_block.dart';

class _FakeAuthRepo extends Fake implements AuthRepository {}

class _SignedInAuth extends AuthController {
  _SignedInAuth() : super(_FakeAuthRepo()) {
    state = const AuthState(
      status: AuthStatus.signedIn,
      profile: UserProfile(id: 7, name: 'Test User'),
    );
  }
}

class _FakeRollcallRepo extends Fake implements RollcallRepository {
  int calls = 0;
  final List<bool> manualFlags = [];
  Completer<List<RollcallItem>>? pending;
  Object? nextError;
  List<RollcallItem> nextItems = const [];

  @override
  Future<List<RollcallItem>> fetchActiveEnriched({
    CancelToken? cancelToken,
    Map<int, String> cachedNumberCodes = const {},
    bool manual = false,
  }) async {
    calls++;
    manualFlags.add(manual);
    if (pending != null) {
      return pending!.future;
    }
    if (nextError != null) {
      final err = nextError!;
      nextError = null;
      throw err;
    }
    return nextItems;
  }
}

RollcallItem _sampleItem({int id = 101, String status = 'absent'}) =>
    RollcallItem.fromJson({
      'rollcall_id': id,
      'course_id': 42,
      'course_title': '软件工程与系统架构',
      'is_number': true,
      'status': status,
      'rollcall_status': 'on',
    });

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() => SharedPreferences.setMockInitialValues({}));

  ProviderContainer createContainer({
    required _FakeRollcallRepo repo,
    required DateTime Function() clock,
  }) {
    return ProviderContainer(
      overrides: [
        authControllerProvider.overrideWith((ref) => _SignedInAuth()),
        activeRollcallClockProvider.overrideWithValue(clock),
        rollcallRepositoryForProvider.overrideWith((ref, id) => repo),
      ],
    );
  }

  test(
    'refreshManual bypasses closed detectionWindow and scheduleWindow',
    () async {
      // Closed detection window (08:00-09:00) while current time is 14:00,
      // plus a schedule catalog with class only at 08:00-09:00.
      var now = DateTime(2026, 11, 20, 14, 0);
      await CourseCatalogStore.write(
        7,
        CourseCatalogSnapshot(
          fetchedAt: now,
          rolesResolved: true,
          courses: [
            CatalogCourse(
              id: '42',
              title: '软件工程与系统架构',
              timetables: {
                5: [
                  TimetableSlot(
                    sequence: 1,
                    start: DateTime(2000, 1, 3, 8, 0),
                    end: DateTime(2000, 1, 3, 9, 0),
                  ),
                ],
              },
            ),
          ],
        ),
      );

      final repo = _FakeRollcallRepo()..nextItems = [_sampleItem()];
      final container = createContainer(repo: repo, clock: () => now);
      addTearDown(container.dispose);

      await container.read(detectionWindowProvider.notifier).ready;
      await container
          .read(detectionWindowProvider.notifier)
          .save(
            const DetectionWindow(
              enabled: true,
              startMinute: 8 * 60,
              endMinute: 9 * 60,
            ),
          );

      // Initial build respects closed detection window -> zero network calls.
      final initial = await container.read(activeRollcallsProvider(null).future);
      expect(initial, isEmpty);
      expect(repo.calls, 0);

      // Manual refresh MUST bypass detectionWindow & scheduleWindow.
      final result = await container
          .read(activeRollcallsProvider(null).notifier)
          .refreshManual();
      expect(result, RollcallRefreshResult.fetched);
      expect(repo.calls, 1);
      expect(repo.manualFlags, [true]);
      expect(
        container.read(activeRollcallsProvider(null)).requireValue,
        hasLength(1),
      );
    },
  );

  test(
    'refreshManual enforces 2s anti-spam cooldown without clearing existing state',
    () async {
      var now = DateTime(2026, 11, 20, 10, 30, 0);
      final repo = _FakeRollcallRepo()..nextItems = [_sampleItem(id: 1)];
      final container = createContainer(repo: repo, clock: () => now);
      addTearDown(container.dispose);

      await container.read(activeRollcallsProvider(null).future);
      expect(repo.calls, 0);

      final notifier = container.read(activeRollcallsProvider(null).notifier);

      // First manual refresh succeeds immediately.
      final r1 = await notifier.refreshManual();
      expect(r1, RollcallRefreshResult.fetched);
      expect(repo.calls, 1);

      // 500ms later: throttled, no network hit, existing state preserved.
      now = now.add(const Duration(milliseconds: 500));
      final r2 = await notifier.refreshManual();
      expect(r2, RollcallRefreshResult.throttled);
      expect(repo.calls, 1);
      expect(
        container.read(activeRollcallsProvider(null)).requireValue.single.rollcallId,
        1,
      );

      // 1999ms after first manual refresh: still throttled.
      now = now.add(const Duration(milliseconds: 1499));
      final r3 = await notifier.refreshManual();
      expect(r3, RollcallRefreshResult.throttled);
      expect(repo.calls, 1);

      // At 2000ms: allowed again.
      now = now.add(const Duration(milliseconds: 1));
      repo.nextItems = [_sampleItem(id: 2)];
      final r4 = await notifier.refreshManual();
      expect(r4, RollcallRefreshResult.fetched);
      expect(repo.calls, 2);
      expect(
        container
            .read(activeRollcallsProvider(null))
            .requireValue
            .map((e) => e.rollcallId),
        contains(2),
      );
    },
  );

  test('refreshManual deduplicates concurrent in-flight requests', () async {
    final now = DateTime(2026, 11, 20, 10, 30, 0);
    final repo = _FakeRollcallRepo();
    final container = createContainer(repo: repo, clock: () => now);
    addTearDown(container.dispose);

    await container.read(activeRollcallsProvider(null).future);
    expect(repo.calls, 0);

    final completer = Completer<List<RollcallItem>>();
    repo.pending = completer;

    final notifier = container.read(activeRollcallsProvider(null).notifier);
    final f1 = notifier.refreshManual();
    final f2 = notifier.refreshManual();

    await Future<void>.delayed(Duration.zero);
    expect(repo.calls, 1);

    completer.complete([_sampleItem(id: 9)]);
    final results = await Future.wait([f1, f2]);
    expect(results, [
      RollcallRefreshResult.fetched,
      RollcallRefreshResult.fetched,
    ]);
    expect(repo.calls, 1);
  });

  test(
    'failed refreshManual returns failed and allows immediate retry',
    () async {
      var now = DateTime(2026, 11, 20, 10, 30, 0);
      final repo = _FakeRollcallRepo()..nextItems = [_sampleItem(id: 5)];
      final container = createContainer(repo: repo, clock: () => now);
      addTearDown(container.dispose);

      await container.read(activeRollcallsProvider(null).future);
      final notifier = container.read(activeRollcallsProvider(null).notifier);

      // Seed initial state via a successful manual refresh, then advance past cooldown.
      expect(await notifier.refreshManual(), RollcallRefreshResult.fetched);
      expect(repo.calls, 1);
      now = now.add(const Duration(seconds: 3));

      repo.nextError = Exception('network timeout');
      final failed = await notifier.refreshManual();
      expect(failed, RollcallRefreshResult.failed);
      expect(repo.calls, 2);
      // Existing data is preserved via copyWithPrevious.
      expect(
        container.read(activeRollcallsProvider(null)).valueOrNull?.single.rollcallId,
        5,
      );

      // Immediate retry at the exact same timestamp is NOT throttled.
      repo.nextItems = [_sampleItem(id: 6)];
      final retried = await notifier.refreshManual();
      expect(retried, RollcallRefreshResult.fetched);
      expect(repo.calls, 3);
    },
  );
}
