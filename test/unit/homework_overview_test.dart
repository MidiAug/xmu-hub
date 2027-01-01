import 'package:dio/dio.dart';
import 'dart:async';
import 'package:xmu_hub/features/schedule/academic_schedule.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:xmu_hub/core/cache/course_catalog_store.dart';
import 'package:xmu_hub/core/storage/json_disk_cache.dart';
import 'package:xmu_hub/features/auth/auth_controller.dart';
import 'package:xmu_hub/features/auth/auth_models.dart';
import 'package:xmu_hub/features/auth/auth_repository.dart';
import 'package:xmu_hub/features/homework/homework_models.dart';
import 'package:xmu_hub/features/homework/homework_overview.dart';
import 'package:xmu_hub/features/homework/homework_providers.dart';
import 'package:xmu_hub/features/homework/homework_repository.dart';
import 'package:xmu_hub/features/homework/homework_submission.dart';
import 'package:xmu_hub/core/academic/session_block.dart';

class _AuthRepo extends Fake implements AuthRepository {}

class _Auth extends AuthController {
  _Auth() : super(_AuthRepo()) {
    state = const AuthState(
      status: AuthStatus.signedIn,
      profile: UserProfile(id: 1, name: 'Test'),
    );
  }
  void clear() => state = const AuthState(status: AuthStatus.signedOut);
}

class _Repo extends Fake implements HomeworkRepository {
  final courses = <int>[];
  int statusCalls = 0;
  CancelToken? statusToken;
  bool fail = false;
  Future<void> Function()? duringTodos;
  List<HomeworkItem> todos = const [];
  Future<void> Function()? duringCourse;
  Future<void> Function()? duringStatus;
  @override
  Future<HomeworkTodosFetch> fetchTodosDetailed() async {
    await duringTodos?.call();
    return HomeworkTodosFetch(items: todos, diag: const {});
  }

  @override
  Future<List<HomeworkItem>> fetchCourseHomework(int id) async {
    courses.add(id);
    await duringCourse?.call();
    if (fail) throw StateError('offline');
    return [
      HomeworkItem(
        id: id * 10,
        title: 'Task $id',
        courseId: id,
        dueAt: DateTime.now().add(Duration(days: id == 1 ? 1 : -1)),
      ),
    ];
  }

