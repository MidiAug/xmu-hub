import 'dart:async';
import 'dart:convert';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:xmu_hub/app/academic_initialization.dart';
import 'package:xmu_hub/app/providers.dart';
import 'package:xmu_hub/core/logging/app_log.dart';
import 'package:xmu_hub/features/academic/academic_student_profile_provider.dart';
import 'package:xmu_hub/features/auth/auth_controller.dart';
import 'package:xmu_hub/features/campus/campus_summary_providers.dart';
import 'package:xmu_hub/features/campus_card/campus_card_providers.dart';
import 'package:xmu_hub/features/campus_card/electricity_provider.dart';
import 'package:xmu_hub/features/exams/exam_providers.dart';
import 'package:xmu_hub/features/grades/grade_providers.dart';
import 'package:xmu_hub/features/homework/homework_overview.dart';
import 'package:xmu_hub/features/notices/notice_providers.dart';
import 'package:xmu_hub/features/rollcall/rollcall_account.dart';

typedef StartupPrewarmAction = Future<void> Function();

/// One bounded prewarm step belonging to Stage 0 or a host-scoped lane.
class StartupPrewarmStep {
  const StartupPrewarmStep({
    required this.name,
    required this.run,
    this.shouldRun,
    this.skipReason = 'skipped',
    this.isCore = false,
  });

  final String name;
  final StartupPrewarmAction run;
  final FutureOr<bool> Function()? shouldRun;
  final String skipReason;

  /// Whether this step gates the cold-sync indicator on TodayHomePage.
  final bool isCore;
}

/// One domain-sharded prewarm lane whose [steps] run strictly serially
/// (max concurrency = 1 per host) while running concurrently with other lanes.
class StartupPrewarmLane {
  const StartupPrewarmLane({
    required this.name,
    required this.steps,
    this.delay = Duration.zero,
    this.isCore = false,
  });

  final String name;
  final Duration delay;
  final List<StartupPrewarmStep> steps;

  /// Marks all [steps] in this lane as core steps when true.
  final bool isCore;
}

typedef StartupPrewarmStepsBuilder =
    List<StartupPrewarmStep> Function(int ownerId, int? selectedUid);

typedef StartupPrewarmLanesBuilder =
    List<StartupPrewarmLane> Function(int ownerId, int? selectedUid);

/// True only during a cold first-login startup when no cached schedule exists
/// on disk yet; returns to false once core lanes finish or on cancel/sign-out.
final startupInitialSyncingProvider = StateProvider<bool>((ref) => false);

/// Returns true iff the given account scope has at least one user-saved dorm
/// room under the canonical campus card rooms key (`campus_card_rooms_v1_*`).
Future<bool> hasSavedElectricRooms({
  required int ownerId,
  required int userId,
}) async {
  final prefs = await SharedPreferences.getInstance();
  final raw = prefs.getString('campus_card_rooms_v1_${ownerId}_$userId');
  if (raw == null || raw.isEmpty) return false;
  try {
    final decoded = jsonDecode(raw);
    if (decoded is! Map) return false;
    for (final kind in CardElectricRoomKind.values) {
      if (decoded[kind.name] is Map) return true;
    }
    return false;
  } catch (_) {
    return false;
  }
}

/// Coordinates domain-sharded, resume-safe background hydration after login or
/// session restore without owning any parallel cache or bypassing SWR rules.
///
/// Pipeline (Hydration V2):
/// - Stage 0 (immediate): hydrate local disk snapshots and detect cold logins.
/// - Lanes run concurrently across independent school hosts, while every lane
///   executes its own steps strictly serially (max concurrency = 1 per host).
/// - Backgrounding (`paused`/`hidden`/`detached`) cancels pending timers and
///   marks unfinished work for automatic resume on `AppLifecycleState.resumed`,
///   skipping steps already completed for the active `(ownerId, selectedUid)`.
class StartupPrewarmCoordinator {
  StartupPrewarmCoordinator({
    required this.isSignedIn,
    required this.currentOwnerId,
    required this.currentSelectedUid,
    this.buildStage0Steps,
    required this.buildLanes,
    this.isColdSession,
    this.onInitialSyncingChanged,
    this.initialSyncTimeout = const Duration(seconds: 25),
  });

