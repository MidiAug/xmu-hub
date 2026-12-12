import 'dart:async';
import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:xmu_rollcall/app/session_lifecycle.dart';
import 'package:xmu_rollcall/core/cache/cache_invalidation.dart';
import 'package:xmu_rollcall/core/cache/cache_registry.dart';
import 'package:xmu_rollcall/core/cache/cache_revisions.dart';
import 'package:xmu_rollcall/core/storage/json_disk_cache.dart';
import 'package:xmu_rollcall/features/academic/academic_progress_provider.dart';
import 'package:xmu_rollcall/features/auth/auth_controller.dart';
import 'package:xmu_rollcall/features/auth/auth_models.dart';
import 'package:xmu_rollcall/features/auth/auth_repository.dart';
import 'package:xmu_rollcall/features/campus/campus_summary_providers.dart';
import 'package:xmu_rollcall/features/exams/exam_models.dart';
import 'package:xmu_rollcall/features/exams/exam_providers.dart';
import 'package:xmu_rollcall/features/grades/grade_models.dart';
import 'package:xmu_rollcall/features/grades/grade_providers.dart';
import 'package:xmu_rollcall/features/homework/homework_overview.dart';
import 'package:xmu_rollcall/features/homework/homework_submission.dart';
import 'package:xmu_rollcall/features/schedule/academic_providers.dart';
import 'package:xmu_rollcall/features/study_resources/study_resource_catalog.dart';
import 'package:xmu_rollcall/features/study_resources/study_resource_github_client.dart';
import 'package:xmu_rollcall/features/study_resources/study_resource_models.dart';
import 'package:xmu_rollcall/features/study_resources/study_resource_providers.dart';
import 'package:xmu_rollcall/features/ta_grading/ta_providers.dart';
import 'package:xmu_rollcall/features/ta_grading/ta_repository.dart';

class _Repository extends Fake implements AuthRepository {}

class _Auth extends AuthController {
  _Auth() : super(_Repository()) {
    transition(1);
  }

  void transition(int? id) => state = AuthState(
    status: id == null ? AuthStatus.signedOut : AuthStatus.signedIn,
    profile: id == null ? null : UserProfile(id: id, name: 'Account $id'),
  );
}

// These overrides deliberately do not watch auth or revisions: disposal proves
// the lifecycle entry point invalidates each provider, independently of its own
// dependency tracking. Real request fencing is exercised below via study metadata.
class _TrackedMemory {
  final disposed = <String>[];
  void track(Ref ref, String name) => ref.onDispose(() => disposed.add(name));
}

class _Homework extends HomeworkOverviewNotifier {
  _Homework(this.memory);
  final _TrackedMemory memory;
  @override
  Future<HomeworkOverview> build() async {
    memory.track(ref, 'homework');
    return const HomeworkOverview([]);
  }
}

class _Grades extends GradeNotifier {
  _Grades(this.memory);
  final _TrackedMemory memory;
  @override
  Future<GradeSnapshot> build() async {
    memory.track(ref, 'grades');
    return GradeSnapshot(at: DateTime(2026), term: '20261', records: []);
  }
}

class _Exams extends ExamNotifier {
  _Exams(this.memory);
  final _TrackedMemory memory;
  @override
  Future<ExamSnapshot> build() async {
    memory.track(ref, 'exams');
    return ExamSnapshot(at: DateTime(2026), term: '20261', exams: []);
  }
}

class _Progress extends AcademicProgressNotifier {
  _Progress(this.memory);
  final _TrackedMemory memory;
  @override
  Future<AcademicProgressSnapshot> build() async {
    memory.track(ref, 'progress');
    return AcademicProgressSnapshot(
      graduate: false,
      fetchedAt: DateTime(2026),
      credits: [],
    );
  }
}

class _TaRepository extends Fake implements TaGradingRepository {}

