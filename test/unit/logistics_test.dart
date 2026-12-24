import 'package:xmu_hub/core/cache/cache_invalidation.dart';
import 'package:xmu_hub/core/cache/cache_registry.dart';
import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';
import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:xmu_hub/core/cache/remote_course_cache.dart';
import 'package:xmu_hub/core/network/rate_limiter.dart';
import 'package:xmu_hub/features/academic/academic_access.dart';
import 'package:xmu_hub/features/academic/academic_identity.dart';
import 'package:xmu_hub/features/browser/browser_session.dart';
import 'package:xmu_hub/features/logistics/logistics_client.dart';
import 'package:xmu_hub/features/logistics/logistics_provider.dart';
import '../fixtures/logistics_fixture.dart';

class _Adapter implements HttpClientAdapter {
  final calls = <RequestOptions>[];
  String account = 'fixture';
  ResponseBody? Function(RequestOptions)? customResponse;
  @override
  Future<ResponseBody> fetch(
    RequestOptions o,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    calls.add(o);
    final custom = customResponse?.call(o);
    if (custom != null) return custom;
    if (o.uri.host == 'ids.xmu.edu.cn') {
      return ResponseBody.fromString(
        '',
        302,
        headers: {
          'location': [
            'https://xdhq.xmu.edu.cn/account/login?userinfo=fixture',
          ],
        },
      );
    }
    final data = switch (o.uri.path) {
      '/api/auth/login/auto' => 'fixture-token',
      '/api/auth/user/info' => {'account': account},
      '/api/repair/oneNetPublish/myList' ||
      '/api/manager/systemPersonalWait/listMessage' => {'total': 0, 'rows': []},
      _ => throw StateError('Unexpected request: ${o.uri.path}'),
    };
    return ResponseBody.fromString(
      logisticsEncrypt(
        jsonEncode({'status': 'success', 'errorCode': 0, 'data': data}),
      ),
      200,
    );
  }

  @override
  void close({bool force = false}) {}
}

final _identity = StateProvider<BrowserIdentity>(
  (ref) => (ownerId: 1, userId: 1, assistId: null),
);
ProviderContainer _container(LogisticsFixtureClient Function() factory) =>
    ProviderContainer(
      overrides: [
        browserIdentityProvider.overrideWith((ref) => ref.watch(_identity)),
        academicIdentityResolverProvider.overrideWithValue(
          (uid) async => AcademicIdentity(
            username: 'fixture',
            isCurrent: () async => true,
          ),
        ),
        logisticsClientFactoryProvider.overrideWithValue(factory),
      ],
    );

class _HashLogisticsNotifier extends LogisticsNotifier {
  String? contentHash(LogisticsSnapshot value) => computeContentHash(value);
}

class _OrderedLogisticsClient extends LogisticsFixtureClient {
  _OrderedLogisticsClient() : super(total: 21);
  final requests = <({int page, Completer<Map<String, dynamic>> gate})>[];
  @override
  Future<Map<String, dynamic>> repairs(int page) {
    final gate = Completer<Map<String, dynamic>>();
    requests.add((page: page, gate: gate));
    return gate.future;
  }
}

Map<String, dynamic> _page(int page, {bool changed = false}) => {
  'total': 21,
  'rows': [
    for (var i = (page - 1) * 20; i < page * 20 && i < 21; i++)
      {...logisticsRepairFixture(i), if (changed) 'ifCommont': '1'},
  ],
};

Future<void> _until(bool Function() done) async {
  for (var i = 0; i < 100 && !done(); i++) {
    await Future<void>.delayed(Duration.zero);
  }
  expect(done(), isTrue);
}

