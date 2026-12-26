import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:xmu_hub/core/storage/scoped_snapshot_store.dart';
import 'package:xmu_hub/core/cache/cache_policy.dart';
import 'package:xmu_hub/core/cache/course_catalog_store.dart';
import 'package:xmu_hub/core/cache/course_rollcalls_store.dart';
import 'package:xmu_hub/core/cache/history_candidates.dart';
import 'package:xmu_hub/core/cache/session_memory.dart';
import 'package:xmu_hub/core/logging/app_log.dart';
import 'package:xmu_hub/features/auth/auth_controller.dart';
import 'package:xmu_hub/features/rollcall/course_catalog_providers.dart';
import 'package:xmu_hub/features/rollcall/rollcall_account.dart';
import 'package:xmu_hub/features/rollcall/rollcall_models.dart';
import 'package:xmu_hub/features/rollcall/rollcall_repository_providers.dart';
import 'package:xmu_hub/features/schedule/academic_providers.dart';

final courseHistoryClockProvider = Provider<DateTime Function()>(
  (ref) => DateTime.now,
);

final courseHistoryProvider =
    AsyncNotifierProvider<CourseHistoryNotifier, List<CourseRollcallRecord>>(
      CourseHistoryNotifier.new,
    );

final scopedCourseHistoryProvider =
    Provider.family<
      AsyncNotifierProvider<CourseHistoryNotifier, List<CourseRollcallRecord>>,
      int?
    >((ref, id) {
      if (id == null) return courseHistoryProvider;
      return AsyncNotifierProvider<
        CourseHistoryNotifier,
        List<CourseRollcallRecord>
      >(() => CourseHistoryNotifier(assistUserId: id));
    });

final importedSeenCourseIdsProvider = StateProvider.family<Set<String>, int>((
  ref,
  id,
) {
  ref.watch(authControllerProvider.select((a) => a.profile?.id));
  return {};
});

final currentCourseHistoryProvider =
    Provider<AsyncValue<List<CourseRollcallRecord>>>((ref) {
      final scope = ref.watch(selectedRollcallAccountProvider);
      return ref.watch(ref.watch(scopedCourseHistoryProvider(scope)));
    });

final currentHistoryControllerProvider = Provider<CourseHistoryNotifier>((ref) {
  final scope = ref.watch(selectedRollcallAccountProvider);
  return ref.read(ref.watch(scopedCourseHistoryProvider(scope)).notifier);
});

class HistoryRefreshProgress {
  const HistoryRefreshProgress({
    required this.completed,
    required this.total,
    required this.succeeded,
    required this.failed,
    this.currentCourseTitle = '',
  });

  final int completed;
  final int total;
  final int succeeded;
  final int failed;
  final String currentCourseTitle;
}

class HistoryRefreshSummary {
  const HistoryRefreshSummary({
    required this.reason,
    required this.total,
    required this.succeeded,
    required this.failed,
    required this.throttled,
  });

  final EnsureFreshReason reason;
  final int total;
  final int succeeded;
  final int failed;
  final int throttled;
}

final scopedHistoryRefreshProgressProvider =
    StateProvider.family<HistoryRefreshProgress?, int?>((ref, id) => null);

final currentHistoryRefreshProgressProvider = Provider<HistoryRefreshProgress?>(
  (ref) {
    final scope = ref.watch(selectedRollcallAccountProvider);
    return ref.watch(scopedHistoryRefreshProgressProvider(scope));
  },
);

class CourseHistoryNotifier extends AsyncNotifier<List<CourseRollcallRecord>> {
  CourseHistoryNotifier({this.assistUserId});
  final int? assistUserId;
  AsyncNotifierProvider<CourseCatalogNotifier, CourseCatalogSnapshot?>
  get _catalogProvider => ref.read(scopedCourseCatalogProvider(assistUserId));
  StateProvider<Set<String>> get _seenProvider => assistUserId == null
      ? seenInProgressCourseIdsProvider
      : importedSeenCourseIdsProvider(assistUserId!);
  int? _boundUserId;
  int _revision = 0;
  Future<void>? _inFlightEnsure;
  Set<String> _inFlightCourses = {};
  final _lastCourseAttempts = <String, DateTime>{};
  final _courseSnaps = <String, CourseRollcallsSnapshot>{};
  Set<String> _attendanceCourseIds = {};
  HistoryRefreshSummary? _lastRefreshSummary;

  HistoryRefreshSummary? get lastRefreshSummary => _lastRefreshSummary;