  final bool Function() isSignedIn;
  final int? Function() currentOwnerId;
  final int? Function() currentSelectedUid;
  final StartupPrewarmStepsBuilder? buildStage0Steps;
  final StartupPrewarmLanesBuilder buildLanes;
  final FutureOr<bool> Function(int ownerId, int? selectedUid)? isColdSession;
  final void Function(bool syncing)? onInitialSyncingChanged;
  final Duration initialSyncTimeout;

  int _generation = 0;
  bool _disposed = false;
  bool _initialSyncing = false;
  bool _needsResume = false;
  ({int ownerId, int? selectedUid})? _sessionKey;
  final Set<String> _completedSteps = {};

  ({int ownerId, int? selectedUid, int generation})? _activeKey;
  Future<void>? _activeRun;
  final Set<Timer> _activeTimers = {};
  final Set<void Function(bool)> _activeWaiters = {};

  bool get hasPendingWork => _activeRun != null || _activeTimers.isNotEmpty;
  bool get initialSyncing => _initialSyncing;
  bool get needsResume => _needsResume;

  /// Schedules domain-sharded hydration for the currently signed-in account.
  Future<void> scheduleForCurrentSession() {
    if (_disposed || !isSignedIn()) return Future<void>.value();
    final ownerId = currentOwnerId();
    if (ownerId == null) return Future<void>.value();
    return schedule(ownerId: ownerId, selectedUid: currentSelectedUid());
  }

  /// Schedules hydration for [ownerId] and [selectedUid].
  ///
  /// Duplicate calls for the same active session coalesce into the existing run.
  Future<void> schedule({required int ownerId, int? selectedUid}) {
    if (_disposed || !isSignedIn()) return Future<void>.value();
    if (currentOwnerId() != ownerId || currentSelectedUid() != selectedUid) {
      return Future<void>.value();
    }

    final targetSession = (ownerId: ownerId, selectedUid: selectedUid);
    if (_sessionKey != targetSession) {
      _completedSteps.clear();
      _needsResume = false;
      _sessionKey = targetSession;
    }

    final existingKey = _activeKey;
    final existingRun = _activeRun;
    if (existingRun != null &&
        existingKey != null &&
        existingKey.ownerId == ownerId &&
        existingKey.selectedUid == selectedUid &&
        existingKey.generation == _generation) {
      return existingRun;
    }

    if (hasPendingWork) {
      cancel(reason: 'rescheduled');
    }

    _needsResume = false;
    final generation = _generation;
    final key = (
      ownerId: ownerId,
      selectedUid: selectedUid,
      generation: generation,
    );
    _activeKey = key;

    late final Future<void> run;
    run = _execute(
      ownerId: ownerId,
      selectedUid: selectedUid,
      generation: generation,
    ).whenComplete(() {
      if (identical(_activeRun, run)) {
        _activeRun = null;
        _activeKey = null;
      }
    });
    _activeRun = run;
    return run;
  }

  /// Cancels pending work and clears per-session completed step tracking.
  void resetSession({String reason = 'session_reset'}) {
    _completedSteps.clear();
    _sessionKey = null;
    _needsResume = false;
    cancel(reason: reason);
  }

  /// Cancels any pending delay timers and prevents further steps from
  /// executing for the previous generation.
  void cancel({required String reason}) {
    final hadWork = hasPendingWork;
    _generation++;
    for (final timer in List<Timer>.of(_activeTimers)) {
      timer.cancel();
    }
    _activeTimers.clear();
    for (final finish in List<void Function(bool)>.of(_activeWaiters)) {
      finish(false);
    }
    _activeWaiters.clear();
    _activeKey = null;
    _setInitialSyncing(false);

    if (_isSessionResetReason(reason) ||
        !isSignedIn() ||
        (_sessionKey != null &&
            (_sessionKey!.ownerId != currentOwnerId() ||
                _sessionKey!.selectedUid != currentSelectedUid()))) {
      _completedSteps.clear();
      _sessionKey = null;
      _needsResume = false;
    }

    if (hadWork) {
      AppLog.event(
        'startup_prewarm.cancelled',
        level: 'D',
        fields: {'reason': reason},
      );
    }
  }

