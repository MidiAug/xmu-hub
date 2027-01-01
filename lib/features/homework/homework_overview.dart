import 'dart:async';
import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:xmu_hub/core/cache/cache_policy.dart';
import 'package:xmu_hub/core/cache/course_catalog_store.dart';
import 'package:xmu_hub/core/logging/fetch_log.dart';
import 'package:xmu_hub/core/storage/json_disk_cache.dart';
import 'package:xmu_hub/features/auth/auth_controller.dart';
import 'package:xmu_hub/features/homework/homework_models.dart';
import 'package:xmu_hub/features/homework/homework_candidates.dart';
import 'package:xmu_hub/features/homework/homework_providers.dart';
import 'package:xmu_hub/features/homework/homework_submission.dart';
import 'package:xmu_hub/features/homework/homework_cache.dart';
import 'package:xmu_hub/core/cache/cache_revisions.dart';
import 'package:xmu_hub/features/rollcall/course_catalog_providers.dart';
import 'package:xmu_hub/features/rollcall/rollcall_account.dart';
import 'package:xmu_hub/features/schedule/academic_schedule.dart';

final homeworkClockProvider = Provider<DateTime Function()>(
  (ref) => DateTime.now,
);

class HomeworkOverview {
  const HomeworkOverview(
    this.items, {
    this.failedCourses = 0,
    this.pendingRefresh = false,
    this.remainingCourses = 0,
  });
  final List<HomeworkItem> items;
  final int failedCourses;
  final bool pendingRefresh;
  final int remainingCourses;
}

final homeworkOverviewProvider =
    AsyncNotifierProvider.autoDispose<
      HomeworkOverviewNotifier,
      HomeworkOverview
    >(HomeworkOverviewNotifier.new);

