import 'dart:async';
import 'dart:convert';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:xmu_hub/app/startup_prewarm.dart';
import 'package:xmu_hub/core/cache/cache_registry.dart';
import 'package:xmu_hub/core/cache/scoped_swr_notifier.dart';
import 'package:xmu_hub/features/browser/browser_session.dart';
import 'package:xmu_hub/features/campus_card/campus_card_models.dart';

class _FakeSwrNotifier extends ScopedSwrNotifier<String> {
  _FakeSwrNotifier(this.harness);

  final _FakeSwrHarness harness;

  @override
  CacheDomain get domain => CacheDomain.campusCard;

  @override
  Future<ScopedCacheHit<String>?> readCache(BrowserIdentity identity) async =>
      harness.cached;

  @override
  Future<String> fetchRemote(int revision, BrowserIdentity identity) async {
    harness.fetchCalls++;
    return 'remote-${harness.fetchCalls}';
  }

  @override
  Future<void> writeCache(
    int revision,
    BrowserIdentity identity,
    String value,
    DateTime fetchedAt,
  ) async {
    harness.cached = ScopedCacheHit(value: value, fetchedAt: fetchedAt);
  }

  @override
  Duration freshFor(String value, DateTime now) => const Duration(minutes: 15);
}

class _FakeSwrHarness {
  ScopedCacheHit<String>? cached;
  int fetchCalls = 0;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('StartupPrewarmCoordinator', () {
    test('does not trigger any stage when unauthenticated', () async {
      final calls = <String>[];
      var signedIn = false;
      int? ownerId;

      final coordinator = StartupPrewarmCoordinator(
        isSignedIn: () => signedIn,
        currentOwnerId: () => ownerId,
        currentSelectedUid: () => null,
        stage1Delay: const Duration(milliseconds: 5),
        stage2Delay: const Duration(milliseconds: 5),
        buildStage0Steps: (_, _) => [
          StartupPrewarmStep(
            name: 'stage0',
            run: () async => calls.add('stage0'),
          ),
        ],
        buildStage1Steps: (_, _) => [
          StartupPrewarmStep(
            name: 'stage1',
            run: () async => calls.add('stage1'),
          ),
        ],
        buildStage2Steps: (_, _) => [
          StartupPrewarmStep(
            name: 'stage2',
            run: () async => calls.add('stage2'),
          ),
        ],
      );
      addTearDown(coordinator.dispose);

      await coordinator.scheduleForCurrentSession();
      expect(calls, isEmpty);
      expect(coordinator.hasPendingWork, isFalse);

      // Even if signedIn is true but ownerId is null, still must not trigger.
      signedIn = true;
      await coordinator.scheduleForCurrentSession();
      expect(calls, isEmpty);
      expect(coordinator.hasPendingWork, isFalse);
    });

    test('runs stages in order and coalesces duplicate schedules', () async {
      final calls = <String>[];
      final stage1Gate = Completer<void>();

      final coordinator = StartupPrewarmCoordinator(
        isSignedIn: () => true,
        currentOwnerId: () => 42,
        currentSelectedUid: () => null,
        stage1Delay: const Duration(milliseconds: 10),
        stage2Delay: const Duration(milliseconds: 10),
        buildStage0Steps: (_, _) => [
          StartupPrewarmStep(
            name: 'disk',
            run: () async => calls.add('stage0:disk'),
          ),
        ],
        buildStage1Steps: (_, _) => [
          StartupPrewarmStep(
            name: 'homework',
            run: () async {
              calls.add('stage1:homework');
              await stage1Gate.future;
            },
          ),
          StartupPrewarmStep(
            name: 'schedule',
            run: () async => calls.add('stage1:schedule'),
          ),
        ],
        buildStage2Steps: (_, _) => [
          StartupPrewarmStep(
            name: 'campus_card',
            run: () async => calls.add('stage2:campus_card'),
          ),
          StartupPrewarmStep(
            name: 'electricity',
            run: () async => calls.add('stage2:electricity'),
          ),
        ],
      );
      addTearDown(coordinator.dispose);

      final first = coordinator.scheduleForCurrentSession();
      final duplicate = coordinator.scheduleForCurrentSession();
      expect(identical(first, duplicate), isTrue);

      stage1Gate.complete();
      await first;

      expect(calls, [
        'stage0:disk',
        'stage1:homework',
        'stage1:schedule',
        'stage2:campus_card',
        'stage2:electricity',
      ]);
    });

    test(
      'skips network when ScopedSwrNotifier cache is fresh and refreshes only when stale',
      () async {
        var now = DateTime(2026, 12, 20, 10, 0);
        final harness = _FakeSwrHarness()
          ..cached = ScopedCacheHit(
            value: 'cached-fresh',
            fetchedAt: now.subtract(const Duration(minutes: 2)),
          );

        final fakeProvider =
            AsyncNotifierProvider.autoDispose<_FakeSwrNotifier, String>(
              () => _FakeSwrNotifier(harness),
            );

        final container = ProviderContainer(
          overrides: [
            cacheClockProvider.overrideWithValue(() => now),
            browserIdentityProvider.overrideWithValue((
              ownerId: 10,
              userId: 10,
              assistId: null,
            )),
          ],
        );
        addTearDown(container.dispose);

        Future<void> prewarmFakeSwr() async {
          final sub = container.listen(fakeProvider, (_, _) {});
          try {
            await container.read(fakeProvider.future);
            await container.read(fakeProvider.notifier).ensureFresh();
          } finally {
            sub.close();
          }
        }

        final coordinator = StartupPrewarmCoordinator(
          isSignedIn: () => true,
          currentOwnerId: () => 10,
          currentSelectedUid: () => null,
          stage1Delay: Duration.zero,
          stage2Delay: Duration.zero,
          buildStage1Steps: (_, _) => const [],
          buildStage2Steps: (_, _) => [
            StartupPrewarmStep(name: 'campus_card', run: prewarmFakeSwr),
          ],
        );
        addTearDown(coordinator.dispose);

        // Fresh cache -> zero network requests.
        await coordinator.scheduleForCurrentSession();
        expect(harness.fetchCalls, 0);
        expect(container.read(fakeProvider).valueOrNull, 'cached-fresh');

        // Advance clock past 15m TTL -> stale cache triggers exactly 1 refresh.
        now = now.add(const Duration(minutes: 20));
        await coordinator.scheduleForCurrentSession();
        expect(harness.fetchCalls, 1);
        expect(container.read(fakeProvider).valueOrNull, 'remote-1');

        // Immediately scheduling again sees fresh cache -> still 1 request.
        await coordinator.scheduleForCurrentSession();
        expect(harness.fetchCalls, 1);
      },
    );

    test(
      'cancels pending stages immediately on account switch, cancel, or app background',
      () async {
        final calls = <String>[];
        int? selectedUid;
        final stage1Started = Completer<void>();
        final stage1Gate = Completer<void>();

        final coordinator = StartupPrewarmCoordinator(
          isSignedIn: () => true,
          currentOwnerId: () => 10,
          currentSelectedUid: () => selectedUid,
          stage1Delay: Duration.zero,
          stage2Delay: const Duration(milliseconds: 500),
          buildStage1Steps: (_, _) => [
            StartupPrewarmStep(
              name: 'homework',
              run: () async {
                calls.add('stage1:homework');
                stage1Started.complete();
                await stage1Gate.future;
              },
            ),
            StartupPrewarmStep(
              name: 'schedule',
              run: () async => calls.add('stage1:schedule'),
            ),
          ],
          buildStage2Steps: (_, _) => [
            StartupPrewarmStep(
              name: 'campus_card',
              run: () async => calls.add('stage2:campus_card'),
            ),
          ],
        );
        addTearDown(coordinator.dispose);

        final run = coordinator.scheduleForCurrentSession();
        await stage1Started.future;

        // Simulate account switch mid-stage-1.
        selectedUid = 99;
        coordinator.cancel(reason: 'account_switched');
        stage1Gate.complete();
        await run;

        expect(calls, ['stage1:homework']);
        expect(coordinator.hasPendingWork, isFalse);

        // Verify backgrounding cancels a pending Stage 2 timer immediately.
        calls.clear();
        final stage2Coordinator = StartupPrewarmCoordinator(
          isSignedIn: () => true,
          currentOwnerId: () => 10,
          currentSelectedUid: () => null,
          stage1Delay: Duration.zero,
          stage2Delay: const Duration(seconds: 10),
          buildStage1Steps: (_, _) => [
            StartupPrewarmStep(
              name: 'homework',
              run: () async => calls.add('stage1:homework'),
            ),
          ],
          buildStage2Steps: (_, _) => [
            StartupPrewarmStep(
              name: 'campus_card',
              run: () async => calls.add('stage2:campus_card'),
            ),
          ],
        );
        addTearDown(stage2Coordinator.dispose);

        final bgRun = stage2Coordinator.scheduleForCurrentSession();
        // Let Stage 1 finish and enter the 10s Stage 2 timer.
        await Future<void>.delayed(const Duration(milliseconds: 20));
        expect(calls, ['stage1:homework']);
        expect(stage2Coordinator.hasPendingWork, isTrue);

        stage2Coordinator.handleAppLifecycleState(AppLifecycleState.paused);
        await bgRun;

        expect(calls, ['stage1:homework']);
        expect(stage2Coordinator.hasPendingWork, isFalse);
      },
    );

    test(
      'single source failure does not block later sources or throw uncaught errors',
      () async {
        final calls = <String>[];

        final coordinator = StartupPrewarmCoordinator(
          isSignedIn: () => true,
          currentOwnerId: () => 10,
          currentSelectedUid: () => null,
          stage1Delay: Duration.zero,
          stage2Delay: Duration.zero,
          buildStage1Steps: (_, _) => [
            StartupPrewarmStep(
              name: 'homework',
              run: () async {
                calls.add('stage1:homework');
                throw StateError('network timeout');
              },
            ),
            StartupPrewarmStep(
              name: 'schedule',
              run: () async => calls.add('stage1:schedule'),
            ),
          ],
          buildStage2Steps: (_, _) => [
            StartupPrewarmStep(
              name: 'campus_card',
              run: () async {
                calls.add('stage2:campus_card');
                throw const FormatException('card unavailable');
              },
            ),
            StartupPrewarmStep(
              name: 'electricity',
              run: () async => calls.add('stage2:electricity'),
            ),
            StartupPrewarmStep(
              name: 'exams',
              run: () async => calls.add('stage2:exams'),
            ),
          ],
        );
        addTearDown(coordinator.dispose);

        await expectLater(coordinator.scheduleForCurrentSession(), completes);
        expect(calls, [
          'stage1:homework',
          'stage1:schedule',
          'stage2:campus_card',
          'stage2:electricity',
          'stage2:exams',
        ]);
      },
    );

    test('hasSavedElectricRooms gates electricity prewarm cleanly', () async {
      SharedPreferences.setMockInitialValues({});
      expect(await hasSavedElectricRooms(ownerId: 10, userId: 10), isFalse);

      SharedPreferences.setMockInitialValues({
        'campus_card_rooms_v1_10_10': jsonEncode({}),
      });
      expect(await hasSavedElectricRooms(ownerId: 10, userId: 10), isFalse);

      SharedPreferences.setMockInitialValues({
        'campus_card_rooms_v1_10_10': jsonEncode({
          CardElectricRoomKind.personal.name: {
            'area': {'id': '1', 'name': '思明'},
            'building': {'id': '2', 'name': '芙蓉'},
            'floor': {'id': '3', 'name': '3层'},
            'id': '301',
            'name': '301',
          },
        }),
      });
      expect(await hasSavedElectricRooms(ownerId: 10, userId: 10), isTrue);

      // Verify coordinator skips electricity step when shouldRun returns false.
      final calls = <String>[];
      SharedPreferences.setMockInitialValues({});
      final coordinator = StartupPrewarmCoordinator(
        isSignedIn: () => true,
        currentOwnerId: () => 10,
        currentSelectedUid: () => null,
        stage1Delay: Duration.zero,
        stage2Delay: Duration.zero,
        buildStage1Steps: (_, _) => const [],
        buildStage2Steps: (ownerId, selectedUid) => [
          StartupPrewarmStep(
            name: 'campus_card',
            run: () async => calls.add('campus_card'),
          ),
          StartupPrewarmStep(
            name: 'electricity',
            shouldRun: () => hasSavedElectricRooms(
              ownerId: ownerId,
              userId: selectedUid ?? ownerId,
            ),
            skipReason: 'no_saved_dorm',
            run: () async => calls.add('electricity'),
          ),
          StartupPrewarmStep(
            name: 'exams',
            run: () async => calls.add('exams'),
          ),
        ],
      );
      addTearDown(coordinator.dispose);

      await coordinator.scheduleForCurrentSession();
      expect(calls, ['campus_card', 'exams']);
    });
  });
}
