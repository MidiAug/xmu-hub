import 'dart:convert';
import 'dart:typed_data';

import 'package:cookie_jar/cookie_jar.dart';
import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:xmu_hub/core/cache/cache_registry.dart';
import 'package:xmu_hub/core/network/rate_limiter.dart';
import 'package:xmu_hub/features/academic/academic_access.dart';
import 'package:xmu_hub/features/academic/academic_identity.dart';
import 'package:xmu_hub/features/browser/browser_session.dart';
import 'package:xmu_hub/features/finance/finance_providers.dart';

class _FakeAdapter implements HttpClientAdapter {
  _FakeAdapter(this.handler);

  final ResponseBody Function(RequestOptions options) handler;
  final List<Uri> requestedUris = [];

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    requestedUris.add(options.uri);
    return handler(options);
  }

  @override
  void close({bool force = false}) {}
}

ResponseBody _textResponse(
  String body, {
  int statusCode = 200,
  Map<String, List<String>>? headers,
}) => ResponseBody.fromBytes(
  Uint8List.fromList(utf8.encode(body)),
  statusCode,
  headers: {
    Headers.contentTypeHeader: ['text/html; charset=utf-8'],
    ...?headers,
  },
);

class _StubFinanceClient extends FinanceClient {
  _StubFinanceClient({required this.onFetch})
    : super(limiter: RateLimiter(minInterval: Duration.zero));

  final Future<FinanceSnapshot> Function() onFetch;
  int connectCalls = 0;
  int fetchCalls = 0;

  @override
  Future<void> connect({
    required String username,
    String? password,
    CookieJar? sso,
  }) async {
    connectCalls++;
  }

  @override
  Future<FinanceSnapshot> fetchSnapshot() async {
    fetchCalls++;
    return onFetch();
  }
}

