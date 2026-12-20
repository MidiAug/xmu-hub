import 'package:xmu_hub/features/academic/academic_access.dart';
import 'package:xmu_hub/core/cache/cache_revisions.dart';
import 'dart:convert';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:xmu_hub/core/cache/cache_registry.dart';
import 'package:xmu_hub/core/cache/scoped_swr_notifier.dart';
import 'package:xmu_hub/features/browser/browser_session.dart';
import 'package:xmu_hub/features/academic/academic_progress_provider.dart';
import 'package:xmu_hub/features/schedule/semester_preferences.dart';
import 'academic_exam_reader.dart';
import 'exam_models.dart';
import 'exam_cache.dart';

final examClockProvider = Provider<DateTime Function()>(
  (ref) => ref.watch(cacheClockProvider),
);
final examReaderProvider = Provider<AcademicExamReader Function()>((ref) {
  final create = ref.watch(academicSessionFactoryProvider);
  return () => AcademicExamReader(create());
});
final examSnapshotProvider =
    AsyncNotifierProvider.autoDispose<ExamNotifier, ExamSnapshot>(
      ExamNotifier.new,
    );

class ExamNotifier extends AcademicCacheNotifier<ExamSnapshot> {
  @override
  CacheDomain get domain => CacheDomain.exams;
  @override
  DateTime now() => ref.read(examClockProvider)();
  @override
  String get throttleWarning => '请间隔15秒再更新考试安排';

  @override
  Future<ScopedCacheHit<ExamSnapshot>?> readAcademicCache(
    BrowserIdentity scope,
  ) async {
    final prefs = await SharedPreferences.getInstance();
    final cache = readExamCache(
      prefs,
      scope.ownerId!,
      scope.userId!,
      currentSemester(now()),
    );
    return cache == null
        ? null
        : ScopedCacheHit(
            value: cache,
            fetchedAt: cache.at,
            forceRevalidate: examRefreshDue(cache, now()),
          );
  }

  @override
  Duration freshFor(ExamSnapshot value, DateTime now) =>
      examRefreshInterval(value, now) ??
      now.difference(value.at).abs() + const Duration(days: 1);

  @override
  Future<ExamSnapshot> fetchRemote(int revision, BrowserIdentity scope) async {
    final access = await resolveAccess(revision, scope);
    final stamp = now(), term = currentSemester(now());
    final reader = ref.read(examReaderProvider)();
    reader.session.identityGuard = () async =>
        isCurrent(revision) && await access.isCurrent();
    final ExamSnapshot next;
    try {
      next = await reader.fetch(
        scope.userId!,
        term: term,
        at: stamp,
        username: access.username,
        password: access.password,
        sso: access.sso,
      );
    } finally {
      reader.session.close();
    }
    if (!await access.isCurrent() || !isCurrent(revision)) {
      throw StateError('账号已切换');
    }
    if (next.term != term) throw const FormatException('考试学期不一致');
    return next;
  }

  @override
  Future<void> writeCache(
    int revision,
    BrowserIdentity scope,
    ExamSnapshot value,
    DateTime fetchedAt,
  ) async {
    final prefs = await SharedPreferences.getInstance();
    if (!isCurrent(revision)) throw StateError('账号已切换');
    if (!await prefs.setString(
      examCacheKey(scope.ownerId!, scope.userId!, value.term),
      jsonEncode(value.toJson()),
    )) {
      throw StateError('考试缓存未能保存');
    }
  }

  @override
  void onCacheWritten(
    BrowserIdentity identity,
    ExamSnapshot value,
    DateTime fetchedAt,
  ) {
    ref.read(examCacheRevisionProvider.notifier).state++;
  }

  Future<void> checkForUpdates() => ensureFresh();
}