  @override
  Future<List<CourseRollcallRecord>> build() async {
    final revision = ++_revision;
    ref.onDispose(() => _revision++);
    ref.keepAlive();
    ref.watch(academicRevisionProvider);
    final auth = ref.watch(authControllerProvider);
    _lastCourseAttempts.clear();
    _inFlightEnsure = null;
    final profile = auth.profile;
    if (!auth.isSignedIn || profile == null || profile.id == 0) {
      _boundUserId = null;
      _courseSnaps.clear();
      return const [];
    }
    _boundUserId = assistUserId ?? profile.id;
    return _loadFromDisk(_boundUserId!, revision);
  }

  Future<List<CourseRollcallRecord>> _loadFromDisk(
    int userId,
    int revision,
  ) async {
    final catalog = await ref.read(_catalogProvider.future);
    if (revision != _revision) return const [];
    final titles = catalog?.attendanceTitlesById ?? <String, String>{};
    _attendanceCourseIds = titles.keys.toSet();
    _courseSnaps.clear();

    // Prefer catalog course ids; also surface any orphan disks via titles keys.
    final ids = <String>{...titles.keys};
    if (ids.isEmpty && catalog == null) {
      // Cold: trigger catalog sticky miss fetch via provider.
      return const [];
    }

    final idList = ids.toList(growable: false);
    final snaps = await Future.wait([
      for (final id in idList) CourseRollcallsStore.read(userId, id),
    ]);
    if (revision != _revision) return const [];
    for (var i = 0; i < idList.length; i++) {
      final id = idList[i];
      final snap = snaps[i];
      if (snap != null) {
        _courseSnaps[id] = snap.courseTitle.isEmpty && titles[id] != null
            ? snap.copyWith(courseTitle: titles[id])
            : snap;
      } else if (titles.containsKey(id)) {
        _courseSnaps[id] = CourseRollcallsSnapshot(
          courseId: id,
          courseTitle: titles[id] ?? '',
        );
      }
    }

    return _flatten();
  }

  List<CourseRollcallRecord> _flatten() {
    final rows = <CourseRollcallRecord>[
      for (final snap in _courseSnaps.values)
        if (_attendanceCourseIds.contains(snap.courseId))
          ...CourseRollcallsStore.toHistoryRows(snap),
    ];
    rows.sort((a, b) {
      final at = a.rollcallTime ?? DateTime.fromMillisecondsSinceEpoch(0);
      final bt = b.rollcallTime ?? DateTime.fromMillisecondsSinceEpoch(0);
      return bt.compareTo(at);
    });
    return rows;
  }

  Future<void> ensureFresh({
    EnsureFreshReason reason = EnsureFreshReason.appear,
    String? courseId,
  }) => _ensureFresh(reason: reason, courseId: courseId);

  Future<void> _ensureFresh({
    required EnsureFreshReason reason,
    String? courseId,
    Set<String> coveredCourses = const {},
  }) {
    final existing = _inFlightEnsure;
    if (existing != null) {
      final handled = _inFlightCourses;
      final revision = _revision;
      return existing.then<void>((_) async {
        if (reason == EnsureFreshReason.appear || revision != _revision) {
          return;
        }
        await _ensureFresh(
          reason: reason,
          courseId: courseId,
          coveredCourses: {...coveredCourses, ...handled},
        );
      });
    }
    final handled = _inFlightCourses = <String>{};
    late final Future<void> pending;
    pending = _ensureFreshBody(reason, courseId, handled, coveredCourses)
        .whenComplete(() {
          if (identical(_inFlightEnsure, pending)) _inFlightEnsure = null;
        });
    return _inFlightEnsure = pending;
  }

