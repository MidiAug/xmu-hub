// Protocol dates remain official text; no local timezone is inferred.
String _text(Object? value) => value?.toString().trim() ?? '';
Object? _field(Map<String, dynamic> value, String name, List<String> keys) {
  if (value.containsKey(name)) return value[name];
  for (final key in keys) {
    if (_text(value[key]).isNotEmpty) return value[key];
  }
  return null;
}

double? _number(Object? value) {
  if (_text(value).isEmpty) return null;
  final number = double.tryParse(_text(value));
  if (number == null || !number.isFinite) {
    throw const FormatException('助教管理数值格式异常');
  }
  return number;
}

int? _integer(Object? value) {
  final number = _number(value);
  if (number == null) return null;
  if (number != number.truncateToDouble()) {
    throw const FormatException('助教管理整数格式异常');
  }
  return number.toInt();
}

Map<String, dynamic> _map(Object? value) {
  if (value is! Map<String, dynamic>) {
    throw const FormatException('助教管理记录格式异常');
  }
  return value;
}

List<T> _list<T>(Object? value, T Function(Map<String, dynamic>) parse) {
  if (value is! List) throw const FormatException('助教管理列表格式异常');
  return value.map((e) => parse(_map(e))).toList();
}

class TaBatchSetting {
  const TaBatchSetting({
    this.wid = '',
    this.termCode = '',
    this.termLabel = '',
    this.applyStart = '',
    this.applyEnd = '',
    this.assessStart = '',
    this.assessEnd = '',
    this.notice = '',
    this.active = false,
  });
  final String wid;
  final String termCode;
  final String termLabel;
  final String applyStart;
  final String applyEnd;
  final String assessStart;
  final String assessEnd;
  final String notice;
  final bool active;
  Map<String, dynamic> toJson() => {
    'wid': wid,
    'termCode': termCode,
    'termLabel': termLabel,
    'applyStart': applyStart,
    'applyEnd': applyEnd,
    'assessStart': assessStart,
    'assessEnd': assessEnd,
    'notice': notice,
    'active': active,
  };
  factory TaBatchSetting.fromJson(Map<String, dynamic> value) => TaBatchSetting(
    wid: _text(_field(value, 'wid', ['WID'])),
    termCode: _text(_field(value, 'termCode', ['XNXQDM'])),
    termLabel: _text(_field(value, 'termLabel', ['XNXQDM_DISPLAY', 'XNXQMC'])),
    applyStart: _text(_field(value, 'applyStart', ['SQKSSJ'])),
    applyEnd: _text(_field(value, 'applyEnd', ['SQJSSJ'])),
    assessStart: _text(_field(value, 'assessStart', ['KHKSSJ'])),
    assessEnd: _text(_field(value, 'assessEnd', ['KHJSSJ'])),
    notice: _text(_field(value, 'notice', ['SQXZ'])),
    active:
        (_field(value, 'active', ['ZT']) == true ||
        _text(_field(value, 'active', ['ZT'])) == '1'),
  );
}

class TaApplicationRecord {
  const TaApplicationRecord({
    this.wid = '',
    this.batchWid = '',
    this.termCode = '',
    this.termLabel = '',
    this.courseCode = '',
    this.courseName = '',
    this.classCode = '',
    this.className = '',
    this.courseLevel = '',
    this.statusCode = '',
    this.statusLabel = '',
    this.applyStart = '',
    this.applyEnd = '',
    this.appliedAt = '',
  });
  final String wid;
  final String batchWid;
  final String termCode;
  final String termLabel;
  final String courseCode;
  final String courseName;
  final String classCode;
  final String className;
  final String courseLevel;
  final String statusCode;
  final String statusLabel;
  final String applyStart;
  final String applyEnd;
  final String appliedAt;
  Map<String, dynamic> toJson() => {
    'wid': wid,
    'batchWid': batchWid,
    'termCode': termCode,
    'termLabel': termLabel,
    'courseCode': courseCode,
    'courseName': courseName,
    'classCode': classCode,
    'className': className,
    'courseLevel': courseLevel,
    'statusCode': statusCode,
    'statusLabel': statusLabel,
    'applyStart': applyStart,
    'applyEnd': applyEnd,
    'appliedAt': appliedAt,
  };
  factory TaApplicationRecord.fromJson(
    Map<String, dynamic> value,
  ) => TaApplicationRecord(
    wid: _text(_field(value, 'wid', ['WID'])),
    batchWid: _text(_field(value, 'batchWid', ['PCSZ_WID'])),
    termCode: _text(_field(value, 'termCode', ['XNXQDM'])),
    termLabel: _text(_field(value, 'termLabel', ['XNXQDM_DISPLAY', 'XNXQMC'])),
    courseCode: _text(_field(value, 'courseCode', ['KCDM'])),
    courseName: _text(_field(value, 'courseName', ['KCMC'])),
    classCode: _text(_field(value, 'classCode', ['BJDM'])),
    className: _text(_field(value, 'className', ['BJMC'])),
    courseLevel: _text(_field(value, 'courseLevel', ['GKCC_DISPLAY', 'GKCC'])),
    statusCode: _text(_field(value, 'statusCode', ['SHZT'])),
    statusLabel: _text(_field(value, 'statusLabel', ['SHZT_DISPLAY'])),
    applyStart: _text(_field(value, 'applyStart', ['SQKSSJ'])),
    applyEnd: _text(_field(value, 'applyEnd', ['SQJSSJ'])),
    appliedAt: _text(_field(value, 'appliedAt', ['SQSJ'])),
  );
}

