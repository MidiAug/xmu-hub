import 'dart:typed_data';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:xmu_hub/core/network/rate_limiter.dart';
import 'package:xmu_hub/features/campus_card/electricity_client.dart';
import 'package:xmu_hub/features/campus_card/campus_card_models.dart';

const initial =
    '<input type="hidden" name="__VIEWSTATE" value="state-0"><input type="submit" name="dxbtnQuery" value="查询"><select name="drxiaoqu"><option value="55">翔安校区博士后公寓区</option></select>';
const area =
    '<input type="hidden" name="__VIEWSTATE" value="state-1"><select name="drlou"><option value="DX1">DX1</option><option value="DX2">DX2</option></select>';
const result =
    '<label id="lableft">账户余额：-2.50元    剩余电量：-5.00度</label><tr id="dxgvElec_DXDataRow0"><td>2026-11-24</td></tr>';
CardElectricRoom room(String id) => CardElectricRoom(
  application: const CardChoice('elec', '宿舍电费'),
  area: const CardChoice('55', '翔安校区博士后公寓区'),
  building: const CardChoice('new-building', '笃行1号'),
  id: id,
  name: id,
);

class _Wire implements HttpClientAdapter {
  final calls = <RequestOptions>[];
  @override
  Future<ResponseBody> fetch(
    RequestOptions o,
    Stream<Uint8List>? body,
    Future<void>? cancel,
  ) async {
    calls.add(o);
    final data = o.data as Map?;
    return ResponseBody.fromString(
      o.method == 'GET'
          ? initial
          : data?['txtRoomid'] == ''
          ? area
          : result,
      200,
    );
  }

  @override
  void close({bool force = false}) {}
}