/// Shared by startup prewarm and the visible page. Restore disk data before
/// mounting any provider whose cold build might wait for the network.
class HomeworkOverviewNotifier
    extends AutoDisposeAsyncNotifier<HomeworkOverview> {
  static const checkTtl = CachePolicy.homeworkActiveFreshFor;
  int _revision = 0;
  int? _scope;
  int? _owner;
  DateTime? _checkedAt;
  Future<bool>? _refreshing;
  int? _workRevision;
  bool _active = true;
  int? _lastReconciled;
  final _pendingRemovals = <int>{};

  @override
  Future<HomeworkOverview> build() async {
    ref.keepAlive();
    ref.onCancel(() {
      _active = false;
      _revision++;
      if (_refreshing != null) _checkedAt = null;
    });
    ref.onResume(() => _active = true);
    final revision = ++_revision;
    ref.onDispose(() => _revision++);
    ref.watch(
      authControllerProvider.select((s) => (s.isSignedIn, s.profile?.id)),
    );
    final auth = ref.read(authControllerProvider);
    _scope = ref.watch(selectedRollcallAccountProvider);
    _owner = auth.profile?.id;
    _lastReconciled = null;
    _pendingRemovals.clear();
    _checkedAt = null;
    if (!auth.isSignedIn || _owner == null) return const HomeworkOverview([]);
    if (!_active) return const HomeworkOverview([]);
    final uid = _scope ?? _owner!;
    final catalog = await readAcademicCatalog(uid);
    _check(revision);
    final cached = await readCachedHomework(uid, catalog);
    _check(revision);
    unawaited(
      Future<void>(() async {
        if (_revision == revision) await ensureFresh();
      }),
    );
    return HomeworkOverview(
      cached.items..sort(compareHomeworkTodos),
      pendingRefresh: true,
    );
  }

  void _check(int revision) {
    if (_revision != revision) throw StateError('作业页面或账号已切换');
  }

  Future<HomeworkOverview> _load({
    required bool force,
    required int revision,
  }) async {
    final epoch = JsonDiskCache.captureWriteEpoch();
    final uid = _scope ?? _owner!;
    final scope = _scope;
    final repository = ref.read(homeworkRepositoryProvider);
    final now = ref.read(homeworkClockProvider)();
    var failed = 0;
    final prior = await JsonDiskCache.readList('homework_todos_$uid');
    _check(revision);
    final previousTodos = [
      for (final row in prior?.items ?? const <Map<String, dynamic>>[])
        HomeworkItem.fromJson(row),
    ];
    var todos = previousTodos;
    try {
      // Join the cold build even on failure, so one check sends one request.
      final feed = ref.read(homeworkTodosProvider);
      if (prior != null || !feed.isLoading) {
        await ref
            .read(homeworkTodosProvider.notifier)
            .ensureFresh(
              reason: force
                  ? EnsureFreshReason.pullToRefresh
                  : EnsureFreshReason.appear,
            );
      }
      _check(revision);
      todos = await ref.read(homeworkTodosProvider.future);
      _check(revision);
      // A vanished todo may just have been submitted. Recheck that course
      // before dropping anything from its mirror.
      final current = todos.map(homeworkTodoIdentityKey).toSet();
      for (final item in previousTodos) {
        if (item.isHomework &&
            item.courseId != null &&
            !current.contains(homeworkTodoIdentityKey(item))) {
          _pendingRemovals.add(item.courseId!);
        }
      }
    } catch (_) {
      _check(revision);
      failed++;
    }

    final catalogProvider = ref.read(scopedCourseCatalogProvider(scope));
    CourseCatalogSnapshot? catalog;
    try {
      catalog = await ref.read(catalogProvider.future);
    } catch (_) {
      _check(revision);
      failed++;
    }
    _check(revision);
    catalog ??= await readAcademicCatalog(uid);
    _check(revision);
    final courses = <int, CatalogCourse>{
      for (final course in catalog?.courses ?? const <CatalogCourse>[])
        if (!course.isTeaching && int.tryParse(course.id) != null)
          int.parse(course.id): course,
    };
    String suffix(int id) => 'course_homework_${uid}_$id';
    final mirrors = await Future.wait([
      for (final id in courses.keys) JsonDiskCache.readList(suffix(id)),
    ]);
    _check(revision);

    final byCourse = <int, List<HomeworkItem>>{};
    final tasks = <({int id, String reason})>[];
    final overdue = <int>[];
    var index = 0;
    for (final entry in courses.entries) {
      final id = entry.key;
      final disk = mirrors[index++];
      byCourse[id] = [
        for (final row in disk?.items ?? const <Map<String, dynamic>>[])
          HomeworkItem.fromJson(row),
      ];
      final reason = homeworkRefreshReason(
        disk: disk,
        course: entry.value,
        todos: todos,
        now: now,
      );
      if (reason != null || _pendingRemovals.contains(id)) {
        tasks.add((id: id, reason: reason ?? 'todo_removed'));
      } else if (disk != null &&
          now.difference(disk.fetchedAt) >=
              CachePolicy.homeworkReconcileAfter) {
        overdue.add(id);
      }
    }
    // Rotate across silent courses without launching a semester-wide rescan.
    if (overdue.isNotEmpty) {
      overdue.sort();
      final id = overdue.firstWhere(
        (id) => id > (_lastReconciled ?? -1),
        orElse: () => overdue.first,
      );
      tasks.add((id: id, reason: 'periodic_reconcile'));
    }

    var remaining = tasks.length;
    HomeworkOverview snapshot() {
      final items = mergeHomeworkItems([
        ...todos,
        for (final entry in byCourse.entries)
          for (final item in entry.value)
            item.copyWith(
              courseId: entry.key,
              courseName: courses[entry.key]!.title,
            ),
      ], catalog)..sort(compareHomeworkTodos);
      return HomeworkOverview(
        items,
        failedCourses: failed,
        pendingRefresh: remaining > 0,
        remainingCourses: remaining,
      );
    }

    if (tasks.isEmpty) return snapshot();
    state = AsyncData(snapshot());
    _check(revision);
    try {
      await prepareHomeworkSession(ref, scope);
    } catch (_) {
      _check(revision);
      failed += remaining;
      remaining = 0;
      return snapshot();
    }
    _check(revision);
    await _runCourseChecks(tasks, revision, (task) async {
      if (task.reason == 'periodic_reconcile') _lastReconciled = task.id;
      try {
        final items = await FetchLog.run(
          event: 'homework.overview.course',
          trigger: task.reason,
          fields: {'userId': uid, 'courseId': task.id},
          fetch: () => repository.fetchCourseHomework(task.id),
        );
        _check(revision);
        final saved = await JsonDiskCache.writeList(suffix(task.id), [
          for (final item in items) item.toJson(),
        ], clearEpoch: epoch);
        _check(revision);
        if (!saved) throw StateError('作业缓存已清除');
        byCourse[task.id] = items;
        _pendingRemovals.remove(task.id);
        ref.invalidate(courseHomeworkProvider(task.id));
        ref.read(homeworkCacheRevisionProvider.notifier).state++;
      } catch (_) {
        _check(revision);
        failed++;
      }
      _check(revision);
      remaining--;
      if (remaining > 0) state = AsyncData(snapshot());
    });
    _check(revision);
    _checkedAt = ref.read(homeworkClockProvider)();
    return snapshot();
  }

  /// Stagger starts while allowing a slow response to overlap the next one.
  /// The HTTP client's global background budget still applies.
  Future<void> _runCourseChecks<T>(
    List<T> tasks,
    int revision,
    Future<void> Function(T) run,
  ) async {
    var next = 0;
    var startGate = Future<void>.value();
    Future<void> worker() async {
      while (next < tasks.length) {
        _check(revision);
        final index = next++;
        if (index > 0) {
          startGate = startGate.then(
            (_) => Future<void>.delayed(CachePolicy.courseFetchGap),
          );
          await startGate;
          _check(revision);
        }
        await run(tasks[index]);
      }
    }

    await Future.wait([worker(), if (tasks.length > 1) worker()]);
  }

  /// False for a fresh snapshot or a check already owned by another caller.
  Future<bool> ensureFresh({bool force = false}) async {
    final existing = _refreshing;
    if (existing != null) {
      final revision = _workRevision;
      await existing;
      if (revision == _revision) return false;
    }
    _workRevision = _revision;
    final work = _refresh(force);
    _refreshing = work;
    try {
      return await work;
    } finally {
      if (identical(_refreshing, work)) _refreshing = null;
    }
  }

  Future<bool> _refresh(bool force) async {
    final revision = _revision;
    try {
      await future;
    } catch (_) {}
    if (revision != _revision) return false;
    if (_owner == null || !_active) return false;
    if (!force &&
        _checkedAt != null &&
        ref.read(homeworkClockProvider)().difference(_checkedAt!) < checkTtl) {
      return false;
    }
    final previous = state.valueOrNull;
    // A check (including a failed one) is throttled across tab switches.
    _checkedAt = ref.read(homeworkClockProvider)();
    final next = await AsyncValue.guard(
      () => _load(force: force, revision: revision),
    );
    if (revision != _revision) return false;
    state = next.hasValue || previous == null
        ? next
        : next.copyWithPrevious(AsyncData(previous));
    return true;
  }
}