  /// Pauses pending prewarm work on backgrounding and resumes unfinished steps
  /// when returning to the foreground for the same signed-in session.
  void handleAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.hidden ||
        state == AppLifecycleState.detached) {
      if (hasPendingWork) {
        _needsResume = true;
      }
      cancel(reason: 'app_background_${state.name}');
      return;
    }

    if (state == AppLifecycleState.resumed) {
      if (!_needsResume || _disposed || !isSignedIn()) return;
      final ownerId = currentOwnerId();
      final selectedUid = currentSelectedUid();
      if (ownerId == null) {
        _needsResume = false;
        return;
      }
      if (_sessionKey != (ownerId: ownerId, selectedUid: selectedUid)) {
        _completedSteps.clear();
        _sessionKey = null;
        _needsResume = false;
        return;
      }
      _needsResume = false;
      unawaited(schedule(ownerId: ownerId, selectedUid: selectedUid));
    }
  }

  void dispose() {
    _disposed = true;
    resetSession(reason: 'disposed');
  }

  static bool _isSessionResetReason(String reason) =>
      reason == 'auth_transition' ||
      reason == 'auth_changed' ||
      reason == 'account_switched' ||
      reason == 'session_reset' ||
      reason == 'disposed';

  void _setInitialSyncing(bool value) {
    if (_initialSyncing == value) return;
    _initialSyncing = value;
    onInitialSyncingChanged?.call(value);
  }

  bool _isCurrent(int ownerId, int? selectedUid, int generation) =>
      !_disposed &&
      generation == _generation &&
      isSignedIn() &&
      currentOwnerId() == ownerId &&
      currentSelectedUid() == selectedUid;

  static String _stage0StepKey(String stepName) => 'stage0:$stepName';
  static String _laneStepKey(String laneName, String stepName) =>
      '$laneName:$stepName';

  Future<bool> _waitForDelay(
    Duration delay, {
    required int ownerId,
    required int? selectedUid,
    required int generation,
  }) {
    if (!_isCurrent(ownerId, selectedUid, generation)) {
      return Future<bool>.value(false);
    }
    if (delay <= Duration.zero) {
      return Future<bool>.value(true);
    }
    final completer = Completer<bool>();
    late final Timer timer;
    void finish(bool proceeded) {
      if (!completer.isCompleted) {
        completer.complete(proceeded);
      }
    }

    timer = Timer(delay, () {
      _activeTimers.remove(timer);
      _activeWaiters.remove(finish);
      finish(_isCurrent(ownerId, selectedUid, generation));
    });
    _activeTimers.add(timer);
    _activeWaiters.add(finish);
    return completer.future;
  }

  Future<void> _execute({
    required int ownerId,
    required int? selectedUid,
    required int generation,
  }) async {
    try {
      // Stage 0: immediate local disk snapshot hydration.
      final stage0 = buildStage0Steps?.call(ownerId, selectedUid) ?? const [];
      if (stage0.isNotEmpty) {
        await _runStage0(
          steps: stage0,
          ownerId: ownerId,
          selectedUid: selectedUid,
          generation: generation,
        );
      }
      if (!_isCurrent(ownerId, selectedUid, generation)) return;

      final lanes = buildLanes(ownerId, selectedUid);
      if (lanes.isEmpty) return;

      // Determine pending core steps for cold-sync pill gating.
      final pendingCoreSteps = <String>{};
      for (final lane in lanes) {
        for (final step in lane.steps) {
          final key = _laneStepKey(lane.name, step.name);
          if ((lane.isCore || step.isCore) && !_completedSteps.contains(key)) {
            pendingCoreSteps.add(key);
          }
        }
      }

      if (pendingCoreSteps.isNotEmpty && isColdSession != null) {
        var isCold = false;
        try {
          isCold = await isColdSession!(ownerId, selectedUid);
        } catch (_) {
          isCold = false;
        }
        if (!_isCurrent(ownerId, selectedUid, generation)) return;
        if (isCold) {
          _setInitialSyncing(true);
          if (initialSyncTimeout > Duration.zero) {
            late final Timer safetyTimer;
            safetyTimer = Timer(initialSyncTimeout, () {
              _activeTimers.remove(safetyTimer);
              if (_isCurrent(ownerId, selectedUid, generation)) {
                _setInitialSyncing(false);
              }
            });
            _activeTimers.add(safetyTimer);
          }
        }
      }

      void markCoreStepSettled(String stepKey) {
        if (pendingCoreSteps.remove(stepKey) && pendingCoreSteps.isEmpty) {
          if (_isCurrent(ownerId, selectedUid, generation)) {
            _setInitialSyncing(false);
          }
        }
      }

      await Future.wait([
        for (final lane in lanes)
          _runLane(
            lane: lane,
            ownerId: ownerId,
            selectedUid: selectedUid,
            generation: generation,
            onStepSettled: markCoreStepSettled,
          ),
      ]);
    } finally {
      if (_isCurrent(ownerId, selectedUid, generation)) {
        _setInitialSyncing(false);
      }
    }
  }

  Future<void> _runStage0({
    required List<StartupPrewarmStep> steps,
    required int ownerId,
    required int? selectedUid,
    required int generation,
  }) async {
    if (steps.isEmpty || !_isCurrent(ownerId, selectedUid, generation)) return;
    AppLog.event(
      'startup_prewarm.stage.start',
      level: 'D',
      fields: {'stage': 0, 'stepCount': steps.length},
    );
    for (final step in steps) {
      if (!_isCurrent(ownerId, selectedUid, generation)) return;
      final key = _stage0StepKey(step.name);
      if (_completedSteps.contains(key)) continue;
      try {
        final predicate = step.shouldRun;
        if (predicate != null) {
          final allowed = await predicate();
          if (!_isCurrent(ownerId, selectedUid, generation)) return;
          if (!allowed) {
            _completedSteps.add(key);
            AppLog.event(
              'startup_prewarm.step.skipped',
              level: 'D',
              fields: {
                'stage': 0,
                'source': step.name,
                'reason': step.skipReason,
              },
            );
            continue;
          }
        }
        await step.run();
        if (_isCurrent(ownerId, selectedUid, generation)) {
          _completedSteps.add(key);
        }
      } catch (e) {
        AppLog.event(
          'startup_prewarm.step.failed',
          level: 'W',
          fields: {
            'stage': 0,
            'source': step.name,
            'errorType': e.runtimeType.toString(),
          },
        );
      }
    }
  }

  Future<void> _runLane({
    required StartupPrewarmLane lane,
    required int ownerId,
    required int? selectedUid,
    required int generation,
    required void Function(String stepKey) onStepSettled,
  }) async {
    if (lane.steps.isEmpty || !_isCurrent(ownerId, selectedUid, generation)) {
      return;
    }

    // Skip delay if every step in this lane already completed in this session.
    final hasUnfinished = lane.steps.any(
      (step) => !_completedSteps.contains(_laneStepKey(lane.name, step.name)),
    );
    if (!hasUnfinished) return;

    if (!await _waitForDelay(
      lane.delay,
      ownerId: ownerId,
      selectedUid: selectedUid,
      generation: generation,
    )) {
      return;
    }

    AppLog.event(
      'startup_prewarm.lane.start',
      level: 'D',
      fields: {'lane': lane.name, 'stepCount': lane.steps.length},
    );

    for (final step in lane.steps) {
      if (!_isCurrent(ownerId, selectedUid, generation)) return;
      final key = _laneStepKey(lane.name, step.name);
      if (_completedSteps.contains(key)) {
        onStepSettled(key);
        continue;
      }
      try {
        final predicate = step.shouldRun;
        if (predicate != null) {
          final allowed = await predicate();
          if (!_isCurrent(ownerId, selectedUid, generation)) return;
          if (!allowed) {
            _completedSteps.add(key);
            onStepSettled(key);
            AppLog.event(
              'startup_prewarm.step.skipped',
              level: 'D',
              fields: {
                'lane': lane.name,
                'source': step.name,
                'reason': step.skipReason,
              },
            );
            continue;
          }
        }
        await step.run();
        if (_isCurrent(ownerId, selectedUid, generation)) {
          _completedSteps.add(key);
          onStepSettled(key);
        }
      } catch (e) {
        if (_isCurrent(ownerId, selectedUid, generation)) {
          onStepSettled(key);
        }
        // Silent, sanitized diagnostic log only — never surface UI errors.
        AppLog.event(
          'startup_prewarm.step.failed',
          level: 'W',
          fields: {
            'lane': lane.name,
            'source': step.name,
            'errorType': e.runtimeType.toString(),
          },
        );
      }
    }
  }
}

