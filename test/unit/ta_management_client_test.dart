import 'dart:convert';
import 'package:cookie_jar/cookie_jar.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:xmu_rollcall/core/storage/secure_store.dart';
import 'package:xmu_rollcall/features/academic/academic_session.dart';
import 'package:xmu_rollcall/features/ta_management/ta_management_client.dart';
import 'package:xmu_rollcall/features/ta_management/ta_management_models.dart';

Map<String, dynamic> response(String block, List<dynamic> rows, {int? total}) =>
    {
      'code': '0',
      'datas': {
        block: {'rows': rows, 'totalSize': total ?? rows.length},
      },
    };

class _Session extends AcademicSession {
  _Session() : super(store: SecureStore.memory());
  final calls = <String>[];
  final bodies = <Map<String, dynamic>?>[];
  final replies = <String, Map<String, dynamic>>{};
  Object? failure;
  int? uid;
  CookieJar? sso;
  String? username, password;
  @override
  Future<void> connect(
    int uid, {
    required String applicationId,
    CookieJar? sso,
    String? username,
    String? password,
  }) async {
    calls.add(applicationId);
    this.uid = uid;
    this.sso = sso;
    this.username = username;
    this.password = password;
    if (failure != null) throw failure!;
  }

  @override
  Future<Map<String, dynamic>> json(
    String path, {
    Map<String, dynamic>? data,
    Map<String, dynamic>? headers,
  }) async {
    calls.add(path);
    bodies.add(data);
    final block = path.split('/').last.replaceAll('.do', '');
    return replies[path] ?? replies[block] ?? response(block, []);
  }
}

