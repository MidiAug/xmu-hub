import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:xmu_hub/app/session_lifecycle.dart';
import 'package:xmu_hub/app/session_lifecycle_participants.dart';
import 'package:xmu_hub/app/session_lifecycle_registry.dart';
import 'package:xmu_hub/core/cache/cache_invalidation.dart';
import 'package:xmu_hub/core/cache/cache_registry.dart';

void main() {
  testWidgets('clear finishes all domains after the initiating page unmounts', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    final release = Completer<void>();
    final phases = <String>[];
    final registry = SessionLifecycleRegistry(
      prepareDeletion: (_) =>
          () => release.future,
      signOut: const [],
      participants: {
        SessionLifecyclePhase.preClear: [(_) => phases.add('before')],
        SessionLifecyclePhase.postClear: [
          (_) => phases.add('after'),
          (_) => phases.add('last'),
        ],
      },
    );
    final container = ProviderContainer(
      overrides: [sessionLifecycleRegistryProvider.overrideWithValue(registry)],
    );
    addTearDown(container.dispose);
    late WidgetRef page;
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: Consumer(
          builder: (_, ref, _) {
            page = ref;
            return const SizedBox();
          },
        ),
      ),
    );
    final context = page.context;
    final bus = container.read(cacheInvalidationBusProvider);
    final telemetry = container.read(cacheTelemetryProvider);
    final clearing = clearRemoteCourseData(page);
    await tester.pumpWidget(const SizedBox());
    expect(context.mounted, isFalse);
    expect(phases, ['before']);
    for (final domain in CacheDomain.values) {
      expect(bus.revisionFor(domain), 1, reason: domain.name);
    }
    telemetry.recordHit(CacheDomain.courses);
    release.complete();
    await clearing;
    expect(telemetry.snapshot(), isEmpty);
    expect(phases, ['before', 'after', 'last']);
    for (final domain in CacheDomain.values) {
      expect(bus.revisionFor(domain), 2, reason: domain.name);
    }
  });

  testWidgets('clear fences synchronously and isolates participant failures', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    final release = Completer<void>();
    final phases = <String>[];
    final registry = SessionLifecycleRegistry(
      prepareDeletion: (_) =>
          () => release.future,
      signOut: const [],
      participants: {
        SessionLifecyclePhase.preClear: [
          (_) => throw StateError('isolated failure'),
          (_) => phases.add('before'),
        ],
        SessionLifecyclePhase.postClear: [(_) => phases.add('after')],
      },
    );
    late WidgetRef ref;
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          sessionLifecycleRegistryProvider.overrideWithValue(registry),
        ],
        child: Consumer(
          builder: (_, r, _) {
            ref = r;
            return const SizedBox();
          },
        ),
      ),
    );
    final bus = ref.read(cacheInvalidationBusProvider);
    final epoch = RemoteCacheBarrier.clearEpoch;
    final clearing = clearRemoteCourseData(ref);
    expect(RemoteCacheBarrier.clearEpoch, epoch + 1);
    expect(RemoteCacheBarrier.clearing, isTrue);
    expect(bus.revisionFor(CacheDomain.courses), 1);
    expect(phases, ['before']);
    release.complete();
    await clearing;
    expect(RemoteCacheBarrier.clearing, isFalse);
    expect(bus.revisionFor(CacheDomain.courses), 2);
    expect(phases, ['before', 'after']);
  });
}
