import 'package:shared_preferences/shared_preferences.dart';
import 'dart:async';
import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:xmu_hub/core/cache/cache_invalidation.dart';
import 'package:xmu_hub/core/cache/cache_registry.dart';
import 'package:xmu_hub/features/notices/notice_client.dart';
import 'package:xmu_hub/features/notices/notice_models.dart';
import 'package:xmu_hub/features/notices/notice_providers.dart';
import 'package:xmu_hub/features/notices/notice_sources.dart';

class _StubAdapter implements HttpClientAdapter {
  _StubAdapter(this.responses);

  final Map<String, String> responses;
  final requests = <RequestOptions>[];
  int status = 200;
  Map<String, List<String>> responseHeaders = {};
  bool closed = false;

  @override
  void close({bool force = false}) {
    closed = true;
  }

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<List<int>>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    requests.add(options);
    final body = responses[options.uri.toString()];
    if (body == null) {
      return ResponseBody.fromString('Not Found', 404);
    }
    return ResponseBody.fromBytes(
      utf8.encode(body),
      status,
      headers: <String, List<String>>{
        ...responseHeaders,
        Headers.contentTypeHeader: <String>['text/html; charset=utf-8'],
      },
    );
  }
}

class _BodyClient extends CampusNoticeClient {
  final calls = <String>[];
  Completer<String>? pending;

  @override
  Future<String> fetchNoticeBody(Uri url) async {
    calls.add(url.toString());
    return pending?.future ?? Future.value('body $url');
  }
}