  @override
  Future<HomeworkSubmissionState> fetchSubmission({
    required int activityId,
    required int studentId,
    CancelToken? cancelToken,
  }) async {
    statusCalls++;
    statusToken = cancelToken;
    await Future.any<void>([
      duringStatus?.call() ?? Future<void>.value(),
      if (cancelToken != null)
        cancelToken.whenCancel.then<void>((error) => throw error),
    ]);
    if (fail) throw StateError('offline');
    return const HomeworkSubmissionState(
      submission: HomeworkSubmission.submitted,
      grading: HomeworkGrading.pending,
    );
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late ProviderContainer container;
  late _Repo repo;
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    repo = _Repo();
    await CourseCatalogStore.write(
      1,
      CourseCatalogSnapshot(
        fetchedAt: DateTime.now(),
        rolesResolved: true,
        courses: [
          for (final id in [1, 2, 3])
            CatalogCourse(
              id: '$id',
              title: 'Course $id',
              roles: id == 3 ? ['instructor_assistant'] : ['student'],
              timetables: {
                1: [
                  TimetableSlot(
                    sequence: 1,
                    start: DateTime(2000, 1, 3, 8),
                    end: DateTime(2000, 1, 3, 9),
                  ),
                ],
              },
            ),
          const CatalogCourse(
            id: '4',
            title: 'Historical course',
            courseCode: '20251-old',
          ),
        ],
      ),
    );
    await AcademicScheduleStore.write(
      1,
      AcademicSchedule(
        term: '20261',
        monday: DateTime(2026, 9, 7),
        fetchedAt: DateTime.now(),
        rows: [
          for (final id in [1, 2])
            AcademicCourseRow(
              courseId: '$id',
              courseName: 'Course $id',
              weekday: 1,
              firstPeriod: 1,
              lastPeriod: 1,
              startMinute: 480,
              endMinute: 540,
              weeks: {for (var w = 1; w <= 18; w++) w},
            ),
        ],
      ),
    );
    container = ProviderContainer(
      overrides: [
        authControllerProvider.overrideWith((ref) => _Auth()),
        homeworkRepositoryProvider.overrideWithValue(repo),
      ],
    );
  });
  tearDown(() => container.dispose());
  test('startup joins a failed cold todo fetch without retrying it', () async {
    var attempts = 0;
    repo.duringTodos = () async {
      attempts++;
      throw StateError('offline');
    };
    final sub = container.listen(homeworkOverviewProvider, (_, _) {});
    addTearDown(sub.close);
    await container.read(homeworkOverviewProvider.notifier).ensureFresh();
    expect(attempts, 1);
    final result = container.read(homeworkOverviewProvider).requireValue;
    expect(result.failedCourses, 1);
    expect(result.items, hasLength(2));
  });

  test(
    'disk overview is available while the cold todo feed is blocked',
    () async {
      final gate = Completer<void>();
      repo.duringTodos = () => gate.future;
      await JsonDiskCache.writeList('course_homework_1_1', [
        const HomeworkItem(id: 10, title: 'saved', courseId: 1).toJson(),
      ]);
      final sub = container.listen(homeworkOverviewProvider, (_, _) {});
      addTearDown(sub.close);
      final first = await container
          .read(homeworkOverviewProvider.future)
          .timeout(const Duration(seconds: 2));
      expect(first.items.single.title, 'saved');
      expect(repo.courses, isEmpty);
      gate.complete();
      await container.read(homeworkOverviewProvider.notifier).ensureFresh();
      expect(repo.courses, [2]);
      expect(
        container.read(homeworkOverviewProvider).requireValue.pendingRefresh,
        isFalse,
      );
    },
  );

  test(
    'a fast course renders and persists before the slow course finishes',
    () async {
      final slow = Completer<void>();
      final partial = Completer<HomeworkOverview>();
      repo.duringCourse = () async {
        if (repo.courses.last == 1) await slow.future;
      };
      final sub = container.listen(homeworkOverviewProvider, (_, next) {
        final value = next.valueOrNull;
        if (value != null &&
            value.remainingCourses == 1 &&
            !partial.isCompleted) {
          partial.complete(value);
        }
      });
      addTearDown(sub.close);
      final progress = await partial.future.timeout(const Duration(seconds: 4));
      expect(progress.items.single.courseId, 2);
      expect(await JsonDiskCache.readList('course_homework_1_2'), isNotNull);
      expect(await JsonDiskCache.readList('course_homework_1_1'), isNull);
      final work = container
          .read(homeworkOverviewProvider.notifier)
          .ensureFresh();
      sub.close();
      await container.pump();
      slow.complete();
      await work;
      final resumed = container.listen(homeworkOverviewProvider, (_, _) {});
      addTearDown(resumed.close);
      await container.read(homeworkOverviewProvider.notifier).ensureFresh();
      expect(repo.courses, [1, 2, 1]);
      expect(
        container.read(homeworkOverviewProvider).requireValue.items,
        hasLength(2),
      );
    },
  );

  test(
    'removed todo checks only its course and retries a failed check',
    () async {
      const prior = HomeworkItem(id: 10, title: 'before', courseId: 1);
      await JsonDiskCache.writeList('homework_todos_1', [
        prior.toJson(),
      ], fetchedAt: DateTime.now().subtract(const Duration(hours: 1)));
      await JsonDiskCache.writeList('course_homework_1_1', [prior.toJson()]);
      await JsonDiskCache.writeList('course_homework_1_2', []);
      repo.fail = true;
      final sub = container.listen(homeworkOverviewProvider, (_, _) {});
      addTearDown(sub.close);
      final notifier = container.read(homeworkOverviewProvider.notifier);
      await notifier.ensureFresh();
      expect(repo.courses, [1]);
      expect(
        container
            .read(homeworkOverviewProvider)
            .requireValue
            .items
            .single
            .title,
        'before',
      );
      repo.fail = false;
      await notifier.ensureFresh(force: true);
      expect(repo.courses, [1, 1]);
      expect(
        container
            .read(homeworkOverviewProvider)
            .requireValue
            .items
            .single
            .title,
        'Task 1',
      );
      await notifier.ensureFresh(force: true);
      expect(repo.courses, [1, 1]);
    },
  );

  test(
    'one silent course per check, including when the previous one failed',
    () async {
      await AcademicScheduleStore.write(
        1,
        AcademicSchedule(
          term: '20261',
          monday: DateTime(2026, 9, 7),
          fetchedAt: DateTime.now(),
          rows: const [],
        ),
      );
      for (final id in [1, 2]) {
        await JsonDiskCache.writeList(
          'course_homework_1_$id',
          [],
          fetchedAt: DateTime.now().subtract(const Duration(days: 8)),
        );
      }
      repo.fail = true;
      final sub = container.listen(homeworkOverviewProvider, (_, _) {});
      addTearDown(sub.close);
      final notifier = container.read(homeworkOverviewProvider.notifier);
      await notifier.ensureFresh();
      expect(repo.courses, [1]);
      repo.fail = false;
      await notifier.ensureFresh(force: true);
      expect(repo.courses, [1, 2]);
      await notifier.ensureFresh(force: true);
      expect(repo.courses, [1, 2, 1]);
      await notifier.ensureFresh(force: true);
      expect(repo.courses, [1, 2, 1]);
    },
  );

  test(
    'warm overview survives tab switches and failures keep their cooldown',
    () async {
      var sub = container.listen(homeworkOverviewProvider, (_, _) {});
      await container.read(homeworkOverviewProvider.future);
      final notifier = container.read(homeworkOverviewProvider.notifier);
      await notifier.ensureFresh();
      final cached = container.read(homeworkOverviewProvider).requireValue;
      for (var i = 0; i < 5; i++) {
        sub.close();
        await container.pump();
        sub = container.listen(homeworkOverviewProvider, (_, _) {});
        expect(container.read(homeworkOverviewProvider).isLoading, isFalse);
        expect(
          container.read(homeworkOverviewProvider).requireValue,
          same(cached),
        );
        await notifier.ensureFresh();
      }
      expect(repo.courses, [1, 2]);
      repo.fail = true;
      expect(await notifier.ensureFresh(force: true), isTrue);
      final afterFailure = repo.courses.length;
      sub.close();
      await container.pump();
      sub = container.listen(homeworkOverviewProvider, (_, _) {});
      expect(await notifier.ensureFresh(), isFalse);
      expect(repo.courses.length, afterFailure);
      expect(
        container.read(homeworkOverviewProvider).requireValue.items,
        hasLength(2),
      );
      sub.close();
    },
  );
  test(
    'leaving during a scan stops later courses and can resume on return',
    () async {
      final entered = Completer<void>();
      final release = Completer<void>();
      repo.duringCourse = () {
        if (!entered.isCompleted) entered.complete();
        return release.future;
      };
      final sub = container.listen(homeworkOverviewProvider, (_, _) {});
      await container.read(homeworkOverviewProvider.future);
      final notifier = container.read(homeworkOverviewProvider.notifier);
      final work = notifier.ensureFresh();
      await entered.future;
      sub.close();
      await container.pump();
      release.complete();
      await work;
      expect(repo.courses, [1]);
      expect(await JsonDiskCache.readList('course_homework_1_1'), isNull);
      final resumed = container.listen(homeworkOverviewProvider, (_, _) {});
      addTearDown(resumed.close);
      await notifier.ensureFresh();
      expect(repo.courses, [1, 1, 2]);
      expect(
        container.read(homeworkOverviewProvider).requireValue.items,
        hasLength(2),
      );
    },
  );
  test(
    'late course response after logout cannot write old account mirrors or query the next course',
    () async {
      final entered = Completer<void>();
      final release = Completer<void>();
      repo.duringCourse = () {
        if (!entered.isCompleted) entered.complete();
        return release.future;
      };
      final sub = container.listen(homeworkOverviewProvider, (_, _) {});
      addTearDown(sub.close);
      final pending = container
          .read(homeworkOverviewProvider.future)
          .then<void>((_) {}, onError: (Object error, StackTrace stack) {});
      await entered.future;
      final refreshing = container
          .read(homeworkOverviewProvider.notifier)
          .ensureFresh();
      (container.read(authControllerProvider.notifier) as _Auth).clear();
      expect(
        (await container.read(homeworkOverviewProvider.future)).items,
        isEmpty,
      );
      release.complete();
      await pending;
      await refreshing;
      expect(await JsonDiskCache.readList('course_homework_1_1'), isNull);
      expect(repo.courses, [1]);
    },
  );
  test(
    'overview scans only current student courses, reuses disk and keeps old lists after failure',
    () async {
      final sub = container.listen(homeworkOverviewProvider, (_, _) {});
      addTearDown(sub.close);
      await container.read(homeworkOverviewProvider.future);
      await container.read(homeworkOverviewProvider.notifier).ensureFresh();
      final first = container.read(homeworkOverviewProvider).requireValue;
      expect(first.items.map((i) => i.courseId), [2, 1]);
      expect(repo.courses, [1, 2]);
      await container.read(homeworkOverviewProvider.notifier).ensureFresh();
      expect(repo.courses, [1, 2]);
      container.invalidate(homeworkOverviewProvider);
      await container.read(homeworkOverviewProvider.future);
      expect(repo.courses, [1, 2]);
      repo.fail = true;
      for (final cid in [1, 2]) {
        final suffix = 'course_homework_1_$cid';
        final disk = (await JsonDiskCache.readList(suffix))!;
        await JsonDiskCache.writeList(
          suffix,
          disk.items,
          fetchedAt: DateTime.now().subtract(const Duration(days: 8)),
        );
      }
      await container
          .read(homeworkOverviewProvider.notifier)
          .ensureFresh(force: true);
      expect(
        container.read(homeworkOverviewProvider).requireValue.items,
        hasLength(2),
      );
      expect(
        container.read(homeworkOverviewProvider).requireValue.failedCourses,
        2,
      );
      expect(
        (await JsonDiskCache.readList(
          'course_homework_1_1',
        ))!.items.single['title'],
        'Task 1',
      );
    },
  );
  testWidgets('a slow cold submission stops loading after its deadline', (
    tester,
  ) async {
    repo.duringStatus = () => Completer<void>().future;
    final provider = homeworkSubmissionProvider(const HomeworkStatusKey(1, 98));
    final sub = container.listen(provider, (_, _) {});
    addTearDown(sub.close);
    final checked = expectLater(
      container.read(provider.future),
      throwsA(isA<DioException>()),
    );
    await tester.pumpAndSettle();
    expect(repo.statusCalls, 1);
    expect(container.read(provider).isLoading, isTrue);
    await tester.pump(const Duration(seconds: 31));
    await checked;
    expect(repo.statusToken?.isCancelled, isTrue);
    expect(container.read(provider).isLoading, isFalse);
    expect(container.read(provider).hasError, isTrue);
  });

  test(
    'leaving a cold status row cancels the queued or active request',
    () async {
      final entered = Completer<void>();
      final hold = Completer<void>();
      repo.duringStatus = () {
        entered.complete();
        return hold.future;
      };
      final provider = homeworkSubmissionProvider(
        const HomeworkStatusKey(1, 99),
      );
      final sub = container.listen(provider, (_, _) {});
      final pending = expectLater(
        container.read(provider.future),
        throwsA(isA<DioException>()),
      );
      await entered.future;
      sub.close();
      await container.pump();
      expect(repo.statusToken?.isCancelled, isTrue);
      await pending;
      expect(await JsonDiskCache.readList('homework_submission_1_99'), isNull);
    },
  );

  test(
    'manual overview refresh does not rescan unchanged warm courses',
    () async {
      final sub = container.listen(homeworkOverviewProvider, (_, _) {});
      addTearDown(sub.close);
      await container.read(homeworkOverviewProvider.future);
      final notifier = container.read(homeworkOverviewProvider.notifier);
      await notifier.ensureFresh();
      expect(repo.courses, [1, 2]);
      await notifier.ensureFresh(force: true);
      expect(repo.courses, [1, 2]);
    },
  );

  test(
    'cold status restores stale cache while a slow request is pending',
    () async {
      const key = HomeworkStatusKey(1, 10);
      const cached = HomeworkSubmissionState(
        submission: HomeworkSubmission.unsubmitted,
        grading: HomeworkGrading.unknown,
      );
      await JsonDiskCache.writeList(
        'homework_submission_1_10',
        [cached.toJson()],
        fetchedAt: DateTime.now().subtract(const Duration(days: 1)),
      );
      final entered = Completer<void>();
      final release = Completer<void>();
      repo.duringStatus = () {
        entered.complete();
        return release.future;
      };
      final updated = Completer<void>();
      final provider = homeworkSubmissionProvider(key);
      final sub = container.listen(provider, (_, value) {
        if (value.valueOrNull?.submission == HomeworkSubmission.submitted &&
            !updated.isCompleted) {
          updated.complete();
        }
      });
      addTearDown(sub.close);
      expect(
        (await container.read(provider.future)).submission,
        HomeworkSubmission.unsubmitted,
      );
      await entered.future;
      expect(container.read(provider).isLoading, isFalse);
      expect(
        container.read(provider).requireValue.submission,
        HomeworkSubmission.unsubmitted,
      );
      release.complete();
      await updated.future;
      expect(
        container.read(provider).requireValue.submission,
        HomeworkSubmission.submitted,
      );
    },
  );

  test(
    'unsubmitted state refreshes at five minutes while submitted pending stays cached',
    () async {
      const cached = HomeworkSubmissionState(
        submission: HomeworkSubmission.unsubmitted,
        grading: HomeworkGrading.unknown,
      );
      await JsonDiskCache.writeList(
        'homework_submission_1_10',
        [cached.toJson()],
        fetchedAt: DateTime.now().subtract(const Duration(minutes: 6)),
      );
      final provider = homeworkSubmissionProvider(
        const HomeworkStatusKey(1, 10),
      );
      final updated = Completer<void>();
      final subscription = container.listen(provider, (_, next) {
        if (next.valueOrNull?.submission == HomeworkSubmission.submitted &&
            !updated.isCompleted) {
          updated.complete();
        }
      });
      addTearDown(subscription.close);
      expect(
        (await container.read(provider.future)).submission,
        HomeworkSubmission.unsubmitted,
      );
      await updated.future.timeout(const Duration(seconds: 2));
      expect(repo.statusCalls, 1);
      await JsonDiskCache.writeList(
        'homework_submission_1_11',
        [
          const HomeworkSubmissionState(
            submission: HomeworkSubmission.submitted,
            grading: HomeworkGrading.pending,
          ).toJson(),
        ],
        fetchedAt: DateTime.now().subtract(const Duration(minutes: 6)),
      );
      final stable = homeworkSubmissionProvider(const HomeworkStatusKey(1, 11));
      final stableSubscription = container.listen(stable, (_, _) {});
      addTearDown(stableSubscription.close);
      expect(
        (await container.read(stable.future)).submission,
        HomeworkSubmission.submitted,
      );
      expect(repo.statusCalls, 1);
    },
  );

  test(
    'failed row refresh is backed off across remounts; a new manual refresh bypasses it',
    () async {
      await JsonDiskCache.writeList(
        'homework_submission_1_10',
        [
          const HomeworkSubmissionState(
            submission: HomeworkSubmission.unsubmitted,
            grading: HomeworkGrading.unknown,
          ).toJson(),
        ],
        fetchedAt: DateTime.now().subtract(const Duration(minutes: 6)),
      );
      repo.fail = true;
      final provider = homeworkSubmissionProvider(
        const HomeworkStatusKey(1, 10),
      );
      final subscription = container.listen(provider, (_, _) {});
      addTearDown(subscription.close);
      await container.read(provider.future);
      await Future<void>.delayed(Duration.zero);
      await container.pump();
      expect(repo.statusCalls, 1);
      container.invalidate(provider);
      await container.read(provider.future);
      await Future<void>.delayed(Duration.zero);
      expect(repo.statusCalls, 1);
      repo.fail = false;
      final manualStarted = Completer<void>();
      repo.duringStatus = () async => manualStarted.complete();
      container.read(homeworkManualRefreshAtProvider(1).notifier).state =
          DateTime.now().add(const Duration(seconds: 1));
      await container.read(provider.future);
      await manualStarted.future.timeout(const Duration(seconds: 2));
      repo.duringStatus = null;
      await Future.doWhile(() async {
        await Future<void>.delayed(const Duration(milliseconds: 5));
        await container.pump();
        return container.read(provider).requireValue.submission !=
            HomeworkSubmission.submitted;
      }).timeout(const Duration(seconds: 2));
      expect(repo.statusCalls, 2);
      expect(
        container.read(provider).requireValue.submission,
        HomeworkSubmission.submitted,
      );
    },
  );

  test(
    'personal status cache honors manual refresh, failures and published-grade TTL',
    () async {
      const key = HomeworkStatusKey(1, 10);
      final provider = homeworkSubmissionProvider(key);
      final sub = container.listen(provider, (_, _) {});
      addTearDown(sub.close);
      await container.read(provider.future);
      expect(repo.statusCalls, 1);
      container.invalidate(provider);
      await container.read(provider.future);
      expect(repo.statusCalls, 1);
      repo.fail = true;
      final manualStarted = Completer<void>();
      repo.duringStatus = () async => manualStarted.complete();
      final persisted = await JsonDiskCache.readList(
        'homework_submission_1_10',
      );
      container.read(homeworkManualRefreshAtProvider(1).notifier).state =
          persisted!.fetchedAt.add(const Duration(microseconds: 1));
      expect(
        (await container.read(provider.future)).submission,
        HomeworkSubmission.submitted,
      );
      await manualStarted.future.timeout(const Duration(seconds: 2));
      await container.pump();
      expect(repo.statusCalls, 2);
      repo.duringStatus = null;
      container.read(homeworkManualRefreshAtProvider(1).notifier).state = null;
      await JsonDiskCache.writeList(
        'homework_submission_1_10',
        [
          const HomeworkSubmissionState(
            submission: HomeworkSubmission.submitted,
            grading: HomeworkGrading.graded,
            score: 0,
          ).toJson(),
        ],
        fetchedAt: DateTime.now().subtract(const Duration(hours: 6)),
      );
      container.invalidate(provider);
      expect((await container.read(provider.future)).score, 0);
      expect(repo.statusCalls, 2);
      repo.fail = false;
      final deadlineKey = HomeworkStatusKey(
        1,
        10,
        closed: true,
        dueAt: DateTime.now().subtract(const Duration(minutes: 1)),
      );
      final deadlineProvider = homeworkSubmissionProvider(deadlineKey);
      final deadlineUpdated = Completer<void>();
      final deadlineSub = container.listen(deadlineProvider, (_, next) {
        if (next.valueOrNull?.grading == HomeworkGrading.pending &&
            !deadlineUpdated.isCompleted) {
          deadlineUpdated.complete();
        }
      });
      addTearDown(deadlineSub.close);
      await container.read(deadlineProvider.future);
      await deadlineUpdated.future.timeout(const Duration(seconds: 2));
      await container.pump();
      expect(
        repo.statusCalls,
        3,
        reason: 'crossing a deadline bypasses an otherwise fresh cache once',
      );
      container.invalidate(deadlineProvider);
      await container.read(deadlineProvider.future);
      await Future<void>.delayed(Duration.zero);
      await container.pump();
      expect(repo.statusCalls, 3);
    },
  );
}