class HomeworkStatusKey {
  const HomeworkStatusKey(
    this.userId,
    this.activityId, {
    this.closed = false,
    this.dueAt,
  });
  final int userId, activityId;
  final bool closed;
  final DateTime? dueAt;
  @override
  bool operator ==(Object other) =>
      other is HomeworkStatusKey &&
      other.userId == userId &&
      other.activityId == activityId &&
      other.closed == closed &&
      other.dueAt == dueAt;
  @override
  int get hashCode => Object.hash(userId, activityId, closed, dueAt);
}

final homeworkManualRefreshAtProvider = StateProvider.family<DateTime?, int>(
  (ref, uid) => null,
);

// Failed row checks must survive the row's autoDispose across tab switches.
final _submissionFailureAtProvider =
    StateProvider.family<DateTime?, ({int? owner, HomeworkStatusKey task})>(
      (ref, key) => null,
    );

/// Bounds concurrent background `/submission_list` fetches so opening a long
/// homework list never floods `TronHttpClient`'s global `RateLimiter` queue.
/// Open (non-closed) assignments are drained ahead of closed historical items.
class _SubmissionFetchGate {
  static const int maxConcurrent = 2;
  int _active = 0;
  final List<({bool open, Completer<void> completer})> _queue = [];

  Future<T> run<T>(
    Future<T> Function() action, {
    required bool open,
    CancelToken? cancelToken,
  }) async {
    if (cancelToken?.isCancelled == true) throw cancelToken!.cancelError!;
    if (_active >= maxConcurrent) {
      final entry = (open: open, completer: Completer<void>());
      if (open) {
        final insertAt = _queue.indexWhere((e) => !e.open);
        if (insertAt == -1) {
          _queue.add(entry);
        } else {
          _queue.insert(insertAt, entry);
        }
      } else {
        _queue.add(entry);
      }
      final sub = cancelToken?.whenCancel.asStream().listen((error) {
        if (_queue.remove(entry) && !entry.completer.isCompleted) {
          entry.completer.completeError(error);
        }
      });
      try {
        await entry.completer.future;
      } finally {
        unawaited(sub?.cancel());
      }
    }
    if (cancelToken?.isCancelled == true) throw cancelToken!.cancelError!;
    _active++;
    try {
      return await action();
    } finally {
      _active--;
      _drain();
    }
  }

  void _drain() {
    while (_active < maxConcurrent && _queue.isNotEmpty) {
      final next = _queue.removeAt(0);
      if (!next.completer.isCompleted) {
        next.completer.complete();
        return;
      }
    }
  }
}

final _submissionFetchGate = _SubmissionFetchGate();

