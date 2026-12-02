import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:xmu_rollcall/app/session_lifecycle.dart';
import 'package:xmu_rollcall/core/cache/cache_registry.dart';
import 'package:xmu_rollcall/features/study_resources/study_resource_catalog.dart';
import 'package:xmu_rollcall/core/theme/app_theme.dart';
import 'package:xmu_rollcall/core/theme/app_tokens.dart';
import 'package:xmu_rollcall/features/academic/academic_student_profile_provider.dart';
import 'package:xmu_rollcall/features/auth/auth_controller.dart';
import 'package:xmu_rollcall/features/auth/auth_models.dart';
import 'package:xmu_rollcall/features/auth/auth_repository.dart';
import 'package:xmu_rollcall/features/study_resources/study_resource_github_client.dart';
import 'package:xmu_rollcall/features/study_resources/study_resource_models.dart';
import 'package:xmu_rollcall/features/study_resources/study_resource_providers.dart';
import 'package:xmu_rollcall/features/study_resources/study_resources_page.dart';

import '../fixtures/preview_fonts.dart';

class _FakeGithubClient extends StudyResourceGithubClient {
  _FakeGithubClient({DateTime Function()? now}) : clock = now ?? DateTime.now;
  final DateTime Function() clock;
  int metaCalls = 0;
  int directoryCalls = 0;
  Future<StudyDirectoryListing?> Function()? directoryResponse;

  @override
  Future<StudyRepoMeta?> fetchRepoMeta(
    String owner,
    String repo, {
    String? etag,
  }) async {
    metaCalls++;
    return StudyRepoMeta(stars: 12, fetchedAt: clock());
  }

  @override
  Future<StudyDirectoryListing?> fetchDirectory(
    String owner,
    String repo, {
    String path = '',
    String? branch,
    String? etag,
  }) async {
    directoryCalls++;
    if (directoryResponse != null) return directoryResponse!();
    if (path.isEmpty) {
      return StudyDirectoryListing(
        fetchedAt: clock(),
        entries: const [
          StudyRepoEntry(name: '大二上', path: '大二上', isDirectory: true),
          StudyRepoEntry(
            name: 'README.md',
            path: 'README.md',
            isDirectory: false,
            sizeBytes: 1280,
            downloadUrl:
                'https://raw.githubusercontent.com/lovemaoli/XMU_SeLearning/main/README.md',
            htmlUrl:
                'https://github.com/lovemaoli/XMU_SeLearning/blob/main/README.md',
          ),
        ],
      );
    }
    return StudyDirectoryListing(
      fetchedAt: clock(),
      entries: const [
        StudyRepoEntry(
          name: '数据结构期末真题.pdf',
          path: '大二上/数据结构期末真题.pdf',
          isDirectory: false,
          sizeBytes: 2457600,
          downloadUrl:
              'https://raw.githubusercontent.com/lovemaoli/XMU_SeLearning/main/exam.pdf',
          htmlUrl:
              'https://github.com/lovemaoli/XMU_SeLearning/blob/main/exam.pdf',
        ),
      ],
    );
  }

  @override
  Future<String> fetchTextPreview(
    String rawDownloadUrl, {
    required StudyResourcePrefs prefs,
  }) async => '# 厦大软工学习材料\n欢迎按课程目录浏览历年试卷与笔记。';
}

class _StubStudentProfileNotifier extends AcademicStudentProfileNotifier {
  @override
  Future<AcademicStudentProfile?> build(int arg) async =>
      const AcademicStudentProfile(college: '信息学院', major: '软件工程');
}

class _FakeAuthRepository extends Fake implements AuthRepository {}

class _StubAuthController extends AuthController {
  _StubAuthController() : super(_FakeAuthRepository()) {
    state = const AuthState(
      status: AuthStatus.signedIn,
      profile: UserProfile(id: 42, name: '测试同学'),
    );
  }
}

Widget _wrap({
  required Widget child,
  bool dark = false,
  _FakeGithubClient? client,
  DateTime Function()? now,
}) => ProviderScope(
  overrides: [
    authControllerProvider.overrideWith((ref) => _StubAuthController()),
    studyResourceGithubClientProvider.overrideWithValue(
      client ?? _FakeGithubClient(),
    ),
    if (now != null) cacheClockProvider.overrideWithValue(now),
    academicStudentProfileProvider.overrideWith(
      () => _StubStudentProfileNotifier(),
    ),
  ],
  child: MaterialApp(
    theme: dark ? AppTheme.dark() : AppTheme.light(),
    home: AppDensityScope(child: child),
  ),
);

