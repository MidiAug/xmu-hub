/// One row from course rollcall history (server).
class CourseRollcallRecord {
  const CourseRollcallRecord({
    required this.courseId,
    required this.courseTitle,
    required this.rollcallId,
    required this.rollcallTime,
    required this.typeLabel,
    required this.signedStatus,
    required this.platformStatus,
    this.detail = '',
  });

  final String courseId;
  final String courseTitle;
  final String rollcallId;
  final DateTime? rollcallTime;
  final String typeLabel;
  final String signedStatus;
  final String platformStatus;
  final String detail;

  bool get isPlaceholder => rollcallId == '-' || signedStatus.contains('无签到');

  String get timeLabel {
    final t = rollcallTime;
    if (t == null) return '-';
    return t.toLocal().toString().substring(0, 19);
  }

  Map<String, dynamic> toJson() => {
    'courseId': courseId,
    'courseTitle': courseTitle,
    'rollcallId': rollcallId,
    'rollcallTime': rollcallTime?.toIso8601String(),
    'typeLabel': typeLabel,
    'signedStatus': signedStatus,
    'platformStatus': platformStatus,
    'detail': detail,
  };

  factory CourseRollcallRecord.fromJson(Map<String, dynamic> j) {
    return CourseRollcallRecord(
      courseId: '${j['courseId'] ?? ''}',
      courseTitle: j['courseTitle'] as String? ?? '',
      rollcallId: '${j['rollcallId'] ?? ''}',
      rollcallTime: DateTime.tryParse(j['rollcallTime'] as String? ?? ''),
      typeLabel: j['typeLabel'] as String? ?? '',
      signedStatus: j['signedStatus'] as String? ?? '',
      platformStatus: j['platformStatus'] as String? ?? '',
      detail: j['detail'] as String? ?? '',
    );
  }
}
