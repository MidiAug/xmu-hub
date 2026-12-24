import 'dart:async';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:xmu_hub/core/cache/cache_revisions.dart';
import 'package:xmu_hub/core/cache/course_catalog_store.dart';
import 'package:xmu_hub/features/homework/homework_cache.dart';
import 'package:xmu_hub/features/auth/auth_controller.dart';
import 'package:xmu_hub/features/rollcall/rollcall_account.dart';
import 'package:xmu_hub/features/schedule/academic_providers.dart';
import 'package:xmu_hub/features/schedule/academic_schedule.dart';
import 'package:xmu_hub/features/homework/homework_models.dart';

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

/// Synchronous access to the shared minute-projected UI time.
final campusTimeProvider = Provider.autoDispose<DateTime>((ref) {
  return ref.watch(campusClockProvider).valueOrNull ??
      ref.watch(campusNowProvider)();
});

class CampusCachedData {
  const CampusCachedData({
    this.schedule,
    this.homework = const [],
    bool hasHomeworkCache = false,
    HomeworkCacheCoverage? homeworkCoverage,
    this.homeworkCachedCourses = 0,
    this.homeworkTotalCourses = 0,
    this.homeworkUpdatedAt,
  }) : homeworkCoverage =
           homeworkCoverage ??
           (hasHomeworkCache
               ? HomeworkCacheCoverage.complete
               : HomeworkCacheCoverage.unknown);
  final AcademicSchedule? schedule;
  final List<HomeworkItem> homework;
  final HomeworkCacheCoverage homeworkCoverage;
  final int homeworkCachedCourses, homeworkTotalCourses;
  final DateTime? homeworkUpdatedAt;
  bool get hasHomeworkCache =>
      homeworkCoverage != HomeworkCacheCoverage.unknown;
}

/// Reads disk snapshots only. Mounting this summary cannot scan courses or log in.
final campusCachedDataProvider = FutureProvider.autoDispose<CampusCachedData>((
  ref,
) async {
  ref.keepAlive();
  ref.watch(academicRevisionProvider);
  ref.watch(homeworkCacheRevisionProvider);
  ref.watch(homeworkSubmissionRevisionProvider);
  final auth = ref.watch(
    authControllerProvider.select(
      (s) => (isSignedIn: s.isSignedIn, uid: s.profile?.id),
    ),
  );
  final scope = ref.watch(selectedRollcallAccountProvider);
  final uid = scope ?? auth.uid;
  if (!auth.isSignedIn || uid == null) return const CampusCachedData();
  final scheduleFuture = ref.watch(academicCachedScheduleProvider(uid).future);
  final rawCatalogFuture = CourseCatalogStore.read(uid);
  final schedule = await scheduleFuture;
  final rawCatalog = await rawCatalogFuture;
  final catalog = rawCatalog == null
      ? null
      : projectAcademicCatalog(rawCatalog, schedule);
  final homework = await readPendingCachedHomework(uid, catalog);
  return CampusCachedData(
    schedule: schedule,
    homework: homework.items,
    homeworkCoverage: homework.coverage,
    homeworkCachedCourses: homework.cachedCourses,
    homeworkTotalCourses: homework.totalCourses,
    homeworkUpdatedAt: homework.lastUpdatedAt,
  );
});
