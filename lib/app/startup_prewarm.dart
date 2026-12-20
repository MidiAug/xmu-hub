import 'dart:async';
import 'dart:convert';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:xmu_hub/core/logging/app_log.dart';
import 'package:xmu_hub/features/auth/auth_controller.dart';
import 'package:xmu_hub/features/campus/campus_summary_providers.dart';
import 'package:xmu_hub/features/campus_card/campus_card_providers.dart';
import 'package:xmu_hub/features/campus_card/electricity_provider.dart';
import 'package:xmu_hub/features/exams/exam_providers.dart';
import 'package:xmu_hub/features/homework/homework_overview.dart';
import 'package:xmu_hub/features/rollcall/rollcall_account.dart';
import 'package:xmu_hub/features/schedule/academic_providers.dart';

typedef StartupPrewarmAction = Future<void> Function();

/// One bounded prewarm step belonging to a stage.
class StartupPrewarmStep {
  const StartupPrewarmStep({
    required this.name,
    required this.run,
    this.shouldRun,
    this.skipReason = 'skipped',
  });

  final String name;
  final StartupPrewarmAction run;
  final FutureOr<bool> Function()? shouldRun;
  final String skipReason;
}

typedef StartupPrewarmStepsBuilder =
    List<StartupPrewarmStep> Function(int ownerId, int? selectedUid);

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

/// Coordinates staged, throttled background prewarm after login or session
/// restore without owning any parallel cache or bypassing provider SWR rules.
///
/// Stages:
/// - Stage 0 (immediate, non-blocking): hydrate local disk snapshots so UI
///   renders cached state immediately without waiting on network.
/// - Stage 1 (short delay, default 300ms): silently revalidate stale core data
///   (homework overview, schedule) via existing provider contracts.
/// - Stage 2 (idle delay, default 1.5s, strictly serial): silently revalidate
///   stale secondary data (campus card balance, saved dorm electricity, exams).
///
/// Any auth transition, account switch, app backgrounding, or disposal cancels
/// pending timers and stops subsequent stages immediately.
class StartupPrewarmCoordinator {
  StartupPrewarmCoordinator({
    required this.isSignedIn,
    required this.currentOwnerId,
    required this.currentSelectedUid,
    this.buildStage0Steps,
    required this.buildStage1Steps,
    required this.buildStage2Steps,
    this.stage1Delay = const Duration(milliseconds: 300),
    this.stage2Delay = const Duration(milliseconds: 1500),
  });

  final bool Function() isSignedIn;
  final int? Function() currentOwnerId;
  final int? Function() currentSelectedUid;
  final StartupPrewarmStepsBuilder? buildStage0Steps;
  final StartupPrewarmStepsBuilder buildStage1Steps;
  final StartupPrewarmStepsBuilder buildStage2Steps;
  final Duration stage1Delay;
  final Duration stage2Delay;

  int _generation = 0;
  bool _disposed = false;
  ({int ownerId, int? selectedUid, int generation})? _activeKey;
  Future<void>? _activeRun;
  final Set<Timer> _activeTimers = {};
  final Set<void Function(bool)> _activeWaiters = {};

  bool get hasPendingWork => _activeRun != null || _activeTimers.isNotEmpty;

  /// Schedules staged prewarm for the currently signed-in account, if any.
  Future<void> scheduleForCurrentSession() {
    if (_disposed || !isSignedIn()) return Future<void>.value();
    final ownerId = currentOwnerId();
    if (ownerId == null) return Future<void>.value();
    return schedule(ownerId: ownerId, selectedUid: currentSelectedUid());
  }