class _Github extends Fake implements StudyResourceGithubClient {
  final pending = Completer<StudyRepoMeta?>();
  final started = Completer<void>();
  @override
  Future<StudyRepoMeta?> fetchRepoMeta(
    String owner,
    String repo, {
    String? etag,
  }) {
    started.complete();
    return pending.future;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  for (final nextId in <int?>[null, 2]) {
    test(
      'auth transition 1 -> $nextId clears memory, fences requests, retains disk',
      () async {
        final item = studyResourceCatalog.first;
        final metaKey = studyRepoMetaCacheKey(item.id);
        final mirrors = <String, Object>{
          for (final prefix in CacheRegistry.allRemoteDiskPrefixes)
            for (final id in [1, 2]) '$prefix${id}_snapshot': 'snapshot-$id',
          metaKey: jsonEncode(
            StudyRepoMeta(stars: 12, fetchedAt: DateTime.now()).toJson(),
          ),
        };
        SharedPreferences.setMockInitialValues(mirrors);
        await JsonDiskCache.writeList('owner_1', [
          {'id': 1},
        ]);
        await JsonDiskCache.writeList('imported_2', [
          {'id': 2},
        ]);
        final prefs = await SharedPreferences.getInstance();
        final diskBefore = {
          for (final key in prefs.getKeys()) key: prefs.get(key),
        };
        final auth = _Auth();
        final memory = _TrackedMemory();
        final github = _Github();
        final c = ProviderContainer(
          overrides: [
            authControllerProvider.overrideWith((ref) => auth),
            studyResourceGithubClientProvider.overrideWithValue(github),
            campusCachedDataProvider.overrideWith((ref) async {
              memory.track(ref, 'campus');
              return const CampusCachedData();
            }),
            homeworkOverviewProvider.overrideWith(() => _Homework(memory)),
            gradeSnapshotProvider.overrideWith(() => _Grades(memory)),
            examSnapshotProvider.overrideWith(() => _Exams(memory)),
            academicProgressProvider.overrideWith(() => _Progress(memory)),
            homeworkSubmissionProvider.overrideWith((ref, key) async {
              memory.track(ref, 'submission');
              return const HomeworkSubmissionState(
                submission: HomeworkSubmission.submitted,
              );
            }),
            taRepositoryProvider.overrideWith((ref) async {
              memory.track(ref, 'ta');
              return _TaRepository();
            }),
          ],
        );
        addTearDown(c.dispose);
        c.listen(sessionLifecycleProvider, (_, _) {});
        final revisions = [
          examCacheRevisionProvider,
          academicRevisionProvider,
          homeworkCacheRevisionProvider,
          lectureCacheRevisionProvider,
          academicProgressCacheRevisionProvider,
        ];
        for (final revision in revisions) {
          c.read(revision.notifier).state = 7;
        }
        final bus = c.read(cacheInvalidationBusProvider);
        final events = <CacheInvalidationEvent>[];
        final sub = bus.streamFor(CacheDomain.courses).listen(events.add);
        addTearDown(sub.cancel);
        const task = HomeworkStatusKey(1, 42);
        c.listen(campusCachedDataProvider, (_, _) {});
        c.listen(homeworkOverviewProvider, (_, _) {});
        c.listen(gradeSnapshotProvider, (_, _) {});
        c.listen(examSnapshotProvider, (_, _) {});
        c.listen(academicProgressProvider, (_, _) {});
        c.listen(homeworkSubmissionProvider(task), (_, _) {});
        c.listen(taRepositoryProvider, (_, _) {});
        await Future.wait([
          c.read(campusCachedDataProvider.future),
          c.read(homeworkOverviewProvider.future),
          c.read(gradeSnapshotProvider.future),
          c.read(examSnapshotProvider.future),
          c.read(academicProgressProvider.future),
          c.read(homeworkSubmissionProvider(task).future),
          c.read(taRepositoryProvider.future),
        ]);
        final study = c.read(studyRepoMetaProvider.notifier);
        final request = study.ensureRepoMeta(item, force: true);
        await github.started.future;
        expect(c.read(studyRepoMetaProvider).items[item.id]?.stars, 12);

        auth.transition(nextId);
        // The bus revision and loaded-memory clear must happen synchronously,
        // before the asynchronous broadcast stream delivers the event.
        for (final domain in CacheDomain.values) {
          expect(bus.revisionFor(domain), 1, reason: domain.name);
        }
        for (final revision in revisions) {
          expect(c.read(revision), 8);
        }
        expect(c.read(studyRepoMetaProvider).items, isEmpty);
        expect(
          memory.disposed,
          unorderedEquals([
            'campus',
            'homework',
            'submission',
            'grades',
            'exams',
            'progress',
            'ta',
          ]),
        );
        await Future<void>.delayed(Duration.zero);
        expect(events, hasLength(1));
        expect(events.single.domains, unorderedEquals(CacheDomain.values));
        expect(events.single.refreshActive, isFalse);
        expect(events.single.reason, 'auth_transition');

        github.pending.complete(
          StudyRepoMeta(stars: 99, fetchedAt: DateTime.now()),
        );
        expect(await request, isNull);
        expect(c.read(studyRepoMetaProvider).items, isEmpty);
        await prefs.reload();
        for (final entry in diskBefore.entries) {
          expect(prefs.get(entry.key), entry.value, reason: entry.key);
        }
        expect(
          prefs.getKeys().where(
            (key) =>
                key.startsWith(JsonDiskCache.keyPrefix) ||
                CacheRegistry.allRemoteDiskPrefixes.any(key.startsWith),
          ),
          unorderedEquals(diskBefore.keys),
        );
        expect((await JsonDiskCache.readList('owner_1'))?.items, [
          {'id': 1},
        ]);
        expect((await JsonDiskCache.readList('imported_2'))?.items, [
          {'id': 2},
        ]);
      },
    );
  }

  test('same-account auth updates do not clear remote memory', () async {
    SharedPreferences.setMockInitialValues({});
    final auth = _Auth();
    final c = ProviderContainer(
      overrides: [authControllerProvider.overrideWith((ref) => auth)],
    );
    addTearDown(c.dispose);
    c.listen(sessionLifecycleProvider, (_, _) {});
    auth.transition(1);
    expect(c.read(academicRevisionProvider), 0);
    for (final domain in CacheDomain.values) {
      expect(c.read(cacheInvalidationBusProvider).revisionFor(domain), 0);
    }
  });
}