class _DelayedNoticeClient extends CampusNoticeClient {
  final gates = <String, Completer<List<CampusNoticeItem>>>{};
  final calls = <String>[];
  @override
  Future<NoticeListSnapshot> fetchNoticeList(
    NoticeSource source, {
    int limit = 30,
    NoticeListSnapshot? cached,
  }) {
    calls.add(source.id);
    return gates
        .putIfAbsent(source.id, Completer<List<CampusNoticeItem>>.new)
        .future
        .then(NoticeListSnapshot.new);
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const item = CampusNoticeItem(
    id: 'jwc_1',
    sourceId: 'jwc',
    sourceTitle: '教务处',
    title: '选课公告',
    url: 'https://jwc.xmu.edu.cn/info/1001/1234.htm',
  );

  test('first successful source renders before a slow sibling fails', () async {
    SharedPreferences.setMockInitialValues({});
    final client = _DelayedNoticeClient();
    final c = ProviderContainer(
      overrides: [
        campusNoticeClientProvider.overrideWithValue(client),
        defaultNoticeSourcesProvider.overrideWithValue({'jwc', 'gs'}),
      ],
    );
    addTearDown(c.dispose);
    final refresh = c
        .read(campusNoticesProvider.notifier)
        .refresh(manual: false);
    await Future<void>.delayed(Duration.zero);
    client.gates['jwc']!.complete([item]);
    await Future<void>.delayed(Duration.zero);
    final partial = c.read(campusNoticesProvider);
    expect(partial.items.single.id, item.id);
    expect(partial.loading, isFalse);
    expect(partial.refreshing, isTrue);
    client.gates['gs']!.completeError(TimeoutException('offline'));
    expect(await refresh, NoticeRefreshOutcome.partialFailure);
    expect(c.read(campusNoticesProvider).items.single.id, item.id);
    expect(c.read(campusNoticesProvider).sourceErrors.keys, ['gs']);
  });

  test(
    '304 reuses a disk snapshot after restart and renews its freshness',
    () async {
      final source = noticeSourceById('jwc')!;
      final now = DateTime(2026, 7, 1, 12);
      SharedPreferences.setMockInitialValues({
        noticeSourceCacheKey('jwc'): jsonEncode({
          'url': source.listUrl,
          'items': [item.toJson()],
          'etag': '"v1"',
          'fetchedAt': now.subtract(const Duration(hours: 1)).toIso8601String(),
        }),
      });
      final adapter = _StubAdapter({source.listUrl: ''})..status = 304;
      final client = CampusNoticeClient(
        dio: Dio()..httpClientAdapter = adapter,
      );
      ProviderContainer create() => ProviderContainer(
        overrides: [
          campusNoticeClockProvider.overrideWithValue(() => now),
          campusNoticeClientProvider.overrideWithValue(client),
          defaultNoticeSourcesProvider.overrideWithValue({'jwc'}),
        ],
      );
      final c = create();
      final done = Completer<void>();
      c.listen(campusNoticesProvider, (_, next) {
        if (!next.refreshing && next.lastFetchedAt == now && !done.isCompleted) {
          done.complete();
        }
      });
      await done.future.timeout(const Duration(seconds: 3));
      expect(adapter.requests.single.headers['If-None-Match'], '"v1"');
      expect(c.read(campusNoticesProvider).items.single.title, item.title);
      c.dispose();
      final next = create();
      addTearDown(next.dispose);
      next.read(campusNoticesProvider);
      await Future<void>.delayed(Duration.zero);
      expect(next.read(campusNoticesProvider).lastFetchedAt, now);
      expect(next.read(campusNoticesProvider).items.single.id, item.id);
      expect(adapter.requests, hasLength(1));
    },
  );

  test('Last-Modified fallback, changed 200, and invalid responses', () async {
    final source = noticeSourceById('jwc')!;
    const date = 'Mon, 02 Mar 2026 12:00:00 GMT';
    final adapter =
        _StubAdapter({
            source.listUrl:
                '<li><a href="/info/1001/1010.htm">教务通知更新</a> 2026-03-04</li>',
          })
          ..responseHeaders = {
            'etag': ['"v2"'],
          };
    final client = CampusNoticeClient(dio: Dio()..httpClientAdapter = adapter);
    final fresh = await client.fetchNoticeList(
      source,
      cached: const NoticeListSnapshot([item], lastModified: date),
    );
    expect(adapter.requests.single.headers['If-Modified-Since'], date);
    expect(fresh.etag, '"v2"');
    expect(fresh.lastModified, isNull);
    expect(fresh.items.single.title, '教务通知更新');
    adapter.responses[source.listUrl] = '<html>gateway unavailable</html>';
    await expectLater(
      client.fetchNoticeList(source, cached: fresh),
      throwsFormatException,
    );
    adapter.status = 304;
    await expectLater(
      client.fetchNoticeList(source),
      throwsA(isA<DioException>()),
    );
  });

  test('corrupt snapshot cannot supply validators to a cold request', () async {
    final source = noticeSourceById('jwc')!;
    SharedPreferences.setMockInitialValues({
      noticeSourceCacheKey(source.id): jsonEncode({
        'items': [{}],
        'etag': '"orphan"',
        'fetchedAt': DateTime.now().toIso8601String(),
      }),
    });
    final adapter = _StubAdapter({
      source.listUrl:
          '<li><a href="/info/1001/1010.htm">教务通知更新</a> 2026-03-04</li>',
    });
    final c = ProviderContainer(
      overrides: [
        campusNoticeClientProvider.overrideWithValue(
          CampusNoticeClient(dio: Dio()..httpClientAdapter = adapter),
        ),
        defaultNoticeSourcesProvider.overrideWithValue({'jwc'}),
      ],
    );
    addTearDown(c.dispose);
    c.read(campusNoticesProvider);
    await Future<void>.delayed(Duration.zero);
    await c.read(campusNoticesProvider.notifier).refresh(manual: false);
    expect(
      adapter.requests.first.headers.containsKey('If-None-Match'),
      isFalse,
    );
    expect(c.read(campusNoticesProvider).items.single.title, '教务通知更新');
  });
  test('latest generation publishes the shared source flight once', () async {
    SharedPreferences.setMockInitialValues({});
    final client = _DelayedNoticeClient();
    final c = ProviderContainer(
      overrides: [
        campusNoticeClientProvider.overrideWithValue(client),
        defaultNoticeSourcesProvider.overrideWithValue({'jwc'}),
      ],
    );
    addTearDown(c.dispose);
    final sub = c.listen(campusNoticesProvider, (_, _) {});
    addTearDown(sub.close);
    await Future<void>.delayed(Duration.zero);
    final refresh = c
        .read(campusNoticesProvider.notifier)
        .refresh(manual: false);
    await Future<void>.delayed(Duration.zero);
    expect(client.calls, ['jwc']);
    client.gates['jwc']!.complete([
      const CampusNoticeItem(
        id: 'current',
        sourceId: 'jwc',
        sourceTitle: '教务处',
        title: 'current',
        url: 'https://jwc.xmu.edu.cn/current',
      ),
    ]);
    await refresh;
    expect(c.read(campusNoticesProvider).items.single.id, 'current');
    final prefs = await SharedPreferences.getInstance();
    expect(
      jsonDecode(
        prefs.getString(noticeSourceCacheKey('jwc'))!,
      )['items'][0]['id'],
      'current',
    );
  });
  test(
    'source flights coalesce and unsubscribed late responses never enter cache',
    () async {
      SharedPreferences.setMockInitialValues({});
      final client = _DelayedNoticeClient();
      final c = ProviderContainer(
        overrides: [
          campusNoticeClientProvider.overrideWithValue(client),
          defaultNoticeSourcesProvider.overrideWithValue({'jwc'}),
        ],
      );
      addTearDown(c.dispose);
      final sub = c.listen(campusNoticesProvider, (_, _) {});
      addTearDown(sub.close);
      await Future<void>.delayed(Duration.zero);
      final refresh = c
          .read(campusNoticesProvider.notifier)
          .refresh(manual: false);
      await Future<void>.delayed(Duration.zero);
      expect(client.calls, ['jwc']);
      await c.read(noticeSubscribedSourcesProvider.notifier).setSources({'gs'});
      await Future<void>.delayed(Duration.zero);
      client.gates['jwc']!.complete([
        const CampusNoticeItem(
          id: 'old',
          sourceId: 'jwc',
          sourceTitle: '教务处',
          title: 'obsolete',
          url: 'https://jwc.xmu.edu.cn/old',
        ),
      ]);
      client.gates['gs']!.complete([]);
      await refresh;
      await Future<void>.delayed(Duration.zero);
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getString(noticeSourceCacheKey('jwc')), isNull);
      expect(c.read(campusNoticesProvider).items, isEmpty);
      // Re-subscribe: discarded in-memory source must require a new fetch.
      client.gates['jwc'] = Completer<List<CampusNoticeItem>>();
      await c.read(noticeSubscribedSourcesProvider.notifier).setSources({
        'jwc',
      });
      await Future<void>.delayed(Duration.zero);
      expect(client.calls.where((id) => id == 'jwc'), hasLength(2));
      client.gates['jwc']!.complete([]);
      await Future<void>.delayed(Duration.zero);
    },
  );
  group('notice resource boundaries', () {
    test('close and provider disposal close internally owned Dio', () async {
      final owned = CampusNoticeClient();
      owned.close();
      await expectLater(
        owned.fetchNoticeBody(Uri.parse('https://example.test/a')),
        throwsA(
          isA<DioException>().having(
            (e) => e.message,
            'message',
            contains('after it was closed'),
          ),
        ),
      );
      final container = ProviderContainer();
      final provided = container.read(campusNoticeClientProvider);
      container.dispose();
      await expectLater(
        provided.fetchNoticeBody(Uri.parse('https://example.test/a')),
        throwsA(
          isA<DioException>().having(
            (e) => e.message,
            'message',
            contains('after it was closed'),
          ),
        ),
      );
    });

    test('close preserves injected Dio ownership and usability', () async {
      const url = 'https://example.test/a';
      final adapter = _StubAdapter({url: '<body>fixture article</body>'});
      final dio = Dio()..httpClientAdapter = adapter;
      addTearDown(dio.close);
      final client = CampusNoticeClient(dio: dio);
      client.close();
      expect(adapter.closed, isFalse);
      expect(
        await client.fetchNoticeBody(Uri.parse(url)),
        contains('fixture article'),
      );
    });

    test('body cache retains 40 most recently used entries', () async {
      final client = _BodyClient();
      addTearDown(client.close);
      final container = ProviderContainer(
        overrides: [campusNoticeClientProvider.overrideWithValue(client)],
      );
      addTearDown(container.dispose);
      Future<String> load(int index) async {
        final provider = noticeBodyProvider('https://example.test/$index');
        final body = await container.read(provider.future);
        container.invalidate(provider);
        return body;
      }

      for (var i = 0; i < 40; i++) {
        await load(i);
      }
      await load(0); // Touch the oldest entry before inserting the 41st.
      expect(client.calls, hasLength(40));
      await load(40);
      await load(0);
      expect(client.calls, hasLength(41));
      await load(1);
      expect(client.calls, hasLength(42));
    });

    test(
      'domain and global invalidation clear bodies, unrelated domains preserve them',
      () async {
        final client = _BodyClient();
        addTearDown(client.close);
        final container = ProviderContainer(
          overrides: [campusNoticeClientProvider.overrideWithValue(client)],
        );
        addTearDown(container.dispose);
        final provider = noticeBodyProvider('https://example.test/a');
        Future<void> load() async {
          await container.read(provider.future);
          container.invalidate(provider);
        }

        final bus = container.read(cacheInvalidationBusProvider);
        await load();
        bus.emit(
          const CacheInvalidationEvent(domains: {CacheDomain.studyResources}),
        );
        await Future<void>.delayed(Duration.zero);
        await load();
        expect(client.calls, hasLength(1));
        for (final event in [
          const CacheInvalidationEvent(domains: {CacheDomain.campusNotices}),
          CacheInvalidationEvent.explicitClearAll(),
        ]) {
          bus.emit(event);
          await Future<void>.delayed(Duration.zero);
          await load();
        }
        expect(client.calls, hasLength(3));
      },
    );

    test(
      'clear during a fetch prevents the old response repopulating cache',
      () async {
        final client = _BodyClient()..pending = Completer<String>();
        addTearDown(client.close);
        final container = ProviderContainer(
          overrides: [campusNoticeClientProvider.overrideWithValue(client)],
        );
        addTearDown(container.dispose);
        final provider = noticeBodyProvider('https://example.test/a');
        final pending = container.read(provider.future);
        container
            .read(cacheInvalidationBusProvider)
            .emit(CacheInvalidationEvent.explicitClearAll());
        await Future<void>.delayed(Duration.zero);
        client.pending!.complete('old body');
        expect(await pending, 'old body');
        container.invalidate(provider);
        client.pending = null;
        expect(
          await container.read(provider.future),
          contains('body https://'),
        );
        expect(client.calls, hasLength(2));
      },
    );
  });

