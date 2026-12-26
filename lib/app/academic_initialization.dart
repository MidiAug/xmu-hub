import 'dart:async';
import 'package:cookie_jar/cookie_jar.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:xmu_hub/app/startup_prewarm.dart';
import 'package:xmu_hub/features/academic/academic_progress_provider.dart';
import 'package:xmu_hub/features/academic/academic_student_profile_provider.dart';
import 'package:xmu_hub/features/auth/auth_controller.dart';
import 'package:xmu_hub/features/rollcall/rollcall_account.dart';
import 'package:xmu_hub/features/schedule/academic_providers.dart';

typedef AcademicScheduleInitialization =
    Future<void> Function(
      int ownerId, {
      CookieJar? sso,
      String? username,
      String? password,
    });

typedef AcademicInitializationStep =
    Future<void> Function(int ownerId, int? selectedUid);

/// Orders the existing academic providers after login without owning their data.
class AcademicInitializationCoordinator {
  AcademicInitializationCoordinator({
    this.appRef,
    required this.currentOwnerId,
    required this.currentSelectedUid,
  });

  final Ref? appRef;
  final int? Function() currentOwnerId;
  final int? Function() currentSelectedUid;
  final Map<
    ({int ownerId, int? selectedUid, int generation, bool freshLogin}),
    Future<void>
  >
  _flights = {};
  ({int ownerId, int? selectedUid, int generation})? _lastCompletedKey;
  int _generation = 0;
  bool _disposed = false;

  Future<void> initializeOwner({
    required int ownerId,
    CookieJar? sso,
    String? username,
    String? password,
  }) {
    final ref = appRef;
    if (ref == null) throw StateError('Coordinator has no application Ref');
    // Start and register the academic flight before scheduling startup prewarm
    // so Lane 2 coalesces onto this exact flight (including fresh-login SSO
    // credentials) instead of double-triggering schedule/profile/progress.
    final flight = _initializeOwnerCore(
      ref,
      ownerId: ownerId,
      sso: sso,
      username: username,
      password: password,
    );
    unawaited(ref.read(startupPrewarmProvider).scheduleForCurrentSession());
    return flight;
  }

  /// Returns an active in-flight initialization for [ownerId] and [selectedUid]
  /// in the current generation, preferring a fresh-login flight if present.
  Future<void>? activeFlightFor({
    required int ownerId,
    required int? selectedUid,
  }) {
    final generation = _generation;
    return _flights[(
          ownerId: ownerId,
          selectedUid: selectedUid,
          generation: generation,
          freshLogin: true,
        )] ??
        _flights[(
          ownerId: ownerId,
          selectedUid: selectedUid,
          generation: generation,
          freshLogin: false,
        )];
  }

  /// Awaits any in-flight or already-completed initialization for [ownerId]
  /// under the current selected identity, or starts a standard initialization
  /// if none has run in the current generation.
  Future<void> ensureOwnerInitialized({required int ownerId}) {
    final selectedUid = currentSelectedUid();
    if (!_isCurrent(ownerId, selectedUid, _generation)) {
      return Future<void>.value();
    }
    final active = activeFlightFor(
      ownerId: ownerId,
      selectedUid: selectedUid,
    );
    if (active != null) return active;
    if (_lastCompletedKey ==
        (
          ownerId: ownerId,
          selectedUid: selectedUid,
          generation: _generation,
        )) {
      return Future<void>.value();
    }
    final ref = appRef;
    if (ref == null) throw StateError('Coordinator has no application Ref');
    return _initializeOwnerCore(ref, ownerId: ownerId);
  }

  Future<void> _initializeOwnerCore(
    Ref ref, {
    required int ownerId,
    CookieJar? sso,
    String? username,
    String? password,
  }) {
    return initialize(
      ownerId: ownerId,
      syncSchedule: (uid, {sso, username, password}) async {
        await ref
            .read(academicSyncProvider)
            .sync(uid, sso: sso, username: username, password: password);
        if (username != null &&
            ref.read(authControllerProvider).profile?.id == uid) {
          ref.read(academicRevisionProvider.notifier).state++;
        }
      },
      loadProfile: (uid, _) => initializeAcademicStudentProfile(ref, uid),
      loadProgress: (uid, selectedUid) => initializeAcademicProgress(
        ref,
        ownerId: uid,
        selectedUid: selectedUid,
      ),
      sso: sso,
      username: username,
      password: password,
    );
  }

  void invalidate() {
    _generation++;
    _lastCompletedKey = null;
  }

  void dispose() {
    _disposed = true;
    invalidate();
  }

