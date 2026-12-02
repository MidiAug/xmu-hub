import 'dart:async';
import 'dart:convert';

import 'package:cookie_jar/cookie_jar.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:xmu_rollcall/app/providers.dart';
import 'package:xmu_rollcall/core/cache/cache_invalidation.dart';
import 'package:xmu_rollcall/core/cache/cache_policy.dart';
import 'package:xmu_rollcall/core/cache/cache_registry.dart';
import 'package:xmu_rollcall/core/cache/cache_revisions.dart';
import 'package:xmu_rollcall/core/cache/remote_course_cache.dart';
import 'package:xmu_rollcall/core/storage/secure_store.dart';
import 'package:xmu_rollcall/core/session/assist_identity.dart';
import 'package:xmu_rollcall/core/session/session_credential.dart';
import 'package:xmu_rollcall/features/assist/assist_controller.dart';
import 'package:xmu_rollcall/features/rollcall/rollcall_account.dart';
import 'package:xmu_rollcall/features/academic/academic_access.dart';
import 'package:xmu_rollcall/features/academic/academic_identity.dart';
import 'package:xmu_rollcall/features/academic/academic_progress_provider.dart';
import 'package:xmu_rollcall/features/academic/academic_session.dart';
import 'package:xmu_rollcall/features/auth/auth_controller.dart';
import 'package:xmu_rollcall/features/auth/auth_models.dart';
import 'package:xmu_rollcall/features/auth/auth_repository.dart';
import 'package:xmu_rollcall/features/exams/academic_exam_reader.dart';
import 'package:xmu_rollcall/features/exams/exam_cache.dart';
import 'package:xmu_rollcall/features/exams/exam_models.dart';
import 'package:xmu_rollcall/features/exams/exam_providers.dart';
import 'package:xmu_rollcall/features/grades/academic_grade_reader.dart';
import 'package:xmu_rollcall/features/grades/grade_models.dart';
import 'package:xmu_rollcall/features/grades/grade_providers.dart';
import 'package:xmu_rollcall/features/schedule/semester_preferences.dart';

class _Repo extends Fake implements AuthRepository {}

class _Auth extends AuthController {
  _Auth() : super(_Repo()) {
    switchTo(1);
  }
  void switchTo(int uid) => state = AuthState(
    status: AuthStatus.signedIn,
    profile: UserProfile(id: uid, name: 'fixture'),
  );
}

typedef _Fetch = Future<Object> Function(int uid);

class _Grades extends AcademicGradeReader {
  _Grades(this.read) : super(AcademicSession(store: SecureStore.memory()));
  final _Fetch read;
  @override
  Future<AcademicGradeResult> fetch(
    int uid, {
    CookieJar? sso,
    String? username,
    String? password,
    bool recent = false,
  }) async => await read(uid) as AcademicGradeResult;
}

class _Exams extends AcademicExamReader {
  _Exams(this.read) : super(AcademicSession(store: SecureStore.memory()));
  final _Fetch read;
  @override
  Future<ExamSnapshot> fetch(
    int uid, {
    required String term,
    required DateTime at,
    CookieJar? sso,
    String? username,
    String? password,
  }) async => await read(uid) as ExamSnapshot;
}

class _Progress extends AcademicProgressReader {
  _Progress(this.read) : super(AcademicSession(store: SecureStore.memory()));
  final _Fetch read;
  @override
  Future<AcademicProgressSnapshot> fetch(
    int uid,
    AcademicIdentity identity,
    DateTime at,
  ) async => await read(uid) as AcademicProgressSnapshot;
}

class _Harness {
  _Harness(this.domain) {
    c = ProviderContainer(
      overrides: [
        secureStoreProvider.overrideWithValue(SecureStore.memory()),
        authControllerProvider.overrideWith((ref) => auth),
        assistControllerProvider.overrideWith(
          (ref) => AssistController(
            ref,
            bootstrap: false,
            initial: const AssistUiState(
              ready: true,
              identities: [
                AssistIdentity(
                  userId: 9,
                  displayName: 'fixture-assist',
                  kind: AssistCredentialKind.account,
                ),
              ],
            ),
          ),
        ),
        cacheClockProvider.overrideWithValue(() => now),
        academicIdentityResolverProvider.overrideWithValue((uid) async {
          resolves++;
          return AcademicIdentity(
            username: 'fixture',
            isCurrent: () async => true,
          );
        }),
        gradeReaderProvider.overrideWithValue(() => _Grades(fetch)),
        examReaderProvider.overrideWithValue(() => _Exams(fetch)),
        academicProgressReaderProvider.overrideWithValue(
          () => _Progress(fetch),
        ),
      ],
    );
  }
  final CacheDomain domain;
  final auth = _Auth();
  late final ProviderContainer c;
  ProviderSubscription<AsyncValue<Object>>? sub;
  DateTime now = DateTime(2026, 12, 3, 10);
  int resolves = 0, requests = 0;
  late _Fetch respond;
  Future<Object> fetch(int uid) {
    requests++;
    return respond(uid);
  }

