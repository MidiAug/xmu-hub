import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:xmu_rollcall/features/auth/auth_controller.dart';
import 'package:xmu_rollcall/features/campus/campus_summary_providers.dart';
import 'package:xmu_rollcall/features/homework/homework_models.dart';

export 'package:xmu_rollcall/core/cache/cache_revisions.dart'
    show homeworkSubmissionRevisionProvider;

enum HomeworkTodoKind { active, undated, recentlyOverdue, excluded }

HomeworkTodoKind classifyHomeworkTodo(
  HomeworkItem item,
  DateTime now, {
  Duration recentOverdueWindow = const Duration(hours: 6),
}) {
  if (!item.isHomework || item.closed == true || item.isSubmitted) {
    return HomeworkTodoKind.excluded;
  }
  final dueAt = item.dueAt;
  if (dueAt == null) return HomeworkTodoKind.undated;
  if (dueAt.isAfter(now)) return HomeworkTodoKind.active;
  if (dueAt.isAfter(now.subtract(recentOverdueWindow))) {
    return HomeworkTodoKind.recentlyOverdue;
  }
  return HomeworkTodoKind.excluded;
}

bool isUnfinishedActiveHomework(HomeworkItem item, DateTime now) {
  final kind = classifyHomeworkTodo(item, now);
  return kind == HomeworkTodoKind.active || kind == HomeworkTodoKind.undated;
}

/// Reads scoped disk mirrors only; a badge must not start course discovery.
final homeworkBadgeCountProvider = FutureProvider.autoDispose<int>((ref) async {
  final auth = ref.watch(authControllerProvider);
  if (!auth.isSignedIn || auth.profile == null) return 0;
  final now =
      ref.watch(campusClockProvider).valueOrNull ??
      ref.read(campusNowProvider)();
  final snapshot = await ref.watch(campusCachedDataProvider.future);
  final ids = <String>{};
  for (final item in snapshot.homework) {
    if (!isUnfinishedActiveHomework(item, now)) continue;
    ids.add('${item.courseId}/${item.id}');
  }
  return ids.length;
});
