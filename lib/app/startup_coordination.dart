import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:xmu_hub/app/academic_initialization.dart';
import 'package:xmu_hub/app/startup_prewarm.dart';
import 'package:xmu_hub/features/auth/auth_controller.dart';
import 'package:xmu_hub/features/rollcall/rollcall_account.dart';

// Resolve the other coordinator only when work starts. Both paths share the
// same per-container academic flights, including fresh-login credentials.
final academicInitializationProvider =
    Provider<AcademicInitializationCoordinator>((ref) {
      final coordinator = AcademicInitializationCoordinator(
        appRef: ref,
        schedulePrewarm: () =>
            ref.read(startupPrewarmProvider).scheduleForCurrentSession(),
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

final startupPrewarmProvider =
    Provider<StartupPrewarmCoordinator>(_buildPrewarm);

StartupPrewarmCoordinator _buildPrewarm(Ref ref) {
  return createStartupPrewarmCoordinator(
    ref,
    ensureAcademicInitialized: (ownerId) => ref
        .read(academicInitializationProvider)
        .ensureOwnerInitialized(ownerId: ownerId),
  );
}