void main() {
  group('Finance HTML parsers', () {
    test('parseFinanceCurrentFeesHtml parses non-empty arrears & entities', () {
      const html = '''
      <html><body>
        <table id="table_xm">
          <tr>
            <th>收费期间</th><th>收费项目</th><th>收费起始</th><th>收费终止</th>
            <th>收费状态</th><th>收费类型</th><th>应缴金额</th><th>实缴金额</th>
            <th>欠费金额</th><th>支付状态</th>
          </tr>
          <tr>
            <td>2026-2027学年</td>
            <td><span>本科学费 &amp; 培养费</span></td>
            <td>2026-09-01</td>
            <td>2026-09-30</td>
            <td>正常收费</td>
            <td>学宿费</td>
            <td>￥5,460.00</td>
            <td>￥0.00</td>
            <td>￥5,460.00</td>
            <td>未交清</td>
          </tr>
          <tr>
            <td>2025-2026学年</td>
            <td>住宿费</td>
            <td>2025-09-01</td>
            <td>2025-09-30</td>
            <td>正常收费</td>
            <td>学宿费</td>
            <td>¥1,200.00</td>
            <td>¥1,200.00</td>
            <td>¥0.00</td>
            <td>已交清</td>
          </tr>
          <tr>
            <td>总共</td><td>2</td><td>条记录</td><td></td><td>总共</td>
            <td>1</td><td>页</td><td></td><td>最首页</td><td>前一页</td>
          </tr>
        </table>
      </body></html>
      ''';

      final items = parseFinanceCurrentFeesHtml(html);
      expect(items, hasLength(2));
      expect(items[0].period, '2026-2027学年');
      expect(items[0].name, '本科学费 & 培养费');
      expect(items[0].payableAmount, 5460.0);
      expect(items[0].paidAmount, 0.0);
      expect(items[0].arrearsAmount, 5460.0);
      expect(items[0].isUnpaid, isTrue);
      expect(items[1].isUnpaid, isFalse);
      expect(items[1].paidAmount, 1200.0);
    });

    test('parseFinanceCurrentFeesHtml handles legal empty tables and rejects missing table', () {
      const emptyArrearsHtml = '''
      <table id="table_xm">
        <tr><th>收费期间</th><th>收费项目</th></tr>
        <tr><td colspan="10">没有欠费！</td></tr>
      </table>
      ''';
      const emptyPlaceholderHtml = '''
      <table id="table_xm">
        <tr><th>收费期间</th><th>收费项目</th></tr>
        <tr><td colspan="10">暂无数据</td></tr>
      </table>
      ''';
      const headerOnlyHtml = '''
      <table id="table_xm">
        <tr><th>收费期间</th><th>收费项目</th></tr>
      </table>
      ''';
      expect(parseFinanceCurrentFeesHtml(emptyArrearsHtml), isEmpty);
      expect(parseFinanceCurrentFeesHtml(emptyPlaceholderHtml), isEmpty);
      expect(parseFinanceCurrentFeesHtml(headerOnlyHtml), isEmpty);
      expect(
        () => parseFinanceCurrentFeesHtml('<div>broken html'),
        throwsA(
          isA<FormatException>().having(
            (e) => e.message,
            'message',
            contains('财务待缴费用页面结构异常'),
          ),
        ),
      );
      expect(
        () => parseFinanceCurrentFeesHtml(''),
        throwsFormatException,
      );
    });

    test('parseFinanceReceiptsHtml resolves BillView.aspx?pid=... links', () {
      const html = '''
      <table id="Table1">
        <tr>
          <td>收费单号</td><td>收费日期</td><td>制单人</td>
          <td>电子票据</td><td>操作列</td><td>票据申请及查询</td>
        </tr>
        <tr>
          <td>BILL20260001</td>
          <td>2026-09-05</td>
          <td>系统自动</td>
          <td><a href="../../BillView.aspx?pid=FAKEPID001">查看电子票据</a></td>
          <td>详情</td>
          <td>已开具电子票据</td>
        </tr>
        <tr>
          <td>BILL20260002</td>
          <td>2026-09-06</td>
          <td>财务窗口</td>
          <td>纸质票据</td>
          <td>—</td>
          <td></td>
        </tr>
      </table>
      ''';

      final records = parseFinanceReceiptsHtml(html);
      expect(records, hasLength(2));
      expect(records[0].billNo, 'BILL20260001');
      expect(records[0].payDate, '2026-09-05');
      expect(records[0].creator, '系统自动');
      expect(
        records[0].receiptUrl,
        'https://cwcxsjf.xmu.edu.cn/wsyh/BillView.aspx?pid=FAKEPID001',
      );
      expect(records[0].hasReceiptUrl, isTrue);
      expect(records[1].billNo, 'BILL20260002');
      expect(records[1].receiptUrl, isNull);
    });

    test('parseFinanceOrdersHtml parses currency amounts and payment status', () {
      const html = '''
      <table id="table">
        <tr>
          <th>银行订单</th><th>订单日期</th><th>订单时间</th><th>交易银行</th>
          <th>订单金额</th><th>手续费</th><th>交易金额</th><th>支付成功</th><th>操作列</th>
        </tr>
        <tr>
          <td>ORD20260001</td>
          <td>2026-09-05</td>
          <td>10:15:30</td>
          <td>聚合支付(微信)</td>
          <td>￥1,200.00</td>
          <td>￥0.00</td>
          <td>￥1,200.00</td>
          <td>成功</td>
          <td>查看</td>
        </tr>
        <tr>
          <td>ORD20260002</td>
          <td>2026-09-04</td>
          <td>09:00:00</td>
          <td>中国银行</td>
          <td>￥500.50</td>
          <td>￥1.50</td>
          <td>￥502.00</td>
          <td>失败</td>
          <td>查看</td>
        </tr>
      </table>
      ''';

      final orders = parseFinanceOrdersHtml(html);
      expect(orders, hasLength(2));
      expect(orders[0].orderNo, 'ORD20260001');
      expect(orders[0].bankName, '聚合支付(微信)');
      expect(orders[0].orderAmount, 1200.0);
      expect(orders[0].feeAmount, 0.0);
      expect(orders[0].tradeAmount, 1200.0);
      expect(orders[0].paySuccess, isTrue);

      expect(orders[1].orderNo, 'ORD20260002');
      expect(orders[1].feeAmount, 1.5);
      expect(orders[1].tradeAmount, 502.0);
      expect(orders[1].paySuccess, isFalse);

      expect(
        parseFinanceOrdersHtml('<table id="table"><tr><th>银行订单</th></tr><tr><td>暂无数据</td></tr></table>'),
        isEmpty,
      );
      expect(
        () => parseFinanceOrdersHtml('<table><tr><td>bad</td></tr></table>'),
        throwsA(
          isA<FormatException>().having(
            (e) => e.message,
            'message',
            contains('财务交易流水页面结构异常'),
          ),
        ),
      );
    });

    test('parseFinanceReceiptsHtml handles legal empty table and rejects missing table', () {
      expect(
        parseFinanceReceiptsHtml(
          '<table id="Table1"><tr><th>收费单号</th><th>收费日期</th></tr><tr><td>暂无数据</td></tr></table>',
        ),
        isEmpty,
      );
      expect(
        () => parseFinanceReceiptsHtml('<html><body><div>页面改版</div></body></html>'),
        throwsA(
          isA<FormatException>().having(
            (e) => e.message,
            'message',
            contains('财务已缴记录页面结构异常'),
          ),
        ),
      );
    });

    test(
      'DOM parsing handles reordered attributes, extra CSS classes, and nested markup',
      () {
        const feesHtml = '''
        <html lang="zh-CN"><body>
          <div class="wrapper">
            <table class="grid striped" data-role="fees" id="table_xm" cellspacing="0">
              <thead class="grid-head">
                <tr class="header-row">
                  <th class="col-period">收费期间</th><th class="col-name">收费项目</th>
                  <th>收费起始</th><th>收费终止</th><th>收费状态</th><th>收费类型</th>
                  <th>应缴金额</th><th>实缴金额</th><th>欠费金额</th><th>支付状态</th>
                </tr>
              </thead>
              <tbody class="grid-body">
                <tr data-index="0" class="row-odd highlight">
                  <td class="c0"><span class="tag">2026-2027学年</span></td>
                  <td class="c1">
                    <div class="cell-wrap">
                      <span class="title"><strong>本科学费</strong> &amp; <em>培养费</em></span>
                      <script>var ignored = "noise";</script>
                      <style>.ignored { display: none; }</style>
                    </div>
                  </td>
                  <td class="c2"><span>2026-09-01</span></td>
                  <td class="c3"><span>2026-09-30</span></td>
                  <td class="c4"><table><tr><td>正常收费</td></tr></table></td>
                  <td class="c5"><b class="type">学宿费</b></td>
                  <td class="c6">&nbsp;&yen;<span class="num">5,460.00</span>&nbsp;</td>
                  <td class="c7">&#165;0.00</td>
                  <td class="c8"><span class="debt">￥<b>5,460.00</b></span></td>
                  <td class="c9"><span class="badge unpaid">未交清</span></td>
                </tr>
              </tbody>
            </table>
          </div>
        </body></html>
        ''';

        final fees = parseFinanceCurrentFeesHtml(feesHtml);
        expect(fees, hasLength(1));
        expect(fees.single.period, '2026-2027学年');
        expect(fees.single.name, '本科学费 & 培养费');
        expect(fees.single.startDate, '2026-09-01');
        expect(fees.single.endDate, '2026-09-30');
        expect(fees.single.feeStatus, '正常收费');
        expect(fees.single.feeType, '学宿费');
        expect(fees.single.payableAmount, 5460.0);
        expect(fees.single.paidAmount, 0.0);
        expect(fees.single.arrearsAmount, 5460.0);
        expect(fees.single.payStatus, '未交清');
        expect(fees.single.isUnpaid, isTrue);

        const receiptsHtml = '''
        <table class="receipt-grid" data-section="receipts" id="Table1">
          <tbody>
            <tr class="hdr">
              <td class="h">收费单号</td><td class="h">收费日期</td>
              <td class="h">制单人</td><td class="h">电子票据</td>
              <td class="h">操作列</td><td class="h">票据申请及查询</td>
            </tr>
            <tr data-row="1" class="data-row">
              <td class="bill"><span>BILL20260001</span></td>
              <td class="date"><time datetime="2026-09-05">2026-09-05</time></td>
              <td class="creator"><span>系统自动</span></td>
              <td class="link">
                <a class="btn btn-primary" target="_blank" data-track="receipt"
                   href="../../BillView.aspx?pid=FAKEPID001&amp;fmt=pdf">
                  <i class="icon-pdf"></i><span>查看电子票据</span>
                </a>
              </td>
              <td class="op"><button type="button" class="btn-detail">详情</button></td>
              <td class="note"><em>已开具电子票据</em></td>
            </tr>
            <tr data-row="2" class="data-row alt">
              <td>BILL20260002</td>
              <td>2026-09-06</td>
              <td>财务窗口</td>
              <td>
                <button class="btn-open" type="button"
                        onclick="window.open('../../BillView.aspx?pid=FAKEPID002')">
                  <span>打开票据</span>
                </button>
              </td>
              <td>—</td>
              <td></td>
            </tr>
          </tbody>
        </table>
        ''';

        final receipts = parseFinanceReceiptsHtml(receiptsHtml);
        expect(receipts, hasLength(2));
        expect(receipts[0].billNo, 'BILL20260001');
        expect(receipts[0].payDate, '2026-09-05');
        expect(receipts[0].creator, '系统自动');
        expect(receipts[0].electronicReceipt, '查看电子票据');
        expect(
          receipts[0].receiptUrl,
          'https://cwcxsjf.xmu.edu.cn/wsyh/BillView.aspx?pid=FAKEPID001&fmt=pdf',
        );
        expect(receipts[0].note, '已开具电子票据');
        expect(receipts[1].billNo, 'BILL20260002');
        expect(
          receipts[1].receiptUrl,
          'https://cwcxsjf.xmu.edu.cn/wsyh/BillView.aspx?pid=FAKEPID002',
        );

        const ordersHtml = '''
        <table class="orders-table" data-type="0" id="table">
          <thead>
            <tr>
              <th>银行订单</th><th>订单日期</th><th>订单时间</th><th>交易银行</th>
              <th>订单金额</th><th>手续费</th><th>交易金额</th><th>支付成功</th><th>操作列</th>
            </tr>
          </thead>
          <tbody>
            <tr class="order-row success">
              <td><span class="mono">ORD20260001</span></td>
              <td><span>2026-09-05</span></td>
              <td><span>10:15:30</span></td>
              <td><div class="bank"><span>聚合支付</span>(<b>微信</b>)</div></td>
              <td><span class="amt">￥1,200.00</span></td>
              <td><span class="amt">￥0.00</span></td>
              <td><span class="amt">￥1,200.00</span></td>
              <td><span class="status-ok">成功</span></td>
              <td><a class="view" href="#"><span>查看</span></a></td>
            </tr>
          </tbody>
        </table>
        ''';

        final orders = parseFinanceOrdersHtml(ordersHtml);
        expect(orders, hasLength(1));
        expect(orders.single.orderNo, 'ORD20260001');
        expect(orders.single.orderDate, '2026-09-05');
        expect(orders.single.orderTime, '10:15:30');
        expect(orders.single.bankName, '聚合支付(微信)');
        expect(orders.single.orderAmount, 1200.0);
        expect(orders.single.feeAmount, 0.0);
        expect(orders.single.tradeAmount, 1200.0);
        expect(orders.single.paySuccess, isTrue);
        expect(orders.single.payStatusText, '成功');
      },
    );
  });

  group('FinanceSnapshot serialization & helpers', () {
    test('JSON round-trip preserves all fields and arrears helpers', () {
      final fetchedAt = DateTime.utc(2026, 12, 1, 8, 30);
      final snapshot = FinanceSnapshot(
        currentFees: const [
          FinanceFeeItem(
            period: '2026-2027学年',
            name: '学费',
            startDate: '2026-09-01',
            endDate: '2026-09-30',
            feeStatus: '正常',
            feeType: '学宿费',
            payableAmount: 5460.0,
            paidAmount: 460.0,
            arrearsAmount: 5000.0,
            payStatus: '未交清',
          ),
          FinanceFeeItem(
            period: '2025-2026学年',
            name: '住宿费',
            startDate: '2025-09-01',
            endDate: '2025-09-30',
            feeStatus: '正常',
            feeType: '学宿费',
            payableAmount: 1200.0,
            paidAmount: 1200.0,
            arrearsAmount: 0.0,
            payStatus: '已交清',
          ),
        ],
        receipts: const [
          FinanceReceiptRecord(
            billNo: 'BILL20260001',
            payDate: '2026-09-05',
            creator: '系统',
            electronicReceipt: '查看',
            receiptUrl:
                'https://cwcxsjf.xmu.edu.cn/wsyh/BillView.aspx?pid=FAKE01',
            note: '已开具',
          ),
        ],
        bankOrders: const [
          FinanceBankOrder(
            orderNo: 'ORD20260001',
            orderDate: '2026-09-05',
            orderTime: '10:00:00',
            bankName: '建设银行',
            orderAmount: 1200.0,
            feeAmount: 0.0,
            tradeAmount: 1200.0,
            paySuccess: true,
            payStatusText: '成功',
          ),
        ],
        partialWarnings: const ['交易流水读取失败'],
        fetchedAt: fetchedAt,
      );

      expect(snapshot.totalArrears, 5000.0);
      expect(snapshot.unpaidItems, hasLength(1));
      expect(snapshot.hasArrears, isTrue);

      final roundTripped = FinanceSnapshot.fromJson(snapshot.toJson());
      expect(roundTripped.totalArrears, 5000.0);
      expect(roundTripped.unpaidItems, hasLength(1));
      expect(roundTripped.receipts.single.receiptUrl, snapshot.receipts.single.receiptUrl);
      expect(roundTripped.bankOrders.single.orderNo, 'ORD20260001');
      expect(roundTripped.partialWarnings, ['交易流水读取失败']);
      expect(roundTripped.fetchedAt, fetchedAt);
    });
  });

  group('FinanceClient protocol & partial failure tolerance', () {
    test('upgrades http->https on allowlisted CAS hops and handles JS redirect', () async {
      final dio = Dio();
      final adapter = _FakeAdapter((options) {
        final url = options.uri.toString();
        if (url == 'https://cwcxsjf.xmu.edu.cn/wsyh/CasLogin.aspx') {
          return _textResponse(
            '',
            statusCode: 302,
            headers: {
              'location': [
                'http://ids.xmu.edu.cn/authserver/login?service=http://cwcxsjf.xmu.edu.cn/wsyh/CasLogin.aspx',
              ],
            },
          );
        }
        if (options.uri.host == 'ids.xmu.edu.cn') {
          return _textResponse(
            '',
            statusCode: 302,
            headers: {
              'location': [
                'http://cwcxsjf.xmu.edu.cn/wsyh/CasLogin.aspx?ticket=ST-FAKE',
              ],
            },
          );
        }
        if (url.contains('CasLogin.aspx?ticket=ST-FAKE')) {
          return _textResponse(
            "<script>window.location.href='main.aspx?ReferUrl=default'</script>",
          );
        }
        if (options.uri.path.endsWith('/main.aspx')) {
          return _textResponse('<html><title>校园缴费平台</title></html>');
        }
        if (options.uri.path.endsWith('/xmcx.aspx')) {
          return _textResponse(
            '<table id="table_xm"><tr><td>2026</td><td>学费</td><td>2026-09-01</td>'
            '<td>2026-09-30</td><td>正常</td><td>学宿费</td><td>￥100</td><td>￥0</td>'
            '<td>￥100</td><td>未交清</td></tr></table>',
          );
        }
        if (options.uri.path.endsWith('/jfxx.aspx')) {
          return _textResponse('Service unavailable', statusCode: 500);
        }
        if (options.uri.path.endsWith('/jyjl.aspx')) {
          return _textResponse(
            '<table id="table"><tr><td>ORD20260001</td><td>2026-09-01</td><td>08:00:00</td>'
            '<td>建行</td><td>￥100</td><td>￥0</td><td>￥100</td><td>成功</td><td>查看</td></tr></table>',
          );
        }
        return _textResponse('not found', statusCode: 404);
      });
      dio.httpClientAdapter = adapter;

      final client = FinanceClient(
        dio: dio,
        limiter: RateLimiter(minInterval: Duration.zero),
      );
      addTearDown(client.close);

      await client.connect(username: '20260000000001');
      final snapshot = await client.fetchSnapshot();

      // Every outbound request must have been upgraded to https.
      expect(adapter.requestedUris.every((u) => u.scheme == 'https'), isTrue);
      expect(snapshot.currentFees, hasLength(1));
      expect(snapshot.bankOrders, hasLength(1));
      expect(snapshot.receipts, isEmpty);
      expect(snapshot.partialWarnings, contains('已缴记录读取失败'));
    });

    test('HTTP 200 login bounce page is rejected and resets connection state', () async {
      var sessionExpired = false;
      final dio = Dio();
      final adapter = _FakeAdapter((options) {
        if (options.uri.path.endsWith('/CasLogin.aspx')) {
          return _textResponse(
            "<script>window.location.href='main.aspx'</script>",
          );
        }
        if (options.uri.path.endsWith('/main.aspx')) {
          return _textResponse('<html><title>校园缴费平台</title></html>');
        }
        if (sessionExpired) {
          return _textResponse(
            '<html><head><title>统一身份认证</title></head>'
            '<body><form action="/authserver/login">会话超时，请重新登录</form></body></html>',
          );
        }
        return _textResponse('<table id="table_xm"><tr><th>收费期间</th></tr></table>');
      });
      dio.httpClientAdapter = adapter;

      final client = FinanceClient(
        dio: dio,
        limiter: RateLimiter(minInterval: Duration.zero),
      );
      addTearDown(client.close);

      await client.connect(username: '20260000000001');
      sessionExpired = true;

      await expectLater(
        client.fetchSnapshot(),
        throwsA(
          isA<FormatException>().having(
            (e) => e.message,
            'message',
            '财务缴费会话已过期，请刷新重试',
          ),
        ),
      );

      // Connection state must have been reset; calling fetchSnapshot again fails before wire dispatch.
      final callsAfterBounce = adapter.requestedUris.length;
      await expectLater(
        client.fetchSnapshot(),
        throwsA(
          isA<FormatException>().having(
            (e) => e.message,
            'message',
            '尚未连接财务缴费平台',
          ),
        ),
      );
      expect(adapter.requestedUris.length, callsAfterBounce);

      // Subsequent connect() performs CAS login again.
      await client.connect(username: '20260000000001');
      expect(
        adapter.requestedUris.skip(callsAfterBounce).any(
          (u) => u.path.endsWith('/CasLogin.aspx'),
        ),
        isTrue,
      );
    });

    test('meta refresh login bounce with reordered attributes is detected', () async {
      final dio = Dio();
      final adapter = _FakeAdapter((options) {
        if (options.uri.path.endsWith('/CasLogin.aspx')) {
          return _textResponse(
            "<script>window.location.href='main.aspx'</script>",
          );
        }
        if (options.uri.path.endsWith('/main.aspx')) {
          return _textResponse('<html><title>校园缴费平台</title></html>');
        }
        return _textResponse(
          '<html><head>'
          '<meta content="0; url=https://cwcxsjf.xmu.edu.cn/wsyh/CasLogin.aspx" http-equiv="Refresh">'
          '</head><body>Redirecting...</body></html>',
        );
      });
      dio.httpClientAdapter = adapter;

      final client = FinanceClient(
        dio: dio,
        limiter: RateLimiter(minInterval: Duration.zero),
      );
      addTearDown(client.close);

      await client.connect(username: '20260000000001');
      await expectLater(
        client.fetchSnapshot(),
        throwsA(
          isA<FormatException>().having(
            (e) => e.message,
            'message',
            '财务缴费会话已过期，请刷新重试',
          ),
        ),
      );
    });

    test('partial HTML structure drift preserves cached section and surfaces warning', () async {
      final dio = Dio();
      final adapter = _FakeAdapter((options) {
        if (options.uri.path.endsWith('/CasLogin.aspx')) {
          return _textResponse(
            "<script>window.location.href='main.aspx'</script>",
          );
        }
        if (options.uri.path.endsWith('/main.aspx')) {
          return _textResponse('<html><title>校园缴费平台</title></html>');
        }
        if (options.uri.path.endsWith('/xmcx.aspx')) {
          // Missing target table#table_xm (upstream HTML layout drift)
          return _textResponse('<html><body><div class="notice">页面结构已变更</div></body></html>');
        }
        if (options.uri.path.endsWith('/jfxx.aspx')) {
          return _textResponse(
            '<table id="Table1"><tr><th>收费单号</th><th>收费日期</th></tr>'
            '<tr><td colspan="6">暂无数据</td></tr></table>',
          );
        }
        if (options.uri.path.endsWith('/jyjl.aspx')) {
          return _textResponse(
            '<table id="table"><tr><td>ORD20260002</td><td>2026-09-02</td><td>09:00:00</td>'
            '<td>工行</td><td>￥200</td><td>￥0</td><td>￥200</td><td>成功</td><td>查看</td></tr></table>',
          );
        }
        return _textResponse('not found', statusCode: 404);
      });
      dio.httpClientAdapter = adapter;

      final client = FinanceClient(
        dio: dio,
        limiter: RateLimiter(minInterval: Duration.zero),
      );
      addTearDown(client.close);

      await client.connect(username: '20260000000001');
      final next = await client.fetchSnapshot();
      expect(next.partialWarnings, ['待缴费用读取失败']);
      expect(next.bankOrders.single.orderNo, 'ORD20260002');
      expect(next.receipts, isEmpty);

      final previous = FinanceSnapshot(
        currentFees: const [
          FinanceFeeItem(
            period: '2026-2027学年',
            name: '旧学费缓存',
            startDate: '2026-09-01',
            endDate: '2026-09-30',
            feeStatus: '正常',
            feeType: '学宿费',
            payableAmount: 5460,
            paidAmount: 0,
            arrearsAmount: 5460,
            payStatus: '未交清',
          ),
        ],
        receipts: const [
          FinanceReceiptRecord(
            billNo: 'OLD-BILL',
            payDate: '2026-09-01',
            creator: '系统',
            electronicReceipt: '查看',
          ),
        ],
        fetchedAt: DateTime.utc(2026, 12, 1, 8, 0),
      );

      final merged = mergeFinanceSnapshot(next, previous);
      expect(merged.currentFees.single.name, '旧学费缓存');
      expect(merged.receipts, isEmpty); // Legal empty table replaces old data
      expect(merged.bankOrders.single.orderNo, 'ORD20260002');
      expect(merged.partialWarnings, ['待缴费用读取失败']);
      expect(merged.fetchedAt, previous.fetchedAt);
    });
  });

  for (final failed in ['currentFees', 'receipts', 'bankOrders']) {
    test('partial finance preserves $failed while successful empty lists replace old data', () {
      final old = FinanceSnapshot.fromJson({
        'fetchedAt': '2026-12-03T08:00:00Z',
        'currentFees': [{'name': '旧费用', 'arrearsAmount': 100}],
        'receipts': [{'name': '旧票据'}],
        'bankOrders': [{'orderNo': 'old-order'}],
      });
      final next = FinanceFetchResult(FinanceSnapshot(fetchedAt: DateTime(2026, 12, 3, 9),
        partialWarnings: const ['部分读取失败']), {
        'currentFees': failed != 'currentFees', 'receipts': failed != 'receipts', 'bankOrders': failed != 'bankOrders',
      });
      final merged = mergeFinanceSnapshot(next, old);
      expect(merged.toJson()[failed], old.toJson()[failed]);
      expect(merged.currentFees.length + merged.receipts.length + merged.bankOrders.length, 1);
      expect(merged.fetchedAt, old.fetchedAt);
    });
  }

  group('FinanceNotifier SWR behavior', () {
    const identity = (ownerId: 1, userId: 42, assistId: null);

    test('reads cached snapshot first and preserves cache on refresh failure', () async {
      final cachedAt = DateTime(2026, 12, 1, 9, 0);
      final cachedSnapshot = FinanceSnapshot(
        currentFees: const [
          FinanceFeeItem(
            period: '2026-2027学年',
            name: '学费',
            startDate: '2026-09-01',
            endDate: '2026-09-30',
            feeStatus: '正常',
            feeType: '学宿费',
            payableAmount: 5000,
            paidAmount: 0,
            arrearsAmount: 5000,
            payStatus: '未交清',
          ),
        ],
        fetchedAt: cachedAt,
      );

      SharedPreferences.setMockInitialValues({
        financeCacheKey(identity): jsonEncode({
          'snapshot': cachedSnapshot.toJson(),
          'fetchedAt': cachedAt.toIso8601String(),
        }),
      });

      var shouldFail = false;
      var partial = false;
      var now = DateTime(2026, 12, 1, 9, 10); // Fresh (within 30m window)
      final stub = _StubFinanceClient(
        onFetch: () async {
          if (shouldFail) {
            throw const FormatException('财务系统维护中');
          }
          if (partial) {
            return FinanceFetchResult(
              FinanceSnapshot(
                fetchedAt: now,
                partialWarnings: const ['fees failed'],
              ),
              {'currentFees': false, 'receipts': true, 'bankOrders': true},
            );
          }
          return FinanceSnapshot(
            currentFees: const [],
            bankOrders: const [
              FinanceBankOrder(
                orderNo: 'ORD20260009',
                orderDate: '2026-12-01',
                orderTime: '09:05:00',
                bankName: '微信支付',
                orderAmount: 5000,
                feeAmount: 0,
                tradeAmount: 5000,
                paySuccess: true,
                payStatusText: '成功',
              ),
            ],
            fetchedAt: now,
          );
        },
      );

      final container = ProviderContainer(
        overrides: [
          browserIdentityProvider.overrideWithValue(identity),
          cacheClockProvider.overrideWithValue(() => now),
          financeClientFactoryProvider.overrideWithValue(() => stub),
          academicIdentityResolverProvider.overrideWithValue(
            (uid) async => AcademicIdentity(
              username: '20260000000001',
              isCurrent: () async => true,
            ),
          ),
        ],
      );
      addTearDown(container.dispose);

      // Fresh cache returns immediately without hitting remote.
      final initial = await container.read(financeProvider.future);
      expect(initial.totalArrears, 5000.0);
      expect(stub.fetchCalls, 0);

      partial = true;
      await container.read(financeProvider.notifier).refresh();
      expect(container.read(financeProvider).requireValue.totalArrears, 5000);
      expect(container.read(financeProvider.notifier).fetchedAt, cachedAt);
      final prefs = await SharedPreferences.getInstance();
      final saved =
          jsonDecode(prefs.getString(financeCacheKey(identity))!) as Map;
      expect(saved['fetchedAt'], cachedAt.toIso8601String());
      expect(
        FinanceSnapshot.fromJson(
          Map<String, dynamic>.from(saved['snapshot'] as Map),
        ).totalArrears,
        5000,
      );
      expect(
        container.read(financeProvider).requireValue.partialWarnings,
        isNotEmpty,
      );
      partial = false;
      now = now.add(const Duration(seconds: 20));

      // Manual refresh fails -> cached snapshot is preserved and warning is set.
      shouldFail = true;
      now = now.add(const Duration(minutes: 1));
      await container.read(financeProvider.notifier).refresh();

      final afterFail = container.read(financeProvider);
      expect(afterFail.hasValue, isTrue);
      expect(afterFail.value!.totalArrears, 5000.0);
      expect(container.read(financeProvider.notifier).warning, '财务系统维护中');

      // Subsequent manual refresh after throttle window succeeds and updates cache.
      shouldFail = false;
      now = now.add(const Duration(seconds: 20));
      await container.read(financeProvider.notifier).refresh();

      final afterSuccess = container.read(financeProvider);
      expect(afterSuccess.hasValue, isTrue);
      expect(afterSuccess.value!.totalArrears, 0.0);
      expect(afterSuccess.value!.bankOrders.single.orderNo, 'ORD20260009');
    });
  });
}
