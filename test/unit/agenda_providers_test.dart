import 'dart:async';
import 'dart:convert';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:xmu_hub/core/cache/cache_revisions.dart';
import 'package:xmu_hub/features/agenda/agenda_providers.dart';
import 'package:xmu_hub/features/auth/auth_controller.dart';
import 'package:xmu_hub/features/auth/auth_models.dart';
import 'package:xmu_hub/features/auth/auth_repository.dart';
import 'package:xmu_hub/features/campus/campus_summary_providers.dart';
import 'package:xmu_hub/features/exams/exam_cache.dart';
import 'package:xmu_hub/features/exams/exam_models.dart';
import 'package:xmu_hub/features/homework/homework_models.dart';
import 'package:xmu_hub/features/schedule/semester_preferences.dart';

class _Repo extends Fake implements AuthRepository {}

class _Auth extends AuthController {
  _Auth() : super(_Repo()) {
    state = const AuthState(
      status: AuthStatus.signedIn,
      profile: UserProfile(id: 1, name: 'Test'),
    );
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('homework uses shared eligibility and custom timeline windows', () {
    final now = DateTime(2026, 12, 12, 12);
    final homework = [
      const HomeworkItem(id: 1, title: '无日期'),
      HomeworkItem(id: 2, title: '刚截止', dueAt: now),
      HomeworkItem(
        id: 3,
        title: '窗口内',
        dueAt: now.subtract(const Duration(hours: 1)),
      ),
      HomeworkItem(
        id: 4,
        title: '窗口边界',
        dueAt: now.subtract(const Duration(hours: 2)),
      ),
      HomeworkItem(
        id: 5,
        title: '未来边界',
        dueAt: now.add(const Duration(days: 1)),
      ),
      HomeworkItem(
        id: 6,
        title: '太远',
        dueAt: now.add(const Duration(days: 1, seconds: 1)),
      ),
      for (final status in ['submitted', 'graded', 'completed'])
        HomeworkItem(id: 7, title: '已交', status: status, dueAt: now),
      HomeworkItem(id: 8, title: '关闭', closed: true, dueAt: now),
      HomeworkItem(id: 9, title: '公告', type: 'notice', dueAt: now),
    ];
    expect(
      buildAgendaItems(
        now: now,
        homework: homework,
        pastWindow: const Duration(hours: 2),
        homeworkWindow: const Duration(days: 1),
      ).map((i) => i.title),
      ['窗口内', '刚截止', '未来边界'],
    );
  });
  test('exam cache revision and minute ticks recompute local agenda', () async {
    SharedPreferences.setMockInitialValues({});
    var now = DateTime(2026, 12, 3, 10);
    final ticks = StreamController<DateTime>();
    final c = ProviderContainer(
      overrides: [
        authControllerProvider.overrideWith((ref) => _Auth()),
        agendaNowProvider.overrideWithValue(() => now),
        agendaMinuteProvider.overrideWith((ref) => ticks.stream),
        campusCachedDataProvider.overrideWith(
          (ref) async => const CampusCachedData(),
        ),
      ],
    );
    addTearDown(c.dispose);
    addTearDown(ticks.close);
    final sub = c.listen(agendaItemsProvider, (_, _) {});
    addTearDown(sub.close);
    expect(await c.read(agendaItemsProvider.future), isEmpty);
    final prefs = await SharedPreferences.getInstance();
    final snapshot = ExamSnapshot(
      term: currentSemester(now),
      at: now,
      exams: [
        AcademicExam(
          id: 'exam-1',
          course: '测试考试',
          name: '',
          mode: '',
          room: '',
          seat: '',
          date: now,
          start: now.add(const Duration(minutes: 1)),
          end: now.add(const Duration(minutes: 2)),
        ),
      ],
    );
    await prefs.setString(
      examCacheKey(1, 1, snapshot.term),
      jsonEncode(snapshot.toJson()),
    );
    c.read(examCacheRevisionProvider.notifier).state++;
    final updated = await c.read(agendaItemsProvider.future);
    expect(updated.single.title, '测试考试');
    now = now.add(const Duration(hours: 7));
    ticks.add(now);
    await Future<void>.delayed(Duration.zero);
    expect(await c.read(agendaItemsProvider.future), isEmpty);
  });

  testWidgets('minute clock cancels its timer as its last consumer leaves', (
    tester,
  ) async {
    var now = DateTime(2026, 12, 3, 10);
    DateTime? shown;
    await tester.pumpWidget(
      ProviderScope(
        overrides: [agendaNowProvider.overrideWithValue(() => now)],
        child: Consumer(
          builder: (context, ref, _) {
            shown = ref.watch(agendaTimeProvider);
            return const SizedBox.shrink();
          },
        ),
      ),
    );
    expect(shown, now);
    now = now.add(const Duration(minutes: 1));
    await tester.pump(const Duration(minutes: 1));
    await tester.pump();
    expect(shown, now);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
  });

  test('agendaTimeProvider reuses campusClockProvider when unoverridden', () {
    final fixed = DateTime(2026, 12, 18, 9, 30);
    final c = ProviderContainer(
      overrides: [
        campusNowProvider.overrideWithValue(() => fixed),
        campusClockProvider.overrideWith((ref) => Stream.value(fixed)),
      ],
    );
    addTearDown(c.dispose);
    expect(c.read(campusTimeProvider), fixed);
    expect(c.read(agendaTimeProvider), fixed);
  });
}