  group('CampusNoticeClient HTML list parsing & URL resolution', () {
    test('parses Boda-style <li> list, resolves relative URLs to https', () {
      final jwc = noticeSourceById('jwc')!;
      const html = '''
      <html>
        <head><script>var bad = '<a href="bad.htm">ignore</a>';</script></head>
        <body>
          <ul class="nav">
            <li><a href="index.htm">首页</a></li>
            <li><a href="javascript:void(0)">更多</a></li>
          </ul>
          <ul class="news_list">
            <li>
              <a href="info/1002/8891.htm" title="关于2026-2027学年春季学期本科生选课与评教的通知">关于2026-2027学年春季学期本科生选课...</a>
              <span class="date">2026-11-28</span>
            </li>
            <li>
              <a href="../info/1002/8890.htm">关于期末考试缓考申请截止时间的提醒</a>
              <span>2026/11/25</span>
            </li>
            <li>
              <a href="http://jwc.xmu.edu.cn/info/1002/8889.htm">2026年本科生转专业工作安排</a>
              <span>2026.11.20</span>
            </li>
          </ul>
        </body>
      </html>
      ''';

      final items = CampusNoticeClient.parseNoticeListHtml(html, jwc);
      expect(items, hasLength(3));

      expect(items[0].title, '关于2026-2027学年春季学期本科生选课与评教的通知');
      expect(items[0].url, 'https://jwc.xmu.edu.cn/info/1002/8891.htm');
      expect(items[0].formattedDate, '2026-11-28');
      expect(items[0].tags, containsAll(<String>['评教', '选课']));

      expect(items[1].url, 'https://jwc.xmu.edu.cn/info/1002/8890.htm');
      expect(items[1].formattedDate, '2026-11-25');
      expect(items[1].tags, containsAll(<String>['考试', '截止']));

      expect(items[2].url, 'https://jwc.xmu.edu.cn/info/1002/8889.htm');
      expect(items[2].formattedDate, '2026-11-20');
      expect(items[2].tags, contains('选课'));
    });

    test('parses Nanda-Star table <tr> list cleanly', () {
      final info = noticeSourceById('informatics')!;
      const html = '''
      <table>
        <tr>
          <td><a href="/info/1010/3201.htm">信息学院关于研究生学位论文开题答辩安排的通知</a></td>
          <td>2026-11-29</td>
        </tr>
        <tr>
          <td><a href="info/1010/3199.htm">信息学院寒假离留校登记通知</a></td>
          <td>2026-11-22</td>
        </tr>
      </table>
      ''';

      final items = CampusNoticeClient.parseNoticeListHtml(html, info);
      expect(items, hasLength(2));
      expect(
        items.first.url,
        'https://informatics.xmu.edu.cn/info/1010/3201.htm',
      );
      expect(items.first.tags, contains('开题'));
      expect(items.last.tags, contains('离留校'));
    });

    test('rejects unsafe or non-HTTP links in resolveNoticeUrl', () {
      expect(
        CampusNoticeClient.resolveNoticeUrl(
          'javascript:alert(1)',
          'https://jwc.xmu.edu.cn/',
        ),
        isNull,
      );
      expect(
        CampusNoticeClient.resolveNoticeUrl('#top', 'https://jwc.xmu.edu.cn/'),
        isNull,
      );
      expect(
        CampusNoticeClient.resolveNoticeUrl(
          'http://gs.xmu.edu.cn/info/1/2.htm',
          'https://gs.xmu.edu.cn/',
        ),
        'https://gs.xmu.edu.cn/info/1/2.htm',
      );
    });
  });

