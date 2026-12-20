import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:xmu_hub/features/browser/browser_session.dart';
import 'package:xmu_hub/features/campus_card/campus_card_models.dart';
import 'package:xmu_hub/features/campus_card/electricity_provider.dart';
import 'package:xmu_hub/features/student_affairs/student_affairs_client.dart';

class _StubAdapter implements HttpClientAdapter {
  _StubAdapter(this.handler);
  final Future<ResponseBody> Function(RequestOptions options) handler;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) => handler(options);

  @override
  void close({bool force = false}) {}
}

ResponseBody _html(String text) => ResponseBody.fromString(
  text,
  200,
  headers: {
    Headers.contentTypeHeader: ['text/html; charset=utf-8'],
  },
);

void main() {
  test('parseXmuxgBusinessId parses map and list payloads', () {
    expect(
      parseXmuxgBusinessId({
        'state': true,
        'data': {
          '0': {
            'business': {'id': 3259},
          },
        },
      }),
      3259,
    );
    expect(
      parseXmuxgBusinessId({
        'state': true,
        'data': [
          {
            'business': {'id': '3267'},
          },
        ],
      }),
      3267,
    );
    expect(parseXmuxgBusinessId({'state': false, 'data': null}), isNull);
  });

  test('parseXmuxgDormInfo extracts 5 dorm fields and last 4 digits of ssbh', () {
    final dorm = parseXmuxgDormInfo({
      'state': true,
      'data': {
        'formData': [
          {
            'title': '校区',
            'value': {'stringValue': '翔安校区'},
          },
          {
            'title': '园区',
            'value': {'stringValue': '笃行园区'},
          },
          {
            'title': '楼栋',
            'value': {'stringValue': '笃行园区01'},
          },
          {
            'title': '房间号',
            'value': {'stringValue': '12340301'},
          },
          {
            'title': '床位号',
            'value': {'stringValue': '2'},
          },
        ],
      },
    });
    expect(dorm, isNotNull);
    expect(dorm!.campus, '翔安校区');
    expect(dorm.area, '笃行园区');
    expect(dorm.building, '笃行园区01');
    expect(dorm.roomNumber, '0301');
    expect(dorm.bedNumber, '2');
  });

  test('matchAreaHint and matchBuilding resolve real elec.xmu.edu.cn options', () {
    const areas = [
      CardChoice('01', '思明校区芙蓉区'),
      CardChoice('08', '海韵学生公寓'),
      CardChoice('09', '曾厝安学生公寓'),
      CardChoice('23', '漳州校区笃行园'),
      CardChoice('33', '翔安校区芙蓉区'),
      CardChoice('40', '翔安笃行区'),
      CardChoice('41', '翔安丰庭区'),
      CardChoice('52', '翔安校区映雪区'),
    ];
    expect(
      ElectricityClient.matchAreaHint(
        areas,
        campus: '翔安校区',
        area: '笃行园区',
      )?.id,
      '40',
    );
    expect(
      ElectricityClient.matchAreaHint(
        areas,
        campus: '思明校区',
        area: '芙蓉园区',
      )?.id,
      '01',
    );
    expect(
      ElectricityClient.matchAreaHint(
        areas,
        campus: '思明校区',
        area: '海韵二期',
      )?.id,
      '08',
    );
    expect(
      ElectricityClient.matchAreaHint(
        areas,
        campus: '翔安校区',
        area: '笃行片区',
      )?.id,
      '40',
    );
    expect(
      ElectricityClient.matchAreaHint(
        areas,
        campus: '翔安校区',
        area: '映雪园区',
      )?.id,
      '52',
    );

    const buildings = [
      CardChoice('b1', '笃行1号'),
      CardChoice('b2', '笃行2号'),
    ];
    final matchedBuilding = ElectricityClient.matchBuilding(
      buildings,
      const CardChoice('', '笃行园区01'),
    );
    expect(matchedBuilding.id, 'b1');

    const cnBuildings = [
      CardChoice('芙蓉二', '芙蓉二'),
      CardChoice('芙蓉六', '芙蓉六'),
      CardChoice('芙蓉12#', '芙蓉12#'),
    ];
    expect(
      ElectricityClient.matchBuilding(
        cnBuildings,
        const CardChoice('', '芙蓉园区06'),
      ).id,
      '芙蓉六',
    );

    // Ambiguous area without distinguishing campus returns null.
    const dupAreas = [
      CardChoice('1', '园区A'),
      CardChoice('2', '园区A'),
    ];
    expect(
      ElectricityClient.matchAreaHint(dupAreas, campus: '', area: '园区A'),
      isNull,
    );
  });

  test(
    'ElectricityNotifier.autoDetectPersonalRoom detects, verifies, and caches dorm',
    () async {
      SharedPreferences.setMockInitialValues({});
      final adapter = _StubAdapter((options) async {
        if (options.method == 'GET') {
          return _html('''
              <input name="__VIEWSTATE" value="vs1" />
              <select name="drxiaoqu">
                <option value="">请选择</option>
                <option value="area_dx">翔安校区-笃行园区</option>
              </select>
            ''');
        }
        final body = options.data as Map<String, dynamic>;
        if ((body['drlou'] ?? '').toString().isEmpty) {
          return _html('''
              <input name="__VIEWSTATE" value="vs2" />
              <select name="drlou">
                <option value="">请选择</option>
                <option value="bld_1">笃行1号</option>
                <option value="bld_2">笃行2号</option>
              </select>
            ''');
        }
        expect(body['drxiaoqu'], 'area_dx');
        expect(body['drlou'], 'bld_1');
        expect(body['txtRoomid'], '0301');
        return _html('''
            <label id="lableft">账户余额：45.60元 剩余电量：82.50度</label>
            <tr id="dxgvElec_DXDataRow0"><td>2026-12-20</td></tr>
          ''');
      });

      final container = ProviderContainer(
        overrides: [
          browserIdentityProvider.overrideWithValue(
            (ownerId: 1, userId: 1, assistId: null),
          ),
          electricityClientFactoryProvider.overrideWithValue(
            () => ElectricityClient(dio: Dio()..httpClientAdapter = adapter),
          ),
          xmuxgDormResolverProvider.overrideWithValue(
            (userId, isCurrent) async => const XmuxgDormInfo(
              campus: '翔安校区',
              area: '笃行园区',
              building: '笃行园区01',
              roomCode: '12340301',
            ),
          ),
        ],
      );
      addTearDown(container.dispose);
      container.listen(electricityProvider, (_, _) {});

      await container.read(electricityProvider.future);
      final detected = await container
          .read(electricityProvider.notifier)
          .autoDetectPersonalRoom();
      expect(detected, isNotNull);
      expect(detected!.id, '0301');
      expect(detected.area.id, 'area_dx');
      expect(detected.building.id, 'bld_1');

      await container.read(electricityProvider.future);
      final saved = await container
          .read(electricityProvider.notifier)
          .savedElectricRooms();
      expect(saved[CardElectricRoomKind.personal]?.id, '0301');

      final cached = await container.read(cachedElectricityProvider.future);
      expect(cached[CardElectricRoomKind.personal]?.balance, 45.60);
      expect(cached[CardElectricRoomKind.personal]?.kwh, 82.50);
      expect(
        jsonDecode(
          (await SharedPreferences.getInstance()).getString(
            'campus_card_rooms_v1_1_1',
          )!,
        ),
        isA<Map<String, dynamic>>(),
      );
    },
  );

  test(
    'matchAreaHint isolates campuses and resolves historical alias + letter zone',
    () {
      const areas = [
        CardChoice('01', '思明校区芙蓉区'),
        CardChoice('08', '海韵学生公寓'),
        CardChoice('09', '曾厝安学生公寓'),
        CardChoice('11', '翔安三期H区'),
        CardChoice('12', '翔安三期K区'),
        CardChoice('23', '漳州校区笃行园'),
        CardChoice('33', '翔安校区芙蓉区'),
        CardChoice('40', '翔安笃行区'),
      ];
      expect(
        ElectricityClient.matchAreaHint(
          areas,
          campus: '翔安校区',
          area: '竞丰园区',
          building: '竞丰H1栋',
        )?.id,
        '11',
      );
      expect(
        ElectricityClient.matchAreaHint(
          areas,
          campus: '翔安校区',
          area: '竞丰园区',
          building: '竞丰K2栋',
        )?.id,
        '12',
      );
      // Without H/K letter zone, 竞丰 ties between H区 and K区 → returns null (never guesses).
      expect(
        ElectricityClient.matchAreaHint(
          areas,
          campus: '翔安校区',
          area: '竞丰园区',
          building: '竞丰1栋',
        ),
        isNull,
      );
      expect(
        ElectricityClient.matchAreaHint(
          areas,
          campus: '漳州校区',
          area: '笃行园区',
        )?.id,
        '23',
      );
      expect(
        ElectricityClient.matchAreaHint(
          areas,
          campus: '思明校区',
          area: '曾厝安公寓',
        )?.id,
        '09',
      );
    },
  );

  test(
    'autoDetectPersonalRoom preserves matched area and room number on building miss',
    () async {
      SharedPreferences.setMockInitialValues({});
      final adapter = _StubAdapter((options) async {
        if (options.method == 'GET') {
          return _html('''
              <input name="__VIEWSTATE" value="vs1" />
              <select name="drxiaoqu">
                <option value="40">翔安笃行区</option>
              </select>
            ''');
        }
        return _html('''
            <input name="__VIEWSTATE" value="vs2" />
            <select name="drlou">
              <option value="b1">笃行1号</option>
              <option value="b2">笃行2号</option>
            </select>
          ''');
      });

      final container = ProviderContainer(
        overrides: [
          browserIdentityProvider.overrideWithValue(
            (ownerId: 2, userId: 2, assistId: null),
          ),
          electricityClientFactoryProvider.overrideWithValue(
            () => ElectricityClient(dio: Dio()..httpClientAdapter = adapter),
          ),
          xmuxgDormResolverProvider.overrideWithValue(
            (userId, isCurrent) async => const XmuxgDormInfo(
              campus: '翔安校区',
              area: '笃行园区',
              building: '笃行园区99',
              roomCode: '12340405',
            ),
          ),
        ],
      );
      addTearDown(container.dispose);
      container.listen(electricityProvider, (_, _) {});

      await container.read(electricityProvider.future);
      final notifier = container.read(electricityProvider.notifier);
      final detected = await notifier.autoDetectPersonalRoom();
      expect(detected, isNull);
      expect(notifier.lastAutoDetect, isNotNull);
      expect(notifier.lastAutoDetect!.matchedArea?.id, '40');
      expect(notifier.lastAutoDetect!.buildings, hasLength(2));
      expect(notifier.lastAutoDetect!.matchedBuilding, isNull);
      expect(notifier.lastAutoDetect!.prefilledRoomNumber, '0405');
    },
  );

  test(
    'autoDetectSharedRoom discovers 0302 for suite 3021 and skips re-probing when absent',
    () async {
      SharedPreferences.setMockInitialValues({});
      var readCount = 0;
      final adapter = _StubAdapter((options) async {
        if (options.method == 'GET') {
          return _html('''
              <input name="__VIEWSTATE" value="vs1" />
              <select name="drxiaoqu">
                <option value="40">翔安笃行区</option>
              </select>
            ''');
        }
        final body = options.data as Map<String, dynamic>;
        if ((body['drlou'] ?? '').toString().isEmpty) {
          return _html('''
              <input name="__VIEWSTATE" value="vs2" />
              <select name="drlou">
                <option value="DX10">DX10</option>
              </select>
            ''');
        }
        readCount++;
        expect(body['txtRoomid'], '0302');
        return _html('''
            <label id="lableft">账户余额：3.07元 剩余电量：5.80度</label>
            <tr id="dxgvElec_DXDataRow0"><td>2026-12-20</td></tr>
          ''');
      });

      final container = ProviderContainer(
        overrides: [
          browserIdentityProvider.overrideWithValue(
            (ownerId: 3, userId: 3, assistId: null),
          ),
          electricityClientFactoryProvider.overrideWithValue(
            () => ElectricityClient(dio: Dio()..httpClientAdapter = adapter),
          ),
        ],
      );
      addTearDown(container.dispose);
      container.listen(electricityProvider, (_, _) {});
      await container.read(electricityProvider.future);

      final personal = const CardElectricRoom(
        application: ElectricityClient.directory,
        area: CardChoice('40', '翔安笃行区'),
        building: CardChoice('DX10', 'DX10'),
        id: '3021',
        name: '3021',
      );
      final shared = await container
          .read(electricityProvider.notifier)
          .autoDetectSharedRoom(personal);
      expect(shared?.id, '0302');
      expect(readCount, 1);

      // Subsequent call on fresh notifier returns already-saved room with 0 extra reads.
      await container.read(electricityProvider.future);
      final again = await container
          .read(electricityProvider.notifier)
          .autoDetectSharedRoom(personal);
      expect(again?.id, '0302');
      expect(readCount, 1);
    },
  );
}
