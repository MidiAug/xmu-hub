import 'package:xmu_hub/features/campus/campus_summary.dart';
import 'package:xmu_hub/features/schedule/academic_calendar.dart';
import 'package:xmu_hub/features/schedule/academic_schedule.dart';

/// Situational calm-state scenarios for the Today hero card when there is no
/// ongoing or upcoming class right now.
enum TodayCalmScenario {
  scheduleSyncing,
  scheduleMissing,
  coursesFinishedToday,
  holiday,
  vacation,
  semesterEnded,
  weekendNoClass,
  weekdayNoClass,
}

/// Deterministic, warm, non-repetitive copy for a calm Today hero state.
///
/// [title] states the current situation directly; [subtitle] offers a gentle
/// suggestion or mood without repeating [title].
class TodayCalmCopy {
  const TodayCalmCopy({
    required this.scenario,
    required this.title,
    required this.subtitle,
    this.badgeLabel,
  });

  final TodayCalmScenario scenario;
  final String title;
  final String subtitle;
  final String? badgeLabel;
}

const _weekdays = ['周一', '周二', '周三', '周四', '周五', '周六', '周日'];

DateTime _dateOnly(DateTime t) {
  final local = t.toLocal();
  return DateTime(local.year, local.month, local.day);
}

int _dayRotationIndex(DateTime now, int length) {
  if (length <= 1) return 0;
  final local = now.toLocal();
  final days = DateTime.utc(
    local.year,
    local.month,
    local.day,
  ).difference(DateTime.utc(2020, 1, 1)).inDays;
  return days.abs() % length;
}

/// Resolves the current XMU teaching week (1-based) if [now] falls inside the
/// active schedule's term or a published XMU academic term.
int? resolveCurrentTeachingWeek(DateTime now, {AcademicSchedule? schedule}) {
  final day = _dateOnly(now);
  if (schedule != null) {
    final start = _dateOnly(schedule.monday);
    final total = semesterWeeks(schedule.term);
    if (!day.isBefore(start)) {
      final week = (day.difference(start).inDays ~/ 7) + 1;
      if (week >= 1 && week <= total) return week;
    }
  }
  for (final term in academicTerms.values) {
    final start = _dateOnly(term.monday);
    final end = _dateOnly(term.end);
    if (!day.isBefore(start) && !day.isAfter(end)) {
      return (day.difference(start).inDays ~/ 7) + 1;
    }
  }
  return null;
}

/// Returns `'寒假'` or `'暑假'` when [now] falls in a published break window
/// between XMU academic terms, or `null` otherwise.
String? resolveVacationLabel(DateTime now) {
  final day = _dateOnly(now);
  // Check published term gaps first.
  for (final term in academicTerms.values) {
    final start = _dateOnly(term.monday);
    final end = _dateOnly(term.end);
    if (!day.isBefore(start) && !day.isAfter(end)) {
      return null; // Inside an active teaching term.
    }
  }
  for (final entry in academicTerms.entries) {
    final code = entry.key;
    if (code.length != 5) continue;
    final year = int.tryParse(code.substring(0, 4));
    if (year == null) continue;
    final term = entry.value;
    final end = _dateOnly(term.end);
    if (code.endsWith('1')) {
      final nextSpring = academicTerms['${year}2'];
      if (nextSpring != null &&
          day.isAfter(end) &&
          day.isBefore(_dateOnly(nextSpring.monday))) {
        return '寒假';
      }
    } else if (code.endsWith('3')) {
      final nextFall = academicTerms['${year + 1}1'];
      if (nextFall != null &&
          day.isAfter(end) &&
          day.isBefore(_dateOnly(nextFall.monday))) {
        return '暑假';
      }
    }
  }
  return null;
}