class TaTeachingClassItem {
  const TaTeachingClassItem({
    this.batchWid = '',
    this.termCode = '',
    this.termLabel = '',
    this.courseCode = '',
    this.courseName = '',
    this.classCode = '',
    this.className = '',
    this.department = '',
    this.courseLevel = '',
    this.sourceLabel = '',
    this.credits,
    this.totalHours,
    this.enrolledCount,
    this.teacher = '',
    this.scheduleLocation = '',
    this.applied = false,
    this.applicantSummary = '',
  });
  final String batchWid;
  final String termCode;
  final String termLabel;
  final String courseCode;
  final String courseName;
  final String classCode;
  final String className;
  final String department;
  final String courseLevel;
  final String sourceLabel;
  final double? credits;
  final double? totalHours;
  final int? enrolledCount;
  final String teacher;
  final String scheduleLocation;
  final bool applied;
  final String applicantSummary;
  Map<String, dynamic> toJson() => {
    'batchWid': batchWid,
    'termCode': termCode,
    'termLabel': termLabel,
    'courseCode': courseCode,
    'courseName': courseName,
    'classCode': classCode,
    'className': className,
    'department': department,
    'courseLevel': courseLevel,
    'sourceLabel': sourceLabel,
    'credits': credits,
    'totalHours': totalHours,
    'enrolledCount': enrolledCount,
    'teacher': teacher,
    'scheduleLocation': scheduleLocation,
    'applied': applied,
    'applicantSummary': applicantSummary,
  };
  factory TaTeachingClassItem.fromJson(
    Map<String, dynamic> value,
  ) => TaTeachingClassItem(
    batchWid: _text(_field(value, 'batchWid', ['PCSZ_WID'])),
    termCode: _text(_field(value, 'termCode', ['XNXQDM'])),
    termLabel: _text(_field(value, 'termLabel', ['XNXQDM_DISPLAY', 'XNXQMC'])),
    courseCode: _text(_field(value, 'courseCode', ['KCDM'])),
    courseName: _text(_field(value, 'courseName', ['KCMC'])),
    classCode: _text(_field(value, 'classCode', ['BJDM'])),
    className: _text(_field(value, 'className', ['BJMC'])),
    department: _text(_field(value, 'department', ['KKDW_DISPLAY', 'KKDW'])),
    courseLevel: _text(_field(value, 'courseLevel', ['GKCC_DISPLAY'])),
    sourceLabel: _text(
      _field(value, 'sourceLabel', ['JXBSJLY_DISPLAY', 'JXBSJLY']),
    ),
    credits: _number(_field(value, 'credits', ['KCXF'])),
    totalHours: _number(_field(value, 'totalHours', ['ZXS'])),
    enrolledCount: _integer(_field(value, 'enrolledCount', ['XKRS'])),
    teacher: _text(_field(value, 'teacher', ['RKJS'])),
    scheduleLocation: _text(_field(value, 'scheduleLocation', ['PKSJDD'])),
    applied:
        (_field(value, 'applied', ['SFSQ']) == true ||
        _text(_field(value, 'applied', ['SFSQ'])) == '1'),
    applicantSummary: _text(_field(value, 'applicantSummary', ['SQRS'])),
  );
}