  Future<void> _ensureFreshBody(
    EnsureFreshReason reason,
    String? courseId,
    Set<String> handled,
    Set<String> coveredCourses,
  ) async {
    final clearEpoch = ScopedSnapshotStore.captureWriteEpoch();
    // Page appearance can race build's disk load. Decide cold/incremental only
    // after the persisted snapshots have been loaded.
    final revision = _revision;
    await future;
    if (revision != _revision) return;
    final uid = _boundUserId;
    if (uid == null || uid == 0) return;

    // Ensure catalog available (sticky; may network once).
    await ref
        .read(_catalogProvider.notifier)
        .ensureFresh(reason: EnsureFreshReason.appear);
    if (revision != _revision) return;

    final catalog = ref.read(_catalogProvider).valueOrNull;
    final titles = catalog?.attendanceTitlesById ?? <String, String>{};
    _attendanceCourseIds = titles.keys.toSet();
    final titleIds = titles.keys.toList(growable: false);
    final diskSnaps = await Future.wait([
      for (final id in titleIds) CourseRollcallsStore.read(uid, id),
    ]);
    if (revision != _revision) return;
    for (var i = 0; i < titleIds.length; i++) {
      final id = titleIds[i];
      final disk = diskSnaps[i];
      if (disk != null) _courseSnaps[id] = disk;
      _courseSnaps.putIfAbsent(
        id,
        () => CourseRollcallsSnapshot(
          courseId: id,
          courseTitle: titles[id] ?? '',
        ),
      );
    }

    // General pulls use the same incremental signals as appearance. Only an
    // explicitly selected course or explicit "refresh all" bypasses those
    // window signals, while still respecting the per-course 15s cooldown.
    final cold = historyNeedsFullScan(_courseSnaps.values);
    final manual = reason != EnsureFreshReason.appear;
    final includeAll = reason == EnsureFreshReason.manualAll;
    final planned = selectHistoryCandidates(
      courseTitles: titles,
      disks: Map<String, CourseRollcallsSnapshot?>.from(_courseSnaps),
      seenInProgressCourseIds: ref.read(_seenProvider),
      timetablesByCourse: catalog?.timetablesByCourse ?? const {},
      now: ref.read(courseHistoryClockProvider)(),
      manualRefresh: manual,
      includeAll: includeAll,
      requestedCourseId: courseId,
    );
    final candidates = (cold || includeAll)
        ? planned.take(CachePolicy.updateAllMaxCourses).toList()
        : planned;

    final now = ref.read(courseHistoryClockProvider)();
    final pendingCourses = ref.read(_seenProvider);
    final prioritized = [
      ...candidates.where((c) => pendingCourses.contains(c.courseId)),
      ...candidates.where((c) => !pendingCourses.contains(c.courseId)),
    ];
    final eligible = prioritized.where((c) {
      if (coveredCourses.contains(c.courseId)) return false;
      final attempted = _lastCourseAttempts[c.courseId];
      return attempted == null ||
          now.difference(attempted) >= CachePolicy.historyRequestGap;
    }).toList();
    final throttledCount =
        candidates.where((c) => !coveredCourses.contains(c.courseId)).length -
        eligible.length;

    AppLog.event(
      'history.ensureFresh',
      fields: {
        'reason': reason.name,
        'userId': uid,
        'scope': 'enrolled_student_courses',
        'cold': cold,
        'candidates': eligible.length,
        'throttled': throttledCount,
        'coalesced': candidates
            .where((c) => coveredCourses.contains(c.courseId))
            .length,
        'requestedCourseId': ?courseId,
        'candidateReasons': {for (final c in eligible) c.courseId: c.reason},
      },
    );

    final progressNotifier = ref.read(
      scopedHistoryRefreshProgressProvider(assistUserId).notifier,
    );
    var succeeded = 0;
    var failed = 0;
    try {
      for (var i = 0; i < eligible.length; i++) {
        final c = eligible[i];
        if (revision != _revision) return;
        if (manual) {
          progressNotifier.state = HistoryRefreshProgress(
            completed: i,
            total: eligible.length,
            succeeded: succeeded,
            failed: failed,
            currentCourseTitle: c.courseTitle,
          );
        }
        final ok = await _fetchOne(
          uid,
          c.courseId,
          c.courseTitle,
          revision,
          clearEpoch,
        );
        if (ok) {
          succeeded++;
        } else {
          failed++;
        }
        handled.add(c.courseId);
        if (revision != _revision) return;
        if (manual) {
          progressNotifier.state = HistoryRefreshProgress(
            completed: i + 1,
            total: eligible.length,
            succeeded: succeeded,
            failed: failed,
            currentCourseTitle: c.courseTitle,
          );
        }
        // A later course can wait in the rate-limit queue for a long time. Publish
        // each completed course so it cannot hold back already confirmed results.
        state = AsyncData(_flatten());
        if (i + 1 < eligible.length) {
          await Future<void>.delayed(CachePolicy.courseFetchGap);
        }
      }
      if (revision == _revision) {
        _lastRefreshSummary = HistoryRefreshSummary(
          reason: reason,
          total: eligible.length,
          succeeded: succeeded,
          failed: failed,
          throttled: throttledCount,
        );
        state = AsyncData(_flatten());
      }
    } finally {
      if (manual && revision == _revision) {
        progressNotifier.state = null;
      }
    }
  }