  ProviderListenable<AsyncValue<Object>> get provider => switch (domain) {
    CacheDomain.grades => gradeSnapshotProvider,
    CacheDomain.exams => examSnapshotProvider,
    _ => academicProgressProvider,
  };
  Future<Object> load() {
    sub ??= c.listen(provider, (_, _) {});
    return switch (domain) {
      CacheDomain.grades => c.read(gradeSnapshotProvider.future),
      CacheDomain.exams => c.read(examSnapshotProvider.future),
      _ => c.read(academicProgressProvider.future),
    };
  }

  Future<void> refresh() => switch (domain) {
    CacheDomain.grades => c.read(gradeSnapshotProvider.notifier).refresh(),
    CacheDomain.exams => c.read(examSnapshotProvider.notifier).refresh(),
    _ => c.read(academicProgressProvider.notifier).refresh(),
  };
  Future<void> check() => switch (domain) {
    CacheDomain.exams =>
      c.read(examSnapshotProvider.notifier).checkForUpdates(),
    _ => c.read(academicProgressProvider.notifier).checkForUpdates(),
  };
  String key(int owner, [int? uid]) => switch (domain) {
    CacheDomain.grades => gradeCacheKey(owner, uid ?? owner),
    CacheDomain.exams => examCacheKey(
      owner,
      uid ?? owner,
      currentSemester(now),
    ),
    _ => academicProgressCacheKey(owner, uid ?? owner),
  };
  Map<String, dynamic> saved(DateTime stamp) => switch (domain) {
    CacheDomain.grades => GradeSnapshot(
      at: stamp,
      term: currentSemester(stamp),
      records: const [],
    ).toJson(),
    CacheDomain.exams => ExamSnapshot(
      at: stamp,
      term: currentSemester(stamp),
      exams: const [],
    ).toJson(),
    _ => AcademicProgressSnapshot(
      graduate: false,
      fetchedAt: stamp,
      credits: const [],
    ).toJson(),
  };
  Object result() => switch (domain) {
    CacheDomain.grades => const AcademicGradeResult(
      rows: [],
      replacedTerms: {},
      complete: true,
    ),
    CacheDomain.exams => ExamSnapshot(
      at: now,
      term: currentSemester(now),
      exams: const [],
    ),
    _ => AcademicProgressSnapshot(
      graduate: false,
      fetchedAt: now,
      credits: const [],
    ),
  };
  DateTime stamp(Object snapshot) => switch (snapshot) {
    GradeSnapshot value => value.at,
    ExamSnapshot value => value.at,
    AcademicProgressSnapshot value => value.fetchedAt,
    _ => throw StateError('unexpected snapshot'),
  };
  CacheDomainStats get stats =>
      c.read(cacheTelemetryProvider).snapshot()[domain]!;
  void close() {
    sub?.close();
    c.dispose();
  }
}

