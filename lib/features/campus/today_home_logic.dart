import 'package:xmu_hub/features/agenda/agenda_models.dart';
import 'package:xmu_hub/features/campus/campus_summary.dart';
import 'package:xmu_hub/features/campus/today_copywriting.dart';
import 'package:xmu_hub/features/homework/homework_cache.dart';
import 'package:xmu_hub/features/homework/homework_models.dart';
import 'package:xmu_hub/features/rollcall/rollcall_models.dart';
import 'package:xmu_hub/features/schedule/academic_schedule.dart';

enum TodayRollcallFeedbackTone { info, success, warning, error }

class TodayRollcallFeedback {
  const TodayRollcallFeedback({
    required this.message,
    this.tone = TodayRollcallFeedbackTone.info,
  });

  static const throttled = TodayRollcallFeedback(
    message: '刷新过快，请稍后再试',
    tone: TodayRollcallFeedbackTone.warning,
  );
  static const failed = TodayRollcallFeedback(
    message: '刷新失败，请重试',
    tone: TodayRollcallFeedbackTone.error,
  );

  final String message;
  final TodayRollcallFeedbackTone tone;
}

const Duration _todayClassPreWindow = Duration(minutes: 15);

String _normalizeCourseKey(String value) =>
    value.trim().toLowerCase().replaceAll(RegExp(r'\s+'), '');

String rollcallTypeLabel(RollcallType type) => switch (type) {
  RollcallType.number => '数字签到',
  RollcallType.radar => '雷达签到',
  RollcallType.qrcode => '二维码签到',
  RollcallType.unknown => '课堂签到',
};

CampusMeeting? resolveHeroRollcallTarget(
  CampusCourseSummary summary,
  DateTime now,
) {
  if (summary.current != null) return summary.current;
  final next = summary.next;
  if (next != null) {
    final untilStart = next.start.difference(now);
    if (!untilStart.isNegative && untilStart <= _todayClassPreWindow) {
      return next;
    }
  }
  return null;
}

bool isWithinTodayClassWindow(AcademicSchedule schedule, DateTime now) {
  final summary = selectCampusCourses(schedule, now);
  return resolveHeroRollcallTarget(summary, now) != null;
}

bool rollcallMatchesMeeting(RollcallItem item, CampusMeeting meeting) {
  final itemCourseId = item.courseId?.trim();
  if (itemCourseId != null && itemCourseId.isNotEmpty) {
    final slash = meeting.id.indexOf('/');
    final meetingCourseId = slash > 0 ? meeting.id.substring(0, slash) : '';
    if (meetingCourseId == itemCourseId) return true;
  }
  final itemTitle = _normalizeCourseKey(item.courseTitle);
  final meetingTitle = _normalizeCourseKey(meeting.title);
  return itemTitle.isNotEmpty && itemTitle == meetingTitle;
}

TodayRollcallFeedback summarizeRollcallRefresh(Iterable<RollcallItem> items) {
  final live = items.where((item) => !item.isExpired);
  final pending = live.where((item) => !item.isAnswered).length;
  if (pending > 0) return TodayRollcallFeedback(message: '已刷新，有 $pending 项待签到');
  if (live.isNotEmpty) {
    return const TodayRollcallFeedback(
      message: '已刷新，当前签到已完成',
      tone: TodayRollcallFeedbackTone.success,
    );
  }
  return const TodayRollcallFeedback(message: '已刷新，暂无进行中的签到');
}

RollcallItem? firstPendingQr(Iterable<RollcallItem> items) => items
    .where((item) => !item.isExpired && !item.isAnswered && item.isQrcode)
    .firstOrNull;

List<AgendaItem> selectTodayExams(Iterable<AgendaItem> items, DateTime now) =>
    List.unmodifiable(
      items.where(
        (item) =>
            item.kind == AgendaItemKind.exam &&
            !item.effectiveEndAt.isBefore(now),
      ),
    );

/// One snapshot drives both the class card and the separate pending list.
final class TodayHeroSummary {
  const TodayHeroSummary._({
    required this.courses,
    required this.loading,
    required this.inRollcallWindow,
    required this.pending,
    required this.answered,
    required this.otherPending,
    required this.calmCopy,
    required this.ongoingProgress,
    required this.remainingLabel,
    required this.untilNext,
  });
  final CampusCourseSummary courses;
  final bool loading;
  final bool inRollcallWindow;
  final RollcallItem? pending;
  final bool answered;
  final List<RollcallItem> otherPending;
  final TodayCalmCopy? calmCopy;
  final double? ongoingProgress;
  final String? remainingLabel;
  final Duration? untilNext;
  CampusMeeting? get primary => courses.current ?? courses.next;
  CampusMeeting? get secondary =>
      courses.current != null ? courses.next : courses.afterNext;

