import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:xmu_hub/core/capabilities/device_capabilities.dart';
import 'package:xmu_hub/core/identity/identity_scope.dart';
import 'browser_environment.dart';
import 'browser_session.dart';

IdentityCleanup browserProfileCleanup(Ref ref) => (ownerId, userId) async {
  if (!ref.read(deviceCapabilitiesProvider).isWindows) {
    await clearSharedWebViewData();
  } else if (ownerId != null) {
    await purgeWindowsBrowserProfile(
      ref,
      browserProfileName((ownerId: ownerId, userId: userId, assistId: userId)),
    );
  }
};
