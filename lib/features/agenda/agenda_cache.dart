import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:xmu_hub/core/cache/cache_revisions.dart';
import 'package:xmu_hub/core/cache/course_catalog_store.dart';
import 'package:xmu_hub/features/homework/homework_cache.dart';
import 'package:xmu_hub/features/auth/auth_controller.dart';
import 'package:xmu_hub/features/rollcall/rollcall_account.dart';
import 'package:xmu_hub/features/schedule/academic_providers.dart';
import 'package:xmu_hub/features/schedule/academic_schedule.dart';
import 'package:xmu_hub/features/homework/homework_models.dart';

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
