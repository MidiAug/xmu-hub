import 'package:cookie_jar/cookie_jar.dart';

import '../academic/academic_session.dart';
import 'ta_management_models.dart';

const taManagementAppId = '6913767517502359';
const taManagementBasePath = '/gsapp/sys/zjglappxmu';
final taManagementWebUri = Uri.parse(
  'https://jw.xmu.edu.cn/gsapp/sys/zjglappxmu/*default/index.do',
);

/// Read-only transport. The caller owns the injected session and its lifetime.
class TaManagementClient {
  TaManagementClient(this.session);
  final AcademicSession session;

  static const _overviewPageSize = 100;
  static const _maxOverviewPages = 20;

  Future<TaManagementSnapshot> fetchOverview({
    required int uid,
    CookieJar? sso,
    String? username,
    String? password,
    DateTime? now,
  }) async {
    await session.connect(
      uid,
      applicationId: taManagementAppId,
      sso: sso,
      username: username,
      password: password,
    );
    var batchRows = await _queryAll('modules/zjkhsq/pcsz_lbcx.do', 'pcsz_lbcx');
    if (batchRows.isEmpty) {
      batchRows = await _queryAll('*default/index/pcsz_lbcx.do', 'pcsz_lbcx');
    }
    final batches = batchRows.map(TaBatchSetting.fromJson).toList();
    final applications = await _queryAll(
      'modules/zjsq/zjsq_wdsq_lbcx.do',
      'zjsq_wdsq_lbcx',
    );
    final assessments = await _queryAll(
      'modules/zjkhsq/zjkhsq_lbcx.do',
      'zjkhsq_lbcx',
    );
    final credits = await _queryAll(
      'modules/zjxfrdsq/zjxfrdsqcx.do',
      'zjxfrdsqcx',
    );
    TaBatchSetting? active;
    for (final batch in batches) {
      if (batch.active) {
        active = batch;
        break;
      }
    }
    return TaManagementSnapshot(
      fetchedAt: now ?? DateTime.now(),
      activeBatch: active,
      batches: batches,
      applications: applications.map(TaApplicationRecord.fromJson).toList(),
      assessments: assessments.map(TaAssessmentRecord.fromJson).toList(),
      creditRecognitions: credits
          .map(TaCreditRecognitionRecord.fromJson)
          .toList(),
    );
  }

  Future<List<Map<String, dynamic>>> _queryAll(
    String path,
    String block,
  ) async {
    final all = <Map<String, dynamic>>[];
    for (var page = 1; page <= _maxOverviewPages; page++) {
      final result = await _query(
        path,
        block,
        data: {'pageNumber': page, 'pageSize': _overviewPageSize},
        paginated: true,
      );
      all.addAll(result.rows);
      final total = result.totalSize;
      if (total < 0) return all;
      if (all.length >= total) {
        if (all.length != total) {
          throw FormatException('助教管理响应不完整：$block');
        }
        return all;
      }
      if (result.rows.isEmpty) {
        throw FormatException('助教管理响应不完整：$block');
      }
    }
    throw FormatException('助教管理响应不完整：$block');
  }

  Future<TaTeachingClassPage> fetchTeachingClasses({
    required int uid,
    String? batchWid,
    String? keyword,
    String? source,
    String? department,
    int pageNumber = 1,
    int pageSize = 20,
    CookieJar? sso,
    String? username,
    String? password,
  }) async {
    if (pageNumber < 1 || pageSize < 1) {
      throw ArgumentError('分页页码和大小必须为正数');
    }
    await session.connect(
      uid,
      applicationId: taManagementAppId,
      sso: sso,
      username: username,
      password: password,
    );
    final data = <String, dynamic>{
      'pageNumber': pageNumber,
      'pageSize': pageSize,
    };
    for (final entry in {
      'PCSZ_WID': batchWid,
      'KCMC': keyword,
      'JXBSJLY': source,
      'KKDW': department,
    }.entries) {
      if (entry.value != null && entry.value!.trim().isNotEmpty) {
        data[entry.key] = entry.value!.trim();
      }
    }
    final result = await _query(
      'modules/zjsq/zjsq_jxb_lbcx.do',
      'zjsq_jxb_lbcx',
      data: data,
      paginated: true,
    );
    return TaTeachingClassPage(
      items: result.rows.map(TaTeachingClassItem.fromJson).toList(),
      totalSize: result.totalSize,
      pageNumber: result.pageNumber ?? pageNumber,
      pageSize: result.pageSize ?? pageSize,
    );
  }

  Future<
    ({
      List<Map<String, dynamic>> rows,
      int totalSize,
      int? pageNumber,
      int? pageSize,
    })
  >
  _query(
    String path,
    String block, {
    Map<String, dynamic> data = const {},
    bool paginated = false,
  }) async {
    final value = await session.json('$taManagementBasePath/$path', data: data);
    final datas = value['datas'];
    final node = datas is Map ? datas[block] : null;
    if ('${value['code']}' != '0' || node is! Map || node['rows'] is! List) {
      throw FormatException('助教管理响应格式异常：$block');
    }
    final raw = node['rows'] as List;
    final total = _count(node['totalSize'], fallback: -1);
    if (!paginated && total >= 0 && total != raw.length) {
      throw FormatException('助教管理响应不完整：$block');
    }
    final rows = raw.map((row) {
      if (row is! Map<String, dynamic>) {
        throw FormatException('助教管理记录格式异常：$block');
      }
      return row;
    }).toList();
    return (
      rows: rows,
      totalSize: total,
      pageNumber: node['pageNumber'] == null
          ? null
          : _count(node['pageNumber'], positive: true),
      pageSize: node['pageSize'] == null
          ? null
          : _count(node['pageSize'], positive: true),
    );
  }
}

int _count(Object? value, {int fallback = -1, bool positive = false}) {
  if (value == null) return fallback;
  final count = int.tryParse('$value');
  if (count == null || (positive && count < 1) || (!positive && count < -1)) {
    throw const FormatException('助教管理分页格式异常');
  }
  return count;
}
