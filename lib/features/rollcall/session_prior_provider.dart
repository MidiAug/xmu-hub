import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:xmu_hub/core/storage/scoped_snapshot_store.dart';
import 'package:xmu_hub/core/cache/cache_policy.dart';
import 'package:xmu_hub/core/cache/course_rollcalls_store.dart';
import 'package:xmu_hub/features/auth/auth_controller.dart';
import 'package:xmu_hub/features/rollcall/course_catalog_providers.dart';
import 'package:xmu_hub/features/rollcall/rollcall_models.dart';
import 'package:xmu_hub/features/rollcall/rollcall_repository_providers.dart';
import 'package:xmu_hub/core/academic/session_block.dart';
import 'package:xmu_hub/features/rollcall/session_prior.dart';

/// UI model for the session-prior panel under an active rollcall card.
class SessionPriorState {
  const SessionPriorState({
    this.snapshot,
    this.unscoped = false,
    this.nowMinutes,
    this.missingTimetable = false,
  });

  final SessionPriorSnapshot? snapshot;
  final bool unscoped;
  final int? nowMinutes;
  final bool missingTimetable;
}

/// Course id -> weekday -> slots from sticky catalog (owner session).
final courseTimetablesProvider =
    Provider<Map<String, Map<int, List<TimetableSlot>>>>((ref) {
      final catalog = ref.watch(courseCatalogProvider).valueOrNull;
      return catalog?.timetablesByCourse ?? const {};
    });

/// Session history follows the same credential scope as the active card.
final sessionPriorProvider = FutureProvider.autoDispose
    .family<SessionPriorState, String>(
      (ref, courseId) => _loadSessionPrior(ref, courseId, null),
    );

final scopedSessionPriorProvider = FutureProvider.autoDispose
    .family<SessionPriorState, ({String courseId, int accountId})>(
      (ref, key) => _loadSessionPrior(ref, key.courseId, key.accountId),
    );

Future<SessionPriorState> _loadSessionPrior(
  Ref ref,
  String courseId,
  int? assistUserId,
) async {
  final profile = ref.watch(authControllerProvider).profile;
  if (profile == null || profile.id == 0) {
    return const SessionPriorState(unscoped: true);
  }
  final studentId = assistUserId ?? profile.id;
  final catalogProvider = ref.watch(scopedCourseCatalogProvider(assistUserId));
  final cid = courseId.trim();
  if (cid.isEmpty) return const SessionPriorState(unscoped: true);

  final now = DateTime.now();
  // Ensure catalog loaded (sticky).
  await ref.watch(catalogProvider.future);
  if (ref.read(authControllerProvider).profile?.id != profile.id) {
    return const SessionPriorState(unscoped: true);
  }
  final tables =
      ref.watch(catalogProvider).valueOrNull?.timetablesByCourse ??
      const <String, Map<int, List<TimetableSlot>>>{};
  final byDay = tables[cid];
  if (byDay == null || byDay.isEmpty) {
    return const SessionPriorState(unscoped: true, missingTimetable: true);
  }
  final slots = byDay[now.weekday]?.where((s) => s.occursOn(now)).toList();
  if (slots == null || slots.isEmpty) {
    return const SessionPriorState(unscoped: true);
  }
  final blocks = splitContiguousBlocks(slots);
  final block = resolveBlock(blocks, now);
  if (block == null) {
    return const SessionPriorState(unscoped: true);
  }

  final history = await _fetchCourseRollcallsCached(
    ref: ref,
    courseId: cid,
    studentId: studentId,
    assistUserId: assistUserId,
    courseTitle: ref.read(catalogProvider).valueOrNull?.titlesById[cid] ?? '',
  );
  if (ref.read(authControllerProvider).profile?.id != profile.id) {
    return const SessionPriorState(unscoped: true);
  }
  final snap = buildSessionPrior(
    block: block,
    weekday: now.weekday,
    history: history,
  );
  return SessionPriorState(snapshot: snap, nowMinutes: minutesOfDay(now));
}

Future<List<CourseRollcallRecord>> _fetchCourseRollcallsCached({
  required Ref ref,
  required String courseId,
  required int studentId,
  String courseTitle = '',
  int? assistUserId,
}) async {
  final principalId = ref.read(authControllerProvider).profile?.id;
  final clearEpoch = ScopedSnapshotStore.captureWriteEpoch();
  final existing = await CourseRollcallsStore.read(studentId, courseId);
  if (existing != null &&
      existing.isFresh(CachePolicy.enterSwrFreshFor) &&
      existing.fetchState != CourseRollcallsFetchState.neverChecked) {
    return existing.records;
  }
  try {
    final checkedThrough = DateTime.now();
    final data = await ref
        .read(
          assistUserId == null
              ? rollcallRepositoryProvider
              : rollcallRepositoryForProvider(assistUserId),
        )
        .fetchCourseRollcalls(
          courseId: courseId,
          studentId: studentId,
          courseTitle: courseTitle,
        );
    if (ref.read(authControllerProvider).profile?.id != principalId) {
      return data;
    }
    await CourseRollcallsStore.writeSuccess(
      clearEpoch: clearEpoch,
      userId: studentId,
      courseId: courseId,
      courseTitle: courseTitle,
      records: data,
      truncated: data.length >= 100,
      checkedThrough: checkedThrough,
    );
    return data;
  } catch (_) {
    if (existing != null) return existing.records;
    rethrow;
  }
}