Future<void> _settle() async {
  for (var i = 0; i < 6; i++) {
    await Future<void>.delayed(Duration.zero);
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  for (final domain in [
    CacheDomain.grades,
    CacheDomain.exams,
    CacheDomain.academicProgress,
  ]) {
    group(domain.name, () {
      late _Harness h;
      setUp(() {
        SharedPreferences.setMockInitialValues({});
        h = _Harness(domain);
      });
      tearDown(() => h.close());

      test(
        'failed manual attempts throttle before credentials and preserve disk and success time',
        () async {
          final prefs = await SharedPreferences.getInstance();
          final at = h.now.subtract(const Duration(hours: 1));
          final raw = jsonEncode(h.saved(at));
          await prefs.setString(h.key(1), raw);
          h.respond = (_) async => throw const FormatException('offline');
          expect(h.stamp(await h.load()), at);
          await expectLater(h.refresh(), throwsFormatException);
          await expectLater(h.refresh(), throwsFormatException);
          expect(h.requests, 1);
          expect(h.resolves, 1);
          expect(h.stamp(h.c.read(h.provider).requireValue), at);
          expect(prefs.getString(h.key(1)), raw);
          expect(h.stats.networkFailures, 1);
          expect(h.stats.throttledSkips, 1);
          h.now = h.now.add(CachePolicy.manualThrottle);
          await expectLater(h.refresh(), throwsFormatException);
          expect(h.requests, 2);
          expect(prefs.getString(h.key(1)), raw);
        },
      );

      for (final seeded in [false, true]) {
        for (final all in [false, true]) {
          test(
            '${all ? 'clear all' : 'domain invalidation'} fences ${seeded ? 'refresh' : 'cold'} late response',
            () async {
              final prefs = await SharedPreferences.getInstance();
              if (seeded) {
                await prefs.setString(h.key(1), jsonEncode(h.saved(h.now)));
              }
              final pending = Completer<Object>();
              h.respond = (_) => pending.future;
              late Future<void> finished;
              if (seeded) {
                await h.load();
                finished = expectLater(h.refresh(), throwsStateError);
              } else {
                finished = expectLater(h.load(), throwsA(isA<Exception>()));
              }
              await _settle();
              expect(h.requests, 1);
              // Production clear fences before deleting. Complete in the same turn
              // as emit to exercise the bus's synchronous revision guard.
              h.c
                  .read(cacheInvalidationBusProvider)
                  .emit(
                    all
                        ? CacheInvalidationEvent.explicitClearAll()
                        : CacheInvalidationEvent(
                            domains: {domain},
                            refreshActive: false,
                          ),
                  );
              pending.complete(h.result());
              h.respond = (_) async =>
                  throw const FormatException('new generation offline');
              await clearRemoteCourseCache();
              await finished;
              await _settle();
              expect(prefs.getString(h.key(1)), isNull);
              expect(h.c.read(h.provider).valueOrNull, isNull);
              expect(h.c.read(examCacheRevisionProvider), 0);
            },
          );
        }
      }

      test(
        'switching owner rejects the late result and loads only the new cache',
        () async {
          final prefs = await SharedPreferences.getInstance();
          final oldAt = h.now.subtract(const Duration(hours: 1));
          final newAt = h.now.subtract(const Duration(hours: 2));
          final oldRaw = jsonEncode(h.saved(oldAt));
          final newRaw = jsonEncode(h.saved(newAt));
          await prefs.setString(h.key(1), oldRaw);
          await prefs.setString(h.key(2), newRaw);
          final pending = Completer<Object>();
          h.respond = (_) => pending.future;
          await h.load();
          final rejected = expectLater(h.refresh(), throwsStateError);
          await _settle();
          h.auth.switchTo(2);
          expect(h.stamp(await h.load()), newAt);
          pending.complete(h.result());
          await rejected;
          await _settle();
          expect(h.stamp(h.c.read(h.provider).requireValue), newAt);
          expect(prefs.getString(h.key(1)), oldRaw);
          expect(prefs.getString(h.key(2)), newRaw);
        },
      );

      test(
        'cold failures are observable and the first retry is attempt-throttled',
        () async {
          h.respond = (_) async => throw const FormatException('offline');
          await expectLater(h.load(), throwsFormatException);
          expect(h.stats.networkFailures, 1);
          await expectLater(h.refresh(), throwsFormatException);
          expect(h.requests, 1);
          expect(h.resolves, 1);
          expect(h.stats.throttledSkips, 1);
          expect(h.c.read(h.provider).valueOrNull, isNull);
        },
      );

      test(
        'concurrent manual refreshes share one reader and persistence',
        () async {
          final prefs = await SharedPreferences.getInstance();
          await prefs.setString(h.key(1), jsonEncode(h.saved(h.now)));
          final pending = Completer<Object>();
          h.respond = (_) => pending.future;
          await h.load();
          final first = h.refresh(), second = h.refresh();
          await _settle();
          expect(h.requests, 1);
          pending.complete(h.result());
          await Future.wait([first, second]);
          expect(h.stats.coalescedHits, 1);
          expect(h.stats.networkSuccesses, 1);
          expect(
            h.c.read(examCacheRevisionProvider),
            domain == CacheDomain.exams ? 1 : 0,
          );
        },
      );

      test(
        'successful persistence records telemetry and exam revision',
        () async {
          final prefs = await SharedPreferences.getInstance();
          await prefs.setString(
            h.key(1),
            jsonEncode(h.saved(h.now.subtract(const Duration(hours: 1)))),
          );
          h.respond = (_) async => h.result();
          await h.load();
          final revision = h.c.read(examCacheRevisionProvider);
          await h.refresh();
          await _settle();
          expect(h.stamp(h.c.read(h.provider).requireValue), h.now);
          expect(prefs.getString(h.key(1)), jsonEncode(h.saved(h.now)));
          expect(h.stats.cacheHits, 1);
          expect(h.stats.networkSuccesses, 1);
          expect(
            h.c.read(examCacheRevisionProvider),
            revision + (domain == CacheDomain.exams ? 1 : 0),
          );
        },
      );

      test(
        'switching to an imported identity isolates snapshots and rejects owner late results',
        () async {
          final prefs = await SharedPreferences.getInstance();
          final at = h.now.subtract(const Duration(hours: 1));
          final raw = jsonEncode(h.saved(at));
          await prefs.setString(h.key(1), jsonEncode(h.saved(h.now)));
          await prefs.setString(h.key(1, 9), raw);
          final pending = Completer<Object>();
          h.respond = (_) => pending.future;
          await h.load();
          final rejected = expectLater(h.refresh(), throwsStateError);
          await _settle();
          h.c.read(selectedRollcallAccountProvider.notifier).state = 9;
          expect(h.stamp(await h.load()), at);
          pending.complete(h.result());
          await rejected;
          await _settle();
          expect(h.stamp(h.c.read(h.provider).requireValue), at);
          expect(prefs.getString(h.key(1, 9)), raw);
          expect(prefs.getString(h.key(1)), jsonEncode(h.saved(h.now)));
        },
      );

      test(
        'active domain invalidation supersedes an in-flight refresh',
        () async {
          final prefs = await SharedPreferences.getInstance();
          final raw = jsonEncode(h.saved(h.now));
          await prefs.setString(h.key(1), raw);
          final pending = Completer<Object>();
          h.respond = (_) => pending.future;
          await h.load();
          final rejected = expectLater(h.refresh(), throwsStateError);
          await _settle();
          h.respond = (_) async =>
              throw const FormatException('new generation offline');
          h.c
              .read(cacheInvalidationBusProvider)
              .emit(CacheInvalidationEvent(domains: {domain}));
          pending.complete(h.result());
          await rejected;
          await _settle();
          expect(prefs.getString(h.key(1)), raw);
          expect(h.stats.networkSuccesses, 0);
          expect(h.requests, 2);
          expect(h.stats.networkFailures, 1);
          expect(h.c.read(examCacheRevisionProvider), 0);
        },
      );

      if (domain == CacheDomain.grades) {
        for (final release in [false, true]) {
          for (final hours in [23, 24]) {
            test(
              'grades age $hours hours release window $release retains adaptive checks',
              () async {
                final prefs = await SharedPreferences.getInstance();
                final at = h.now.subtract(Duration(hours: hours));
                final cache = h.saved(at);
                if (release) {
                  cache['exams'] = {
                    'term': currentSemester(h.now),
                    'at': h.now
                        .subtract(const Duration(days: 2))
                        .toIso8601String(),
                    'dates': [
                      h.now.subtract(const Duration(days: 1)).toIso8601String(),
                    ],
                  };
                } else {
                  expect(gradeReleaseWindow(h.now), false);
                }
                await prefs.setString(h.key(1), jsonEncode(cache));
                h.respond = (_) async => h.result();
                expect(h.stamp(await h.load()), at);
                await _settle();
                expect(h.requests, release && hours == 24 ? 1 : 0);
              },
            );
          }
        }
      }

      if (domain != CacheDomain.grades) {
        test(
          'automatic failure uses the academic 30 minute backoff across rebuilds',
          () async {
            final prefs = await SharedPreferences.getInstance();
            await prefs.setString(
              h.key(1),
              jsonEncode(h.saved(h.now.subtract(const Duration(days: 8)))),
            );
            h.respond = (_) async => throw const FormatException('offline');
            await h.load();
            await _settle();
            expect(h.requests, 1);
            expect(
              h.stats.backoffUntil,
              h.now.add(const Duration(minutes: 30)),
            );
            h.now = h.now.add(const Duration(minutes: 29));
            await h.check();
            expect(h.requests, 1);
            expect(h.stats.backoffSkips, greaterThan(0));
            await expectLater(h.refresh(), throwsFormatException);
            expect(h.requests, 2);
          },
        );
      }
    });
  }
}