class TaAssessmentRecord {
  const TaAssessmentRecord({
    this.wid = '',
    this.batchWid = '',
    this.termCode = '',
    this.termLabel = '',
    this.courseCode = '',
    this.courseName = '',
    this.classCode = '',
    this.className = '',
    this.department = '',
    this.courseLevel = '',
    this.sourceLabel = '',
    this.teacher = '',
    this.scheduleLocation = '',
    this.assessStart = '',
    this.assessEnd = '',
    this.statusCode = '',
    this.statusLabel = '',
    this.resultCode = '',
    this.resultLabel = '',
    this.teacherComment = '',
    this.actualHours,
    this.workSummary = '',
    this.recognitionType = '',
    this.recognizedCredits,
  });
  final String wid;
  final String batchWid;
  final String termCode;
  final String termLabel;
  final String courseCode;
  final String courseName;
  final String classCode;
  final String className;
  final String department;
  final String courseLevel;
  final String sourceLabel;
  final String teacher;
  final String scheduleLocation;
  final String assessStart;
  final String assessEnd;
  final String statusCode;
  final String statusLabel;
  final String resultCode;
  final String resultLabel;
  final String teacherComment;
  final double? actualHours;
  final String workSummary;
  final String recognitionType;
  final double? recognizedCredits;
  Map<String, dynamic> toJson() => {
    'wid': wid,
    'batchWid': batchWid,
    'termCode': termCode,
    'termLabel': termLabel,
    'courseCode': courseCode,
    'courseName': courseName,
    'classCode': classCode,
    'className': className,
    'department': department,
    'courseLevel': courseLevel,
    'sourceLabel': sourceLabel,
    'teacher': teacher,
    'scheduleLocation': scheduleLocation,
    'assessStart': assessStart,
    'assessEnd': assessEnd,
    'statusCode': statusCode,
    'statusLabel': statusLabel,
    'resultCode': resultCode,
    'resultLabel': resultLabel,
    'teacherComment': teacherComment,
    'actualHours': actualHours,
    'workSummary': workSummary,
    'recognitionType': recognitionType,
    'recognizedCredits': recognizedCredits,
  };
  factory TaAssessmentRecord.fromJson(
    Map<String, dynamic> value,
  ) => TaAssessmentRecord(
    wid: _text(_field(value, 'wid', ['WID'])),
    batchWid: _text(_field(value, 'batchWid', ['PCSZ_WID'])),
    termCode: _text(_field(value, 'termCode', ['XNXQDM'])),
    termLabel: _text(_field(value, 'termLabel', ['XNXQDM_DISPLAY', 'XNXQMC'])),
    courseCode: _text(_field(value, 'courseCode', ['KCDM'])),
    courseName: _text(_field(value, 'courseName', ['KCMC'])),
    classCode: _text(_field(value, 'classCode', ['BJDM'])),
    className: _text(_field(value, 'className', ['BJMC'])),
    department: _text(_field(value, 'department', ['KKDW_DISPLAY', 'KKDW'])),
    courseLevel: _text(_field(value, 'courseLevel', ['GKCC_DISPLAY'])),
    sourceLabel: _text(
      _field(value, 'sourceLabel', ['JXBSJLY_DISPLAY', 'JXBSJLY']),
    ),
    teacher: _text(_field(value, 'teacher', ['RKJS'])),
    scheduleLocation: _text(_field(value, 'scheduleLocation', ['PKSJDD'])),
    assessStart: _text(_field(value, 'assessStart', ['KHKSSJ'])),
    assessEnd: _text(_field(value, 'assessEnd', ['KHJSSJ'])),
    statusCode: _text(_field(value, 'statusCode', ['SHZT'])),
    statusLabel: _text(_field(value, 'statusLabel', ['SHZT_DISPLAY'])),
    resultCode: _text(_field(value, 'resultCode', ['KHJG'])),
    resultLabel: _text(_field(value, 'resultLabel', ['KHJG_DISPLAY'])),
    teacherComment: _text(_field(value, 'teacherComment', ['RKJSKHPY'])),
    actualHours: _number(_field(value, 'actualHours', ['SJGZXS'])),
    workSummary: _text(_field(value, 'workSummary', ['ZYGZNR'])),
    recognitionType: _text(
      _field(value, 'recognitionType', ['RDLX_DISPLAY', 'SQRDLX_DISPLAY']),
    ),
    recognizedCredits: _number(_field(value, 'recognizedCredits', ['RDXF'])),
  );
}