/// Matches common Chinese statutory holidays offline (fixed solar dates plus
/// published 2025-2027 lunar holiday windows).
String? resolveStatutoryHolidayName(DateTime now) {
  final day = _dateOnly(now);
  final y = day.year;
  final m = day.month;
  final d = day.day;

  // Fixed solar statutory holidays.
  if (m == 1 && d == 1) return '元旦';
  if (m == 4 && (d == 4 || d == 5)) return '清明节';
  if (m == 5 && d >= 1 && d <= 5) return '劳动节';
  if (m == 10 && d >= 1 && d <= 7) return '国庆节';

  // Lunar statutory holidays (2025-2027 published dates).
  const lunarRanges = <(int, int, int, int, int, String)>[
    // Spring Festival (Eve through day 7)
    (2025, 1, 28, 2, 4, '春节'),
    (2026, 2, 16, 2, 23, '春节'),
    (2027, 2, 5, 2, 12, '春节'),
    // Dragon Boat Festival
    (2025, 5, 31, 6, 2, '端午节'),
    (2026, 6, 19, 6, 21, '端午节'),
    (2027, 6, 9, 6, 11, '端午节'),
    // Mid-Autumn Festival
    (2025, 10, 6, 10, 6, '中秋节'),
    (2026, 9, 25, 9, 27, '中秋节'),
    (2027, 9, 15, 9, 17, '中秋节'),
  ];
  for (final range in lunarRanges) {
    if (range.$1 != y) continue;
    final start = DateTime(y, range.$2, range.$3);
    final end = DateTime(y, range.$4, range.$5);
    if (!day.isBefore(start) && !day.isAfter(end)) {
      return range.$6;
    }
  }
  return null;
}

/// Formats the concise Today header line using date, weekday, and teaching week
/// (e.g. `12月20日 周日  第16周`). Never uses middle-dot separators.
String formatTodayDateHeader(DateTime now, {AcademicSchedule? schedule}) {
  final local = now.toLocal();
  final datePart =
      '${local.month}月${local.day}日 ${_weekdays[local.weekday - 1]}';
  final week = resolveCurrentTeachingWeek(local, schedule: schedule);
  if (week != null) return '$datePart  第$week周';
  final vacation = resolveVacationLabel(local);
  if (vacation != null) return '$datePart  $vacation';
  return datePart;
}

bool _isPastScheduleCourses(DateTime now, AcademicSchedule schedule) {
  if (schedule.rows.isEmpty) return false;
  final day = _dateOnly(now);
  final start = _dateOnly(schedule.monday);
  if (day.isBefore(start)) return false;
  final currentWeek = (day.difference(start).inDays ~/ 7) + 1;
  var maxRowWeek = 0;
  for (final row in schedule.rows) {
    for (final w in row.weeks) {
      if (w > maxRowWeek) maxRowWeek = w;
    }
  }
  return maxRowWeek > 0 && currentWeek > maxRowWeek;
}

