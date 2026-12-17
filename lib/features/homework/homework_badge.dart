import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:xmu_hub/features/auth/auth_controller.dart';
import 'package:xmu_hub/features/campus/campus_summary_providers.dart';
import 'package:xmu_hub/features/homework/homework_cache.dart';
import 'package:xmu_hub/features/homework/homework_models.dart';

export 'package:xmu_hub/core/cache/cache_revisions.dart'
    show homeworkSubmissionRevisionProvider;
export 'package:xmu_hub/features/homework/homework_cache.dart'
    show compareHomeworkTodos, homeworkTodoIdentityKey, isOpenHomeworkCandidate;

enum HomeworkTodoKind { active, undated, recentlyOverdue, excluded }

HomeworkTodoKind classifyHomeworkTodo(
  HomeworkItem item,
  DateTime now, {
  Duration recentOverdueWindow = const Duration(hours: 6),
}) {
  if (!isOpenHomeworkCandidate(item)) {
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

/// Canonical pending homework projection shared by Today, Campus context, and badges.
List<HomeworkItem> selectPendingHomeworkTodos(
  Iterable<HomeworkItem> items,
  DateTime now, {
  bool includeRecentlyOverdue = true,
  Duration recentOverdueWindow = const Duration(hours: 6),
}) {
  final unique = <String, HomeworkItem>{};
  for (final item in items) {
    final kind = classifyHomeworkTodo(
      item,
      now,
      recentOverdueWindow: recentOverdueWindow,
    );
    if (kind == HomeworkTodoKind.excluded) continue;
    if (!includeRecentlyOverdue && kind == HomeworkTodoKind.recentlyOverdue) {
      continue;
    }
    unique[homeworkTodoIdentityKey(item)] = item;
  }
  return unique.values.toList()..sort(compareHomeworkTodos);
}

int countActiveHomeworkTodos(Iterable<HomeworkItem> items, DateTime now) =>
    selectPendingHomeworkTodos(
      items,
      now,
      includeRecentlyOverdue: false,
    ).length;

/// Reads scoped disk mirrors only; a badge must not start course discovery.
final homeworkBadgeCountProvider = FutureProvider.autoDispose<int>((ref) async {
  final auth = ref.watch(authControllerProvider);
  if (!auth.isSignedIn || auth.profile == null) return 0;
  final now = ref.watch(campusTimeProvider);
  final snapshot = await ref.watch(campusCachedDataProvider.future);
  return countActiveHomeworkTodos(snapshot.homework, now);
});