  Future<void> initialize({
    required int ownerId,
    required AcademicScheduleInitialization syncSchedule,
    required AcademicInitializationStep loadProfile,
    required AcademicInitializationStep loadProgress,
    CookieJar? sso,
    String? username,
    String? password,
  }) {
    final selectedUid = currentSelectedUid();
    if (!_isCurrent(ownerId, selectedUid, _generation)) {
      return Future<void>.value();
    }
    final generation = _generation;
    final freshLogin = username != null || password != null || sso != null;
    if (!freshLogin) {
      final activeFresh = _flights[(
        ownerId: ownerId,
        selectedUid: selectedUid,
        generation: generation,
        freshLogin: true,
      )];
      if (activeFresh != null) return activeFresh;
    }
    final key = (
      ownerId: ownerId,
      selectedUid: selectedUid,
      generation: generation,
      freshLogin: freshLogin,
    );
    final existing = _flights[key];
    if (existing != null) return existing;

    late final Future<void> flight;
    flight =
        _run(
          ownerId: ownerId,
          selectedUid: selectedUid,
          generation: generation,
          syncSchedule: syncSchedule,
          loadProfile: loadProfile,
          loadProgress: loadProgress,
          sso: sso,
          username: username,
          password: password,
        ).whenComplete(() {
          if (identical(_flights[key], flight)) _flights.remove(key);
        });
    _flights[key] = flight;
    return flight;
  }

  Future<void> _run({
    required int ownerId,
    required int? selectedUid,
    required int generation,
    required AcademicScheduleInitialization syncSchedule,
    required AcademicInitializationStep loadProfile,
    required AcademicInitializationStep loadProgress,
    CookieJar? sso,
    String? username,
    String? password,
  }) async {
    try {
      await syncSchedule(
        ownerId,
        sso: sso,
        username: username,
        password: password,
      );
    } catch (_) {
      // Each business provider owns its own failure state and retry policy.
    }
    if (!_isCurrent(ownerId, selectedUid, generation)) return;

    try {
      await loadProfile(ownerId, selectedUid);
    } catch (_) {
      // A profile failure must not prevent the selected identity from loading.
    }
    if (!_isCurrent(ownerId, selectedUid, generation)) return;

    try {
      await loadProgress(ownerId, selectedUid);
    } catch (_) {
      // The progress page/provider remains the owner of its recovery state.
    }
    if (_isCurrent(ownerId, selectedUid, generation)) {
      _lastCompletedKey = (
        ownerId: ownerId,
        selectedUid: selectedUid,
        generation: generation,
      );
    }
  }

  bool _isCurrent(int ownerId, int? selectedUid, int generation) =>
      !_disposed &&
      generation == _generation &&
      currentOwnerId() == ownerId &&
      currentSelectedUid() == selectedUid;
}

final academicInitializationProvider =
    Provider<AcademicInitializationCoordinator>((ref) {
      final coordinator = AcademicInitializationCoordinator(
        appRef: ref,
        currentOwnerId: () => ref.read(authControllerProvider).profile?.id,
        currentSelectedUid: () => ref.read(selectedRollcallAccountProvider),
      );
      ref.listen(authControllerProvider, (previous, next) {
        if (previous?.profile?.id != next.profile?.id ||
            previous?.isSignedIn != next.isSignedIn) {
          coordinator.invalidate();
        }
      });
      ref.listen(selectedRollcallAccountProvider, (previous, next) {
        if (previous != next) {
          coordinator.invalidate();
          // A restored or manually selected identity starts its own warm-up;
          // cancelling the old queue alone would leave imported accounts cold.
          final auth = ref.read(authControllerProvider);
          if (auth.isSignedIn && auth.profile != null) {
            unawaited(coordinator.initializeOwner(ownerId: auth.profile!.id));
          }
        }
      });
      ref.onDispose(coordinator.dispose);
      return coordinator;
    });

/// Holds the auto-dispose profile provider until its existing read/refresh settles.
Future<void> initializeAcademicStudentProfile(Ref ref, int ownerId) async {
  final profileProvider = academicStudentProfileProvider(ownerId);
  final profileSubscription = ref.container.listen(profileProvider, (_, _) {});
  try {
    try {
      await ref.read(profileProvider.future);
      final refresh = ref.read(profileProvider.notifier).backgroundRefresh;
      if (refresh != null) await refresh;
    } catch (_) {
      // Keep progressing; the feature owns its cached value and warning.
    }
  } finally {
    profileSubscription.close();
  }
}

/// Holds the progress provider through its cache read and its own refresh check.
Future<void> initializeAcademicProgress(
  Ref ref, {
  required int ownerId,
  required int? selectedUid,
}) async {
  bool current() =>
      ref.read(authControllerProvider).profile?.id == ownerId &&
      ref.read(selectedRollcallAccountProvider) == selectedUid;
  if (!current()) return;
  final progressSubscription = ref.container.listen(
    academicProgressProvider,
    (_, _) {},
  );
  try {
    try {
      await ref.read(academicProgressProvider.future);
    } catch (_) {
      // The provider keeps its own recovery state for a later page visit.
    }
    if (current()) {
      await ref.read(academicProgressProvider.notifier).checkForUpdates();
    }
  } finally {
    progressSubscription.close();
  }
}
