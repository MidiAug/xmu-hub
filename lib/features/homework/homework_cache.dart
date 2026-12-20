import 'package:xmu_hub/core/cache/course_catalog_store.dart';
import 'package:xmu_hub/core/storage/json_disk_cache.dart';
import 'homework_models.dart';
import 'homework_submission.dart';

enum HomeworkCacheCoverage { unknown, partial, complete }

typedef CachedHomeworkSnapshot = ({
  List<HomeworkItem> items,
  bool hasCache,
  HomeworkCacheCoverage coverage,
  int cachedCourses,
  int totalCourses,
  DateTime? lastUpdatedAt,
});

String homeworkTodoIdentityKey(HomeworkItem item) =>
    '${item.courseId}/${item.id}';

bool isOpenHomeworkCandidate(HomeworkItem item) =>
    item.isHomework && item.closed != true && !item.isSubmitted;

int compareHomeworkTodos(HomeworkItem a, HomeworkItem b) {
  final aDue = a.dueAt;
  final bDue = b.dueAt;
  if (aDue == null) return bDue == null ? a.id.compareTo(b.id) : 1;
  if (bDue == null) return -1;
  final cmp = aDue.compareTo(bDue);
  return cmp != 0 ? cmp : a.id.compareTo(b.id);
}

List<HomeworkItem> mergeHomeworkItems(
  Iterable<HomeworkItem> sources,
  CourseCatalogSnapshot? catalog,
) {
  final courses = {
    for (final c in catalog?.courses ?? <CatalogCourse>[]) c.id: c,
  };
  final items = <String, HomeworkItem>{};
  for (var item in sources) {
    final course = courses['${item.courseId}'];
    if (catalog != null &&
        item.courseId != null &&
        (course == null || course.isTeaching)) {
      continue;
    }
    if (item.courseName.isEmpty && course != null) {
      item = item.copyWith(courseName: course.title);
    }
    items[homeworkTodoIdentityKey(item)] = item;
  }
  return items.values.toList();
}

/// Same sources as the overview, without mounting any network providers.
Future<CachedHomeworkSnapshot> readCachedHomework(
  int uid,
  CourseCatalogSnapshot? catalog,
) async {
  final todos = await JsonDiskCache.readList('homework_todos_$uid');
  var cachedCourses = 0;
  var totalCourses = 0;
  DateTime? lastUpdatedAt = todos?.fetchedAt;
  final items = [
    for (final row in todos?.items ?? <Map<String, dynamic>>[])
      HomeworkItem.fromJson(row),
  ];
  final studentCourses = [
    for (final course
        in catalog?.courses.where((c) => !c.isTeaching) ?? <CatalogCourse>[])
      if (int.tryParse(course.id) != null) (course: course, cid: int.parse(course.id)),
  ];
  totalCourses = studentCourses.length;
  final disks = await Future.wait([
    for (final entry in studentCourses)
      JsonDiskCache.readList('course_homework_${uid}_${entry.cid}'),
  ]);
  for (var i = 0; i < studentCourses.length; i++) {
    final entry = studentCourses[i];
    final disk = disks[i];
    if (disk != null) {
      cachedCourses++;
      if (lastUpdatedAt == null || disk.fetchedAt.isAfter(lastUpdatedAt)) {
        lastUpdatedAt = disk.fetchedAt;
      }
    }
    for (final row in disk?.items ?? <Map<String, dynamic>>[]) {
      items.add(
        HomeworkItem.fromJson(
          row,
        ).copyWith(courseId: entry.cid, courseName: entry.course.title),
      );
    }
  }
  final coverage = catalog == null
      ? (todos != null
            ? HomeworkCacheCoverage.partial
            : HomeworkCacheCoverage.unknown)
      : totalCourses == 0
      ? (todos != null
            ? HomeworkCacheCoverage.complete
            : HomeworkCacheCoverage.unknown)
      : cachedCourses >= totalCourses
      ? HomeworkCacheCoverage.complete
      : cachedCourses > 0 || todos != null
      ? HomeworkCacheCoverage.partial
      : HomeworkCacheCoverage.unknown;
  return (
    items: mergeHomeworkItems(items, catalog),
    hasCache: coverage != HomeworkCacheCoverage.unknown,
    coverage: coverage,
    cachedCourses: cachedCourses,
    totalCourses: totalCourses,
    lastUpdatedAt: lastUpdatedAt,
  );
}

/// Disk-only pending homework projection with local submission state applied.
Future<CachedHomeworkSnapshot> readPendingCachedHomework(
  int uid,
  CourseCatalogSnapshot? catalog,
) async {
  final homework = await readCachedHomework(uid, catalog);
  final candidates = [
    for (final item in homework.items)
      if (isOpenHomeworkCandidate(item)) item,
  ];
  final submissions = await Future.wait([
    for (final item in candidates)
      JsonDiskCache.readList('homework_submission_${uid}_${item.id}'),
  ]);
  final pending = <HomeworkItem>[];
  for (var i = 0; i < candidates.length; i++) {
    final submission = submissions[i];
    if (submission != null &&
        submission.items.isNotEmpty &&
        HomeworkSubmissionState.fromJson(submission.items.first).submission ==
            HomeworkSubmission.submitted) {
      continue;
    }
    pending.add(candidates[i]);
  }
  return (
    items: pending,
    hasCache: homework.hasCache,
    coverage: homework.coverage,
    cachedCourses: homework.cachedCourses,
    totalCourses: homework.totalCourses,
    lastUpdatedAt: homework.lastUpdatedAt,
  );
}