  group('CampusNoticeClient body extraction via injected Dio', () {
    test(
      'strips scripts, styles, and tags while preserving readable paragraphs',
      () async {
        const articleUrl = 'https://jwc.xmu.edu.cn/info/1002/8891.htm';
        const html = '''
      <!DOCTYPE html>
      <html>
        <head>
          <style>.hidden { display: none; }</style>
          <script>window.alert("xss");</script>
        </head>
        <body>
          <div class="header">导航栏</div>
          <div id="vsb_content" class="v_news_content">
            <p>各学院、各位同学：</p>
            <p>本学期学生评教与下学期选课将于&nbsp;2026年12月1日启动。</p>
            <script>console.log("strip me");</script>
            <p>请在截止日期前登录教务系统完成确认。</p>
          </div>
        </body>
      </html>
      ''';

        final dio = Dio()..httpClientAdapter = _StubAdapter({articleUrl: html});
        final client = CampusNoticeClient(dio: dio);

        final text = await client.fetchNoticeBody(Uri.parse(articleUrl));
        expect(text, contains('各学院、各位同学：'));
        expect(text, contains('2026年12月1日启动'));
        expect(text, contains('请在截止日期前登录教务系统完成确认。'));
        expect(text, isNot(contains('<script')));
        expect(text, isNot(contains('window.alert')));
        expect(text, isNot(contains('strip me')));
        expect(text, isNot(contains('<p>')));
      },
    );
  });