  factory TodayHeroSummary({
    required AcademicSchedule? schedule,
    required DateTime now,
    bool loading = false,
    bool scheduleSyncing = false,
    List<RollcallItem> activeRollcalls = const [],
  }) {
    final courseSummary = schedule == null
        ? const CampusCourseSummary()
        : selectCampusCourses(schedule, now);
    final heroTarget = loading
        ? null
        : resolveHeroRollcallTarget(courseSummary, now);
    RollcallItem? pending;
    var hasAnsweredMatch = false;
    for (final item in activeRollcalls) {
      if (heroTarget == null) break;
      if (item.isExpired || !rollcallMatchesMeeting(item, heroTarget)) continue;
      if (!item.isAnswered) {
        pending = item;
        break;
      }
      hasAnsweredMatch = true;
    }
    // Exclude by ID, including duplicates that appeared before the match.
    final otherPending = activeRollcalls.where(
      (item) =>
          !item.isExpired &&
          !item.isAnswered &&
          item.rollcallId != pending?.rollcallId,
    );

    final current = courseSummary.current;
    final primary = current ?? courseSummary.next;
    final calmCopy = !loading && primary == null
        ? resolveTodayCalmCopy(
            now: now,
            schedule: schedule,
            summary: courseSummary,
            scheduleSyncing: scheduleSyncing,
          )
        : null;

    double? ongoingProgress;
    if (current != null) {
      final totalSeconds = current.end.difference(current.start).inSeconds;
      if (totalSeconds > 0) {
        final elapsed = now.difference(current.start).inSeconds;
        ongoingProgress = (elapsed / totalSeconds).clamp(0.04, 1.0);
      }
    }

    return TodayHeroSummary._(
      courses: courseSummary,
      loading: loading,
      inRollcallWindow: heroTarget != null,
      pending: pending,
      answered: pending == null && hasAnsweredMatch,
      otherPending: List.unmodifiable(otherPending),
      calmCopy: calmCopy,
      ongoingProgress: ongoingProgress,
      remainingLabel: current == null
          ? null
          : _formatOngoingRemaining(current.end.difference(now)),
      untilNext: courseSummary.next?.start.difference(now),
    );
  }
}

String? partialHomeworkNotice({
  required HomeworkCacheCoverage coverage,
  required int cachedCourses,
  required int totalCourses,
}) {
  if (coverage != HomeworkCacheCoverage.partial) return null;
  return totalCourses > 0
      ? '部分课程尚未同步（已同步 $cachedCourses/$totalCourses 门）'
      : '部分课程尚未同步';
}

String allClearMessage(HomeworkCacheCoverage coverage) => switch (coverage) {
  HomeworkCacheCoverage.complete => '近期无未交作业与考试',
  HomeworkCacheCoverage.partial => '部分课程尚未同步，近期暂无已知考试',
  HomeworkCacheCoverage.unknown => '前往同步作业，近期暂无考试',
};

String homeworkEmptyMessage(HomeworkCacheCoverage coverage) =>
    switch (coverage) {
      HomeworkCacheCoverage.complete => '暂无未交作业',
      HomeworkCacheCoverage.partial => '部分课程尚未同步',
      HomeworkCacheCoverage.unknown => '前往查看作业',
    };

enum TodayDeadline { overdue, urgent, soon, normal }

TodayDeadline homeworkDeadline(HomeworkItem item, DateTime now) {
  final due = item.dueAt?.toLocal();
  if (due == null) return TodayDeadline.normal;
  final remaining = due.difference(now);
  if (remaining.isNegative) return TodayDeadline.overdue;
  if (remaining <= const Duration(hours: 24)) return TodayDeadline.urgent;
  if (remaining <= const Duration(hours: 72)) return TodayDeadline.soon;
  return TodayDeadline.normal;
}

bool emphasizeExam(AgendaItem item, DateTime now) =>
    item.urgent || item.startAt.difference(now) <= const Duration(days: 3);

String formatHm(DateTime t) {
  final local = t.toLocal();
  return '${local.hour.toString().padLeft(2, '0')}:${local.minute.toString().padLeft(2, '0')}';
}

String _formatOngoingRemaining(Duration remaining) {
  if (remaining.inMinutes <= 1) return '即将下课';
  if (remaining.inHours >= 1) {
    final h = remaining.inHours;
    final m = remaining.inMinutes % 60;
    return m > 0 ? '还剩 $h 小时 $m 分' : '还剩 $h 小时';
  }
  return '还剩 ${remaining.inMinutes} 分钟';
}

String formatHomeworkDue(HomeworkItem item, DateTime now) {
  final due = item.dueAt?.toLocal();
  if (due == null) return '无截止日期';
  if (due.isBefore(now)) return '已截止';
  final localNow = now.toLocal();
  final dayDiff = DateTime(
    due.year,
    due.month,
    due.day,
  ).difference(DateTime(localNow.year, localNow.month, localNow.day)).inDays;
  final hm = formatHm(due);
  if (dayDiff == 0) return '今天 $hm';
  if (dayDiff == 1) return '明天 $hm';
  return '${due.month}/${due.day} $hm';
}

String formatExamCountdown(DateTime start, DateTime now) {
  final localNow = now.toLocal();
  if (!start.isAfter(localNow)) return '进行中';
  final dayDiff = DateTime(
    start.year,
    start.month,
    start.day,
  ).difference(DateTime(localNow.year, localNow.month, localNow.day)).inDays;
  if (dayDiff <= 0) return '今天';
  if (dayDiff == 1) return '明天';
  return '$dayDiff天后';
}
