import 'package:xmu_hub/features/location/location_models.dart';
import 'package:xmu_hub/features/location/place_matching.dart';
import 'package:xmu_hub/features/rollcall/rollcall_models.dart';
import 'package:xmu_hub/features/campus/campus_summary.dart';

typedef RadarTaskLocation = ({
  CourseRadarPref? point,
  bool fromPreference,
  String? meeting,
});

enum RollcallAction { picker, radar, number, secondary }

RollcallAction rollcallAction(
  RollcallItem item, {
  required bool directNumber,
  required bool numberFailed,
  required bool locationRejected,
}) {
  if (item.isRadar) {
    return locationRejected ? RollcallAction.picker : RollcallAction.radar;
  }
  if (directNumber &&
      item.isNumber &&
      item.numberCode?.isNotEmpty == true &&
      !numberFailed) {
    return RollcallAction.number;
  }
  return RollcallAction.secondary;
}

/// Keep the last label during a refresh, but never across users or tasks.
class RadarDisplayCache {
  Object? _key;
  (int?, int?, int, String?)? _identity;
  Future<RadarTaskLocation>? future;
  RadarTaskLocation? last;

  void invalidate() => _key = null;
  void clear() {
    invalidate();
    _identity = null;
    future = null;
    last = null;
  }

  void update({
    required int? owner,
    required int? assistUserId,
    required RollcallItem item,
    required CampusMeeting? classroom,
    required Object? preferences,
    required Object? places,
    required Object? issues,
    required Future<RadarTaskLocation> Function(int) resolve,
  }) {
    final key = (
      owner,
      assistUserId,
      item,
      classroom,
      preferences,
      places,
      issues,
    );
    if (_key == key) return;
    final identity = (owner, assistUserId, item.rollcallId, item.courseId);
    if (identity != _identity) last = null;
    _identity = identity;
    _key = key;
    if (owner == null) {
      future = null;
      return;
    }
    late final Future<RadarTaskLocation> pending;
    pending = resolve(owner).then((value) {
      if (identical(future, pending)) last = value;
      return value;
    });
    future = pending;
  }
}

class RadarTaskResolver {
  const RadarTaskResolver({
    required this.item,
    required this.at,
    required this.classroom,
    required this.readMeeting,
    required this.readPreference,
    required this.ready,
    required this.places,
    required this.rejected,
    required this.requireCurrent,
  });
  final RollcallItem item;
  final DateTime at;
  final CampusMeeting? Function() classroom;
  final Future<String?> Function() readMeeting;
  final Future<CourseRadarPref?> Function(String?) readPreference;
  final Future<void> Function() ready;
  final List<SavedLocation> Function() places;
  final Future<bool> Function(CourseRadarPref) rejected;
  final void Function() requireCurrent;

  Future<RadarTaskLocation> resolve() async {
    final meeting = await readMeeting();
    requireCurrent();
    var point = await readPreference(meeting);
    requireCurrent();
    final fromPreference = point != null;
    final classroom = this.classroom();
    if (point == null &&
        classroom != null &&
        !at.isBefore(classroom.start.subtract(const Duration(minutes: 30))) &&
        !at.isAfter(classroom.end.add(const Duration(minutes: 30))) &&
        classroom.room.trim().isNotEmpty &&
        item.courseId?.isNotEmpty == true) {
      await ready();
      requireCurrent();
      final place = matchCoursePlace(classroom.room, places());
      if (place != null) {
        point = CourseRadarPref(
          courseTitle: item.courseTitle,
          courseId: item.courseId!,
          latitude: place.latitude,
          longitude: place.longitude,
          accuracy: place.accuracy,
          placeId: place.id,
          labelSnapshot: place.note,
          obtainedVia: RadarObtainedVia.place.storageKey,
          meetingKey: meeting ?? '',
        );
      }
    }

    if (point != null && await rejected(point)) point = null;
    requireCurrent();
    return (point: point, fromPreference: fromPreference, meeting: meeting);
  }

  Future<bool> unchanged(RadarTaskLocation location) async {
    final point = location.point;
    if (point == null) return false;
    if (location.fromPreference) {
      final latest = await readPreference(location.meeting);
      return latest != null &&
          latest.latitude == point.latitude &&
          latest.longitude == point.longitude &&
          latest.accuracy == point.accuracy;
    }
    final room = classroom()?.room;
    if (room == null) return false;
    final latest = matchCoursePlace(room, places());
    return latest != null &&
        latest.id == point.placeId &&
        latest.latitude == point.latitude &&
        latest.longitude == point.longitude &&
        latest.accuracy == point.accuracy;
  }

  Future<void> beforeSend(
    RadarTaskLocation location,
    bool Function() canSubmit,
  ) async {
    requireCurrent();
    if (!canSubmit()) throw StateError('签到状态已改变');
    if (!await unchanged(location)) throw StateError('签到位置已改变');
    requireCurrent();
  }
}
