import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:xmu_hub/app/providers.dart';
import 'package:xmu_hub/app/startup_coordination.dart';
import 'package:xmu_hub/core/cache/cache_revisions.dart';
import 'package:xmu_hub/core/network/campus_cas_client.dart';
import 'package:xmu_hub/features/academic/academic_progress_provider.dart';
import 'package:xmu_hub/features/academic/academic_student_profile_provider.dart';
import 'package:xmu_hub/features/assist/assist_controller.dart';
import 'package:xmu_hub/features/auth/auth_controller.dart';
import 'package:xmu_hub/features/auth/auth_models.dart';
import 'package:xmu_hub/features/browser/browser_environment.dart';
import 'package:xmu_hub/features/campus/campus_summary_providers.dart';
import 'package:xmu_hub/features/campus_card/campus_card_providers.dart';
import 'package:xmu_hub/features/campus_card/electricity_provider.dart';
import 'package:xmu_hub/features/classrooms/classroom_providers.dart';
import 'package:xmu_hub/features/courseware/courseware_providers.dart';
import 'package:xmu_hub/features/exams/exam_providers.dart';
import 'package:xmu_hub/features/finance/finance_providers.dart';
import 'package:xmu_hub/features/grades/grade_providers.dart';
import 'package:xmu_hub/features/homework/homework_overview.dart';
import 'package:xmu_hub/features/homework/homework_providers.dart';
import 'package:xmu_hub/features/lectures/lecture_provider.dart';
import 'package:xmu_hub/features/lectures/lecture_requirement_provider.dart';
import 'package:xmu_hub/features/lifestyle/life_service_balance.dart';
import 'package:xmu_hub/features/logistics/logistics_provider.dart';
import 'package:xmu_hub/features/notices/notice_providers.dart';
import 'package:xmu_hub/features/rollcall/course_catalog_providers.dart';
import 'package:xmu_hub/features/rollcall/rollcall_providers.dart';
import 'package:xmu_hub/features/schedule/academic_providers.dart';
import 'package:xmu_hub/features/student_affairs/student_affairs_providers.dart';
import 'package:xmu_hub/features/study_resources/study_resource_providers.dart';
import 'package:xmu_hub/features/ta_grading/ta_providers.dart';
import 'package:xmu_hub/features/ta_management/ta_management_providers.dart';

import 'session_lifecycle_registry.dart';

void watchOwnerTransitions(Ref ref, void Function(int?) onTransition) {
  ref.listen<AuthState>(authControllerProvider, (prev, next) {
    final wasIn = prev?.isSignedIn == true;
    final nowOut = !next.isSignedIn;
    final switched =
        prev?.profile?.id != null &&
        next.profile?.id != null &&
        prev!.profile!.id != next.profile!.id;
    if ((wasIn && nowOut) || switched) {
      onTransition(prev?.profile?.id);
    }
  });
}

// Snapshot identities before entering the barrier. A queued deletion may
// execute after the settings widget has been disposed.
BeforeDelete _prepareDeletion(WidgetRef ref) {
  final ids = <int>{
    if (ref.exists(authControllerProvider))
      ?ref.read(authControllerProvider).profile?.id,
    if (ref.exists(assistControllerProvider))
      for (final assist in ref.read(assistControllerProvider).identities)
        assist.userId,
  };
  final store = ids.isEmpty ? null : ref.read(secureStoreProvider);

  return () async {
    for (final id in ids) {
      try {
        await store!.delete(academicStudentProfileKey(id));
      } catch (_) {}
    }
  };
}

Future<void> _deleteOwnerProfile(Ref ref, int? id) async {
  if (id != null) {
    await ref.read(secureStoreProvider).delete(academicStudentProfileKey(id));
  }
}

Future<void> _clearBrowser(Ref ref, int? id) async {
  if (Platform.isWindows) {
    if (id != null) await purgeWindowsOwnerBrowserProfiles(ref, id);
  } else {
    resetTrackedWebViewIdentity();
    await clearSharedWebViewData();
  }
}