void main() {
  setUpAll(loadDesktopPreviewFonts);

  setUp(() {
    SharedPreferences.setMockInitialValues(<String, Object>{});
  });

  testWidgets('page re-entry and foreground resume respect 24h metadata TTL', (
    tester,
  ) async {
    var now = DateTime.utc(2026, 12, 3);
    final client = _FakeGithubClient(now: () => now);
    var visible = true;
    late StateSetter changePage;
    await tester.pumpWidget(
      _wrap(
        client: client,
        now: () => now,
        child: StatefulBuilder(
          builder: (context, setState) {
            changePage = setState;
            return visible ? const StudyResourcesPage() : const SizedBox();
          },
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(client.metaCalls, studyResourceCatalog.length);
    changePage(() => visible = false);
    await tester.pumpAndSettle();
    changePage(() => visible = true);
    await tester.pumpAndSettle();
    expect(client.metaCalls, studyResourceCatalog.length);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpAndSettle();
    expect(client.metaCalls, studyResourceCatalog.length);
    now = now.add(const Duration(hours: 24));
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpAndSettle();
    expect(client.metaCalls, studyResourceCatalog.length * 2);
  });

  testWidgets(
    'directory rate limit keeps stale disk data and shares backoff with metadata',
    (tester) async {
      var now = DateTime.utc(2026, 12, 3);
      final client = _FakeGithubClient(now: () => now);
      late WidgetRef pageRef;
      await tester.pumpWidget(
        _wrap(
          client: client,
          now: () => now,
          child: Consumer(
            builder: (context, ref, _) {
              pageRef = ref;
              return const SizedBox();
            },
          ),
        ),
      );
      final request = StudyDirectoryRequest(
        item: studyResourceCatalog.first,
        branch: 'main',
        path: '',
      );
      final first = await loadStudyDirectory(pageRef, request);
      final prefs = await SharedPreferences.getInstance();
      final key = studyDirectoryCacheKey(
        request.item.id,
        request.branch,
        request.path,
      );
      final originalDisk = prefs.getString(key);
      now = now.add(const Duration(hours: 24));
      client.directoryResponse = () async => throw StudyRateLimitException(
        resetAt: now.add(const Duration(hours: 1)),
      );
      final stale = await loadStudyDirectory(pageRef, request);
      expect(stale.fromCache, isTrue);
      expect(stale.rateLimited, isTrue);
      expect(stale.listing.fetchedAt, first.listing.fetchedAt);
      expect(prefs.getString(key), originalDisk);
      await loadStudyDirectory(pageRef, request, forceRefresh: true);
      expect(client.directoryCalls, 2);
      await pageRef
          .read(studyRepoMetaProvider.notifier)
          .refreshCatalog(manual: true);
      expect(client.metaCalls, 0);
      now = now.add(const Duration(hours: 1));
      client.directoryResponse = null;
      await loadStudyDirectory(pageRef, request);
      expect(client.directoryCalls, 3);
    },
  );

  testWidgets(
    'directory TTL, concurrent reuse, and production clear fence old flights',
    (tester) async {
      var now = DateTime.utc(2026, 12, 3);
      final client = _FakeGithubClient(now: () => now);
      late WidgetRef pageRef;
      await tester.pumpWidget(
        _wrap(
          client: client,
          now: () => now,
          child: Consumer(
            builder: (context, ref, _) {
              pageRef = ref;
              return const SizedBox();
            },
          ),
        ),
      );
      final request = StudyDirectoryRequest(
        item: studyResourceCatalog.first,
        branch: 'main',
        path: '',
      );
      final initial = await loadStudyDirectory(pageRef, request);
      final cached = await loadStudyDirectory(pageRef, request);
      expect(cached.fromCache, isTrue);
      expect(client.directoryCalls, 1);
      now = now.add(const Duration(hours: 24));
      final pending = Completer<StudyDirectoryListing?>();
      client.directoryResponse = () => pending.future;
      final first = loadStudyDirectory(pageRef, request);
      final second = loadStudyDirectory(pageRef, request);
      await tester.pump();
      expect(client.directoryCalls, 2);
      final invalidatedFirst = expectLater(first, throwsA(isA<Exception>()));
      final invalidatedSecond = expectLater(second, throwsA(isA<Exception>()));
      final preferences = pageRef.read(studyResourcePrefsProvider.notifier);
      await tester.pump();
      await preferences.toggleFavorite('saved');
      await preferences.setMirrorMode(StudyMirrorMode.direct);
      final meta = pageRef.read(studyRepoMetaProvider.notifier);
      await meta.ensureRepoMeta(studyResourceCatalog.first);
      expect(meta.state.items, isNotEmpty);
      final clearing = clearRemoteCourseData(pageRef);
      // The production entry clears visible memory before its first await.
      expect(meta.state.items, isEmpty);
      await clearing;
      pending.complete(initial.listing);
      await invalidatedFirst;
      await invalidatedSecond;
      await tester.pump();
      final prefs = await SharedPreferences.getInstance();
      expect(
        prefs.getKeys().where(
          (key) => key.startsWith(studyResourceCachePrefix),
        ),
        isEmpty,
      );
      expect(preferences.state.favoriteIds, contains('saved'));
      expect(
        prefs.getString('${studyResourcePrefsPrefix}mirror_mode'),
        'direct',
      );
      client.directoryResponse = null;
      await loadStudyDirectory(pageRef, request);
      expect(client.directoryCalls, 3);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('filters, favorites, and prioritizes college-matched repos', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1100, 820);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(_wrap(child: const StudyResourcesPage()));
    await tester.pumpAndSettle();

    expect(find.text('学习资料'), findsOneWidget);
    expect(find.text('厦大软件工程学习材料'), findsOneWidget);
    expect(find.text('本院相关'), findsWidgets);

    // Search filters catalog down to matching repo.
    await tester.enterText(
      find.byKey(const ValueKey('study-resources-search-field')),
      'SeLearning',
    );
    await tester.pumpAndSettle();
    expect(find.text('厦大软件工程学习材料'), findsOneWidget);
    expect(find.text('浙大课程攻略共享计划'), findsNothing);

    // Toggle favorite and switch to favorites segment.
    await tester.tap(find.byTooltip('收藏资料库').first);
    await tester.pumpAndSettle();

    await tester.enterText(
      find.byKey(const ValueKey('study-resources-search-field')),
      '',
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('已收藏'));
    await tester.pumpAndSettle();
    expect(find.text('厦大软件工程学习材料'), findsOneWidget);
    expect(find.text('厦门大学攻略大全'), findsNothing);
  });

  testWidgets('browses nested GitHub directory tree and opens file actions', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(980, 780);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      _wrap(child: const StudyResourcesPage(initialQuery: 'SeLearning')),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('浏览目录'));
    await tester.pumpAndSettle();

    // Root directory entries and README disclosure are visible.
    expect(find.text('大二上'), findsOneWidget);
    expect(find.text('仓库说明（README.md）'), findsOneWidget);

    // Expand README preview.
    await tester.tap(find.text('仓库说明（README.md）'));
    await tester.pumpAndSettle();
    expect(find.textContaining('欢迎按课程目录浏览历年试卷与笔记'), findsOneWidget);

    // Enter subdirectory.
    await tester.tap(find.text('大二上'));
    await tester.pumpAndSettle();
    expect(find.text('数据结构期末真题.pdf'), findsOneWidget);

    // Tap file to show accelerated action sheet.
    await tester.tap(find.text('数据结构期末真题.pdf'));
    await tester.pumpAndSettle();
    expect(find.text('加速打开或下载'), findsOneWidget);
    expect(find.text('复制加速链接'), findsOneWidget);
    expect(find.text('查看原站页面'), findsOneWidget);

    await tester.tap(find.byTooltip('关闭'));
    await tester.pumpAndSettle();

    // Navigate back to root via breadcrumb.
    await tester.tap(find.text('根目录'));
    await tester.pumpAndSettle();
    expect(find.text('大二上'), findsOneWidget);
  });

  testWidgets('renders cleanly in narrow dark mode without overflow', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      _wrap(child: const StudyResourcesPage(), dark: true),
    );
    await tester.pumpAndSettle();

    expect(find.text('学习资料'), findsOneWidget);
    expect(find.text('厦大软件工程学习材料'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
