import 'dart:convert';
import 'package:cookie_jar/cookie_jar.dart';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:xmu_hub/app/app_metric.dart';
import 'package:xmu_hub/core/identity/device_identity.dart';
import 'package:xmu_hub/core/network/rate_limiter.dart';
import 'package:xmu_hub/core/network/tron_http_client.dart';
import 'package:xmu_hub/core/storage/secure_store.dart';
import 'package:xmu_hub/features/academic/academic_session.dart';
import 'package:xmu_hub/features/monitor/detection_window.dart';
import 'package:xmu_hub/features/rollcall/rollcall_repository.dart';
import 'package:xmu_hub/features/schedule/academic_calendar.dart';
import 'package:xmu_hub/features/schedule/academic_providers.dart';
import 'package:xmu_hub/features/schedule/academic_schedule.dart';
import 'package:xmu_hub/features/schedule/academic_timetable_reader.dart';
import 'package:xmu_hub/features/ta_grading/ta_models.dart';
import 'package:xmu_hub/features/ta_management/ta_management_client.dart';

class _RadarAdapter implements HttpClientAdapter {
  int radarRequests = 0;

  @override
  void close({bool force = false}) {}

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<List<int>>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    radarRequests++;
    return ResponseBody.fromString(
      jsonEncode({
        'rollcalls': [
          {
            'rollcall_id': 77,
            'course_id': 42,
            'course_title': '测试课程',
            'status': 'on_call_fine',
            'is_radar': false,
            'is_number': false,
            'source': 'qr',
            'rollcall_time': '2026-10-20T01:00:00Z',
          },
        ],
      }),
      200,
      headers: {
        Headers.contentTypeHeader: [Headers.jsonContentType],
      },
    );
  }
}

class _PagedTaSession extends AcademicSession {
  _PagedTaSession() : super(store: SecureStore.memory());
  final pagesRequested = <String, List<int>>{};

  @override
  Future<void> connect(
    int uid, {
    required String applicationId,
    CookieJar? sso,
    String? username,
    String? password,
  }) async {}

  @override
  Future<Map<String, dynamic>> json(
    String path, {
    Map<String, dynamic>? data,
    Map<String, dynamic>? headers,
  }) async {
    final block = path.split('/').last.replaceAll('.do', '');
    final page = data?['pageNumber'] as int? ?? 1;
    pagesRequested.putIfAbsent(block, () => []).add(page);
    if (block == 'zjsq_wdsq_lbcx') {
      final rows = page == 1
          ? [
              {'WID': 'a1', 'KCMC': '课程1'},
              {'WID': 'a2', 'KCMC': '课程2'},
            ]
          : [
              {'WID': 'a3', 'KCMC': '课程3'},
            ];
      return {
        'code': '0',
        'datas': {
          block: {'rows': rows, 'totalSize': 3},
        },
      };
    }
    return {
      'code': '0',
      'datas': {
        block: {
          'rows': block == 'pcsz_lbcx'
              ? [
                  {'WID': 'b1', 'ZT': '1'},
                ]
              : [],
          'totalSize': block == 'pcsz_lbcx' ? 1 : 0,
        },
      },
    };
  }
}

void main() {
  test('manual fetchActive bypasses a closed DetectionWindow', () async {
    final adapter = _RadarAdapter();
    final store = SecureStore.memory();
    final http = TronHttpClient(
      store: store,
      dio: Dio()..httpClientAdapter = adapter,
      cookieJar: CookieJar(),
      rateLimiter: RateLimiter(minInterval: Duration.zero, maxPerMinute: 10000),
    );
    final repo = RollcallRepository(
      http: http,
      identity: DeviceIdentity(store),
      loadDetectionWindow: () async => const DetectionWindow(
        enabled: true,
        startMinute: 8 * 60,
        endMinute: 9 * 60,
      ),
      discoveryClock: () => DateTime(2026, 10, 20, 22, 0),
    );

    await expectLater(
      repo.fetchActive(manual: false),
      throwsA(isA<DetectionWindowClosed>()),
    );
    expect(adapter.radarRequests, 0);

    final items = await repo.fetchActive(manual: true);
    expect(adapter.radarRequests, 1);
    expect(items, hasLength(1));
    expect(items.single.rollcallId, 77);
  });

  test('DST-safe calendar arithmetic preserves whole-day offsets', () {
    expect(
      formatRelativeDayTag(DateTime(2026, 3, 9, 8), DateTime(2026, 3, 8, 23)),
      '明天',
    );
    expect(
      formatRelativeDayTag(DateTime(2026, 11, 2, 1), DateTime(2026, 11, 1, 23)),
      '明天',
    );
    final info = SemesterInfo(term: '20252', start: DateTime(2026, 3, 2));
    expect(info.weekLabel(DateTime(2026, 3, 2)), '第1周');
    expect(info.weekLabel(DateTime(2026, 3, 9)), '第2周');
    expect(
      academicMonday('20992', 3, DateTime(2026, 3, 18)),
      DateTime(2026, 3, 2),
    );
  });

  test('malformed TA and schedule payloads throw FormatException', () {
    expect(
      () => TaAssignment.parse({'id': 1, 'title': 123}),
      throwsFormatException,
    );
    expect(
      () => TaScoreRecord.parse({'id': 1, 'created_at': 42, 'final_score': 90}),
      throwsFormatException,
    );
    expect(
      () => TaZip.parse({
        'zip': {'id': 1, 'status': 123},
      }),
      throwsFormatException,
    );
    expect(
      () => AcademicSchedule.parse(
        term: '20261',
        monday: DateTime(2026, 9, 7),
        at: DateTime(2026, 9, 7),
        payload: {
          'success': true,
          'pkjgList': ['not-a-map'],
        },
        clock: const {},
      ),
      throwsFormatException,
    );
    expect(
      () => selectAcademicTerm(['not-a-map'], DateTime(2026, 9, 10)),
      throwsFormatException,
    );
  });

  test('TaManagementClient.fetchOverview paginates multi-page blocks', () async {
    final session = _PagedTaSession();
    final client = TaManagementClient(session);
    addTearDown(session.close);

    final snapshot = await client.fetchOverview(uid: 42);
    expect(snapshot.applications, hasLength(3));
    expect(session.pagesRequested['zjsq_wdsq_lbcx'], [1, 2]);
  });
}
