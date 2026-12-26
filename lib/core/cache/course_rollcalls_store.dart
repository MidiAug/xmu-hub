import 'package:xmu_hub/core/storage/scoped_snapshot_store.dart';
import 'package:xmu_hub/core/academic/course_rollcall_record.dart';
import 'package:xmu_hub/core/storage/json_disk_cache.dart';

/// Per-course rollcall disk envelope (R-35 §3). Shared by history + session prior.
enum CourseRollcallsFetchState {
  /// Never had a successful response.
  neverChecked,

  /// Last response was success with zero records.
  emptySuccess,

  /// Last response was success with ≥1 records.
  hasRecords,

  /// Last attempt failed; [CourseRollcallsSnapshot.records] may still hold old data.
  failed,
}

class CourseRollcallsSnapshot {
  const CourseRollcallsSnapshot({
    required this.courseId,
    required this.courseTitle,
    this.lastSuccessfulFetch,
    this.error,
    this.records = const [],
    this.truncated = false,
    this.checkedThrough,
    this.observedTimes = const [],
  });

  final String courseId;
  final String courseTitle;
  final DateTime? lastSuccessfulFetch;
  final String? error;
  final List<CourseRollcallRecord> records;
  final bool truncated;

  /// Conservative coverage watermark: request start, rather than response end.
  final DateTime? checkedThrough;

  /// Timing evidence survives an empty/truncated response; it is not a timetable.
  final List<DateTime> observedTimes;
  Iterable<DateTime> get timingEvidence sync* {
    yield* observedTimes;
    for (final record in records) {
      if (!record.isPlaceholder && record.rollcallTime != null) {
        yield record.rollcallTime!;
      }
    }
  }

  CourseRollcallsFetchState get fetchState {
    if (error != null && error!.isNotEmpty) {
      return CourseRollcallsFetchState.failed;
    }
    if (lastSuccessfulFetch == null) {
      return CourseRollcallsFetchState.neverChecked;
    }
    if (records.isEmpty) return CourseRollcallsFetchState.emptySuccess;
    return CourseRollcallsFetchState.hasRecords;
  }

  bool isFresh(Duration floor, {DateTime? now}) {
    final at = lastSuccessfulFetch;
    if (at == null) return false;
    final age = (now ?? DateTime.now()).difference(at);
    if (age.isNegative) return true;
    return age < floor;
  }

  Map<String, dynamic> toJson() => {
    'courseId': courseId,
    'courseTitle': courseTitle,
    if (lastSuccessfulFetch != null)
      'lastSuccessfulFetch': lastSuccessfulFetch!.toIso8601String(),
    if (error != null) 'error': error,
    'records': [for (final r in records) r.toJson()],
    'truncated': truncated,
    if (checkedThrough != null)
      'checkedThrough': checkedThrough!.toIso8601String(),
    'observedTimes': [for (final t in observedTimes) t.toIso8601String()],
  };

  factory CourseRollcallsSnapshot.fromJson(Map<String, dynamic> j) {
    final raw = j['records'];
    final records = <CourseRollcallRecord>[];
    if (raw is List) {
      for (final e in raw) {
        if (e is Map) {
          records.add(
            CourseRollcallRecord.fromJson(Map<String, dynamic>.from(e)),
          );
        }
      }
    }
    return CourseRollcallsSnapshot(
      courseId: '${j['courseId'] ?? ''}',
      courseTitle: j['courseTitle'] as String? ?? '',
      lastSuccessfulFetch: DateTime.tryParse(
        j['lastSuccessfulFetch'] as String? ?? '',
      ),
      error: j['error'] as String?,
      records: records,
      truncated: j['truncated'] as bool? ?? false,
      checkedThrough: DateTime.tryParse('${j['checkedThrough'] ?? ''}'),
      observedTimes: [
        if (j['observedTimes'] is List)
          for (final raw in j['observedTimes'] as List)
            if (DateTime.tryParse('$raw') case final DateTime time) time,
      ],
    );
  }

  CourseRollcallsSnapshot copyWith({
    String? courseTitle,
    DateTime? lastSuccessfulFetch,
    String? error,
    bool clearError = false,
    List<CourseRollcallRecord>? records,
    bool? truncated,
    DateTime? checkedThrough,
    List<DateTime>? observedTimes,
  }) {
    return CourseRollcallsSnapshot(
      courseId: courseId,
      courseTitle: courseTitle ?? this.courseTitle,
      lastSuccessfulFetch: lastSuccessfulFetch ?? this.lastSuccessfulFetch,
      error: clearError ? null : (error ?? this.error),
      records: records ?? this.records,
      truncated: truncated ?? this.truncated,
      checkedThrough: checkedThrough ?? this.checkedThrough,
      observedTimes: observedTimes ?? this.observedTimes,
    );
  }
}

/// Disk IO for `rollcalls_{userId}_{courseId}` (under [JsonDiskCache.keyPrefix]).
abstract final class CourseRollcallsStore {
  static String suffix(int userId, String courseId) =>
      'rollcalls_${userId}_$courseId';