Future<void> _prewarmHomeworkOverview(
  Ref ref,
  bool Function() isCurrent,
) async {
  final sub = ref.container.listen(homeworkOverviewProvider, (_, _) {});
  try {
    await ref
        .read(homeworkOverviewProvider.future)
        .timeout(const Duration(seconds: 25));
    if (!isCurrent()) return;
    await ref
        .read(homeworkOverviewProvider.notifier)
        .ensureFresh()
        .timeout(const Duration(seconds: 25));
  } finally {
    sub.close();
  }
}

Future<void> _prewarmCampusCard(Ref ref, bool Function() isCurrent) async {
  final sub = ref.container.listen(campusCardInfoProvider, (_, _) {});
  try {
    await ref.read(campusCardInfoProvider.future);
    if (!isCurrent()) return;
    await ref.read(campusCardInfoProvider.notifier).ensureFresh();
  } finally {
    sub.close();
  }
}

Future<void> _prewarmElectricity(
  Ref ref,
  bool Function() isCurrent, {
  required int ownerId,
  required int activeUid,
}) async {
  final sub = ref.container.listen(electricityProvider, (_, _) {});
  try {
    await ref.read(electricityProvider.future);
    if (!isCurrent()) return;
    final notifier = ref.read(electricityProvider.notifier);
    var hasRooms = await hasSavedElectricRooms(
      ownerId: ownerId,
      userId: activeUid,
    );
    if (!isCurrent()) return;
    if (!hasRooms) {
      final prefs = await SharedPreferences.getInstance();
      final attemptKey =
          'campus_card_dorm_autodetect_v1_${ownerId}_$activeUid';
      if (prefs.getBool(attemptKey) != true) {
        await prefs.setBool(attemptKey, true);
        final detected = await notifier.autoDetectPersonalRoom();
        if (!isCurrent()) return;
        if (detected != null) {
          hasRooms = true;
          await notifier.autoDetectSharedRoom(detected);
          if (!isCurrent()) return;
        }
      }
    }
    if (!hasRooms) return;
    await notifier.ensureFresh();
  } finally {
    sub.close();
  }
}