  /// Schedules staged prewarm for [ownerId] and [selectedUid].
  ///
  /// Duplicate calls for the same active session coalesce into the existing run.
  Future<void> schedule({required int ownerId, int? selectedUid}) {
    if (_disposed || !isSignedIn()) return Future<void>.value();
    if (currentOwnerId() != ownerId || currentSelectedUid() != selectedUid) {
      return Future<void>.value();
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

    // Cancel any stale session's pending timers before starting a new queue.
    if (hasPendingWork) {
      cancel(reason: 'rescheduled');
    }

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

  /// Cancels any pending delay timers and prevents further stages/steps from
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
    if (hadWork) {
      AppLog.event(
        'startup_prewarm.cancelled',
        level: 'D',
        fields: {'reason': reason},
      );
    }
  }

  /// Cancels pending prewarm stages when the app moves to the background.
  void handleAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.hidden ||
        state == AppLifecycleState.detached) {
      cancel(reason: 'app_background_${state.name}');
    }
  }

  void dispose() {
    _disposed = true;
    cancel(reason: 'disposed');
  }

  bool _isCurrent(int ownerId, int? selectedUid, int generation) =>
      !_disposed &&
      generation == _generation &&
      isSignedIn() &&
      currentOwnerId() == ownerId &&
      currentSelectedUid() == selectedUid;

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
    // Stage 0: non-blocking local disk snapshot hydration.
    final stage0 = buildStage0Steps?.call(ownerId, selectedUid) ?? const [];
    if (stage0.isNotEmpty) {
      await _runStage(
        stage: 0,
        steps: stage0,
        ownerId: ownerId,
        selectedUid: selectedUid,
        generation: generation,
      );
    }
    if (!_isCurrent(ownerId, selectedUid, generation)) return;

    // Stage 1: short post-first-frame delay for high-frequency core data.
    if (!await _waitForDelay(
      stage1Delay,
      ownerId: ownerId,
      selectedUid: selectedUid,
      generation: generation,
    )) {
      return;
    }
    await _runStage(
      stage: 1,
      steps: buildStage1Steps(ownerId, selectedUid),
      ownerId: ownerId,
      selectedUid: selectedUid,
      generation: generation,
    );
    if (!_isCurrent(ownerId, selectedUid, generation)) return;

    // Stage 2: idle delay, strictly serial (concurrency = 1 <= 2).
    if (!await _waitForDelay(
      stage2Delay,
      ownerId: ownerId,
      selectedUid: selectedUid,
      generation: generation,
    )) {
      return;
    }
    await _runStage(
      stage: 2,
      steps: buildStage2Steps(ownerId, selectedUid),
      ownerId: ownerId,
      selectedUid: selectedUid,
      generation: generation,
    );
  }

  Future<void> _runStage({
    required int stage,
    required List<StartupPrewarmStep> steps,
    required int ownerId,
    required int? selectedUid,
    required int generation,
  }) async {
    if (steps.isEmpty || !_isCurrent(ownerId, selectedUid, generation)) return;
    AppLog.event(
      'startup_prewarm.stage.start',
      level: 'D',
      fields: {'stage': stage, 'stepCount': steps.length},
    );
    for (final step in steps) {
      if (!_isCurrent(ownerId, selectedUid, generation)) return;
      try {
        final predicate = step.shouldRun;
        if (predicate != null) {
          final allowed = await predicate();
          if (!_isCurrent(ownerId, selectedUid, generation)) return;
          if (!allowed) {
            AppLog.event(
              'startup_prewarm.step.skipped',
              level: 'D',
              fields: {
                'stage': stage,
                'source': step.name,
                'reason': step.skipReason,
              },
            );
            continue;
          }
        }
        await step.run();
      } catch (e) {
        // Silent, sanitized diagnostic log only — never surface UI errors.
        AppLog.event(
          'startup_prewarm.step.failed',
          level: 'W',
          fields: {
            'stage': stage,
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
    await ref.read(homeworkOverviewProvider.future);
    if (!isCurrent()) return;
    await ref.read(homeworkOverviewProvider.notifier).ensureFresh();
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

Future<void> _prewarmElectricity(Ref ref, bool Function() isCurrent) async {
  final sub = ref.container.listen(electricityProvider, (_, _) {});
  try {
    await ref.read(electricityProvider.future);
    if (!isCurrent()) return;
    await ref.read(electricityProvider.notifier).ensureFresh();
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

final startupPrewarmProvider = Provider<StartupPrewarmCoordinator>((ref) {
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
    buildStage1Steps: (ownerId, selectedUid) => [
      StartupPrewarmStep(
        name: 'homework_overview',
        run: () => _prewarmHomeworkOverview(
          ref,
          () => isStillActive(ownerId, selectedUid),
        ),
      ),
      StartupPrewarmStep(
        name: 'schedule',
        run: () => ref.read(academicSyncProvider).sync(selectedUid ?? ownerId),
      ),
    ],
    buildStage2Steps: (ownerId, selectedUid) {
      final activeUid = selectedUid ?? ownerId;
      return [
        StartupPrewarmStep(
          name: 'campus_card',
          run: () => _prewarmCampusCard(
            ref,
            () => isStillActive(ownerId, selectedUid),
          ),
        ),
        StartupPrewarmStep(
          name: 'electricity',
          shouldRun: () =>
              hasSavedElectricRooms(ownerId: ownerId, userId: activeUid),
          skipReason: 'no_saved_dorm',
          run: () => _prewarmElectricity(
            ref,
            () => isStillActive(ownerId, selectedUid),
          ),
        ),
        StartupPrewarmStep(
          name: 'exams',
          run: () => _prewarmExams(
            ref,
            () => isStillActive(ownerId, selectedUid),
          ),
        ),
      ];
    },
  );

  ref.listen(authControllerProvider, (previous, next) {
    if (previous?.profile?.id != next.profile?.id ||
        previous?.isSignedIn != next.isSignedIn) {
      coordinator.cancel(reason: 'auth_changed');
    }
  });

  ref.listen(selectedRollcallAccountProvider, (previous, next) {
    if (previous != next) {
      coordinator.cancel(reason: 'account_switched');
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
    lifecycle?.dispose();
    coordinator.dispose();
  });

  return coordinator;
});
