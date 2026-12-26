import 'package:flutter_test/flutter_test.dart';
import 'package:xmu_hub/features/agenda/agenda_models.dart';
import 'package:xmu_hub/features/campus/campus_summary.dart';
import 'package:xmu_hub/features/campus/today_copywriting.dart';
import 'package:xmu_hub/features/campus/today_home_logic.dart';
import 'package:xmu_hub/features/homework/homework_cache.dart';
import 'package:xmu_hub/features/homework/homework_models.dart';
import 'package:xmu_hub/features/rollcall/rollcall_models.dart';
import 'package:xmu_hub/features/schedule/academic_schedule.dart';

RollcallItem _item(
  int id, {
  String title = 'Data Science',
  String? courseId,
  bool answered = false,
  bool expired = false,
  RollcallType type = RollcallType.number,
}) => RollcallItem(
  rollcallId: id,
  courseTitle: title,
  createdByName: '教师',
  type: type,
  status: answered ? 'on_call_fine' : 'absent',
  rollcallStatus: 'on',
  isExpired: expired,
  scored: false,
  raw: {'course_id': ?courseId},
);

void main() {
  final start = DateTime(2026, 11, 20, 10, 10);
  final end = DateTime(2026, 11, 20, 11, 50);
  final schedule = AcademicSchedule(
    term: '20261',
    monday: DateTime(2026, 9, 7),
    fetchedAt: start,
    rows: const [
      AcademicCourseRow(
        courseId: 'c1',
        courseName: 'Data Science',
        room: '204',
        weekday: 5,
        firstPeriod: 3,
        lastPeriod: 4,
        startMinute: 610,
        endMinute: 710,
        weeks: {11},
      ),
    ],
  );
  TodayHeroSummary hero(
    DateTime now, {
    List<RollcallItem> items = const [],
    bool loading = false,
  }) => TodayHeroSummary(
    schedule: schedule,
    now: now,
    activeRollcalls: items,
    loading: loading,
  );

  group('class window', () {
    test('opens exactly 15 minutes before class', () {
      final boundary = start.subtract(const Duration(minutes: 15));
      final before = boundary.subtract(const Duration(microseconds: 1));
      expect(isWithinTodayClassWindow(schedule, before), isFalse);
      expect(hero(before).primary?.title, 'Data Science');
      expect(hero(before).inRollcallWindow, isFalse);
      expect(isWithinTodayClassWindow(schedule, boundary), isTrue);
      expect(hero(boundary).pending?.rollcallId, isNull);
      expect(hero(boundary).untilNext, const Duration(minutes: 15));
      expect(hero(boundary, items: [_item(1)]).pending?.rollcallId, 1);
    });
    test('start inclusive, end exclusive, live progress and final minute', () {
      expect(hero(start).ongoingProgress, 0.04);
      expect(hero(start.add(const Duration(minutes: 50))).ongoingProgress, 0.5);
      expect(
        hero(end.subtract(const Duration(minutes: 1))).remainingLabel,
        '即将下课',
      );
      expect(isWithinTodayClassWindow(schedule, end), isFalse);
      expect(
        hero(end).calmCopy?.scenario,
        TodayCalmScenario.coursesFinishedToday,
      );
    });
    test('current wins over an imminent class and stale next is ignored', () {
      final current = hero(start).primary!;
      final next = CampusMeeting(
        id: 'c2/slot',
        title: 'Math',
        room: '',
        start: end,
        end: end.add(const Duration(hours: 1)),
      );
      expect(
        resolveHeroRollcallTarget(
          CampusCourseSummary(current: current, next: next),
          end.subtract(const Duration(minutes: 5)),
        ),
        same(current),
      );
      expect(
        resolveHeroRollcallTarget(CampusCourseSummary(next: current), end),
        isNull,
      );
    });
    test('idle, missing schedule, sync and loading remain distinct', () {
      final idle = hero(start.subtract(const Duration(days: 1)));
      expect(idle.primary, isNull);
      expect(idle.inRollcallWindow, isFalse);
      expect(idle.calmCopy?.scenario, TodayCalmScenario.weekdayNoClass);
      expect(
        TodayHeroSummary(schedule: null, now: start).calmCopy?.scenario,
        TodayCalmScenario.scheduleMissing,
      );
      expect(
        TodayHeroSummary(
          schedule: null,
          now: start,
          scheduleSyncing: true,
        ).calmCopy?.scenario,
        TodayCalmScenario.scheduleSyncing,
      );
      expect(
        TodayHeroSummary(schedule: null, now: start, loading: true).calmCopy,
        isNull,
      );
    });
  });
  group('rollcall', () {
    test('matches ID or normalized nonempty title, never a partial ID', () {
      final meeting = CampusMeeting(
        id: 'c1/slot',
        title: 'Data Science',
        room: '',
        start: start,
        end: end,
      );
      expect(
        rollcallMatchesMeeting(_item(1, title: '', courseId: ' c1 '), meeting),
        isTrue,
      );
      expect(
        rollcallMatchesMeeting(
          _item(2, title: ' DATA\tscience ', courseId: 'c2'),
          meeting,
        ),
        isTrue,
      );
      expect(
        rollcallMatchesMeeting(_item(3, title: ' ', courseId: 'c'), meeting),
        isFalse,
      );
    });
    test(
      'first live pending wins over answered and only its ID is removed',
      () {
        final state = hero(
          start,
          items: [
            _item(1, expired: true),
            _item(2, answered: true),
            _item(3, title: 'Math'),
            _item(4),
            _item(4),
            _item(5),
          ],
        );
        expect(state.pending?.rollcallId, 4);
        expect(state.answered, isFalse);
        expect(state.otherPending.map((item) => item.rollcallId), [3, 5]);
        expect(state.otherPending.clear, throwsUnsupportedError);
      },
    );
    test(
      'answered badge requires a live match and loading leaves pending outside',
      () {
        expect(hero(start, items: [_item(1, answered: true)]).answered, isTrue);
        expect(
          hero(
            start,
            items: [_item(1, answered: true, expired: true)],
          ).answered,
          isFalse,
        );
        final loading = hero(start, loading: true, items: [_item(2)]);
        expect(loading.inRollcallWindow, isFalse);
        expect(loading.otherPending.single.rollcallId, 2);
      },
    );
    test('refresh and QR lookup exclude expired and answered requests', () {
      final expired = _item(1, expired: true, type: RollcallType.qrcode);
      final done = _item(2, answered: true, type: RollcallType.qrcode);
      final open = _item(3, type: RollcallType.qrcode);
      expect(firstPendingQr([expired, done, _item(4), open]), same(open));
      expect(
        summarizeRollcallRefresh([expired, done, open]).message,
        '已刷新，有 1 项待签到',
      );
      expect(
        summarizeRollcallRefresh([done]).tone,
        TodayRollcallFeedbackTone.success,
      );
      expect(summarizeRollcallRefresh([expired]).message, '已刷新，暂无进行中的签到');
    });
  });
  test('exam filter includes effective end but excludes non-exams', () {
    final exam = AgendaItem(
      id: 'e',
      title: '期末',
      kind: AgendaItemKind.exam,
      startAt: start,
    );
    final alert = AgendaItem(
      id: 'a',
      title: '提醒',
      kind: AgendaItemKind.alert,
      startAt: exam.effectiveEndAt,
    );
    expect(selectTodayExams([alert, exam], exam.effectiveEndAt), [exam]);
    expect(
      selectTodayExams([
        exam,
      ], exam.effectiveEndAt.add(const Duration(seconds: 1))),
      isEmpty,
    );
    expect(formatExamCountdown(start, start), '进行中');
  });
  test(
    'deadline tiers include 24 and 72 hours and partial cache stays explicit',
    () {
      HomeworkItem due(int hours) => HomeworkItem(
        id: 1,
        title: '作业',
        dueAt: start.add(Duration(hours: hours)),
      );
      expect(homeworkDeadline(due(-1), start), TodayDeadline.overdue);
      expect(homeworkDeadline(due(24), start), TodayDeadline.urgent);
      expect(homeworkDeadline(due(72), start), TodayDeadline.soon);
      expect(homeworkDeadline(due(73), start), TodayDeadline.normal);
      expect(formatHomeworkDue(due(24), start), '明天 10:10');
      expect(
        allClearMessage(HomeworkCacheCoverage.partial),
        contains('部分课程尚未同步'),
      );
      expect(homeworkEmptyMessage(HomeworkCacheCoverage.unknown), '前往查看作业');
    },
  );
}
