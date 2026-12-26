import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:xmu_hub/core/logging/app_log.dart';

enum SessionLifecyclePhase { authTransition, preClear, postClear }

typedef SessionLifecycleParticipant =
    void Function(ProviderContainer container);
typedef SignOutCleanup = Future<void> Function(Ref ref, int? previousOwner);
typedef BeforeDelete = Future<void> Function();

/// Memory participants must run synchronously, including during auth changes.
/// Only disk and browser cleanup may outlive the initiating call.
class SessionLifecycleRegistry {
  const SessionLifecycleRegistry({
    required this.participants,
    required this.prepareDeletion,
    required this.signOut,
  });

  final Map<SessionLifecyclePhase, List<SessionLifecycleParticipant>>
  participants;
  final BeforeDelete Function(WidgetRef ref) prepareDeletion;
  final List<SignOutCleanup> signOut;

  void run(SessionLifecyclePhase phase, ProviderContainer container) {
    final actions = participants[phase];
    if (actions == null) return;
    for (final participant in actions) {
      try {
        participant(container);
      } catch (error) {
        AppLog.e('Session participant failed: ${phase.name}', error: error);
      }
    }
  }

  void cleanup(Ref ref, int? previousOwner) {
    for (final action in signOut) {
      unawaited(
        Future<void>.sync(() => action(ref, previousOwner)).catchError(
          (Object error) => AppLog.e('Sign-out cleanup failed', error: error),
        ),
      );
    }
  }
}
