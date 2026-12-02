import 'dart:async';
import 'dart:convert';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:xmu_rollcall/core/cache/cache_revisions.dart';
import 'package:xmu_rollcall/features/agenda/agenda_providers.dart';
import 'package:xmu_rollcall/features/auth/auth_controller.dart';
import 'package:xmu_rollcall/features/auth/auth_models.dart';
import 'package:xmu_rollcall/features/auth/auth_repository.dart';
import 'package:xmu_rollcall/features/campus/campus_summary_providers.dart';
import 'package:xmu_rollcall/features/exams/exam_cache.dart';
import 'package:xmu_rollcall/features/exams/exam_models.dart';
import 'package:xmu_rollcall/features/schedule/semester_preferences.dart';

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
}
