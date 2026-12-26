import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:xmu_hub/core/cache/cache_invalidation.dart';
import 'package:xmu_hub/core/cache/cache_registry.dart';
import 'package:xmu_hub/core/cache/remote_course_cache.dart';

import 'session_lifecycle_participants.dart';
import 'session_lifecycle_registry.dart';

/// Auth transitions invalidate owner views without deleting disk snapshots.
void invalidateOwnerRemoteMemory(Ref ref) {
  // Advance the fence synchronously before disposing providers. Late responses
  // must not publish or persist data from the previous authentication session.
  ref
      .read(cacheInvalidationBusProvider)
      .emit(
        CacheInvalidationEvent(
          domains: CacheDomain.values.toSet(),
          refreshActive: false,
          reason: 'auth_transition',
        ),
      );

  ref
      .read(sessionLifecycleRegistryProvider)
      .run(SessionLifecyclePhase.authTransition, ref.container);
}

/// The explicit clear action covers owner and imported accounts.
Future<void> clearRemoteCourseData(WidgetRef ref) async {
  final registry = ref.read(sessionLifecycleRegistryProvider);
  final container = ProviderScope.containerOf(ref.context, listen: false);
  // Enter the barrier (advancing clearEpoch) before any invalidation or await.
  final clearing = clearRemoteCourseCache(
    beforeDelete: registry.prepareDeletion(ref),
  );
  ref
      .read(cacheInvalidationBusProvider)
      .emit(CacheInvalidationEvent.explicitClearAll());
  registry.run(SessionLifecyclePhase.preClear, container);
  await clearing;
  // The settings page can close while deletion is in flight.
  container
      .read(cacheInvalidationBusProvider)
      .emit(CacheInvalidationEvent.explicitClearAll());
  container.read(cacheTelemetryProvider).reset();
  registry.run(SessionLifecyclePhase.postClear, container);
}

/// Watched once by the app shell to keep the listener alive.
final sessionLifecycleProvider = Provider<void>((ref) {
  watchOwnerTransitions(ref, (previousOwner) {
    invalidateOwnerRemoteMemory(ref);
    ref.read(sessionLifecycleRegistryProvider).cleanup(ref, previousOwner);
  });
});