Future<void> _prewarmExams(Ref ref, bool Function() isCurrent) async {
  final sub = ref.container.listen(examSnapshotProvider, (_, _) {});
  try {
    await ref.read(examSnapshotProvider.future);
    if (!isCurrent()) return;
    await ref.read(examSnapshotProvider.notifier).checkForUpdates();
  } finally {
    sub.close();
  }
}

/// Silently triggers SWR hydration for grades without ever force-refreshing
/// fresh cached snapshots.
Future<void> _prewarmGrades(Ref ref, bool Function() isCurrent) async {
  final sub = ref.container.listen(gradeSnapshotProvider, (_, _) {});
  try {
    await ref.read(gradeSnapshotProvider.future);
    if (!isCurrent()) return;
  } finally {
    sub.close();
  }
}

/// Prewarms public campus notices using its built-in 30-minute per-source SWR
/// cache check (zero authentication required).
Future<void> _prewarmPublicNotices(Ref ref) async {
  ref.read(campusNoticesProvider);
}

final startupPrewarmProvider = Provider<StartupPrewarmCoordinator>((ref) {
  var disposed = false;

  bool isStillActive(int ownerId, int? selectedUid) {
    final auth = ref.read(authControllerProvider);
    return auth.isSignedIn &&
        auth.profile?.id == ownerId &&
        ref.read(selectedRollcallAccountProvider) == selectedUid;
  }

  final coordinator = StartupPrewarmCoordinator(
    isSignedIn: () => ref.read(authControllerProvider).isSignedIn,
    currentOwnerId: () => ref.read(authControllerProvider).profile?.id,
    currentSelectedUid: () => ref.read(selectedRollcallAccountProvider),
    buildStage0Steps: (ownerId, selectedUid) => [
      StartupPrewarmStep(
        name: 'campus_cached_data',
        run: () async {
          await ref.read(campusCachedDataProvider.future);
        },
      ),
    ],
    isColdSession: (ownerId, selectedUid) async {
      final cached = await ref.read(campusCachedDataProvider.future);
      return cached.schedule == null;
    },
    onInitialSyncingChanged: (syncing) {
      if (disposed) return;
      ref.read(startupInitialSyncingProvider.notifier).state = syncing;
    },
    buildLanes: (ownerId, selectedUid) {
      final activeUid = selectedUid ?? ownerId;
      return [
        // Lane 1: TronClass (lnt.xmu.edu.cn) — already authenticated at login.
        StartupPrewarmLane(
          name: 'tronclass',
          delay: Duration.zero,
          steps: [
            StartupPrewarmStep(
              name: 'homework_overview',
              isCore: true,
              run: () => _prewarmHomeworkOverview(
                ref,
                () => isStillActive(ownerId, selectedUid),
              ),
            ),
          ],
        ),
        // Lane 2: Academic (jw.xmu.edu.cn) — coalesces with academic init for
        // schedule -> profile -> progress, then continues to exams -> grades.
        StartupPrewarmLane(
          name: 'academic',
          delay: Duration.zero,
          steps: [
            StartupPrewarmStep(
              name: 'academic_init',
              isCore: true,
              run: () => ref
                  .read(academicInitializationProvider)
                  .ensureOwnerInitialized(ownerId: ownerId),
            ),
            StartupPrewarmStep(
              name: 'exams',
              shouldRun: () async {
                try {
                  final raw = await ref
                      .read(secureStoreProvider)
                      .read(academicStudentProfileKey(activeUid));
                  if (raw == null || raw.isEmpty) return true;
                  final profile = AcademicStudentProfile.fromJson(
                    jsonDecode(raw) as Map<String, dynamic>,
                  );
                  final label =
                      '${profile.educationLevel} ${profile.studentCategory}'
                          .toLowerCase();
                  final isGraduate =
                      label.contains('研') ||
                      label.contains('硕') ||
                      label.contains('博') ||
                      label.contains('graduate');
                  return !isGraduate;
                } catch (_) {
                  return true;
                }
              },
              skipReason: 'graduate_no_undergrad_exams',
              run: () => _prewarmExams(
                ref,
                () => isStillActive(ownerId, selectedUid),
              ),
            ),
            StartupPrewarmStep(
              name: 'grades',
              run: () => _prewarmGrades(
                ref,
                () => isStillActive(ownerId, selectedUid),
              ),
            ),
          ],
        ),
        // Lane 3: Campus Card (ecardpay.xmu.edu.cn) — runs concurrently while
        // jw.xmu.edu.cn is busy with slow schedule queries.
        StartupPrewarmLane(
          name: 'campus_card',
          delay: const Duration(milliseconds: 600),
          steps: [
            StartupPrewarmStep(
              name: 'campus_card',
              run: () => _prewarmCampusCard(
                ref,
                () => isStillActive(ownerId, selectedUid),
              ),
            ),
            StartupPrewarmStep(
              name: 'electricity',
              run: () => _prewarmElectricity(
                ref,
                () => isStillActive(ownerId, selectedUid),
                ownerId: ownerId,
                activeUid: activeUid,
              ),
            ),
          ],
        ),
        // Lane 4: Public Notices — zero auth, 30m SWR freshness window.
        StartupPrewarmLane(
          name: 'public_notices',
          delay: Duration.zero,
          steps: [
            StartupPrewarmStep(
              name: 'notices',
              run: () => _prewarmPublicNotices(ref),
            ),
          ],
        ),
      ];
    },
  );

  ref.listen(authControllerProvider, (previous, next) {
    if (previous?.profile?.id != next.profile?.id ||
        previous?.isSignedIn != next.isSignedIn) {
      coordinator.resetSession(reason: 'auth_changed');
    }
  });

  ref.listen(selectedRollcallAccountProvider, (previous, next) {
    if (previous != next) {
      coordinator.resetSession(reason: 'account_switched');
    }
  });

  AppLifecycleListener? lifecycle;
  try {
    WidgetsBinding.instance;
    lifecycle = AppLifecycleListener(
      onStateChange: coordinator.handleAppLifecycleState,
    );
  } catch (_) {
    // Pure Dart tests without an initialized WidgetsBinding skip lifecycle hooks.
  }

  ref.onDispose(() {
    disposed = true;
    lifecycle?.dispose();
    coordinator.dispose();
  });

  return coordinator;
});
