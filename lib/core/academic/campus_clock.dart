import 'dart:async';
import 'package:flutter_riverpod/flutter_riverpod.dart';

final campusNowProvider = Provider<DateTime Function()>((ref) => DateTime.now);

/// Builds a minute-boundary-aligned UI clock stream whose timer stops whenever
/// all listeners pause or dispose.
Stream<DateTime> createMinuteClockStream(
  Ref ref,
  DateTime Function() clock, {
  bool emitInitial = true,
}) {
  final controller = StreamController<DateTime>();
  Timer? timer;

  void stop() {
    timer?.cancel();
    timer = null;
  }

  void scheduleNext(DateTime reference) {
    stop();
    final delayMs = 60000 - reference.millisecondsSinceEpoch % 60000;
    timer = Timer(Duration(milliseconds: delayMs), () {
      final now = clock();
      if (!controller.isClosed) {
        controller.add(now);
        scheduleNext(now);
      }
    });
  }

  void start({required bool emitNow}) {
    final now = clock();
    if (emitNow && !controller.isClosed) {
      controller.add(now);
    }
    scheduleNext(now);
  }

  start(emitNow: emitInitial);
  // Stop the local timer as soon as the last visible consumer leaves, including
  // the auto-dispose grace frame. Resume only if a consumer returns.
  ref.onCancel(stop);
  ref.onResume(() => start(emitNow: true));
  ref.onDispose(() {
    stop();
    unawaited(controller.close());
  });
  return controller.stream;
}

/// Minute-aligned UI clock. No HTTP or detection work; disposed with consumers.
final campusClockProvider = StreamProvider.autoDispose<DateTime>((ref) {
  final clock = ref.watch(campusNowProvider);
  return createMinuteClockStream(ref, clock);
});
