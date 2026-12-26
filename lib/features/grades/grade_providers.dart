import 'package:xmu_hub/features/academic/academic_access.dart';
import 'package:xmu_hub/core/academic/grade_release_policy.dart';
import 'package:xmu_hub/features/exams/exam_cache.dart';
import 'dart:convert';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:xmu_hub/core/cache/cache_registry.dart';
import 'package:xmu_hub/core/cache/scoped_swr_notifier.dart';
import 'package:xmu_hub/features/browser/browser_session.dart';
import 'package:xmu_hub/features/academic/academic_progress_provider.dart';
import 'academic_grade_reader.dart';
import 'package:xmu_hub/features/schedule/semester_preferences.dart';
import 'grade_models.dart';

export 'package:xmu_hub/core/academic/grade_release_policy.dart'
    show gradeReleaseWindow;

String gradeCacheKey(int owner, int uid) => 'grades_v1_${owner}_$uid';
final gradeClockProvider = Provider<DateTime Function()>(
  (ref) => ref.watch(cacheClockProvider),
);
final gradeReaderProvider = Provider<AcademicGradeReader Function()>((ref) {
  final createSession = ref.watch(academicSessionFactoryProvider);
  return () => AcademicGradeReader(createSession(), queryExams: true);
});
final gradeSnapshotProvider =
    AsyncNotifierProvider.autoDispose<GradeNotifier, GradeSnapshot>(
      GradeNotifier.new,
    );

final _gradeCacheProvider =
    AsyncNotifierProvider.autoDispose<_GradeCacheNotifier, GradeSnapshot>(
      _GradeCacheNotifier.new,
    );

// Keep the public zero-argument refresh contract used by pages and overrides.
class GradeNotifier extends AutoDisposeAsyncNotifier<GradeSnapshot> {
  String? warning;

  @override
  Future<GradeSnapshot> build() {
    final cache = ref.read(_gradeCacheProvider.notifier);
    ref.listen(_gradeCacheProvider, (_, next) {
      warning = cache.warning;
      if (next.hasValue) {
        state = next;
      } else {
        ref.invalidateSelf();
      }
    });
    return ref.watch(_gradeCacheProvider.future);
  }

  Future<void> refresh() async {
    final cache = ref.read(_gradeCacheProvider.notifier);
    try {
      await cache.refresh();
    } finally {
      warning = cache.warning;
    }
  }
}

class _GradeCacheNotifier extends AcademicCacheNotifier<GradeSnapshot> {
  GradeSnapshot? _cache;
  AcademicExamDates? _examDates;
  @override
  CacheDomain get domain => CacheDomain.grades;
  @override
  DateTime now() => ref.read(gradeClockProvider)();
  @override
  String get throttleWarning => '请稍后再更新成绩';
  @override
  String formatError(Object error) {
    final msg = super.formatError(error);
    return error is FormatException ? msg : '成绩更新失败，已保留本地缓存';
  }
  @override
  void onIdentityReset(BrowserIdentity next) {
    _cache = null;
    _examDates = null;
  }

  @override
  Future<ScopedCacheHit<GradeSnapshot>?> readAcademicCache(
    BrowserIdentity scope,
  ) async {
    final prefs = await SharedPreferences.getInstance();
    final revision = currentRevision;
    if (!isCurrent(revision)) throw StateError('账号已切换');
    try {
      final raw = prefs.getString(gradeCacheKey(scope.ownerId!, scope.userId!));
      if (raw == null) return null;
      final cache = _cache = GradeSnapshot.fromJson(
        jsonDecode(raw) as Map<String, dynamic>,
      );
      final stamp = now();
      final exams = cache.education == 'graduate'
          ? null
          : readExamCache(
              prefs,
              scope.ownerId!,
              scope.userId!,
              currentSemester(stamp),
            );
      _examDates = cache.education == 'graduate'
          ? null
          : exams != null &&
                (cache.exams == null || exams.at.isAfter(cache.exams!.at))
          ? AcademicExamDates(
              term: exams.term,
              at: exams.at,
              dates: exams.exams
                  .map((e) => e.date)
                  .whereType<DateTime>()
                  .toSet()
                  .toList(),
            )
          : cache.exams;
      final due =
          gradeReleaseWindow(stamp, exams: _examDates) &&
          (cache.version < 2 || stamp.isBefore(cache.at));
      return ScopedCacheHit(
        value: cache,
        fetchedAt: cache.at,
        forceRevalidate: due,
      );
    } catch (_) {
      return null;
    }
  }

  @override
  Duration freshFor(GradeSnapshot value, DateTime now) =>
      gradeReleaseWindow(now, exams: _examDates)
      ? const Duration(hours: 24)
      : now.difference(value.at).abs() + const Duration(days: 1);

  @override
  Future<GradeSnapshot> fetchRemote(int revision, BrowserIdentity scope) async {
    final cache = _cache;
    final access = await resolveAccess(revision, scope);
    final stamp = now();
    final recent =
        cache != null && cache.version >= 2 && useRecentGrades(cache, stamp);
    final reader = ref.read(gradeReaderProvider)();
    reader.session.identityGuard = () async =>
        isCurrent(revision) && await access.isCurrent();
    final result = await reader.fetch(
      scope.userId!,
      username: access.username,
      password: access.password,
      sso: access.sso,
      recent: recent,
    );
    if (!await access.isCurrent() || !isCurrent(revision)) {
      throw StateError('账号已切换');
    }
    final rows = result.rows.map(GradeRecord.new).toList();
    return GradeSnapshot(
      at: stamp,
      term: currentSemester(stamp),
      education: result.education,
      exams: result.exams ?? cache?.exams,
      records: recent && !result.complete
          ? mergeRecentGrades(cache.records, rows, result.replacedTerms)
          : rows,
    );
  }

  @override
  Future<void> writeCache(
    int revision,
    BrowserIdentity scope,
    GradeSnapshot value,
    DateTime fetchedAt,
  ) async {
    final prefs = await SharedPreferences.getInstance();
    if (!isCurrent(revision)) throw StateError('账号已切换');
    if (!await prefs.setString(
      gradeCacheKey(scope.ownerId!, scope.userId!),
      jsonEncode(value.toJson()),
    )) {
      throw StateError('成绩缓存未能保存');
    }
  }

  @override
  void onCacheWritten(
    BrowserIdentity identity,
    GradeSnapshot value,
    DateTime fetchedAt,
  ) {
    _cache = value;
    _examDates = value.education == 'graduate' ? null : value.exams;
  }
}
