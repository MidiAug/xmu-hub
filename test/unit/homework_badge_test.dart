import 'package:xmu_hub/core/cache/course_catalog_store.dart';
import 'package:xmu_hub/features/schedule/semester_preferences.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:xmu_hub/core/storage/json_disk_cache.dart';
import 'package:xmu_hub/features/auth/auth_controller.dart';
import 'package:xmu_hub/features/auth/auth_models.dart';
import 'package:xmu_hub/features/auth/auth_repository.dart';
import 'package:xmu_hub/features/campus/campus_summary_providers.dart';
import 'package:xmu_hub/features/homework/homework_badge.dart';
import 'package:xmu_hub/features/homework/homework_models.dart';
import 'package:xmu_hub/features/homework/homework_providers.dart';
import 'package:xmu_hub/features/rollcall/rollcall_account.dart';

class _Repo extends Fake implements AuthRepository {}

class _Auth extends AuthController {
  _Auth() : super(_Repo()) {
    state = const AuthState(
      status: AuthStatus.signedIn,
      profile: UserProfile(id: 1, name: '测试'),
    );
  }
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));
  test('classifier handles strict deadline boundaries and eligibility', () {
    final now = DateTime(2026, 12, 12, 12);
    const item = HomeworkItem(id: 1, title: '作业');
    expect(classifyHomeworkTodo(item, now), HomeworkTodoKind.undated);
    for (final entry in [
      (const Duration(seconds: 1), HomeworkTodoKind.active),
      (Duration.zero, HomeworkTodoKind.recentlyOverdue),
      (
        const Duration(hours: -6, microseconds: 1),
        HomeworkTodoKind.recentlyOverdue,
      ),
      (const Duration(hours: -6), HomeworkTodoKind.excluded),
      (const Duration(hours: -7), HomeworkTodoKind.excluded),
    ]) {
      final task = item.copyWith(dueAt: now.add(entry.$1));
      expect(classifyHomeworkTodo(task, now), entry.$2);
      expect(
        isUnfinishedActiveHomework(task, now),
        entry.$2 == HomeworkTodoKind.active,
      );
    }
    for (final excluded in [
      item.copyWith(closed: true),
      item.copyWith(type: 'notice'),
      for (final status in ['submitted', 'graded', 'completed'])
        item.copyWith(status: status),
    ]) {
      expect(classifyHomeworkTodo(excluded, now), HomeworkTodoKind.excluded);
      expect(
        classifyHomeworkTodo(
          excluded.copyWith(dueAt: now.add(const Duration(days: 1))),
          now,
        ),
        HomeworkTodoKind.excluded,
      );
    }
  });
  test(
    'campus cache includes unscheduled current-course tasks without fetching',
    () async {
      await CourseCatalogStore.write(
        1,
        CourseCatalogSnapshot(
          fetchedAt: DateTime.now(),
          courses: [
            CatalogCourse(
              id: '7',
              title: '本学期课程',
              courseCode: '${currentSemester(DateTime.now())}-sample',
            ),
            const CatalogCourse(id: '8', title: '旧课程', courseCode: '20252-old'),
          ],
        ),
      );
      await JsonDiskCache.writeList('course_homework_1_7', [
        const HomeworkItem(id: 70, courseId: 7, title: '本学期任务').toJson(),
      ]);
      await JsonDiskCache.writeList('course_homework_1_8', [
        const HomeworkItem(id: 80, courseId: 8, title: '旧任务').toJson(),
      ]);
      final container = ProviderContainer(
        overrides: [authControllerProvider.overrideWith((ref) => _Auth())],
      );
      addTearDown(container.dispose);
      final snapshot = await container.read(campusCachedDataProvider.future);
      expect(snapshot.hasHomeworkCache, isTrue);
      expect(snapshot.homework.map((i) => i.id), [70]);
      expect(container.exists(homeworkTodosProvider), isFalse);
      container.read(selectedRollcallAccountProvider.notifier).state = 2;
      expect(
        (await container.read(campusCachedDataProvider.future)).homework,
        isEmpty,
      );
    },
  );

  test('active badge excludes closed, expired, completed and non homework', () {
    final now = DateTime(2026, 10, 29);
    const item = HomeworkItem(id: 1, title: '作业');
    expect(isUnfinishedActiveHomework(item, now), isTrue);
    for (final excluded in [
      item.copyWith(closed: true),
      item.copyWith(status: 'submitted'),
      item.copyWith(status: 'graded'),
      item.copyWith(type: 'exam'),
      item.copyWith(dueAt: now),
      item.copyWith(dueAt: now.subtract(const Duration(seconds: 1))),
    ]) {
      expect(isUnfinishedActiveHomework(excluded, now), isFalse);
    }
  });
  test(
    'badge is disk only, scoped, deduplicated and reacts to submission',
    () async {
      await JsonDiskCache.writeList('homework_todos_1', [
        const HomeworkItem(id: 1, title: '主账号作业').toJson(),
        const HomeworkItem(id: 1, title: '重复').toJson(),
        const HomeworkItem(id: 2, title: '已经提交').toJson(),
      ]);
      await JsonDiskCache.writeList('homework_todos_2', [
        const HomeworkItem(id: 3, title: '协助作业').toJson(),
      ]);
      await JsonDiskCache.writeList('homework_submission_1_2', [
        {'submission': 'submitted'},
      ]);
      final container = ProviderContainer(
        overrides: [
          authControllerProvider.overrideWith((ref) => _Auth()),
          campusNowProvider.overrideWithValue(() => DateTime(2026, 10, 29)),
        ],
      );
      addTearDown(container.dispose);
      final sub = container.listen(homeworkBadgeCountProvider, (_, _) {});
      addTearDown(sub.close);
      expect(await container.read(homeworkBadgeCountProvider.future), 1);
      await JsonDiskCache.writeList('homework_submission_1_1', [
        {'submission': 'submitted'},
      ]);
      container.read(homeworkSubmissionRevisionProvider.notifier).state++;
      expect(await container.read(homeworkBadgeCountProvider.future), 0);
      container.read(selectedRollcallAccountProvider.notifier).state = 2;
      expect(await container.read(homeworkBadgeCountProvider.future), 1);
      expect(container.exists(homeworkTodosProvider), isFalse);
    },
  );

  test(
    'shared pending projection unifies sorting and active vs overdue counts',
    () {
      final now = DateTime(2026, 12, 12, 12);
      final items = [
        const HomeworkItem(id: 30, courseId: 1, title: '无截止作业'),
        HomeworkItem(
          id: 20,
          courseId: 1,
          title: '明日截止',
          dueAt: now.add(const Duration(days: 1)),
        ),
        HomeworkItem(
          id: 10,
          courseId: 1,
          title: '刚逾期两小时',
          dueAt: now.subtract(const Duration(hours: 2)),
        ),
        HomeworkItem(
          id: 40,
          courseId: 1,
          title: '逾期八小时',
          dueAt: now.subtract(const Duration(hours: 8)),
        ),
      ];
      final visible = selectPendingHomeworkTodos(items, now);
      expect(visible.map((e) => e.id), [10, 20, 30]);
      expect(countActiveHomeworkTodos(items, now), 2);
    },
  );
}