class TaCreditRecognitionRecord {
  const TaCreditRecognitionRecord({
    this.wid = '',
    this.courseName = '',
    this.recognizedCredits,
    this.statusLabel = '',
    this.termLabel = '',
  });
  final String wid;
  final String courseName;
  final double? recognizedCredits;
  final String statusLabel;
  final String termLabel;
  Map<String, dynamic> toJson() => {
    'wid': wid,
    'courseName': courseName,
    'recognizedCredits': recognizedCredits,
    'statusLabel': statusLabel,
    'termLabel': termLabel,
  };
  factory TaCreditRecognitionRecord.fromJson(
    Map<String, dynamic> value,
  ) => TaCreditRecognitionRecord(
    wid: _text(_field(value, 'wid', ['WID'])),
    courseName: _text(_field(value, 'courseName', ['KCMC'])),
    recognizedCredits: _number(_field(value, 'recognizedCredits', ['RDXF'])),
    statusLabel: _text(_field(value, 'statusLabel', ['SHZT_DISPLAY'])),
    termLabel: _text(_field(value, 'termLabel', ['XNXQDM_DISPLAY', 'XNXQMC'])),
  );
}

class TaTeachingClassPage {
  TaTeachingClassPage({
    required List<TaTeachingClassItem> items,
    required this.totalSize,
    required this.pageNumber,
    required this.pageSize,
  }) : items = List.unmodifiable(items);
  final List<TaTeachingClassItem> items;
  final int totalSize, pageNumber, pageSize;
  bool get hasMore => totalSize >= 0
      ? pageNumber * pageSize < totalSize
      : items.length >= pageSize;
  Map<String, dynamic> toJson() => {
    'items': items.map((e) => e.toJson()).toList(),
    'totalSize': totalSize,
    'pageNumber': pageNumber,
    'pageSize': pageSize,
    'hasMore': hasMore,
  };
  factory TaTeachingClassPage.fromJson(Map<String, dynamic> value) =>
      TaTeachingClassPage(
        items: _list(value['items'], TaTeachingClassItem.fromJson),
        totalSize: _integer(value['totalSize']) ?? -1,
        pageNumber: _integer(value['pageNumber']) ?? 1,
        pageSize: _integer(value['pageSize']) ?? 20,
      );
}

class TaManagementSnapshot {
  TaManagementSnapshot({
    required this.fetchedAt,
    this.activeBatch,
    List<TaBatchSetting> batches = const [],
    List<TaApplicationRecord> applications = const [],
    List<TaAssessmentRecord> assessments = const [],
    List<TaCreditRecognitionRecord> creditRecognitions = const [],
  }) : batches = List.unmodifiable(batches),
       applications = List.unmodifiable(applications),
       assessments = List.unmodifiable(assessments),
       creditRecognitions = List.unmodifiable(creditRecognitions);
  int get version => 1;
  final DateTime fetchedAt;
  final TaBatchSetting? activeBatch;
  final List<TaBatchSetting> batches;
  final List<TaApplicationRecord> applications;
  final List<TaAssessmentRecord> assessments;
  final List<TaCreditRecognitionRecord> creditRecognitions;
  Map<String, dynamic> toJson() => {
    'version': version,
    'fetchedAt': fetchedAt.toIso8601String(),
    'activeBatch': activeBatch?.toJson(),
    'batches': batches.map((e) => e.toJson()).toList(),
    'applications': applications.map((e) => e.toJson()).toList(),
    'assessments': assessments.map((e) => e.toJson()).toList(),
    'creditRecognitions': creditRecognitions.map((e) => e.toJson()).toList(),
  };
  factory TaManagementSnapshot.fromJson(Map<String, dynamic> value) {
    final at = DateTime.tryParse(_text(value['fetchedAt']));
    if (value['version'] != 1 || at == null) {
      throw const FormatException('助教管理缓存版本或时间异常');
    }
    return TaManagementSnapshot(
      fetchedAt: at,
      activeBatch: value['activeBatch'] == null
          ? null
          : TaBatchSetting.fromJson(_map(value['activeBatch'])),
      batches: _list(value['batches'], TaBatchSetting.fromJson),
      applications: _list(value['applications'], TaApplicationRecord.fromJson),
      assessments: _list(value['assessments'], TaAssessmentRecord.fromJson),
      creditRecognitions: _list(
        value['creditRecognitions'],
        TaCreditRecognitionRecord.fromJson,
      ),
    );
  }
}
