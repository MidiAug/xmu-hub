import 'package:xmu_hub/core/academic/rollcall_type.dart';
import 'package:xmu_hub/core/capabilities/platform_ports.dart';

export 'package:xmu_hub/core/academic/course_rollcall_record.dart';
export 'package:xmu_hub/core/academic/rollcall_type.dart';

class RollcallItem {
  const RollcallItem({
    required this.rollcallId,
    required this.courseTitle,
    required this.createdByName,
    required this.type,
    required this.status,
    required this.rollcallStatus,
    required this.isExpired,
    required this.scored,
    this.departmentName = '',
    this.raw = const {},
    this.numberCode,
    this.numberCodeError,
  });

  PlatformRollcallAlert get platformAlert => (
    rollcallId: rollcallId,
    courseTitle: courseTitle,
    typeLabel: type == RollcallType.unknown ? null : typeLabel,
  );

  final int rollcallId;
  final String courseTitle;
  final String createdByName;
  final String departmentName;
  final RollcallType type;
  final String status;
  final String rollcallStatus;
  final bool isExpired;
  final bool scored;
  final Map<String, dynamic> raw;

  /// Populated for [RollcallType.number] after the timetable rollcall fetch.
  final String? numberCode;

  /// Set when number fetch failed or field missing.
  final String? numberCodeError;

  bool get isAnswered => status == 'on_call_fine';

  bool get isNumber => type == RollcallType.number;
  bool get isRadar => type == RollcallType.radar;
  bool get isQrcode => type == RollcallType.qrcode;

  Map<String, dynamic> toMonitorJson() => {
    ...raw,
    'rollcall_id': rollcallId,
    'course_title': courseTitle,
    'created_by_name': createdByName,
    'department_name': departmentName,
    'is_number': isNumber,
    'is_radar': isRadar,
    'is_qrcode': isQrcode,
    'status': status,
    'rollcall_status': rollcallStatus,
    'is_expired': isExpired,
    'scored': scored,
    'cachedNumberCode': isNumber ? numberCode : null,
  };

  /// Best-effort course id from list payload (for assist same-course filter).
  String? get courseId {
    for (final k in const [
      'course_id',
      'courseId',
      'cid',
      'teaching_unit_id',
    ]) {
      final v = raw[k];
      if (v != null && '$v'.trim().isNotEmpty) return '$v'.trim();
    }
    return null;
  }

  String get typeLabel => switch (type) {
    RollcallType.number => '数字',
    RollcallType.radar => '雷达',
    RollcallType.qrcode => '二维码',
    RollcallType.unknown => '未知',
  };

  RollcallItem copyWith({
    String? status,
    String? numberCode,
    String? numberCodeError,
    bool clearNumberCode = false,
    bool clearNumberCodeError = false,
  }) {
    return RollcallItem(
      rollcallId: rollcallId,
      courseTitle: courseTitle,
      createdByName: createdByName,
      departmentName: departmentName,
      type: type,
      status: status ?? this.status,
      rollcallStatus: rollcallStatus,
      isExpired: isExpired,
      scored: scored,
      raw: raw,
      numberCode: clearNumberCode ? null : (numberCode ?? this.numberCode),
      numberCodeError: clearNumberCodeError
          ? null
          : (numberCodeError ?? this.numberCodeError),
    );
  }

  factory RollcallItem.fromJson(Map<String, dynamic> d) {
    final type = resolveRollcallType(d);

    return RollcallItem(
      rollcallId: (d['rollcall_id'] as num).toInt(),
      courseTitle: (d['course_title'] as String?) ?? '',
      createdByName: (d['created_by_name'] as String?) ?? '',
      departmentName: (d['department_name'] as String?) ?? '',
      type: type,
      status: (d['status'] as String?) ?? '',
      rollcallStatus: (d['rollcall_status'] as String?) ?? '',
      isExpired: d['is_expired'] == true,
      scored: d['scored'] == true,
      raw: d,
      numberCode: type == RollcallType.number && d['cachedNumberCode'] is String
          ? d['cachedNumberCode'] as String
          : null,
    );
  }
}

class AnswerResult {
  const AnswerResult({
    required this.ok,
    this.message,
    this.raw = const {},
    this.status,
  });

  final bool ok;
  final String? message;
  final Map<String, dynamic> raw;
  final int? status;

  /// Only explicit server location validation failures require correction.
  bool get isLocationRejected {
    if (ok ||
        status == 401 ||
        status == 429 ||
        (status != null && status! >= 500)) {
      return false;
    }
    final reason = [
      raw['code'],
      raw['error_code'],
      raw['error'],
      raw['message'],
      message,
    ].whereType<String>().join(' ').toLowerCase();
    if (RegExp(
      r'权限|登录|过期|已结束|未开始|时间|超时|permission|unauthori[sz]ed|forbidden|expired|ended|not[_ -]started|timeout|rate[_ -]limit',
    ).hasMatch(reason)) {
      return false;
    }
    if (reason.contains('radar_out_of_rollcall_scope')) return true;
    final distance = raw['distance'];
    if (distance is num &&
        distance.isFinite &&
        distance > 0 &&
        (status == 400 || status == 403 || status == 422)) {
      return true;
    }
    return RegExp(
      r'out[_ -]of[_ -](?:range|bounds)|too[_ -]far|not[_ -]in[_ -]range|invalid[_ -](?:location|position)|(?:location|position)[_ -](?:invalid|out[_ -]of[_ -]range)|距离(?:过远|超出)|(?:不在|超出).{0,10}(?:签到|定位|位置).{0,4}范围|(?:签到|定位|位置).{0,10}(?:不在|超出).{0,4}范围|(?:位置|定位|签到范围).{0,6}(?:校验失败|验证失败)',
    ).hasMatch(reason);
  }
}

class RollcallHistoryEntry {
  const RollcallHistoryEntry({
    required this.rollcallId,
    required this.courseTitle,
    required this.typeLabel,
    required this.ok,
    required this.at,
    this.detail,
  });

  final int rollcallId;
  final String courseTitle;
  final String typeLabel;
  final bool ok;
  final DateTime at;
  final String? detail;

  Map<String, dynamic> toJson() => {
    'rollcallId': rollcallId,
    'courseTitle': courseTitle,
    'typeLabel': typeLabel,
    'ok': ok,
    'at': at.toIso8601String(),
    'detail': detail,
  };

  factory RollcallHistoryEntry.fromJson(Map<String, dynamic> j) {
    return RollcallHistoryEntry(
      rollcallId: (j['rollcallId'] as num).toInt(),
      courseTitle: j['courseTitle'] as String? ?? '',
      typeLabel: j['typeLabel'] as String? ?? '',
      ok: j['ok'] == true,
      at: DateTime.tryParse(j['at'] as String? ?? '') ?? DateTime.now(),
      detail: j['detail'] as String?,
    );
  }
}