  static ScopedSnapshotStore<CourseRollcallsSnapshot> _store(
    int userId,
    String courseId,
  ) => ScopedSnapshotStore(
    JsonDiskCache.key(suffix(userId, courseId)),
    decode: (json) {
      final map = json as Map<String, dynamic>;
      final records = map['records'];
      if (map['courseId'] != courseId ||
          records is! List ||
          records.any((row) => row is! Map)) {
        throw const FormatException('签到缓存不完整');
      }
      return CourseRollcallsSnapshot.fromJson(map);
    },
    encode: (snap) => snap.toJson(),
  );

  static Future<CourseRollcallsSnapshot?> read(int userId, String courseId) =>
      _store(userId, courseId).read();

  static Future<void> write(
    int userId,
    CourseRollcallsSnapshot snap, {
    int? clearEpoch,
  }) async {
    await _store(userId, snap.courseId).write(
      snap,
      clearEpoch: clearEpoch ?? ScopedSnapshotStore.captureWriteEpoch(),
    );
  }

  /// Success path: update [lastSuccessfulFetch], clear error, replace records.
  static Future<CourseRollcallsSnapshot> writeSuccess({
    required int userId,
    int? clearEpoch,
    required String courseId,
    required String courseTitle,
    required List<CourseRollcallRecord> records,
    bool truncated = false,
    DateTime? at,
    DateTime? checkedThrough,
  }) async {
    clearEpoch ??= ScopedSnapshotStore.captureWriteEpoch();
    final previous = await read(userId, courseId);
    final previousThrough =
        previous?.checkedThrough ?? previous?.lastSuccessfulFetch;
    if (checkedThrough != null &&
        previousThrough != null &&
        previousThrough.isAfter(checkedThrough)) {
      return previous!;
    }
    final evidence = <DateTime>{
      ...?previous?.timingEvidence.map((t) => t.toUtc()),
      for (final record in records)
        if (!record.isPlaceholder && record.rollcallTime != null)
          record.rollcallTime!.toUtc(),
    }.toList()..sort((a, b) => b.compareTo(a));
    final completedAt = at ?? DateTime.now();
    final snap = CourseRollcallsSnapshot(
      courseId: courseId,
      courseTitle: courseTitle,
      lastSuccessfulFetch: completedAt,
      records: records,
      truncated: truncated,
      checkedThrough: checkedThrough ?? completedAt,
      observedTimes: evidence.take(128).toList(),
    );
    await write(userId, snap, clearEpoch: clearEpoch);
    return snap;
  }

  /// Failure path: keep previous records; set error; do not touch lastSuccessfulFetch.
  static Future<CourseRollcallsSnapshot> writeFailure({
    required int userId,
    int? clearEpoch,
    required String courseId,
    required String courseTitle,
    required Object error,
    CourseRollcallsSnapshot? previous,
  }) async {
    final snap =
        (previous ??
                CourseRollcallsSnapshot(
                  courseId: courseId,
                  courseTitle: courseTitle,
                ))
            .copyWith(
              courseTitle: courseTitle.isNotEmpty
                  ? courseTitle
                  : previous?.courseTitle,
              error: '$error',
            );
    await write(userId, snap, clearEpoch: clearEpoch);
    return snap;
  }

  /// Rows for the flat history list (success empty → placeholder; never → status row).
  static List<CourseRollcallRecord> toHistoryRows(
    CourseRollcallsSnapshot snap,
  ) {
    switch (snap.fetchState) {
      case CourseRollcallsFetchState.hasRecords:
        return [
          for (final r in snap.records)
            r.courseTitle.isEmpty && snap.courseTitle.isNotEmpty
                ? CourseRollcallRecord(
                    courseId: r.courseId,
                    courseTitle: snap.courseTitle,
                    rollcallId: r.rollcallId,
                    rollcallTime: r.rollcallTime,
                    typeLabel: r.typeLabel,
                    signedStatus: r.signedStatus,
                    platformStatus: r.platformStatus,
                    detail: r.detail,
                  )
                : r,
        ];
      case CourseRollcallsFetchState.emptySuccess:
        return [
          CourseRollcallRecord(
            courseId: snap.courseId,
            courseTitle: snap.courseTitle,
            rollcallId: '-',
            rollcallTime: null,
            typeLabel: '-',
            signedStatus: '本课暂无签到记录',
            platformStatus: '-',
          ),
        ];
      case CourseRollcallsFetchState.neverChecked:
        return [
          CourseRollcallRecord(
            courseId: snap.courseId,
            courseTitle: snap.courseTitle,
            rollcallId: '-',
            rollcallTime: null,
            typeLabel: '-',
            signedStatus: '尚未更新',
            platformStatus: '-',
            detail: 'enter_unchecked',
          ),
        ];
      case CourseRollcallsFetchState.failed:
        if (snap.records.isNotEmpty) {
          return [
            ...toHistoryRows(snap.copyWith(clearError: true)),
            CourseRollcallRecord(
              courseId: snap.courseId,
              courseTitle: snap.courseTitle,
              rollcallId: '-',
              rollcallTime: null,
              typeLabel: '-',
              signedStatus: '本课更新失败',
              platformStatus: '-',
              detail: snap.error ?? '',
            ),
          ];
        }
        return [
          CourseRollcallRecord(
            courseId: snap.courseId,
            courseTitle: snap.courseTitle,
            rollcallId: '-',
            rollcallTime: null,
            typeLabel: '-',
            signedStatus: '本课更新失败',
            platformStatus: '-',
            detail: snap.error ?? '',
          ),
        ];
    }
  }
}
