import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:xmu_hub/core/network/rate_limiter.dart';
import 'package:xmu_hub/core/session/cookie_codec.dart';
import 'package:xmu_hub/core/storage/secure_store.dart';
import 'package:xmu_hub/features/academic/academic_session.dart';

class _AcademicAdapter implements HttpClientAdapter {
  final requests = <RequestOptions>[];
  final responseCookies = <String, List<String>>{};

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<List<int>>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    requests.add(options);
    if (options.uri.path == '/appShow') {
      final app = options.uri.queryParameters['appId'];
      return ResponseBody.fromString(
        '',
        302,
        headers: {
          'location': ['/${app == 'xywccx' ? 'jwapp' : 'gsapp'}/sys/$app/'],
        },
      );
    }
    return ResponseBody.fromString(
      '{}',
      200,
      headers: {'set-cookie': responseCookies[options.uri.path] ?? []},
    );
  }

  @override
  void close({bool force = false}) {}
}

void main() {
  group('Cookie expiry codec', () {
    final now = DateTime.utc(2026, 12, 3);

    test('preserves attributes and UTC expires, ahead of maxAge', () {
      final expires = DateTime.parse('2026-12-04T08:00:00+08:00');
      final cookie = Cookie('session', 'fixture')
        ..domain = '.xmu.edu.cn'
        ..path = '/gsapp/sys/zjglappxmu/'
        ..secure = true
        ..httpOnly = true
        ..expires = expires
        ..maxAge = 5;
      final encoded = cookieToJson(cookie, now: now);
      expect(encoded['expires'], '2026-12-04T00:00:00.000Z');
      final restored = decodeCookies(encodeCookies([cookie], now: now)).single;
      expect(restored.name, cookie.name);
      expect(restored.value, cookie.value);
      expect(restored.domain, cookie.domain);
      expect(restored.path, cookie.path);
      expect(restored.secure, isTrue);
      expect(restored.httpOnly, isTrue);
      expect(restored.expires, expires);
      expect(restored.maxAge, isNull);
    });

    test('maxAge becomes absolute expiry and does not restart on decoding', () {
      for (final seconds in [3600, 0, -1]) {
        final cookie = Cookie('age', 'fixture')..maxAge = seconds;
        final restored = decodeCookies(
          encodeCookies([cookie], now: now),
        ).single;
        expect(restored.expires, now.add(Duration(seconds: seconds)));
        expect(restored.maxAge, isNull);
        expect(cookie.maxAge, seconds);
      }
    });

    test('old session cookies and invalid expiry remain compatible', () {
      final legacy = {'name': 'legacy', 'value': 'fixture'};
      expect(cookieFromJson(legacy).path, '/');
      expect(cookieFromJson(legacy).expires, isNull);
      expect(
        cookieToJson(Cookie('session', 'fixture')),
        isNot(contains('expires')),
      );
      for (final value in ['invalid', 123, null]) {
        expect(cookieFromJson({...legacy, 'expires': value}).expires, isNull);
      }
      expect(decodeCookies(jsonEncode([legacy])).single.name, 'legacy');
    });
  });

  group('Academic multi-application cookie persistence', () {
    late SecureStore store;
    late _AcademicAdapter adapter;
    final sessions = <AcademicSession>[];

    AcademicSession session() {
      final dio = Dio()..httpClientAdapter = adapter;
      final result = AcademicSession(
        store: store,
        dio: dio,
        limiter: RateLimiter(minInterval: Duration.zero),
      );
      sessions.add(result);
      return result;
    }

    Future<List<Cookie>> saved() async {
      final raw =
          jsonDecode((await store.read(AcademicSession.credentialKey(7)))!)
              as Map;
      return decodeCookies(raw[AcademicSession.jw.host] as String);
    }

    setUp(() {
      store = SecureStore.memory({SecureStore.keyUserId: '7'});
      adapter = _AcademicAdapter();
    });
    tearDown(() {
      for (final value in sessions) {
        value.close();
      }
      sessions.clear();
    });

    test(
      'logout revokes pending commit even after same-account relogin',
      () async {
        final active = session();
        final checked = Completer<void>();
        final resume = Completer<bool>();
        var checks = 0;
        active.identityGuard = () async {
          if (++checks == 1) return true;
          checked.complete();
          return resume.future;
        };
        final pending = expectLater(active.persist(7), throwsStateError);
        await checked.future;
        final deletion = AcademicSession.deleteCredentials(store, 7);
        resume.complete(true);
        await pending;
        await deletion;
        expect(await store.read(AcademicSession.credentialKey(7)), isNull);
        active.identityGuard = () async => true;
        await expectLater(active.persist(7), throwsStateError);
      },
    );

    test(
      'concurrent readers preserve independent rotations on shared path',
      () async {
        final first = session();
        final second = session();
        await first.jar.saveFromResponse(AcademicSession.jw, [
          Cookie('a', 'old')..path = '/',
        ]);
        await first.persist(7);
        await second.connect(7, applicationId: 'xywccx');
        await first.jar.saveFromResponse(AcademicSession.jw, [
          Cookie('a', 'new')..path = '/',
        ]);
        await second.jar.saveFromResponse(AcademicSession.jw, [
          Cookie('b', 'other')..path = '/',
        ]);
        final entered = Completer<void>();
        final release = Completer<bool>();
        first.identityGuard = () async {
          if (!entered.isCompleted) entered.complete();
          return release.future;
        };
        final one = first.persist(7);
        await entered.future;
        final two = second.persist(7);
        release.complete(true);
        await Future.wait([one, two]);
        expect(
          {for (final cookie in await saved()) cookie.name: cookie.value},
          {'a': 'new', 'b': 'other'},
        );
      },
    );

    test(
      'saves all visited app paths, restores isolation and expiry',
      () async {
        const paths = [
          '/gsapp/sys/wdkbapp/',
          '/gsapp/sys/zjglappxmu/',
          '/jwapp/sys/xywccx/',
          '/jwapp/sys/cjcx/',
          '/jwapp/sys/ksap/',
        ];
        final first = session();
        await first.jar.saveFromResponse(AcademicSession.jw, [
          Cookie('root', 'fixture')..path = '/',
        ]);
        for (var i = 0; i < paths.length; i++) {
          adapter.responseCookies[paths[i]] = [
            'session=app$i; Path=${paths[i]}; Max-Age=3600; HttpOnly',
          ];
          await first.hop('GET', AcademicSession.jw.resolve(paths[i]));
        }
        await first.persist(7);
        expect(await saved(), hasLength(6));
        expect(
          (await saved())
              .where((c) => c.name == 'session')
              .every((c) => c.expires != null),
          isTrue,
        );

        adapter.responseCookies.clear();
        final restored = session();
        await restored.connect(7, applicationId: 'zjglappxmu');
        for (var i = 0; i < paths.length; i++) {
          final cookies = await restored.jar.loadForRequest(
            AcademicSession.jw.resolve(paths[i]),
          );
          expect(
            cookies.where((c) => c.name == 'session').single.value,
            'app$i',
          );
          expect(cookies.any((c) => c.name == 'root'), isTrue);
        }
        expect(
          (await restored.jar.loadForRequest(
            AcademicSession.jw,
          )).map((c) => c.name),
          ['root'],
        );
        await restored.persist(7);
        expect(await saved(), hasLength(6));
      },
    );

    test(
      'merges unvisited slots, replaces matching keys, filters expired cookies',
      () async {
        const taPath = '/gsapp/sys/zjglappxmu/';
        const progressPath = '/jwapp/sys/xywccx/';
        final active = session();
        await active.connect(7, applicationId: 'zjglappxmu');
        final future = DateTime.now().add(const Duration(days: 1));
        await store.write(
          AcademicSession.credentialKey(7),
          jsonEncode({
            AcademicSession.jw.host: encodeCookies([
              Cookie('session', 'old-ta')..path = taPath,
              Cookie('session', 'progress')
                ..path = progressPath
                ..expires = future,
              Cookie('expired', 'fixture')
                ..path = '/unvisited/'
                ..expires = DateTime.utc(2000),
            ]),
          }),
        );
        await active.jar.saveFromResponse(AcademicSession.jw.resolve(taPath), [
          Cookie('session', 'new-ta')..path = taPath,
          Cookie('expired', 'fixture')
            ..path = taPath
            ..secure = true
            ..expires = DateTime.utc(2000),
        ]);
        await active.persist(7);
        final cookies = await saved();
        expect(cookies, hasLength(2));
        expect(cookies.singleWhere((c) => c.path == taPath).value, 'new-ta');
        expect(
          cookies.singleWhere((c) => c.path == progressPath).expires,
          future.toUtc(),
        );

        final next = session();
        await next.connect(7, applicationId: 'xywccx');
        await next.jar.saveFromResponse(
          AcademicSession.jw.resolve(progressPath),
          [Cookie('session', 'new-progress')..path = progressPath],
        );
        await next.persist(7);
        expect(
          (await saved()).singleWhere((c) => c.path == taPath).value,
          'new-ta',
        );
        expect(
          (await saved()).singleWhere((c) => c.path == progressPath).value,
          'new-progress',
        );
      },
    );

    test(
      'deleted cookies are not resurrected and switched identity cannot persist',
      () async {
        const path = '/gsapp/sys/zjglappxmu/';
        await store.write(
          AcademicSession.credentialKey(7),
          jsonEncode({
            AcademicSession.jw.host: encodeCookies([
              Cookie('session', 'fixture')..path = path,
            ]),
          }),
        );
        final active = session();
        await active.connect(7, applicationId: 'zjglappxmu');
        await active.jar.saveFromResponse(AcademicSession.jw.resolve(path), [
          Cookie('session', '')
            ..path = path
            ..maxAge = 0,
        ]);
        await active.persist(7);
        expect(await saved(), isEmpty);
        await store.write(SecureStore.keyUserId, '8');
        await expectLater(active.persist(7), throwsStateError);
      },
    );
  });
}
