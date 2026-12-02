import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:xmu_rollcall/core/cache/cache_invalidation.dart';
import 'package:xmu_rollcall/core/cache/cache_policy.dart';
import 'package:xmu_rollcall/core/cache/remote_course_cache.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:xmu_rollcall/core/cache/cache_registry.dart';
import 'package:xmu_rollcall/features/study_resources/study_resource_catalog.dart';
import 'package:xmu_rollcall/features/study_resources/study_resource_github_client.dart';
import 'package:xmu_rollcall/features/study_resources/study_resource_models.dart';
import 'package:xmu_rollcall/features/study_resources/study_resource_providers.dart';

class _StubAdapter implements HttpClientAdapter {
  _StubAdapter(this._handler);

  final Future<ResponseBody> Function(RequestOptions options) _handler;
  final List<RequestOptions> requests = <RequestOptions>[];
  bool closed = false;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) {
    requests.add(options);
    return _handler(options);
  }

  @override
  void close({bool force = false}) {
    closed = true;
  }
}

ResponseBody _jsonBody(
  Object body, {
  int statusCode = 200,
  Map<String, List<String>>? headers,
}) => ResponseBody.fromString(
  jsonEncode(body),
  statusCode,
  headers: {
    Headers.contentTypeHeader: [Headers.jsonContentType],
    ...?headers,
  },
);