/// Mounted lazily by visible student rows. No submission attachments or comments
/// are cached; only the normalized personal submission / grading state survives.
final homeworkSubmissionProvider = FutureProvider.autoDispose
    .family<HomeworkSubmissionState, HomeworkStatusKey>((ref, key) async {
      var alive = true;
      final token = CancelToken();
      Timer? timeout;
      ref.onDispose(() {
        alive = false;
        timeout?.cancel();
        token.cancel('作业状态已离开');
      });
      final scope = ref.watch(selectedRollcallAccountProvider);
      final owner = ref.watch(authControllerProvider).profile?.id;
      if ((scope ?? owner) != key.userId) throw StateError('作业身份已切换');
      final repository = ref.watch(homeworkRepositoryProvider);
      final requestedAt = ref.watch(
        homeworkManualRefreshAtProvider(key.userId),
      );
      final failureProvider = _submissionFailureAtProvider((
        owner: owner,
        task: key,
      ));
      final suffix = 'homework_submission_${key.userId}_${key.activityId}';
      final disk = await JsonDiskCache.readList(suffix);
      final cached = disk == null || disk.items.isEmpty
          ? null
          : HomeworkSubmissionState.fromJson(disk.items.first);
      final ttl = cached?.grading == HomeworkGrading.graded
          ? const Duration(hours: 24)
          : key.closed
          ? const Duration(hours: 2)
          : cached?.submission == HomeworkSubmission.submitted
          ? const Duration(minutes: 30)
          : CachePolicy.homeworkActiveFreshFor;
      final deadlinePassed =
          disk != null &&
          key.dueAt != null &&
          key.dueAt!.isAfter(disk.fetchedAt) &&
          !key.dueAt!.isAfter(DateTime.now());
      final isSettledHistory =
          cached?.grading == HomeworkGrading.graded ||
          (key.closed && cached != null);
      final manualBypass =
          !isSettledHistory &&
          requestedAt != null &&
          disk != null &&
          disk.fetchedAt.isBefore(requestedAt);
      if (cached != null &&
          !deadlinePassed &&
          disk!.isFresh(ttl) &&
          !manualBypass) {
        return cached;
      }
      final failedAt = ref.read(failureProvider);
      if (failedAt != null &&
          DateTime.now().difference(failedAt) <
              CachePolicy.homeworkStatusFailureBackoff &&
          (requestedAt == null || !requestedAt.isAfter(failedAt))) {
        if (cached != null) return cached;
        throw StateError('作业状态暂不可用，请稍后重试');
      }
      bool isCurrent() =>
          alive &&
          ref.read(selectedRollcallAccountProvider) == scope &&
          ref.read(authControllerProvider).profile?.id == owner;
      Future<HomeworkSubmissionState> refresh() async {
        final epoch = JsonDiskCache.captureWriteEpoch();
        try {
          if (!isCurrent()) throw StateError('作业身份已切换');
          timeout = Timer(
            const Duration(seconds: 30),
            () => token.cancel('作业状态查询超时'),
          );
          await Future.any<void>([
            prepareHomeworkSession(ref, scope),
            token.whenCancel.then<void>((error) => throw error),
          ]);
          if (!isCurrent()) throw StateError('作业身份已切换');
          final result = await _submissionFetchGate.run(
            open: !key.closed,
            cancelToken: token,
            () => FetchLog.run(
              event: 'homework.submission.refresh',
              trigger: requestedAt == null ? 'visible' : 'manual',
              fields: {'userId': key.userId, 'activityId': key.activityId},
              fetch: () => repository.fetchSubmission(
                activityId: key.activityId,
                studentId: key.userId,
                cancelToken: token,
              ),
            ),
          );
          if (!isCurrent()) throw StateError('作业身份已切换');
          ref.read(failureProvider.notifier).state = null;
          await JsonDiskCache.writeList(suffix, [
            result.toJson(),
          ], clearEpoch: epoch);
          if (isCurrent()) {
            ref.read(homeworkSubmissionRevisionProvider.notifier).state++;
          }
          return result;
        } catch (_) {
          if (isCurrent()) {
            ref.read(failureProvider.notifier).state = DateTime.now();
          }
          if (cached != null) return cached;
          rethrow;
        } finally {
          timeout?.cancel();
        }
      }

      if (cached == null) return refresh();
      // Restore the last known status before waiting for the network. The
      // deferred response may update only this still-mounted account scope.
      unawaited(
        Future<void>(() async {
          if (!isCurrent()) return;
          final result = await refresh();
          if (isCurrent()) ref.state = AsyncData(result);
        }),
      );
      return cached;
    });