  group('extractNoticeTags & defaultSubscribedSourceIds', () {
    test('extracts all high-signal campus keywords', () {
      expect(extractNoticeTags('2026年本科生国家奖学金评审通知'), contains('奖学金'));
      expect(extractNoticeTags('关于大学生医保参保缴费及报销指南'), contains('医保'));
      expect(extractNoticeTags('博士生开题与中期考核安排'), contains('开题'));
      expect(extractNoticeTags('寒假离留校去向填报截止提醒'), containsAll(['离留校', '截止']));
      expect(extractNoticeTags('普通校园讲座预告'), isEmpty);
    });

    test(
      'matches undergraduate and graduate default subscriptions with college',
      () {
        final undergradInfo = defaultSubscribedSourceIds(
          college: '信息学院',
          studentLevel: '本科生',
        );
        expect(
          undergradInfo,
          containsAll(<String>['jwc', 'xsc', 'informatics']),
        );
        expect(undergradInfo, isNot(contains('gs')));

        final gradEcon = defaultSubscribedSourceIds(
          college: '王亚南经济研究院',
          studentLevel: '硕士研究生',
        );
        expect(gradEcon, containsAll(<String>['gs', 'xsc', 'soe']));
        expect(gradEcon, isNot(contains('jwc')));

        final unknown = defaultSubscribedSourceIds();
        expect(unknown, containsAll(<String>['jwc', 'gs', 'xsc']));
      },
    );
  });

  group('CampusNoticeClient malformed href resilience', () {
    test('skips malformed href without crashing notice list parsing', () {
      const source = NoticeSource(
        id: 'jwc',
        title: '教务处',
        category: NoticeSourceCategory.university,
        baseUrl: 'https://jwc.xmu.edu.cn/',
        listUrl: 'https://jwc.xmu.edu.cn/tzgg.htm',
      );
      expect(
        CampusNoticeClient.resolveNoticeUrl(
          'http://[invalid-host/path',
          source.baseUrl,
        ),
        isNull,
      );
      const html = '''
        <ul>
          <li><a href="http://[invalid-host/broken">损坏链接通知</a><span>2026-12-02</span></li>
          <li><a href="/info/1002/9999.htm">2026年期末考试安排通知</a><span>2026-12-01</span></li>
        </ul>
      ''';
      final items = CampusNoticeClient.parseNoticeListHtml(html, source);
      expect(items, hasLength(1));
      expect(items.single.title, '2026年期末考试安排通知');
      expect(items.single.url, 'https://jwc.xmu.edu.cn/info/1002/9999.htm');
    });
  });
}