void main() {
  test(
    'cross-site building IDs cannot override ambiguous building numbers',
    () {
      expect(
        () => ElectricityClient.matchBuilding([
          const CardChoice('1', '笃行1号'),
          const CardChoice('2', '芙蓉1号'),
        ], const CardChoice('1', 'DX1')),
        throwsFormatException,
      );
    },
  );
  test(
    'parses real labels, negative balances, energy and source date without invented zero',
    () {
      final value = parseElectricReading(result, room('0301'));
      expect(value.balance, -2.5);
      expect(value.kwh, -5);
      expect(value.reportedAt, '2026-11-24');
      expect(
        () => parseElectricReading('<html>no data</html>', room('0301')),
        throwsFormatException,
      );
    },
  );
  test(
    'personal and common rooms share one directory lookup and never need credentials',
    () async {
      final wire = _Wire();
      final client = ElectricityClient(
        dio: Dio()..httpClientAdapter = wire,
        limiter: RateLimiter(minInterval: Duration.zero),
      );
      addTearDown(client.close);
      final choices = await client.areas();
      expect(choices.single.name, '翔安校区博士后公寓区');
      expect((await client.buildings(choices.single)).first.id, 'DX1');
      await client.read(room('0301'));
      await client.read(room('0300'));
      expect(wire.calls, hasLength(4));
      expect(wire.calls.map((v) => v.method), ['GET', 'POST', 'POST', 'POST']);
      for (final call in wire.calls) {
        expect(call.uri.host, 'elec.xmu.edu.cn');
        expect(call.headers.containsKey('Authorization'), isFalse);
      }
      final post = wire.calls[2].data as Map;
      expect(post['__VIEWSTATE'], 'state-1');
      expect(post['drlou'], 'DX1');
      expect(post['txtRoomid'], '0301');
    },
  );
  test(
    'identity guard stops anonymous queries from publishing into another account',
    () async {
      final wire = _Wire();
      final client = ElectricityClient(
        dio: Dio()..httpClientAdapter = wire,
        limiter: RateLimiter(minInterval: Duration.zero),
      );
      addTearDown(client.close);
      client.identityGuard = () async => false;
      await expectLater(client.read(room('0301')), throwsStateError);
      expect(wire.calls, isEmpty);
    },
  );
  test(
    'parses full dxgvElec daily usage and dxgvSubInfo recharges with analytics and JSON round-trip',
    () {
      const fullHtml = '''
        <label id="lableft">账户余额：10.50元    剩余电量：17.78度</label>
        <tr id="dxgvElec_DXDataRow0">
          <td>0301</td><td>2026-12-20</td><td>笃行1号0301</td><td>4.80</td><td>8.00</td><td>17.78</td>
        </tr>
        <tr id="dxgvElec_DXDataRow1">
          <td>0301</td><td>2026-12-19</td><td>笃行1号0301</td><td>5.40</td><td>9.00</td><td>25.78</td>
        </tr>
        <tr id="dxgvElec_DXDataRow2">
          <td>0301</td><td>2026-11-30</td><td>笃行1号0301</td><td>3.00</td><td>5.00</td><td>34.78</td>
        </tr>
        <tr id="dxgvSubInfo_DXDataRow0">
          <td>0301</td><td>2026-12-10 14:20:00</td><td>20230001</td><td>笃行1号0301</td><td>100.00</td>
        </tr>
        <tr id="dxgvSubInfo_DXDataRow1">
          <td>0301</td><td>2026-12-18 09:05:00</td><td>20230001</td><td>笃行1号0301</td><td>50.00</td>
        </tr>
      ''';
      final reading = parseElectricReading(fullHtml, room('0301'));
      expect(reading.balance, 10.50);
      expect(reading.kwh, 17.78);
      expect(reading.reportedAt, '2026-12-20');
      expect(reading.dailyUsage, hasLength(3));
      expect(reading.dailyUsage.first.date, '2026-11-30');
      expect(reading.dailyUsage.last.date, '2026-12-20');
      expect(reading.dailyUsage.last.costYuan, 4.80);
      expect(reading.dailyUsage.last.remainingKwh, 17.78);
      expect(reading.recent7DayAverageKwh, closeTo((5.0 + 9.0 + 8.0) / 3, 0.01));
      expect(reading.estimatedDaysWhole, 2);
      expect(reading.currentMonthKwh, closeTo(17.0, 0.01));
      expect(reading.currentMonthDayCount, 2);
      expect(reading.recharges, hasLength(2));
      expect(reading.recharges.first.time, '2026-12-18 09:05:00');
      expect(reading.recharges.first.amountYuan, 50.0);

      final roundTripped = ElectricReading.fromJson(reading.toJson());
      expect(roundTripped.dailyUsage, hasLength(3));
      expect(roundTripped.recharges, hasLength(2));
      expect(roundTripped.estimatedDaysWhole, 2);
    },
  );
  test(
    'matchBuilding disambiguates letter zones and Chinese stems without guessing',
    () {
      expect(
        ElectricityClient.matchBuilding([
          const CardChoice('1', '三期1A栋'),
          const CardChoice('2', '三期1B栋'),
        ], const CardChoice('', '竞丰1B')).id,
        '2',
      );
      expect(
        ElectricityClient.matchBuilding([
          const CardChoice('1', '笃行1号'),
          const CardChoice('2', '芙蓉1号'),
        ], const CardChoice('', '笃行园区01')).id,
        '1',
      );
    },
  );
  test(
    'parses real 7-column POST dxgvElec headers, skips summary rows, and computes exact days',
    () {
      const realPostHtml = '''
        <label id="lableft">账户余额：5.54元    剩余电量：10.46度</label>
        <tr id="dxgvElec_DXHeadersRow0">
          <td><table><tr><td>日期</td></tr></table></td>
          <td><table><tr><td>缴费用量(元)</td></tr></table></td>
          <td><table><tr><td>补助用量(元)</td></tr></table></td>
          <td><table><tr><td>总用量(元)</td></tr></table></td>
          <td><table><tr><td>缴费余额(元)</td></tr></table></td>
          <td><table><tr><td>补助余额(元)</td></tr></table></td>
          <td><table><tr><td>总余额(元)</td></tr></table></td>
        </tr>
        <tr id="dxgvElec_DXDataRow0">
          <td>2026/12/19 23:56:40</td><td></td><td>0.47</td><td>0.47</td><td>2.90</td><td>2.95</td><td>5.85</td>
        </tr>
        <tr id="dxgvElec_DXDataRow1">
          <td>2026/12/18 23:55:10</td><td></td><td>0.43</td><td>0.43</td><td>2.90</td><td>3.42</td><td>6.32</td>
        </tr>
        <tr id="dxgvElec_DXDataRow2">
          <td>小结</td><td>0.00</td><td>0.90</td><td>0.90</td><td></td><td></td><td></td>
        </tr>
        <tr id="dxgvSubInfo_DXDataRow0">
          <td>40010301</td><td>2026/12/1 9:50:00</td><td>系统补助</td><td>DX1-301</td><td>10.66</td>
        </tr>
        <tr id="dxgvSubInfo_DXDataRow1">
          <td>总计</td><td></td><td></td><td></td><td>10.66</td>
        </tr>
      ''';
      final reading = parseElectricReading(realPostHtml, room('0301'));
      expect(reading.dailyUsage, hasLength(2));
      expect(reading.dailyUsage.last.date, '2026-12-19');
      expect(reading.dailyUsage.last.costYuan, closeTo(0.47, 0.001));
      expect(reading.dailyUsage.last.remainingYuan, closeTo(5.85, 0.001));
      // 0.47 / (5.54 / 10.46) ≈ 0.89 kWh (NOT 2.90!)
      expect(reading.dailyUsage.last.kwh, closeTo(0.89, 0.02));
      expect(reading.currentMonthCostYuan, closeTo(0.90, 0.001));
      expect(reading.currentMonthKwh, closeTo(1.70, 0.05));
      // 5.54 / 0.45 = 12.31 days -> 12
      expect(reading.estimatedDaysWhole, 12);
      expect(reading.recharges, hasLength(1));
      expect(reading.recharges.single.channel, '系统补助');
      expect(reading.recharges.single.amountYuan, 10.66);
    },
  );
  test('formatDormDisplayAddress humanizes campus and Pinyin building codes', () {
    expect(
      ElectricityClient.formatDormDisplayAddress(
        const CardElectricRoom(
          application: ElectricityClient.directory,
          area: CardChoice('40', '翔安笃行区'),
          building: CardChoice('DX10', 'DX10'),
          id: '3021',
          name: '3021',
        ),
      ),
      '翔安校区 笃行10 3021',
    );
    expect(
      ElectricityClient.formatDormDisplayAddress(
        const CardElectricRoom(
          application: ElectricityClient.directory,
          area: CardChoice('01', '思明校区芙蓉区'),
          building: CardChoice('芙蓉六', '芙蓉六'),
          id: '0301',
          name: '0301',
        ),
      ),
      '思明校区 芙蓉六 0301',
    );
    expect(
      ElectricityClient.formatDormDisplayAddress(
        const CardElectricRoom(
          application: ElectricityClient.directory,
          area: CardChoice('11', '翔安三期H区'),
          building: CardChoice('H1', 'H1'),
          id: '0401',
          name: '0401',
        ),
      ),
      '翔安校区 三期H1 0401',
    );
  });
  test('deriveSharedLivingRoomId derives suite living room without false positives', () {
    expect(ElectricityClient.deriveSharedLivingRoomId('3021'), '0302');
    expect(ElectricityClient.deriveSharedLivingRoomId('5042'), '0504');
    expect(ElectricityClient.deriveSharedLivingRoomId('0301'), isNull);
    expect(ElectricityClient.deriveSharedLivingRoomId('1205'), isNull);
    expect(ElectricityClient.deriveSharedLivingRoomId('1021'), isNull);
  });
  test(
    'DOM parsing handles reordered attributes, extra CSS classes, and whitespace identically',
    () async {
      const messyInitial = '''
        <form class="elec-form">
          <input value = "state-reordered-0"
                 class="hidden-field"
                 name = "__VIEWSTATE"
                 type = 'hidden' />
          <input class="btn primary" value="查询" name="dxbtnQuery" type="submit">
          <select class="form-select wide"
                  data-role="area"
                  name = 'drxiaoqu'
                  id="drxiaoqu">
            <option class="placeholder" value=""> 请选择 </option>
            <option data-index="1"
                    class="opt-item"
                    value = '55'>
              &nbsp;翔安校区博士后公寓区&nbsp;
            </option>
          </select>
        </form>
      ''';
      const messyArea = '''
        <input value="state-reordered-1" class="hidden" name="__VIEWSTATE" type="hidden">
        <select id="drlou" class="form-select" name="drlou">
          <option class="opt" value="DX1">  DX1  </option>
          <option class="opt" value='DX2'>DX2</option>
        </select>
      ''';
      const messyResult = '''
        <div class="summary-wrap">
          <label class="balance-label highlight"
                 data-test="bal"
                 id = "lableft">
            <span>账户余额：5.54元</span>&nbsp;&nbsp;<span>剩余电量：10.46度</span>
          </label>
        </div>
        <table class="dxgvTable_DevEx" id="dxgvElec_DXMainTable">
          <tbody>
            <tr class="dxgvHeaderRow" id="dxgvElec_DXHeadersRow0">
              <td class="dxgvHeader"><table><tr><td> 日期 </td></tr></table></td>
              <td class="dxgvHeader"><table><tr><td>缴费用量(元)</td></tr></table></td>
              <td class="dxgvHeader"><table><tr><td>补助用量(元)</td></tr></table></td>
              <td class="dxgvHeader"><table><tr><td>总用量(元)</td></tr></table></td>
              <td class="dxgvHeader"><table><tr><td>缴费余额(元)</td></tr></table></td>
              <td class="dxgvHeader"><table><tr><td>补助余额(元)</td></tr></table></td>
              <td class="dxgvHeader"><table><tr><td>总余额(元)</td></tr></table></td>
            </tr>
            <tr class="dxgvDataRow alt"
                data-row="0"
                id = 'dxgvElec_DXDataRow0'>
              <td class="cell"> 2026/12/19 23:56:40 </td>
              <td class="cell">&nbsp;</td>
              <td class="cell">0.47</td>
              <td class="cell"> 0.47 </td>
              <td class="cell">2.90</td>
              <td class="cell">2.95</td>
              <td class="cell"> 5.85 </td>
            </tr>
            <tr class="dxgvDataRow" id="dxgvElec_DXDataRow1">
              <td>2026/12/18 23:55:10</td><td></td><td>0.43</td><td>0.43</td><td>2.90</td><td>3.42</td><td>6.32</td>
            </tr>
          </tbody>
        </table>
        <table class="dxgvTable_DevEx" id="dxgvSubInfo_DXMainTable">
          <tbody>
            <tr class="dxgvDataRow recharge"
                data-row="0"
                id = "dxgvSubInfo_DXDataRow0">
              <td class="c0">40010301</td>
              <td class="c1"> 2026/12/1 9:50:00 </td>
              <td class="c2">系统&amp;补助</td>
              <td class="c3">DX1-301</td>
              <td class="c4"> 10.66 </td>
            </tr>
          </tbody>
        </table>
      ''';

      // Direct option & reading parsing checks
      final areaChoices = electricOptions(messyInitial, 'drxiaoqu');
      expect(areaChoices, hasLength(1));
      expect(areaChoices.single.id, '55');
      expect(areaChoices.single.name, '翔安校区博士后公寓区');

      final buildingChoices = electricOptions(messyArea, 'drlou');
      expect(buildingChoices.map((e) => e.id), ['DX1', 'DX2']);
      expect(buildingChoices.map((e) => e.name), ['DX1', 'DX2']);

      // Full client flow verifying <input> hidden fields with reordered attributes
      final calls = <RequestOptions>[];
      final dio = Dio()
        ..httpClientAdapter = _CallbackWire((o) {
          calls.add(o);
          final data = o.data as Map?;
          return o.method == 'GET'
              ? messyInitial
              : data?['txtRoomid'] == ''
              ? messyArea
              : messyResult;
        });
      final client = ElectricityClient(
        dio: dio,
        limiter: RateLimiter(minInterval: Duration.zero),
      );
      addTearDown(client.close);

      final reading = await client.read(room('0301'));
      expect((calls[1].data as Map)['__VIEWSTATE'], 'state-reordered-0');
      expect((calls[2].data as Map)['__VIEWSTATE'], 'state-reordered-1');
      expect(reading.balance, 5.54);
      expect(reading.kwh, 10.46);
      expect(reading.reportedAt, '2026-12-19');
      expect(reading.dailyUsage, hasLength(2));
      expect(reading.dailyUsage.last.date, '2026-12-19');
      expect(reading.dailyUsage.last.costYuan, closeTo(0.47, 0.001));
      expect(reading.dailyUsage.last.remainingYuan, closeTo(5.85, 0.001));
      expect(reading.recharges, hasLength(1));
      expect(reading.recharges.single.time, '2026/12/1 9:50:00');
      expect(reading.recharges.single.channel, '系统&补助');
      expect(reading.recharges.single.amountYuan, 10.66);
    },
  );
  test(
    'backfills 1-year historical recharges when current month has fewer than 5 records',
    () async {
      final calls = <RequestOptions>[];
      final wire = _CallbackWire((o) {
        calls.add(o);
        if (o.method == 'GET') {
          return '<input type="hidden" name="__VIEWSTATE" value="s0">'
              '<input type="hidden" name="dxdateStart_Raw" value="1796083200000">'
              '<input name="dxdateStart" value="2026年12月01日">'
              '<select name="drxiaoqu"><option value="55">翔安校区博士后公寓区</option></select>';
        }
        final data = o.data as Map;
        if (data['txtRoomid'] == '') {
          return '<input type="hidden" name="__VIEWSTATE" value="s1">'
              '<input type="hidden" name="dxdateStart_Raw" value="1796083200000">'
              '<input name="dxdateStart" value="2026年12月01日">'
              '<select name="drlou"><option value="DX1">DX1</option></select>';
        }
        if (data['dxdateStart_Raw'] == '1796083200000') {
          return '<label id="lableft">账户余额：42.50元 剩余电量：80.00度</label>'
              '<tr id="dxgvElec_DXDataRow0"><td>0301</td><td>2026-12-20</td><td>DX1</td><td>2.00</td><td>3.77</td><td>80.00</td></tr>';
        }
        return '<label id="lableft">账户余额：42.50元 剩余电量：80.00度</label>'
            '<tr id="dxgvElec_DXDataRow0"><td>0301</td><td>2025-12-25</td><td>DX1</td><td>1.00</td><td>1.88</td><td>50.00</td></tr>'
            '<tr id="dxgvSubInfo_DXDataRow0"><td>0301</td><td>2026-10-05 12:00:00</td><td>支付宝</td><td>DX1</td><td>100.00</td></tr>'
            '<tr id="dxgvSubInfo_DXDataRow1"><td>0301</td><td>2026-08-18 09:30:00</td><td>支付宝</td><td>DX1</td><td>50.00</td></tr>';
      });
      final client = ElectricityClient(
        dio: Dio()..httpClientAdapter = wire,
        limiter: RateLimiter(minInterval: Duration.zero),
      );
      addTearDown(client.close);
      final reading = await client.read(room('0301'));
      expect(calls, hasLength(4));
      expect(reading.dailyUsage.single.date, '2026-12-20');
      expect(reading.recharges, hasLength(2));
      expect(reading.recharges.first.time, '2026-10-05 12:00:00');
      expect(reading.recharges.last.amountYuan, 50.0);
    },
  );
}

class _CallbackWire implements HttpClientAdapter {
  _CallbackWire(this.responder);
  final String Function(RequestOptions) responder;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async => ResponseBody.fromString(responder(options), 200);

  @override
  void close({bool force = false}) {}
}