/// Resolves deterministic situational copy when the Today hero card has no
/// active or upcoming class.
TodayCalmCopy resolveTodayCalmCopy({
  required DateTime now,
  required AcademicSchedule? schedule,
  required CampusCourseSummary summary,
  bool scheduleSyncing = false,
}) {
  if (schedule == null) {
    if (scheduleSyncing) {
      return const TodayCalmCopy(
        scenario: TodayCalmScenario.scheduleSyncing,
        badgeLabel: '同步中',
        title: '正在更新课表…',
        subtitle: '同步完成后会自动显示今天的课程与教室',
      );
    }
    return const TodayCalmCopy(
      scenario: TodayCalmScenario.scheduleMissing,
      title: '尚未同步教务课表',
      subtitle: '打开课表同步后，这里会直接提示当前与下一节课程',
    );
  }

  if (summary.hasCoursesToday) {
    const pool = <(String, String)>[
      ('今天的课都上完啦', '晚间时间属于你自己，可以收个尾或好好放松'),
      ('今日课程已全部结束', '合上笔记歇一会儿，去操场散步或早点休息吧'),
      ('今天的教学安排完成啦', '剩下的时间自由支配，吃顿好的犒劳自己'),
      ('今天的课已经告一段落', '适合整理一下待办，或者安安静静放空一会儿'),
    ];
    final pick = pool[_dayRotationIndex(now, pool.length)];
    return TodayCalmCopy(
      scenario: TodayCalmScenario.coursesFinishedToday,
      badgeLabel: '已结课',
      title: pick.$1,
      subtitle: pick.$2,
    );
  }

  final holiday = resolveStatutoryHolidayName(now);
  if (holiday != null) {
    const subtitles = <String>[
      '难得的假期，去逛逛校园或见见想见的人吧',
      '放慢脚步享受节日，把琐事先放到一边',
      '趁着假期充个电，愿今天轻松又愉快',
    ];
    return TodayCalmCopy(
      scenario: TodayCalmScenario.holiday,
      badgeLabel: holiday,
      title: '$holiday快乐',
      subtitle: subtitles[_dayRotationIndex(now, subtitles.length)],
    );
  }

  final vacation = resolveVacationLabel(now);
  if (vacation != null) {
    const pool = <(String, String)>[
      ('假期模式已开启', '享受悠长时光，读书、旅行或陪陪家人都很好'),
      ('正值校园假期', '远离早八的日子里，按自己的节奏生活吧'),
      ('惬意的假期时光', '睡到自然醒，把一直想做的事慢慢安排上'),
    ];
    final pick = pool[_dayRotationIndex(now, pool.length)];
    return TodayCalmCopy(
      scenario: TodayCalmScenario.vacation,
      badgeLabel: vacation,
      title: pick.$1,
      subtitle: pick.$2,
    );
  }

  if (_isPastScheduleCourses(now, schedule)) {
    const pool = <(String, String)>[
      ('本学期课程已收官', '专心备考或准备迎接假期吧，一切都会顺利'),
      ('这学期的课都上完啦', '稳住节奏复盘重点，祝接下来的考试都顺心'),
      ('本学期教学周已近尾声', '整理好手头收尾事项，静待假期到来'),
    ];
    final pick = pool[_dayRotationIndex(now, pool.length)];
    return TodayCalmCopy(
      scenario: TodayCalmScenario.semesterEnded,
      badgeLabel: '已收官',
      title: pick.$1,
      subtitle: pick.$2,
    );
  }

  final weekday = now.toLocal().weekday;
  if (weekday == DateTime.saturday || weekday == DateTime.sunday) {
    const pool = <(String, String)>[
      ('周末愉快，今天没课', '放慢节奏，去白城吹吹风或好好补个觉'),
      ('自在的周末时光', '泡杯热茶读点闲书，或者约上朋友去逛逛'),
      ('今天是无课周末', '不必赶早八，按喜欢的步调安排这一天吧'),
      ('周末好，今日无排课', '去演武场走走，或者安心窝在宿舍充个电'),
    ];
    final pick = pool[_dayRotationIndex(now, pool.length)];
    return TodayCalmCopy(
      scenario: TodayCalmScenario.weekendNoClass,
      badgeLabel: '周末',
      title: pick.$1,
      subtitle: pick.$2,
    );
  }

  const pool = <(String, String)>[
    ('今天是难得的无课日', '适合去图书馆推进度，或者安心睡个懒觉'),
    ('今日全天无排课', '整块自由时间很难得，拿来攻坚或放空都挺好'),
    ('今天没有安排课程', '错峰去自习室效率很高，也别忘了好好休息'),
    ('偷得浮生半日闲', '按自己的节奏推进计划，轻松度过这一天'),
  ];
  final pick = pool[_dayRotationIndex(now, pool.length)];
  return TodayCalmCopy(
    scenario: TodayCalmScenario.weekdayNoClass,
    badgeLabel: '无课日',
    title: pick.$1,
    subtitle: pick.$2,
  );
}
