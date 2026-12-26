import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:xmu_hub/core/academic/campus_clock.dart';

export 'package:xmu_hub/core/academic/campus_clock.dart';
export 'package:xmu_hub/features/agenda/agenda_cache.dart';

/// Synchronous access to the shared minute-projected UI time.
final campusTimeProvider = Provider.autoDispose<DateTime>((ref) {
  return ref.watch(campusClockProvider).valueOrNull ??
      ref.watch(campusNowProvider)();
});