  Future<bool> _fetchOne(
    int userId,
    String courseId,
    String title,
    int revision,
    int clearEpoch,
  ) async {
    final checkedThrough = ref.read(courseHistoryClockProvider)();
    _lastCourseAttempts[courseId] = checkedThrough;
    final started = DateTime.now();
    AppLog.event(
      'history.course.start',
      fields: {'userId': userId, 'courseId': courseId},
    );
    final previous = _courseSnaps[courseId];
    // Consume before awaiting so a new live observation during the request
    // remains pending. Failed requests restore the signal for the next refresh.
    final seen = ref.read(_seenProvider);
    final wasPending = seen.contains(courseId);
    if (wasPending) {
      ref.read(_seenProvider.notifier).state = {...seen}..remove(courseId);
    }
    try {
      final data = await ref
          .read(
            assistUserId == null
                ? rollcallRepositoryProvider
                : rollcallRepositoryForProvider(assistUserId),
          )
          .fetchCourseRollcalls(
            courseId: courseId,
            studentId: userId,
            courseTitle: title,
          );
      if (revision != _revision) return false;
      final truncated = data.length >= 100;
      final snap = await CourseRollcallsStore.writeSuccess(
        clearEpoch: clearEpoch,
        userId: userId,
        courseId: courseId,
        courseTitle: title.isNotEmpty ? title : (previous?.courseTitle ?? ''),
        records: data,
        truncated: truncated,
        at: ref.read(courseHistoryClockProvider)(),
        checkedThrough: checkedThrough,
      );
      if (revision != _revision) return false;
      _courseSnaps[courseId] = snap;
      AppLog.event(
        'history.course.complete',
        fields: {
          'userId': userId,
          'courseId': courseId,
          'count': data.length,
          'durationMs': DateTime.now().difference(started).inMilliseconds,
        },
      );
      return true;
    } catch (e) {
      if (revision != _revision) return false;
      if (wasPending) {
        final pending = ref.read(_seenProvider);
        ref.read(_seenProvider.notifier).state = {...pending, courseId};
      }
      final snap = await CourseRollcallsStore.writeFailure(
        clearEpoch: clearEpoch,
        userId: userId,
        courseId: courseId,
        courseTitle: title,
        error: e,
        previous: previous,
      );
      if (revision != _revision) return false;
      _courseSnaps[courseId] = snap;
      AppLog.event(
        'history.course.failed',
        level: 'W',
        fields: {
          'userId': userId,
          'courseId': courseId,
          'durationMs': DateTime.now().difference(started).inMilliseconds,
          'errorType': e.runtimeType.toString(),
        },
      );
      return false;
    }
  }

  Future<void> refresh({String? courseId}) =>
      ensureFresh(reason: EnsureFreshReason.pullToRefresh, courseId: courseId);

  Future<HistoryRefreshSummary> refreshAll() async {
    await ensureFresh(reason: EnsureFreshReason.manualAll);
    return _lastRefreshSummary ??
        const HistoryRefreshSummary(
          reason: EnsureFreshReason.manualAll,
          total: 0,
          succeeded: 0,
          failed: 0,
          throttled: 0,
        );
  }

  Future<void> refreshCourse(String courseId) async {
    await ensureFresh(
      reason: EnsureFreshReason.manualCourse,
      courseId: courseId,
    );
  }
}

@visibleForTesting
List<CourseRollcallRecord> mergeCourseHistory(
  List<CourseRollcallRecord> previous,
  List<CourseRollcallRecord> incoming,
) {
  String key(CourseRollcallRecord r) =>
      r.isPlaceholder ? 'c:${r.courseId}' : 'r:${r.rollcallId}';

  bool same(CourseRollcallRecord a, CourseRollcallRecord b) =>
      a.courseId == b.courseId &&
      a.courseTitle == b.courseTitle &&
      a.rollcallId == b.rollcallId &&
      a.typeLabel == b.typeLabel &&
      a.signedStatus == b.signedStatus &&
      a.platformStatus == b.platformStatus &&
      a.detail == b.detail &&
      a.rollcallTime == b.rollcallTime;

  final prevByKey = {for (final r in previous) key(r): r};
  final merged = <CourseRollcallRecord>[
    for (final r in incoming)
      if (prevByKey[key(r)] != null && same(prevByKey[key(r)]!, r))
        prevByKey[key(r)]!
      else
        r,
  ];

  if (merged.length == previous.length) {
    var allSame = true;
    for (var i = 0; i < merged.length; i++) {
      if (!identical(merged[i], previous[i])) {
        allSame = false;
        break;
      }
    }
    if (allSame) return previous;
  }
  return merged;
}
