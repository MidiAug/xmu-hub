import 'dart:async';
import 'dart:convert';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:xmu_hub/app/startup_prewarm.dart';
import 'package:xmu_hub/core/cache/cache_registry.dart';
import 'package:xmu_hub/features/assist/identity_cache.dart';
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

  group('StartupPrewarmCoordinator (Hydration V2)', () {
    test('does not trigger any stage or lane when unauthenticated', () async {
      final calls = <String>[];
      var signedIn = false;
      int? ownerId;

      final coordinator = StartupPrewarmCoordinator(
        isSignedIn: () => signedIn,
        currentOwnerId: () => ownerId,
        currentSelectedUid: () => null,
        buildStage0Steps: (_, _) => [
          StartupPrewarmStep(
            name: 'stage0',
            run: () async => calls.add('stage0'),
          ),
        ],
        buildLanes: (_, _) => [
          StartupPrewarmLane(
            name: 'tronclass',
            steps: [
              StartupPrewarmStep(
                name: 'homework',
                run: () async => calls.add('tronclass:homework'),
              ),
            ],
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

    test(
      'runs lanes in parallel while keeping each lane strictly serial and coalescing duplicates',
      () async {
        final events = <String>[];
        final laneBStarted = Completer<void>();
        final laneBGate = Completer<void>();
        var laneBActive = 0;
        var laneBMaxConcurrency = 0;

        final coordinator = StartupPrewarmCoordinator(
          isSignedIn: () => true,
          currentOwnerId: () => 42,
          currentSelectedUid: () => null,
          buildStage0Steps: (_, _) => [
            StartupPrewarmStep(
              name: 'disk',
              run: () async => events.add('stage0:disk'),
            ),
          ],
          buildLanes: (_, _) => [
            StartupPrewarmLane(
              name: 'tronclass',
              steps: [
                StartupPrewarmStep(
                  name: 'homework',
                  run: () async => events.add('tronclass:homework'),
                ),
              ],
            ),
            StartupPrewarmLane(
              name: 'academic',
              steps: [
                StartupPrewarmStep(
                  name: 'academic_init',
                  run: () async {
                    laneBActive++;
                    if (laneBActive > laneBMaxConcurrency) {
                      laneBMaxConcurrency = laneBActive;
                    }
                    events.add('academic:init:start');
                    laneBStarted.complete();
                    await laneBGate.future;
                    events.add('academic:init:end');
                    laneBActive--;
                  },
                ),
                StartupPrewarmStep(
                  name: 'exams',
                  run: () async {
                    laneBActive++;
                    if (laneBActive > laneBMaxConcurrency) {
                      laneBMaxConcurrency = laneBActive;
                    }
                    events.add('academic:exams');
                    laneBActive--;
                  },
                ),
                StartupPrewarmStep(
                  name: 'grades',
                  run: () async {
                    laneBActive++;
                    if (laneBActive > laneBMaxConcurrency) {
                      laneBMaxConcurrency = laneBActive;
                    }
                    events.add('academic:grades');
                    laneBActive--;
                  },
                ),
              ],
            ),
            StartupPrewarmLane(
              name: 'campus_card',
              delay: const Duration(milliseconds: 10),
              steps: [
                StartupPrewarmStep(
                  name: 'campus_card',
                  run: () async => events.add('campus_card:card'),
                ),
                StartupPrewarmStep(
                  name: 'electricity',
                  run: () async => events.add('campus_card:electricity'),
                ),
              ],
            ),
            StartupPrewarmLane(
              name: 'public_notices',
              steps: [
                StartupPrewarmStep(
                  name: 'notices',
                  run: () async => events.add('public_notices:notices'),
                ),
              ],
            ),
          ],
        );
        addTearDown(coordinator.dispose);

        final first = coordinator.scheduleForCurrentSession();
        final duplicate = coordinator.scheduleForCurrentSession();
        expect(identical(first, duplicate), isTrue);

        await laneBStarted.future;
        // Let Lane A, Lane C (10ms delay), and Lane D finish while Lane B is still blocked!
        await Future<void>.delayed(const Duration(milliseconds: 40));

        expect(events.first, 'stage0:disk');
        expect(events, contains('tronclass:homework'));
        expect(events, contains('public_notices:notices'));
        expect(events, contains('campus_card:card'));
        expect(events, contains('campus_card:electricity'));
        expect(
          events.indexOf('campus_card:card'),
          lessThan(events.indexOf('campus_card:electricity')),
        );
        // Lane B must NOT have advanced past academic_init while blocked.
        expect(events, isNot(contains('academic:exams')));
        expect(events, isNot(contains('academic:grades')));

        laneBGate.complete();
        await first;

        expect(laneBMaxConcurrency, 1);
        expect(
          events.indexOf('academic:init:end'),
          lessThan(events.indexOf('academic:exams')),
        );
        expect(
          events.indexOf('academic:exams'),
          lessThan(events.indexOf('academic:grades')),
        );
      },
    );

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
          buildLanes: (_, _) => [
            StartupPrewarmLane(
              name: 'campus_card',
              steps: [
                StartupPrewarmStep(name: 'campus_card', run: prewarmFakeSwr),
              ],
            ),
          ],
        );
        addTearDown(coordinator.dispose);

        // Fresh cache -> zero network requests.
        await coordinator.scheduleForCurrentSession();
        expect(harness.fetchCalls, 0);
        expect(container.read(fakeProvider).valueOrNull, 'cached-fresh');

        // Advance clock past 15m TTL and simulate a fresh launch -> 1 refresh.
        now = now.add(const Duration(minutes: 20));
        coordinator.resetSession();
        await coordinator.scheduleForCurrentSession();
        expect(harness.fetchCalls, 1);
        expect(container.read(fakeProvider).valueOrNull, 'remote-1');

        // Immediately simulating another launch sees fresh cache -> still 1 request.
        coordinator.resetSession();
        await coordinator.scheduleForCurrentSession();
        expect(harness.fetchCalls, 1);
      },
    );

    test(
      'background pause cancels pending work and resume runs only unfinished steps',
      () async {
        final calls = <String>[];
        final resumedDone = Completer<void>();

        final coordinator = StartupPrewarmCoordinator(
          isSignedIn: () => true,
          currentOwnerId: () => 10,
          currentSelectedUid: () => null,
          buildStage0Steps: (_, _) => [
            StartupPrewarmStep(
              name: 'disk',
              run: () async => calls.add('stage0:disk'),
            ),
          ],
          buildLanes: (_, _) => [
            StartupPrewarmLane(
              name: 'tronclass',
              steps: [
                StartupPrewarmStep(
                  name: 'homework',
                  run: () async => calls.add('tronclass:homework'),
                ),
              ],
            ),
            StartupPrewarmLane(
              name: 'campus_card',
              delay: const Duration(milliseconds: 500),
              steps: [
                StartupPrewarmStep(
                  name: 'campus_card',
                  run: () async {
                    calls.add('campus_card:card');
                    if (!resumedDone.isCompleted) resumedDone.complete();
                  },
                ),
              ],
            ),
          ],
        );
        addTearDown(coordinator.dispose);

        final firstRun = coordinator.scheduleForCurrentSession();
        // Wait for Stage 0 and immediate Lane 1 to finish while Lane 3 waits on its 500ms timer.
        await Future<void>.delayed(const Duration(milliseconds: 30));
        expect(calls, ['stage0:disk', 'tronclass:homework']);
        expect(coordinator.hasPendingWork, isTrue);

        // App moves to background -> cancels timer and marks needsResume.
        coordinator.handleAppLifecycleState(AppLifecycleState.paused);
        await firstRun;
        expect(coordinator.hasPendingWork, isFalse);
        expect(coordinator.needsResume, isTrue);
        expect(calls, ['stage0:disk', 'tronclass:homework']);

        // App returns to foreground -> reschedules and runs ONLY unfinished campus_card step.
        coordinator.handleAppLifecycleState(AppLifecycleState.resumed);
        await resumedDone.future.timeout(const Duration(seconds: 2));
        // Allow microtasks to settle.
        await Future<void>.delayed(const Duration(milliseconds: 20));

        expect(calls, [
          'stage0:disk',
          'tronclass:homework',
          'campus_card:card',
        ]);
        expect(coordinator.needsResume, isFalse);
      },
    );

    test(
      'startupInitialSyncingProvider is true only on cold empty cache and clears once core lanes finish',
      () async {
        final container = ProviderContainer();
        addTearDown(container.dispose);

        final coreGate = Completer<void>();
        final secondaryGate = Completer<void>();
        final coreStarted = Completer<void>();
        final secondaryStarted = Completer<void>();
        final states = <bool>[];
        var cold = true;

        final coordinator = StartupPrewarmCoordinator(
          isSignedIn: () => true,
          currentOwnerId: () => 10,
          currentSelectedUid: () => null,
          isColdSession: (_, _) => cold,
          onInitialSyncingChanged: (syncing) {
            states.add(syncing);
            container.read(startupInitialSyncingProvider.notifier).state =
                syncing;
          },
          buildLanes: (_, _) => [
            StartupPrewarmLane(
              name: 'tronclass',
              steps: [
                StartupPrewarmStep(
                  name: 'homework',
                  isCore: true,
                  run: () async {},
                ),
              ],
            ),
            StartupPrewarmLane(
              name: 'academic',
              steps: [
                StartupPrewarmStep(
                  name: 'academic_init',
                  isCore: true,
                  run: () async {
                    if (!coreStarted.isCompleted) coreStarted.complete();
                    await coreGate.future;
                  },
                ),
                StartupPrewarmStep(
                  name: 'exams',
                  run: () async {
                    if (!secondaryStarted.isCompleted) {
                      secondaryStarted.complete();
                    }
                    await secondaryGate.future;
                  },
                ),
              ],
            ),
          ],
        );
        addTearDown(coordinator.dispose);

        expect(container.read(startupInitialSyncingProvider), isFalse);

        final coldRun = coordinator.scheduleForCurrentSession();
        await coreStarted.future;
        expect(container.read(startupInitialSyncingProvider), isTrue);

        // Once core steps finish, initialSyncing must flip back to false even
        // while secondary steps (exams) are still in flight.
        coreGate.complete();
        await secondaryStarted.future;
        expect(container.read(startupInitialSyncingProvider), isFalse);

        secondaryGate.complete();
        await coldRun;
        expect(states, [true, false]);

        // Warm start (cached schedule exists) -> never turns true (zero flicker).
        states.clear();
        cold = false;
        coordinator.resetSession();
        await coordinator.scheduleForCurrentSession();
        expect(states, isEmpty);
        expect(container.read(startupInitialSyncingProvider), isFalse);
      },
    );

    test(
      'account switch or sign-out cancels immediately and clears completed step tracking',
      () async {
        final calls = <String>[];
        var signedIn = true;
        int? selectedUid;
        final gate = Completer<void>();
        final started = Completer<void>();

        final coordinator = StartupPrewarmCoordinator(
          isSignedIn: () => signedIn,
          currentOwnerId: () => 10,
          currentSelectedUid: () => selectedUid,
          isColdSession: (_, _) => true,
          buildLanes: (_, uid) => [
            StartupPrewarmLane(
              name: 'academic',
              steps: [
                StartupPrewarmStep(
                  name: 'academic_init',
                  isCore: true,
                  run: () async {
                    calls.add('init:${uid ?? "owner"}');
                    if (uid == null && !started.isCompleted) {
                      started.complete();
                      await gate.future;
                    }
                  },
                ),
                StartupPrewarmStep(
                  name: 'exams',
                  run: () async => calls.add('exams:${uid ?? "owner"}'),
                ),
              ],
            ),
          ],
        );
        addTearDown(coordinator.dispose);

        final firstRun = coordinator.scheduleForCurrentSession();
        await started.future;
        expect(coordinator.initialSyncing, isTrue);

        // Switch account mid-flight -> cancels immediately and clears syncing.
        selectedUid = 99;
        coordinator.resetSession(reason: 'account_switched');
        gate.complete();
        await firstRun;

        expect(calls, ['init:owner']);
        expect(coordinator.initialSyncing, isFalse);
        expect(coordinator.hasPendingWork, isFalse);
        expect(coordinator.needsResume, isFalse);

        // New account runs its full set of steps cleanly.
        await coordinator.scheduleForCurrentSession();
        expect(calls, ['init:owner', 'init:99', 'exams:99']);

        // Sign out clears tracking so returning to the same account later runs fresh.
        signedIn = false;
        coordinator.cancel(reason: 'auth_transition');
        signedIn = true;
        await coordinator.scheduleForCurrentSession();
        expect(calls, [
          'init:owner',
          'init:99',
          'exams:99',
          'init:99',
          'exams:99',
        ]);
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
          buildLanes: (_, _) => [
            StartupPrewarmLane(
              name: 'academic',
              steps: [
                StartupPrewarmStep(
                  name: 'academic_init',
                  run: () async {
                    calls.add('academic:init');
                    throw StateError('network timeout');
                  },
                ),
                StartupPrewarmStep(
                  name: 'exams',
                  run: () async => calls.add('academic:exams'),
                ),
              ],
            ),
            StartupPrewarmLane(
              name: 'campus_card',
              steps: [
                StartupPrewarmStep(
                  name: 'campus_card',
                  run: () async {
                    calls.add('campus_card:card');
                    throw const FormatException('card unavailable');
                  },
                ),
                StartupPrewarmStep(
                  name: 'electricity',
                  run: () async => calls.add('campus_card:electricity'),
                ),
              ],
            ),
          ],
        );
        addTearDown(coordinator.dispose);

        await expectLater(coordinator.scheduleForCurrentSession(), completes);
        expect(
          calls,
          unorderedEquals([
            'academic:init',
            'academic:exams',
            'campus_card:card',
            'campus_card:electricity',
          ]),
        );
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
        buildLanes: (ownerId, selectedUid) => [
          StartupPrewarmLane(
            name: 'campus_card',
            steps: [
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
            ],
          ),
          StartupPrewarmLane(
            name: 'academic',
            steps: [
              StartupPrewarmStep(
                name: 'exams',
                run: () async => calls.add('exams'),
              ),
            ],
          ),
        ],
      );
      addTearDown(coordinator.dispose);

      await coordinator.scheduleForCurrentSession();
      expect(calls, unorderedEquals(['campus_card', 'exams']));
    });
  });
}
