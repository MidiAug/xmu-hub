import 'package:flutter_test/flutter_test.dart';
import 'package:xmu_hub/features/campus/campus_summary.dart';
import 'package:xmu_hub/features/campus/today_copywriting.dart';
import 'package:xmu_hub/features/schedule/academic_schedule.dart';

AcademicSchedule _schedule({
  String term = '20261',
  DateTime? monday,
  Set<int> weeks = const {1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16},
}) => AcademicSchedule(
  term: term,
  monday: monday ?? DateTime(2026, 9, 7),
  fetchedAt: DateTime(2026, 11, 1),
  rows: [
    AcademicCourseRow(
      courseId: 'c1',
      courseName: '软件工程',
      room: '海韵 204',
      weekday: 1,
      firstPeriod: 1,
      lastPeriod: 2,
      startMinute: 8 * 60,
      endMinute: 9 * 60 + 40,
      weeks: weeks,
    ),
  ],
);

void main() {
  final middleDot = RegExp(r'[\u00B7\u2022\u22C5]');

  group('formatTodayDateHeader', () {
    test('formats date, weekday, and teaching week without middle dots', () {
      final header = formatTodayDateHeader(
        DateTime(2026, 11, 20, 10, 0),
        schedule: _schedule(),
      );
      expect(header, '11月20日 周五  第11周');
      expect(middleDot.hasMatch(header), isFalse);
    });

    test('falls back to published academic calendar when schedule is null', () {
      final header = formatTodayDateHeader(DateTime(2026, 12, 27, 9, 0));
      expect(header, '12月27日 周日  第16周');
      expect(middleDot.hasMatch(header), isFalse);
    });

    test('shows winter and summer vacation labels between published terms', () {
      expect(
        formatTodayDateHeader(DateTime(2026, 1, 20, 10, 0)),
        '1月20日 周二  寒假',
      );
      expect(
        formatTodayDateHeader(DateTime(2026, 8, 10, 10, 0)),
        '8月10日 周一  暑假',
      );
    });

    test('omits week label outside known calendar without schedule', () {
      expect(
        formatTodayDateHeader(DateTime(2035, 3, 15, 10, 0)),
        '3月15日 周四',
      );
    });
  });

  group('resolveTodayCalmCopy scenarios', () {
    test('handles schedule syncing and missing states', () {
      final syncing = resolveTodayCalmCopy(
        now: DateTime(2026, 11, 20, 9, 0),
        schedule: null,
        summary: const CampusCourseSummary(),
        scheduleSyncing: true,
      );
      expect(syncing.scenario, TodayCalmScenario.scheduleSyncing);
      expect(syncing.badgeLabel, '同步中');

      final missing = resolveTodayCalmCopy(
        now: DateTime(2026, 11, 20, 9, 0),
        schedule: null,
        summary: const CampusCourseSummary(),
        scheduleSyncing: false,
      );
      expect(missing.scenario, TodayCalmScenario.scheduleMissing);
      expect(missing.title, '尚未同步教务课表');
    });

    test('handles coursesFinishedToday and rotates deterministically by day', () {
      final day1 = resolveTodayCalmCopy(
        now: DateTime(2026, 11, 20, 22, 0),
        schedule: _schedule(),
        summary: const CampusCourseSummary(hasCoursesToday: true),
      );
      final day1Repeat = resolveTodayCalmCopy(
        now: DateTime(2026, 11, 20, 23, 30),
        schedule: _schedule(),
        summary: const CampusCourseSummary(hasCoursesToday: true),
      );
      final day2 = resolveTodayCalmCopy(
        now: DateTime(2026, 11, 21, 22, 0),
        schedule: _schedule(),
        summary: const CampusCourseSummary(hasCoursesToday: true),
      );

      expect(day1.scenario, TodayCalmScenario.coursesFinishedToday);
      expect(day1.title, day1Repeat.title);
      expect(day1.subtitle, day1Repeat.subtitle);
      expect(day1.title, isNot(day2.title));
    });

    test('handles statutory holidays offline', () {
      final nationalDay = resolveTodayCalmCopy(
        now: DateTime(2026, 10, 1, 10, 0),
        schedule: _schedule(),
        summary: const CampusCourseSummary(),
      );
      expect(nationalDay.scenario, TodayCalmScenario.holiday);
      expect(nationalDay.badgeLabel, '国庆节');
      expect(nationalDay.title, '国庆节快乐');

      final springFestival = resolveTodayCalmCopy(
        now: DateTime(2026, 2, 17, 10, 0),
        schedule: _schedule(),
        summary: const CampusCourseSummary(),
      );
      expect(springFestival.scenario, TodayCalmScenario.holiday);
      expect(springFestival.badgeLabel, '春节');
    });

    test('handles winter and summer vacations', () {
      final winter = resolveTodayCalmCopy(
        now: DateTime(2026, 1, 20, 10, 0),
        schedule: _schedule(term: '20251', monday: DateTime(2025, 9, 1)),
        summary: const CampusCourseSummary(),
      );
      expect(winter.scenario, TodayCalmScenario.vacation);
      expect(winter.badgeLabel, '寒假');

      final summer = resolveTodayCalmCopy(
        now: DateTime(2026, 8, 10, 10, 0),
        schedule: _schedule(term: '20253', monday: DateTime(2026, 6, 29)),
        summary: const CampusCourseSummary(),
      );
      expect(summer.scenario, TodayCalmScenario.vacation);
      expect(summer.badgeLabel, '暑假');
    });

    test('handles semesterEnded after last scheduled week', () {
      // 20261 runs 18 weeks; schedule rows end at week 16; 2026-12-30 is week 17.
      final ended = resolveTodayCalmCopy(
        now: DateTime(2026, 12, 30, 10, 0),
        schedule: _schedule(weeks: const {1, 16}),
        summary: const CampusCourseSummary(),
      );
      expect(ended.scenario, TodayCalmScenario.semesterEnded);
      expect(ended.badgeLabel, '已收官');
    });

    test('handles weekendNoClass and weekdayNoClass with no middle dots', () {
      final saturday = resolveTodayCalmCopy(
        now: DateTime(2026, 11, 21, 10, 0),
        schedule: _schedule(),
        summary: const CampusCourseSummary(),
      );
      expect(saturday.scenario, TodayCalmScenario.weekendNoClass);
      expect(saturday.badgeLabel, '周末');

      final wednesday = resolveTodayCalmCopy(
        now: DateTime(2026, 11, 18, 10, 0),
        schedule: _schedule(),
        summary: const CampusCourseSummary(),
      );
      expect(wednesday.scenario, TodayCalmScenario.weekdayNoClass);
      expect(wednesday.badgeLabel, '无课日');

      for (var d = 1; d <= 10; d++) {
        final copy = resolveTodayCalmCopy(
          now: DateTime(2026, 11, d, 10, 0),
          schedule: _schedule(),
          summary: const CampusCourseSummary(),
        );
        expect(copy.title.trim(), isNotEmpty);
        expect(copy.subtitle.trim(), isNotEmpty);
        expect(copy.title, isNot(copy.subtitle));
        expect(middleDot.hasMatch(copy.title), isFalse);
        expect(middleDot.hasMatch(copy.subtitle), isFalse);
      }
    });
  });
}