void main() {
  for (final oldFirst in [false, true]) {
    test(
      'refresh supersedes old pagination, old finishes first=$oldFirst',
      () async {
        final client = _OrderedLogisticsClient();
        final c = _container(() => client);
        addTearDown(c.dispose);
        final sub = c.listen(logisticsProvider, (_, _) {});
        addTearDown(sub.close);
        final initial = c.read(logisticsProvider.future);
        await _until(() => client.requests.length == 1);
        client.requests[0].gate.complete(_page(1));
        await initial;
        final notifier = c.read(logisticsProvider.notifier);
        final more = notifier.refresh(more: true);
        await _until(() => client.requests.length == 2);
        final refresh = notifier.refresh(afterMutation: true);
        await _until(() => client.requests.length == 3);
        if (oldFirst) {
          client.requests[1].gate.complete(_page(2));
          await more;
        }
        client.requests[2].gate.complete(_page(1, changed: true));
        await refresh;
        if (!oldFirst) {
          client.requests[1].gate.complete(_page(2));
          await more;
        }
        expect(c.read(logisticsProvider).requireValue.page, 1);
        expect(
          c.read(logisticsProvider).requireValue.repairs.first.evaluated,
          isTrue,
        );
        final appended = notifier.refresh(more: true);
        await _until(() => client.requests.length == 4);
        client.requests[3].gate.complete(_page(2, changed: true));
        await appended;
        expect(c.read(logisticsProvider).requireValue.repairs, hasLength(21));
        final prefs = await SharedPreferences.getInstance();
        expect(jsonDecode(prefs.getString('logistics_v1_1_1')!)['page'], 2);
      c.read(cacheInvalidationBusProvider).emit(CacheInvalidationEvent.logisticsMutated());
      await _until(() => client.requests.length == 5);
      client.requests[4].gate.complete(_page(1));
      await _until(() => !notifier.updating);
      expect(c.read(logisticsProvider).requireValue.page, 1);
      },
    );
  }

  test(
    'pagination started during refresh appends to the refreshed homepage',
    () async {
      final client = _OrderedLogisticsClient();
      final c = _container(() => client);
      addTearDown(c.dispose);
      final sub = c.listen(logisticsProvider, (_, _) {});
      addTearDown(sub.close);
      final initial = c.read(logisticsProvider.future);
      await _until(() => client.requests.length == 1);
      client.requests[0].gate.complete(_page(1));
      await initial;
      final notifier = c.read(logisticsProvider.notifier);
      final refresh = notifier.refresh(afterMutation: true);
      final more = notifier.refresh(more: true);
      await _until(() => client.requests.length == 2);
      expect(client.requests.length, 2);
      client.requests[1].gate.complete(_page(1, changed: true));
      await refresh;
      await _until(() => client.requests.length == 3);
      client.requests[2].gate.complete(_page(2));
      await more;
      expect(c.read(logisticsProvider).requireValue.page, 2);
      expect(c.read(logisticsProvider).requireValue.repairs, hasLength(21));
      expect(
        c.read(logisticsProvider).requireValue.repairs.first.evaluated,
        isTrue,
      );
    },
  );

  test(
    'business state changes reset unchanged streak; timestamps do not',
    () async {
      final client = _OrderedLogisticsClient();
      final c = _container(() => client);
      addTearDown(c.dispose);
      final sub = c.listen(logisticsProvider, (_, _) {});
      addTearDown(sub.close);
      final initial = c.read(logisticsProvider.future);
      await _until(() => client.requests.length == 1);
      client.requests[0].gate.complete(_page(1));
      await initial;
      final notifier = c.read(logisticsProvider.notifier);
      final value = c.read(logisticsProvider).requireValue;
      final hash = _HashLogisticsNotifier().contentHash(value);
      LogisticsSnapshot variant(
        Map<String, dynamic> repair, {
        int read = 0,
        String time = 'later',
      }) => LogisticsSnapshot(
        repairs: [LogisticsRepair(repair), ...value.repairs.skip(1)],
        messages: [
          LogisticsMessage({
            ...value.messages.first.toJson(),
            'status': read,
            'sendTime': time,
          }),
        ],
        total: value.total,
        page: value.page,
        fetchedAt: DateTime(2030),
      );
      final row = value.repairs.first.toJson();
      expect(
        _HashLogisticsNotifier().contentHash(
          variant({...row, 'ifCommont': '1'}),
        ),
        isNot(hash),
      );
      expect(
        _HashLogisticsNotifier().contentHash(
          variant({...row, 'ifComplete': '0'}),
        ),
        isNot(hash),
      );
      expect(
        _HashLogisticsNotifier().contentHash(
          variant({
            ...row,
            'logs': [
              {'statusName': '派工', 'content': 'new'},
            ],
          }),
        ),
        isNot(hash),
      );
      expect(
        _HashLogisticsNotifier().contentHash(variant(row, read: 1)),
        isNot(hash),
      );
      expect(
        _HashLogisticsNotifier().contentHash(
          variant({
            ...row,
            'logs': [
              for (final log in value.repairs.first.logs)
                {...log.toJson(), 'createTime': 'later'},
            ],
          }),
        ),
        hash,
      );
      final runtime = c
          .read(cacheTelemetryProvider)
          .runtimeStateFor(CacheDomain.logistics, ownerId: 1, userId: 1);
      runtime.unchangedStreak = 2;
      final refreshed = notifier.refresh(afterMutation: true);
      await _until(() => client.requests.length == 2);
      client.requests[1].gate.complete(_page(1, changed: true));
      await refreshed;
      expect(runtime.unchangedStreak, 0);
    },
  );
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => SharedPreferences.setMockInitialValues({}));
  test('official AES response vector and damaged envelope', () {
    // Independent Node crypto AES/CBC/PKCS7 vector.
    const encoded =
        'KCZ+7o41+kywq/8vTPqM4n2Y5/W7Lr9uSPXTBA4DB/zhAJe3tBUNCfWO041drWM1PZ7v6ja+0TdwhdvJVNFHgg==';
    expect(logisticsDecode(encoded)['data'], {'total': 0, 'rows': []});
    expect(() => logisticsDecode('broken'), throwsFormatException);
    expect(
      () => LogisticsRepair({...logisticsRepairFixture(1), 'id': ''}),
      throwsFormatException,
    );
  });
  test(
    'CAS callback, auth headers and current-account check precede business reads',
    () async {
      final adapter = _Adapter();
      final client = LogisticsClient(
        dio: Dio()..httpClientAdapter = adapter,
        limiter: RateLimiter(minInterval: Duration.zero),
      );
      await client.connect(username: 'fixture');
      expect(await client.repairs(1), {'total': 0, 'rows': []});
      expect(await client.messages(), {'total': 0, 'rows': []});
      expect(adapter.calls.length, 5);
      expect(adapter.calls.last.headers['TokenKey'], 'fixture-token');
      expect(adapter.calls.last.headers.containsKey('Authorization'), isFalse);
      adapter.account = 'other-account';
      final other = LogisticsClient(
        dio: Dio()..httpClientAdapter = adapter,
        limiter: RateLimiter(minInterval: Duration.zero),
      );
      await expectLater(
        other.connect(username: 'fixture'),
        throwsFormatException,
      );
      expect(adapter.calls.last.uri.path, '/api/auth/user/info');
    },
  );
  for (final total in [0, 21, 111]) {
    test(
      'batch pagination $total never requests individual repair details',
      () async {
        final client = LogisticsFixtureClient(total: total);
        final container = _container(() => client);
        addTearDown(container.dispose);
        final sub = container.listen(logisticsProvider, (_, _) {});
        addTearDown(sub.close);
        await container.read(logisticsProvider.future);
        final notifier = container.read(logisticsProvider.notifier);
        while (container.read(logisticsProvider).requireValue.repairs.length <
            total) {
          await notifier.refresh(more: true);
        }
        expect(
          container.read(logisticsProvider).requireValue.repairs.length,
          total,
        );
        expect(client.pages, [
          for (var i = 1; i <= (total == 0 ? 1 : (total / 20).ceil()); i++) i,
        ]);
        expect(client.messageRequests, 1);
      },
    );
  }
  test(
    'failed update preserves cache time and does not replace existing data',
    () async {
      final identity = (ownerId: 1, userId: 1, assistId: null);
      final stamp = DateTime.now();
      final cached = LogisticsSnapshot(
        repairs: [LogisticsRepair(logisticsRepairFixture(0))],
        messages: [],
        total: 1,
        page: 1,
        fetchedAt: stamp,
      );
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(
        logisticsCacheKey(identity),
        jsonEncode(cached.toJson()),
      );
      final client = LogisticsFixtureClient()..fail = true;
      final container = _container(() => client);
      addTearDown(container.dispose);
      final sub = container.listen(logisticsProvider, (_, _) {});
      addTearDown(sub.close);
      await container.read(logisticsProvider.future);
      expect(client.pages, isEmpty);
      await container.read(logisticsProvider.notifier).refresh();
      expect(container.read(logisticsProvider).requireValue.fetchedAt, stamp);
      expect(container.read(logisticsProvider.notifier).warning, '网络暂不可用');
      expect(
        jsonDecode(prefs.getString(logisticsCacheKey(identity))!)['fetchedAt'],
        stamp.toIso8601String(),
      );
      await clearRemoteCourseCache();
      expect(prefs.getString(logisticsCacheKey(identity)), isNull);
    },
  );
  test(
    'in-flight previous identity cannot populate the next identity or its disk cache',
    () async {
      final delayed = LogisticsFixtureClient()..pending = Completer<void>();
      final next = LogisticsFixtureClient(total: 0);
      var count = 0;
      final container = _container(() => count++ == 0 ? delayed : next);
      addTearDown(container.dispose);
      final sub = container.listen(logisticsProvider, (_, _) {});
      addTearDown(sub.close);
      final old = container.read(logisticsProvider.future);
      while (delayed.pages.isEmpty) {
        await Future<void>.delayed(Duration.zero);
      }
      container.read(_identity.notifier).state = (
        ownerId: 1,
        userId: 2,
        assistId: 2,
      );
      final newer = container.read(logisticsProvider.future);
      delayed.pending!.complete();
      expect((await old).repairs, isEmpty);
      expect((await newer).repairs, isEmpty);
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getString('logistics_v1_1_1'), isNull);
      expect(container.read(logisticsProvider).requireValue.total, 0);
    },
  );
  test(
    'last repair location persists only confirmed writes, is isolated and clears with cache',
    () async {
      final client = LogisticsFixtureClient(total: 0);
      final container = _container(() => client);
      addTearDown(container.dispose);
      final sub = container.listen(logisticsProvider, (_, _) {});
      addTearDown(sub.close);
      await container.read(logisticsProvider.future);
      final notifier = container.read(logisticsProvider.notifier);
      expect(await notifier.lastRepairLocation(), isNull);
      final form = {
        'areaId': 'building',
        'areaName': '翔安校区/测试楼',
        'address': '101室',
        'content': 'private content',
        'repairUserMobile': '13800000000',
      };
      await notifier.submitRepair(form);
      expect((await notifier.lastRepairLocation())?.address, '101室');
      final prefs = await SharedPreferences.getInstance();
      final key = logisticsLastLocationKey((
        ownerId: 1,
        userId: 1,
        assistId: null,
      ));
      final saved = prefs.getString(key)!;
      expect(jsonDecode(saved), {
        'areaId': 'building',
        'areaName': '翔安校区/测试楼',
        'address': '101室',
      });
      client.submission = Completer<void>();
      final uncertain = notifier.submitRepair({...form, 'address': '202室'});
      final assertion = expectLater(
        uncertain,
        throwsA(isA<LogisticsWriteUncertain>()),
      );
      await Future<void>.delayed(Duration.zero);
      client.submission!.completeError(const LogisticsWriteUncertain());
      await assertion;
      expect(prefs.getString(key), saved);
      container.read(_identity.notifier).state = (
        ownerId: 1,
        userId: 2,
        assistId: 2,
      );
      await container.read(logisticsProvider.future);
      expect(
        await container.read(logisticsProvider.notifier).lastRepairLocation(),
        isNull,
      );
      expect(prefs.getString(key), saved);
      await clearRemoteCourseCache();
      expect(prefs.getString(key), isNull);
    },
  );
  test(
    'reuse can read the first existing personal repair without detail requests',
    () async {
      final client = LogisticsFixtureClient();
      final container = _container(() => client);
      addTearDown(container.dispose);
      final sub = container.listen(logisticsProvider, (_, _) {});
      addTearDown(sub.close);
      await container.read(logisticsProvider.future);
      final location = await container
          .read(logisticsProvider.notifier)
          .lastRepairLocation();
      expect(location?.areaId, 'building');
      expect(location?.address, '测试楼101');
      expect(client.pages, [1]);
      expect(client.messageRequests, 1);
    },
  );
  test(
    '3xx redirect and HTML login responses clear token and trigger reconnect; non-200 write is uncertain',
    () async {
      final adapter = _Adapter();
      final client = LogisticsClient(
        dio: Dio()..httpClientAdapter = adapter,
        limiter: RateLimiter(minInterval: Duration.zero),
      );
      addTearDown(client.dio.close);
      await client.connect(username: 'fixture');

      // 302 redirect clears _token so next connect() re-authenticates.
      adapter.customResponse = (o) => o.uri.path == '/api/repair/oneNetPublish/myList'
          ? ResponseBody.fromString(
              '',
              302,
              headers: {
                'location': ['https://ids.xmu.edu.cn/authserver/login'],
              },
            )
          : null;
      await expectLater(client.repairs(1), throwsFormatException);
      adapter.customResponse = null;
      final before302Reconnect = adapter.calls.length;
      await client.connect(username: 'fixture');
      expect(
        adapter.calls.skip(before302Reconnect).map((c) => c.uri.path),
        contains('/api/auth/login/auto'),
      );

      // HTTP 200 HTML login page clears _token so next connect() re-authenticates.
      adapter.customResponse = (o) => o.uri.path == '/api/repair/oneNetPublish/myList'
          ? ResponseBody.fromString(
              '<!doctype html><html><title>统一身份认证</title><input id="pwdEncryptSalt" value="x"></html>',
              200,
              headers: {
                Headers.contentTypeHeader: ['text/html; charset=utf-8'],
              },
            )
          : null;
      await expectLater(client.repairs(1), throwsFormatException);
      adapter.customResponse = null;
      final beforeHtmlReconnect = adapter.calls.length;
      await client.connect(username: 'fixture');
      expect(
        adapter.calls.skip(beforeHtmlReconnect).map((c) => c.uri.path),
        contains('/api/auth/login/auto'),
      );

      // Non-200 response on a write throws LogisticsWriteUncertain.
      adapter.customResponse = (o) =>
          o.uri.path == '/api/manager/systemPersonalWait/statusMessage'
          ? ResponseBody.fromString('not found', 404)
          : null;
      await expectLater(
        client.markMessageRead('msg-1'),
        throwsA(isA<LogisticsWriteUncertain>()),
      );
    },
  );
}