Iterable<SessionLifecycleParticipant> _invalidate(
  List<ProviderOrFamily> providers,
) sync* {
  for (final provider in providers) {
    yield (container) => container.invalidate(provider);
  }
}

void _studyMetadata(ProviderContainer c) =>
    c.read(studyRepoMetaProvider.notifier).clearRemoteMemory();

void _examRevision(ProviderContainer c) {
  c.read(examCacheRevisionProvider.notifier).state++;
}

void _resetSeenCourses(ProviderContainer c) {
  c.read(seenInProgressCourseIdsProvider.notifier).state = {};
}

final _homeworkDetails = _invalidate([
  homeworkOverviewProvider,
  homeworkSubmissionProvider,
]);
final _homeworkLists = _invalidate([
  homeworkTodosProvider,
  courseHomeworkProvider,
]);
final _grading = _invalidate([taRepositoryProvider]);
final _logistics = _invalidate([logisticsProvider]);

final _academic = <SessionLifecycleParticipant>[
  (c) => c.read(academicRevisionProvider.notifier).state++,
  (c) => c.read(homeworkCacheRevisionProvider.notifier).state++,
  (c) => c.read(lectureCacheRevisionProvider.notifier).state++,
  (c) => c.read(academicProgressCacheRevisionProvider.notifier).state++,
  ..._invalidate([campusCachedDataProvider]),
  ..._homeworkDetails,
  ..._invalidate([
    gradeSnapshotProvider,
    examSnapshotProvider,
    academicProgressProvider,
  ]),
];

final _services = _invalidate([
  financeProvider,
  studentAffairsProvider,
  coursewareContentProvider,
  coursewareRepositoryProvider,
  campusNoticesProvider,
  taManagementProvider,
  taTeachingClassesProvider,
  campusCardInfoProvider,
  classroomProvider,
  lectureProvider,
  lectureRequirementProvider,
  electricityProvider,
  cachedElectricityProvider,
  campusCardCachedInfoProvider,
]);

final _allRollcalls = _invalidate([
  activeRollcallsProvider,
  sessionPriorProvider,
  scopedSessionPriorProvider,
]);

final _selectionAndProfile = <SessionLifecycleParticipant>[
  (c) => c.read(selectedCoursewareCourseIdProvider.notifier).state = null,
  ..._invalidate([
    lifeServiceSnapshotProvider,
    academicSyncProvider,
    academicStudentProfileProvider,
  ]),
];

final sessionLifecycleRegistryProvider = Provider<SessionLifecycleRegistry>(
  (ref) => SessionLifecycleRegistry(
    prepareDeletion: _prepareDeletion,
    signOut: [_deleteOwnerProfile, _clearBrowser],
    participants: {
      SessionLifecyclePhase.authTransition: [
        (c) => c.read(startupPrewarmProvider).cancel(reason: 'auth_transition'),
        (_) => CampusSsoCookiePool.clear(),
        _studyMetadata,
        ..._academic,
        ..._grading,
        ..._logistics,
        _examRevision,
        ..._services,
        ..._invalidate([courseCatalogProvider, courseHistoryProvider]),
        ..._homeworkLists,
        ..._invalidate([activeRollcallsProvider(null), sessionPriorProvider]),
        _resetSeenCourses,
        ..._selectionAndProfile,
      ],
      SessionLifecyclePhase.preClear: [
        ..._homeworkLists,
        ..._homeworkDetails,
        ..._allRollcalls,
        ..._grading,
        _studyMetadata,
      ],
      SessionLifecyclePhase.postClear: [
        ..._logistics,
        ..._services,
        ..._grading,
        ..._invalidate([
          courseCatalogProvider,
          scopedCourseCatalogProvider,
          courseHistoryProvider,
          scopedCourseHistoryProvider,
        ]),
        ..._homeworkLists,
        ..._allRollcalls,
        ..._invalidate([importedSeenCourseIdsProvider]),
        _resetSeenCourses,
        _examRevision,
        ..._academic,
        ..._selectionAndProfile,
      ],
    },
  ),
);
