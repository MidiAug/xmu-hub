import 'dart:async';
import 'dart:io';

import 'package:xmu_hub/app/providers.dart';
import 'package:xmu_hub/app/startup_prewarm.dart';
import 'package:xmu_hub/core/network/campus_cas_client.dart';
import 'package:xmu_hub/features/academic/academic_student_profile_provider.dart';
import 'package:xmu_hub/features/assist/assist_controller.dart';
import 'package:xmu_hub/features/browser/browser_environment.dart';
import 'package:xmu_hub/features/lifestyle/life_service_balance.dart';
import 'package:xmu_hub/features/study_resources/study_resource_providers.dart';
import 'package:xmu_hub/features/finance/finance_providers.dart';
import 'package:xmu_hub/features/student_affairs/student_affairs_providers.dart';
import 'package:xmu_hub/features/courseware/courseware_providers.dart';
import 'package:xmu_hub/features/notices/notice_providers.dart';
import 'package:xmu_hub/features/ta_management/ta_management_providers.dart';
import 'package:xmu_hub/features/lectures/lecture_requirement_provider.dart';
import 'package:xmu_hub/features/lectures/lecture_provider.dart';
import 'package:xmu_hub/features/classrooms/classroom_providers.dart';
import 'package:xmu_hub/features/campus_card/electricity_provider.dart';
import 'package:xmu_hub/features/campus_card/campus_card_providers.dart';
import 'package:xmu_hub/core/cache/cache_invalidation.dart';
import 'package:xmu_hub/core/cache/cache_registry.dart';
import 'package:xmu_hub/core/cache/remote_course_cache.dart';
import 'package:xmu_hub/features/logistics/logistics_provider.dart';
import 'package:xmu_hub/core/cache/cache_revisions.dart';
import 'package:xmu_hub/features/campus/campus_summary_providers.dart';
import 'package:xmu_hub/features/exams/exam_providers.dart';
import 'package:xmu_hub/features/academic/academic_progress_provider.dart';
import 'package:xmu_hub/features/grades/grade_providers.dart';
import 'package:xmu_hub/features/homework/homework_overview.dart';
import 'package:xmu_hub/features/schedule/academic_providers.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:xmu_hub/features/auth/auth_controller.dart';
import 'package:xmu_hub/features/auth/auth_models.dart';
import 'package:xmu_hub/features/homework/homework_providers.dart';
import 'package:xmu_hub/features/rollcall/course_catalog_providers.dart';
import 'package:xmu_hub/features/rollcall/rollcall_providers.dart';
import 'package:xmu_hub/features/ta_grading/ta_providers.dart';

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
  ref.read(startupPrewarmProvider).cancel(reason: 'auth_transition');
  CampusSsoCookiePool.clear();
  ref.read(studyRepoMetaProvider.notifier).clearRemoteMemory();
  ref.read(academicRevisionProvider.notifier).state++;
  ref.read(homeworkCacheRevisionProvider.notifier).state++;
  ref.read(lectureCacheRevisionProvider.notifier).state++;
  ref.read(academicProgressCacheRevisionProvider.notifier).state++;
  ref.invalidate(campusCachedDataProvider);
  ref.invalidate(homeworkOverviewProvider);
  ref.invalidate(homeworkSubmissionProvider);
  ref.invalidate(gradeSnapshotProvider);
  ref.invalidate(examSnapshotProvider);
  ref.invalidate(academicProgressProvider);
  ref.invalidate(taRepositoryProvider);
  ref.invalidate(logisticsProvider);
  ref.read(examCacheRevisionProvider.notifier).state++;
  ref.invalidate(financeProvider);
  ref.invalidate(studentAffairsProvider);
  ref.invalidate(coursewareContentProvider);
  ref.invalidate(coursewareRepositoryProvider);
  ref.invalidate(campusNoticesProvider);
  ref.invalidate(taManagementProvider);
  ref.invalidate(taTeachingClassesProvider);
  ref.invalidate(campusCardInfoProvider);
  ref.invalidate(classroomProvider);
  ref.invalidate(lectureProvider);
  ref.invalidate(lectureRequirementProvider);
  ref.invalidate(electricityProvider);
  ref.invalidate(cachedElectricityProvider);
  ref.invalidate(campusCardCachedInfoProvider);
  ref.invalidate(courseCatalogProvider);
  ref.invalidate(courseHistoryProvider);
  ref.invalidate(homeworkTodosProvider);
  ref.invalidate(courseHomeworkProvider);
  ref.invalidate(activeRollcallsProvider(null));
  ref.invalidate(sessionPriorProvider);
  ref.read(seenInProgressCourseIdsProvider.notifier).state = {};
  ref.read(selectedCoursewareCourseIdProvider.notifier).state = null;
  ref.invalidate(lifeServiceSnapshotProvider);
  ref.invalidate(academicSyncProvider);
  ref.invalidate(academicStudentProfileProvider);
}