void main() {
  late _Session session;
  late TaManagementClient client;
  setUp(() {
    session = _Session();
    client = TaManagementClient(session);
  });
  tearDown(() => session.close());
  const row = <String, dynamic>{
    'WID': 'record',
    'PCSZ_WID': 'batch',
    'XNXQDM': '20261',
    'XNXQDM_DISPLAY': '秋季',
    'KCDM': 'course',
    'KCMC': '课程',
    'BJDM': 'class',
    'BJMC': '教学班',
    'GKCC_DISPLAY': '研究生课程',
    'KKDW_DISPLAY': '学院',
    'JXBSJLY_DISPLAY': '研究生',
    'SQKSSJ': '2026-09-01',
    'SQJSSJ': '2026-09-30',
    'KHKSSJ': '2026-12-01',
    'KHJSSJ': '2026-12-31',
    'SHZT': '2',
    'SHZT_DISPLAY': '审核通过',
    'SQSJ': '2026-09-02',
    'KCXF': '2.5',
    'ZXS': 32,
    'XKRS': '40',
    'RKJS': '测试教师',
    'PKSJDD': '测试地点',
    'SFSQ': '1',
    'SQRS': '已申请1',
    'KHJG': '1',
    'KHJG_DISPLAY': '通过',
    'RKJSKHPY': '良好',
    'SJGZXS': '12.5',
    'ZYGZNR': '辅助教学',
    'SQRDLX_DISPLAY': '实践',
    'RDXF': '1',
    'SQXZ': '须知',
    'ZT': '1',
    'XH': 'sensitive-fixture',
  };

  test(
    'overview connects once, reads four blocks in order and roundtrips cache',
    () async {
      for (final block in [
        'pcsz_lbcx',
        'zjsq_wdsq_lbcx',
        'zjkhsq_lbcx',
        'zjxfrdsqcx',
      ]) {
        session.replies[block] = response(block, [
          row,
        ], total: block == 'pcsz_lbcx' ? -1 : 1);
      }
      final at = DateTime.utc(2026, 12, 3);
      final jar = CookieJar();
      final result = await client.fetchOverview(
        uid: 7,
        sso: jar,
        username: 'fixture',
        password: 'fixture',
        now: at,
      );
      expect(session.uid, 7);
      expect(session.sso, same(jar));
      expect(session.username, 'fixture');
      expect(session.password, 'fixture');
      expect(session.calls, [
        taManagementAppId,
        '$taManagementBasePath/modules/zjkhsq/pcsz_lbcx.do',
        '$taManagementBasePath/modules/zjsq/zjsq_wdsq_lbcx.do',
        '$taManagementBasePath/modules/zjkhsq/zjkhsq_lbcx.do',
        '$taManagementBasePath/modules/zjxfrdsq/zjxfrdsqcx.do',
      ]);
      expect(session.bodies.every((e) => e != null), isTrue);
      expect(result.activeBatch!.notice, '须知');
      expect(result.applications.single.batchWid, 'batch');
      expect(result.applications.single.appliedAt, '2026-09-02');
      final assessment = result.assessments.single;
      expect(assessment.recognitionType, '实践');
      expect(assessment.actualHours, 12.5);
      expect(assessment.teacherComment, '良好');
      expect(assessment.resultLabel, '通过');
      expect(result.creditRecognitions.single.recognizedCredits, 1);
      final encoded = jsonEncode(result.toJson());
      expect(encoded, isNot(contains('sensitive-fixture')));
      expect(
        TaManagementSnapshot.fromJson(jsonDecode(encoded)).toJson(),
        result.toJson(),
      );
      expect(() => result.batches.clear(), throwsUnsupportedError);
      expect(() => result.applications.clear(), throwsUnsupportedError);
      expect(() => result.assessments.clear(), throwsUnsupportedError);
      expect(() => result.creditRecognitions.clear(), throwsUnsupportedError);
      expect(result.fetchedAt, at);
    },
  );

  test('empty batches fall back once; other empty blocks are valid', () async {
    final result = await client.fetchOverview(uid: 1);
    expect(result.activeBatch, isNull);
    expect(result.applications, isEmpty);
    expect(result.assessments, isEmpty);
    expect(result.creditRecognitions, isEmpty);
    expect(
      session.calls[2],
      '$taManagementBasePath/*default/index/pcsz_lbcx.do',
    );
    expect(session.calls, hasLength(6));
    session.calls.clear();
    session.replies['$taManagementBasePath/*default/index/pcsz_lbcx.do'] =
        response('pcsz_lbcx', [row]);
    expect((await client.fetchOverview(uid: 1)).activeBatch!.wid, 'record');
  });

  test('teaching list requests one page with only nonempty filters', () async {
    session.replies['zjsq_jxb_lbcx'] = response('zjsq_jxb_lbcx', [
      row,
    ], total: 1481);
    final page = await client.fetchTeachingClasses(
      uid: 1,
      batchWid: ' batch ',
      keyword: '课程',
      source: 'grad',
      department: 'dept',
      pageNumber: 2,
      pageSize: 1,
    );
    expect(session.calls, hasLength(2));
    expect(session.bodies.single, {
      'pageNumber': 2,
      'pageSize': 1,
      'PCSZ_WID': 'batch',
      'KCMC': '课程',
      'JXBSJLY': 'grad',
      'KKDW': 'dept',
    });
    expect(page.totalSize, 1481);
    expect(page.pageNumber, 2);
    expect(page.hasMore, isTrue);
    expect(page.items.single.credits, 2.5);
    expect(page.items.single.enrolledCount, 40);
    expect(page.items.single.applied, isTrue);
    expect(
      TaTeachingClassPage.fromJson(
        jsonDecode(jsonEncode(page.toJson())),
      ).toJson(),
      page.toJson(),
    );
    expect(() => page.items.clear(), throwsUnsupportedError);
    session.bodies.clear();
    session.replies.clear();
    final empty = await client.fetchTeachingClasses(
      uid: 1,
      keyword: ' ',
      source: '',
    );
    expect(empty.hasMore, isFalse);
    expect(session.bodies.single, {'pageNumber': 1, 'pageSize': 20});
  });

  test('server pagination and unknown totals are retained', () async {
    final data = response('zjsq_jxb_lbcx', [row], total: -1);
    final node = (data['datas'] as Map)['zjsq_jxb_lbcx'] as Map;
    node['pageNumber'] = '3';
    node['pageSize'] = '1';
    session.replies['zjsq_jxb_lbcx'] = data;
    final page = await client.fetchTeachingClasses(uid: 1);
    expect(page.totalSize, -1);
    expect(page.pageNumber, 3);
    expect(page.pageSize, 1);
    expect(page.hasMore, isTrue);
    node['totalSize'] = 3;
    expect((await client.fetchTeachingClasses(uid: 1)).hasMore, isFalse);
  });

  for (final error in [
    const AcademicApplicationDenied(),
    const AcademicLoginRequired(),
  ]) {
    test(
      'connection failures propagate without querying: ${error.runtimeType}',
      () async {
        session.failure = error;
        await expectLater(client.fetchOverview(uid: 1), throwsA(same(error)));
        await expectLater(
          client.fetchTeachingClasses(uid: 1),
          throwsA(same(error)),
        );
        expect(session.bodies, isEmpty);
      },
    );
  }

  test('invalid responses fail safely without leaking response data', () async {
    final invalid = <Map<String, dynamic>>[
      {'code': '9', 'message': 'sensitive-fixture'},
      {'code': '0', 'datas': {}},
      {
        'code': '0',
        'datas': {
          'pcsz_lbcx': {'rows': {}, 'XH': 'sensitive-fixture'},
        },
      },
      response('pcsz_lbcx', ['sensitive-fixture']),
      response('pcsz_lbcx', [], total: 2),
      {
        'code': '0',
        'datas': {
          'pcsz_lbcx': {'rows': [], 'totalSize': 'bad'},
        },
      },
    ];
    for (final value in invalid) {
      session.replies['pcsz_lbcx'] = value;
      await expectLater(
        client.fetchOverview(uid: 1),
        throwsA(
          isA<FormatException>().having(
            (e) => e.toString(),
            'safe message',
            isNot(contains('sensitive-fixture')),
          ),
        ),
      );
    }
    session.replies['zjsq_jxb_lbcx'] = response('zjsq_jxb_lbcx', [
      {'KCXF': 'NaN'},
    ]);
    await expectLater(
      client.fetchTeachingClasses(uid: 1),
      throwsFormatException,
    );
    await expectLater(
      client.fetchTeachingClasses(uid: 1, pageSize: 0),
      throwsArgumentError,
    );
    await expectLater(
      client.fetchTeachingClasses(uid: 1, pageNumber: 0),
      throwsArgumentError,
    );
  });

  test(
    'field fallbacks, absent credit fields and strict numeric validation',
    () {
      expect(
        TaBatchSetting.fromJson({
          'XNXQDM_DISPLAY': '',
          'XNXQMC': '学期',
        }).termLabel,
        '学期',
      );
      expect(TaApplicationRecord.fromJson({'GKCC': '本科'}).courseLevel, '本科');
      final item = TaTeachingClassItem.fromJson({
        'KKDW': '学院',
        'JXBSJLY': '来源',
      });
      expect(item.department, '学院');
      expect(item.sourceLabel, '来源');
      expect(item.applied, isFalse);
      expect(TaCreditRecognitionRecord.fromJson({}).recognizedCredits, isNull);
      expect(TaCreditRecognitionRecord.fromJson({}).courseName, '');
      expect(
        () => TaTeachingClassItem.fromJson({'XKRS': 2.5}),
        throwsFormatException,
      );
      expect(
        () => TaAssessmentRecord.fromJson({'SJGZXS': 'invalid'}),
        throwsFormatException,
      );
      expect(
        () => TaManagementSnapshot.fromJson({'version': 2}),
        throwsFormatException,
      );
      expect(
        () => TaManagementSnapshot.fromJson({'version': 1, 'fetchedAt': 'bad'}),
        throwsFormatException,
      );
    },
  );
}
