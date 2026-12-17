import 'package:xmu_hub/features/monitor/detection_window_provider.dart';
import 'package:xmu_hub/features/auth/auth_controller.dart';
import 'package:xmu_hub/features/schedule/schedule_detection.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:xmu_hub/app/providers.dart';
import 'package:xmu_hub/core/session/session_key.dart';
import 'package:xmu_hub/features/assist/assist_controller.dart';
import 'package:xmu_hub/features/rollcall/rollcall_repository.dart';

/// [assistUserId] null = owner session; otherwise assist jar + roster deviceId.
final rollcallRepositoryForProvider = Provider.family<RollcallRepository, int?>(
  (ref, assistUserId) {
    final registry = ref.watch(sessionClientRegistryProvider);
    final key = assistUserId == null
        ? SessionKey.owner
        : SessionKey.assist(assistUserId);
    String? deviceOverride;
    if (assistUserId != null) {
      for (final e in ref.watch(assistControllerProvider).identities) {
        if (e.userId == assistUserId) {
          deviceOverride = e.deviceId;
          break;
        }
      }
    }
    return RollcallRepository(
      loadDetectionWindow: () async {
        await ref.read(detectionWindowProvider.notifier).ready;
        return readScheduleDetectionWindow(
          assistUserId ?? ref.read(authControllerProvider).profile?.id,
        );
      },
      http: registry.forKey(key),
      identity: ref.watch(deviceIdentityProvider),
      deviceIdOverride: deviceOverride,
      requireExplicitDeviceId: assistUserId != null,
    );
  },
);

final rollcallRepositoryProvider = Provider<RollcallRepository>((ref) {
  return ref.watch(rollcallRepositoryForProvider(null));
});