Map<String, Object> _metadataDisk(DateTime stamp) => {
  for (final item in studyResourceCatalog)
    studyRepoMetaCacheKey(item.id): jsonEncode(
      StudyRepoMeta(stars: 12, etag: 'old-etag', fetchedAt: stamp).toJson(),
    ),
};

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  group('public study resource cache integration', () {
    late DateTime now;
    late _StubAdapter adapter;
    late ProviderContainer container;
    late StudyRepoMetaController controller;
    Future<ResponseBody> Function(RequestOptions)? respond;

    setUp(() {
      now = DateTime.utc(2026, 12, 3, 12);
      respond = null;
      SharedPreferences.setMockInitialValues(_metadataDisk(now));
      adapter = _StubAdapter(
        (options) async => respond == null
            ? _jsonBody({'stargazers_count': 99})
            : await respond!(options),
      );
      final dio = Dio(BaseOptions(validateStatus: (s) => s != null && s < 500))
        ..httpClientAdapter = adapter;
      container = ProviderContainer(
        overrides: [
          cacheClockProvider.overrideWithValue(() => now),
          studyResourceGithubClientProvider.overrideWithValue(
            StudyResourceGithubClient(dio: dio, now: () => now),
          ),
        ],
      );
      controller = container.read(studyRepoMetaProvider.notifier);
      addTearDown(() {
        container.dispose();
        dio.close();
      });
    });

    test('anonymous 24h cache hit and exact TTL expiry', () async {
      await controller.ensureFresh();
      now = now.add(const Duration(hours: 23, minutes: 59));
      await controller.ensureFresh();
      expect(adapter.requests, isEmpty);
      expect(
        container
            .read(cacheTelemetryProvider)
            .statsFor(CacheDomain.studyResources)
            .cacheHits,
        studyResourceCatalog.length * 2,
      );
      now = now.add(const Duration(minutes: 1));
      await controller.ensureFresh();
      expect(adapter.requests.length, studyResourceCatalog.length);
      expect(controller.state.items.values.every((m) => m.stars == 99), isTrue);
    });

    test('concurrent metadata calls share one ETag revalidation', () async {
      final response = Completer<ResponseBody>();
      final started = Completer<void>();
      respond = (options) {
        started.complete();
        return response.future;
      };
      final item = studyResourceCatalog.first;
      final first = controller.ensureRepoMeta(item, force: true);
      final second = controller.ensureRepoMeta(item, force: true);
      await started.future;
      now = now.add(const Duration(seconds: 1));
      response.complete(_jsonBody('', statusCode: 304));
      final results = await Future.wait([first, second]);
      expect(adapter.requests.length, 1);
      expect(adapter.requests.single.headers['If-None-Match'], 'old-etag');
      expect(results.first!.stars, 12);
      expect(results.first!.fetchedAt, now);
      expect(identical(results.first, results.last), isTrue);
      expect(
        container
            .read(cacheTelemetryProvider)
            .statsFor(CacheDomain.subpageSession)
            .coalescedHits,
        1,
      );
    });

    test(
      'clear discards old flight and keeps favorites and mirror settings',
      () async {
        final prefs = await SharedPreferences.getInstance();
        await prefs.setStringList('${studyResourcePrefsPrefix}favorites', [
          'saved',
        ]);
        await prefs.setString(
          '${studyResourcePrefsPrefix}mirror_mode',
          'custom',
        );
        await prefs.setString(
          '${studyResourcePrefsPrefix}custom_mirror',
          'https://mirror.example/',
        );
        final preferences = container.read(studyResourcePrefsProvider.notifier);
        final response = Completer<ResponseBody>();
        final started = Completer<void>();
        respond = (_) {
          started.complete();
          return response.future;
        };
        final item = studyResourceCatalog.first;
        final flight = controller.ensureRepoMeta(item, force: true);
        await started.future;
        await clearRemoteCourseCache();
        container
            .read(cacheInvalidationBusProvider)
            .emit(CacheInvalidationEvent.explicitClearAll());
        await Future<void>.delayed(Duration.zero);
        expect(controller.state.items, isEmpty);
        respond = (_) async => _jsonBody({'stargazers_count': 88});
        final replacement = await controller.ensureRepoMeta(item, force: true);
        response.complete(_jsonBody({'stargazers_count': 7}));
        expect(await flight, isNull);
        expect(replacement!.stars, 88);
        expect(controller.state.items[item.id]!.stars, 88);
        expect(
          jsonDecode(prefs.getString(studyRepoMetaCacheKey(item.id))!)['stars'],
          88,
        );
        expect(preferences.state.favoriteIds, contains('saved'));
        expect(preferences.state.mirrorMode, StudyMirrorMode.custom);
        expect(preferences.state.customMirrorPrefix, 'https://mirror.example/');
        expect(prefs.getStringList('${studyResourcePrefsPrefix}favorites'), [
          'saved',
        ]);
      },
    );

    test(
      'failed manual refresh throttles attempts and retains values and timestamps',
      () async {
        final original = now;
        now = now.add(const Duration(days: 2));
        respond = (_) async => _jsonBody({}, statusCode: 500);
        await controller.refreshCatalog(manual: true);
        final count = adapter.requests.length;
        expect(count, studyResourceCatalog.length);
        await controller.refreshCatalog(manual: true);
        expect(adapter.requests.length, count);
        expect(
          controller.state.items.values.every(
            (m) => m.stars == 12 && m.fetchedAt == original,
          ),
          isTrue,
        );
        expect(
          container
              .read(cacheTelemetryProvider)
              .statsFor(CacheDomain.studyResources)
              .throttledSkips,
          1,
        );
        now = now.add(CachePolicy.manualThrottle);
        await controller.refreshCatalog(manual: true);
        expect(adapter.requests.length, count * 2);
        final prefs = await SharedPreferences.getInstance();
        expect(
          prefs.getString(studyRepoMetaCacheKey(studyResourceCatalog.first.id)),
          _metadataDisk(original)[studyRepoMetaCacheKey(
            studyResourceCatalog.first.id,
          )],
        );
      },
    );

    test(
      'automatic failures use global backoff and GitHub reset blocks manual fetch',
      () async {
        now = now.add(const Duration(days: 2));
        respond = (_) async => _jsonBody({}, statusCode: 500);
        await controller.ensureFresh();
        await controller.ensureFresh();
        expect(adapter.requests.length, 1);
        now = now.add(const Duration(minutes: 5));
        final reset = now.add(const Duration(hours: 1));
        respond = (_) async => _jsonBody(
          {},
          statusCode: 429,
          headers: {
            'x-ratelimit-reset': ['${reset.millisecondsSinceEpoch ~/ 1000}'],
          },
        );
        await controller.ensureFresh();
        expect(adapter.requests.length, 2);
        await controller.refreshCatalog(manual: true);
        expect(adapter.requests.length, 2);
        expect(
          controller.state.rateLimitedUntil!.isAtSameMomentAs(reset),
          isTrue,
        );
        expect(
          container
              .read(cacheTelemetryProvider)
              .statsFor(CacheDomain.studyResources)
              .backoffSkips,
          greaterThanOrEqualTo(2),
        );
        now = reset;
        respond = (_) async => _jsonBody({'stargazers_count': 99});
        await controller.ensureFresh();
        expect(adapter.requests.length, 2 + studyResourceCatalog.length);
      },
    );
  });

  group('study resource client lifecycle', () {
    test('close and provider disposal close internally owned Dio', () async {
      final owned = StudyResourceGithubClient();
      owned.close();
      await expectLater(
        owned.fetchRepoMeta('fixture', 'repo'),
        throwsA(
          isA<DioException>().having(
            (e) => e.message,
            'message',
            contains('after it was closed'),
          ),
        ),
      );
      final container = ProviderContainer();
      final provided = container.read(studyResourceGithubClientProvider);
      container.dispose();
      await expectLater(
        provided.fetchTextPreview(
          'https://example.test/README.md',
          prefs: const StudyResourcePrefs(mirrorMode: StudyMirrorMode.direct),
        ),
        throwsA(
          isA<DioException>().having(
            (e) => e.message,
            'message',
            contains('after it was closed'),
          ),
        ),
      );
    });

    test('close preserves externally injected Dio', () async {
      final adapter = _StubAdapter(
        (_) async => _jsonBody({'stargazers_count': 12}),
      );
      final dio = Dio()..httpClientAdapter = adapter;
      addTearDown(dio.close);
      final client = StudyResourceGithubClient(dio: dio);
      client.close();
      expect(adapter.closed, isFalse);
      expect((await client.fetchRepoMeta('fixture', 'repo'))!.stars, 12);
    });
  });

  group('StudyResourcePrefs mirror resolution', () {
    test('resolves autoMirror, direct, and custom HTTPS prefixes safely', () {
      const url = 'https://github.com/lovemaoli/XMU_SeLearning';
      const autoPrefs = StudyResourcePrefs(
        mirrorMode: StudyMirrorMode.autoMirror,
      );
      expect(
        autoPrefs.resolveWebUrl(url).toString(),
        '${StudyResourcePrefs.defaultWebMirrorPrefix}$url',
      );

      const directPrefs = StudyResourcePrefs(
        mirrorMode: StudyMirrorMode.direct,
      );
      expect(directPrefs.resolveWebUrl(url).toString(), url);

      const customPrefs = StudyResourcePrefs(
        mirrorMode: StudyMirrorMode.custom,
        customMirrorPrefix: 'https://mirror.example.org',
      );
      expect(
        customPrefs.resolveWebUrl(url).toString(),
        'https://mirror.example.org/$url',
      );

      // Non-HTTPS custom prefix falls back to direct URL.
      const invalidCustom = StudyResourcePrefs(
        mirrorMode: StudyMirrorMode.custom,
        customMirrorPrefix: 'http://insecure.example.org/',
      );
      expect(invalidCustom.resolveWebUrl(url).toString(), url);
    });
  });

  group('StudyResourceCatalog & cache registry contract', () {
    test('catalog matches student college and major keywords', () {
      final seRepo = studyResourceCatalog.firstWhere(
        (e) => e.id == 'xmu-se-learning',
      );
      expect(
        seRepo.matchesStudentProfile(college: '信息学院', major: '软件工程'),
        isTrue,
      );
      expect(
        seRepo.matchesStudentProfile(college: '经济学院', major: '金融学'),
        isFalse,
      );
    });

    test('CacheRegistry clears remote cache but preserves user prefs', () {
      final prefixes = CacheRegistry.allRemoteDiskPrefixes;
      expect(prefixes, contains(studyResourceCachePrefix));
      expect(prefixes, isNot(contains(studyResourcePrefsPrefix)));
    });
  });

  group('StudyResourceGithubClient', () {
    test('parses repo metadata, handles 304 ETag and 403 rate limit', () async {
      var mode = 'ok';
      final adapter = _StubAdapter((options) async {
        if (mode == '304') {
          return ResponseBody.fromString('', 304);
        }
        if (mode == 'limit') {
          return _jsonBody(
            {'message': 'API rate limit exceeded'},
            statusCode: 403,
            headers: const {
              'x-ratelimit-remaining': ['0'],
              'x-ratelimit-reset': ['1800000000'],
            },
          );
        }
        return _jsonBody(
          {
            'stargazers_count': 512,
            'pushed_at': '2026-11-28T10:00:00Z',
            'default_branch': 'main',
          },
          headers: const {
            'etag': ['W/"abc123"'],
          },
        );
      });
      final dio = Dio(BaseOptions(validateStatus: (s) => s != null && s < 500))
        ..httpClientAdapter = adapter;
      final client = StudyResourceGithubClient(
        dio: dio,
        now: () => DateTime.utc(2026, 11, 30, 12),
      );

      final meta = await client.fetchRepoMeta('lovemaoli', 'XMU_SeLearning');
      expect(meta, isNotNull);
      expect(meta!.stars, 512);
      expect(meta.defaultBranch, 'main');
      expect(meta.etag, 'W/"abc123"');

      mode = '304';
      final unchanged = await client.fetchRepoMeta(
        'lovemaoli',
        'XMU_SeLearning',
        etag: meta.etag,
      );
      expect(unchanged, isNull);
      expect(adapter.requests.last.headers['If-None-Match'], 'W/"abc123"');

      mode = 'limit';
      await expectLater(
        () => client.fetchRepoMeta('lovemaoli', 'XMU_SeLearning'),
        throwsA(isA<StudyRateLimitException>()),
      );
    });

    test('sorts directories before files and identifies README', () async {
      final adapter = _StubAdapter((options) async {
        return _jsonBody([
          {
            'name': 'README.md',
            'path': 'README.md',
            'type': 'file',
            'size': 2048,
            'download_url':
                'https://raw.githubusercontent.com/lovemaoli/XMU_SeLearning/main/README.md',
            'html_url':
                'https://github.com/lovemaoli/XMU_SeLearning/blob/main/README.md',
          },
          {
            'name': '大二上',
            'path': '大二上',
            'type': 'dir',
            'size': 0,
            'html_url':
                'https://github.com/lovemaoli/XMU_SeLearning/tree/main/%E5%A4%A7%E4%BA%8C%E4%B8%8A',
          },
          {
            'name': 'a-note.pdf',
            'path': 'a-note.pdf',
            'type': 'file',
            'size': 102400,
          },
        ]);
      });
      final dio = Dio(BaseOptions(validateStatus: (s) => s != null && s < 500))
        ..httpClientAdapter = adapter;
      final client = StudyResourceGithubClient(dio: dio);

      final listing = await client.fetchDirectory(
        'lovemaoli',
        'XMU_SeLearning',
        branch: 'main',
      );
      expect(listing, isNotNull);
      expect(listing!.entries.first.isDirectory, isTrue);
      expect(listing.entries.first.name, '大二上');
      expect(listing.entries[1].name, 'a-note.pdf');
      expect(listing.readmeEntry?.name, 'README.md');
    });

    test(
      'fetchTextPreview falls back to direct URL when mirror fails',
      () async {
        const rawUrl = 'https://raw.githubusercontent.com/x/y/main/README.md';
        final adapter = _StubAdapter((options) async {
          if (options.uri.toString().startsWith(
            StudyResourcePrefs.defaultRawMirrorPrefix,
          )) {
            return ResponseBody.fromString('error', 502);
          }
          return ResponseBody.fromString('# Hello XMU', 200);
        });
        final dio = Dio(
          BaseOptions(validateStatus: (s) => s != null && s < 500),
        )..httpClientAdapter = adapter;
        final client = StudyResourceGithubClient(dio: dio);

        final text = await client.fetchTextPreview(
          rawUrl,
          prefs: const StudyResourcePrefs(
            mirrorMode: StudyMirrorMode.autoMirror,
          ),
        );
        expect(text, '# Hello XMU');
        expect(adapter.requests.length, 2);
      },
    );
  });
}