/// The explicit clear action covers owner and imported accounts.
Future<void> clearRemoteCourseData(WidgetRef ref) async {
  // Fence academic and public GitHub requests before disk deletion starts, so an old
  // response cannot recreate a key already removed by the cleanup loop.
  ref
      .read(cacheInvalidationBusProvider)
      .emit(
        const CacheInvalidationEvent(
          domains: {
            CacheDomain.studyResources,
            CacheDomain.grades,
            CacheDomain.exams,
            CacheDomain.academicProgress,
          },
          refreshActive: false,
          reason: 'explicit_clear_all',
        ),
      );
  ref.read(studyRepoMetaProvider.notifier).clearRemoteMemory();
  if (ref.exists(authControllerProvider)) {
    final ownerId = ref.read(authControllerProvider).profile?.id;
    if (ownerId != null) {
      try {
        await ref
            .read(secureStoreProvider)
            .delete(academicStudentProfileKey(ownerId));
      } catch (_) {}
    }
  }
  if (ref.exists(assistControllerProvider)) {
    final store = ref.read(secureStoreProvider);
    for (final assist in ref.read(assistControllerProvider).identities) {
      try {
        await store.delete(academicStudentProfileKey(assist.userId));
      } catch (_) {}
    }
  }
  await clearRemoteCourseCache();
  if (!ref.context.mounted) return;
  ref
      .read(cacheInvalidationBusProvider)
      .emit(CacheInvalidationEvent.explicitClearAll());
  ref.read(cacheTelemetryProvider).reset();
  ref.invalidate(logisticsProvider);
  ref.invalidate(financeProvider);
  ref.invalidate(studentAffairsProvider);
  ref.invalidate(coursewareContentProvider);
  ref.invalidate(coursewareRepositoryProvider);
  ref.invalidate(campusNoticesProvider);
  ref.invalidate(taManagementProvider);
  ref.invalidate(taTeachingClassesProvider);
  ref.invalidate(campusCardInfoProvider);
  ref.invalidate(classroomProvider);
  ref.invalidate(lectureProvider);
  ref.invalidate(lectureRequirementProvider);
  ref.invalidate(electricityProvider);
  ref.invalidate(cachedElectricityProvider);
  ref.invalidate(campusCardCachedInfoProvider);
  ref.invalidate(taRepositoryProvider);
  ref.invalidate(courseCatalogProvider);
  ref.invalidate(scopedCourseCatalogProvider);
  ref.invalidate(courseHistoryProvider);
  ref.invalidate(scopedCourseHistoryProvider);
  ref.invalidate(homeworkTodosProvider);
  ref.invalidate(courseHomeworkProvider);
  ref.invalidate(activeRollcallsProvider);
  ref.invalidate(sessionPriorProvider);
  ref.invalidate(scopedSessionPriorProvider);
  ref.invalidate(importedSeenCourseIdsProvider);
  ref.read(seenInProgressCourseIdsProvider.notifier).state = {};
  ref.read(examCacheRevisionProvider.notifier).state++;
  ref.read(academicRevisionProvider.notifier).state++;
  ref.read(homeworkCacheRevisionProvider.notifier).state++;
  ref.read(lectureCacheRevisionProvider.notifier).state++;
  ref.read(academicProgressCacheRevisionProvider.notifier).state++;
  ref.invalidate(campusCachedDataProvider);
  ref.invalidate(homeworkOverviewProvider);
  ref.invalidate(homeworkSubmissionProvider);
  ref.invalidate(gradeSnapshotProvider);
  ref.invalidate(examSnapshotProvider);
  ref.invalidate(academicProgressProvider);
  ref.read(selectedCoursewareCourseIdProvider.notifier).state = null;
  ref.invalidate(lifeServiceSnapshotProvider);
  ref.invalidate(academicSyncProvider);
  ref.invalidate(academicStudentProfileProvider);
}

/// Watches auth transitions and clears owner remote memory on logout / account switch.
///
/// Must be [ref.watch]ed once from the app shell so the listener stays alive.
final sessionLifecycleProvider = Provider<void>((ref) {
  ref.listen<AuthState>(authControllerProvider, (prev, next) {
    final wasIn = prev?.isSignedIn == true;
    final nowOut = !next.isSignedIn;
    final switched =
        prev?.profile?.id != null &&
        next.profile?.id != null &&
        prev!.profile!.id != next.profile!.id;
    if ((wasIn && nowOut) || switched) {
      invalidateOwnerRemoteMemory(ref);
      final prevOwnerId = prev?.profile?.id;
      if (prevOwnerId != null) {
        unawaited(
          ref
              .read(secureStoreProvider)
              .delete(academicStudentProfileKey(prevOwnerId))
              .catchError((Object _) {}),
        );
        if (Platform.isWindows) {
          unawaited(purgeWindowsOwnerBrowserProfiles(ref, prevOwnerId));
        }
      }
      if (!Platform.isWindows) {
        resetTrackedWebViewIdentity();
        unawaited(clearSharedWebViewData());
      }
    }
  });
});
