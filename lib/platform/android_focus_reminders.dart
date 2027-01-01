import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:timezone/timezone.dart' as tz;

/// The app's Android shell owns plugin initialization and notification taps.
/// Only operate on our two IDs. The monitor uses IDs >= 2602.
class AndroidFocusReminders {
  static const _timer = 2500;
  static const _finish = 2501;

  AndroidFlutterLocalNotificationsPlugin? get _android =>
      FlutterLocalNotificationsPlugin()
          .resolvePlatformSpecificImplementation<
            AndroidFlutterLocalNotificationsPlugin
          >();

  Future<bool> requestExact() async =>
      await _android?.requestExactAlarmsPermission() ?? false;

  Future<void> cancel() async {
    await _android?.cancel(id: _finish);
    await _android?.cancel(id: _timer);
  }

  Future<bool> schedule(DateTime end, String label, {bool ask = false}) async {
    final android = _android;
    if (android == null) return false;
    if (await android.areNotificationsEnabled() != true) {
      if (!ask || await android.requestNotificationsPermission() != true) {
        return false;
      }
    }
    if (!end.isAfter(DateTime.now())) return false;
    final precise = await android.canScheduleExactNotifications() == true;
    await android.zonedSchedule(
      id: _finish,
      title: '$label结束',
      body: label == '专注' ? '完成一轮专注，起来活动一下吧。' : '休息结束，可以开始下一轮专注了。',
      scheduledDate: tz.TZDateTime.from(end, tz.UTC),
      scheduleMode: precise
          ? AndroidScheduleMode.exactAllowWhileIdle
          : AndroidScheduleMode.inexactAllowWhileIdle,
      notificationDetails: const AndroidNotificationDetails(
        'focus_finish',
        '专注结束提醒',
        icon: '@mipmap/ic_launcher',
        importance: Importance.high,
        priority: Priority.high,
        category: AndroidNotificationCategory.reminder,
      ),
    );
    final ms = end.difference(DateTime.now()).inMilliseconds;
    if (ms > 0) {
      await android.show(
        id: _timer,
        title: '$label中',
        body: '鹭汐专注计时',
        notificationDetails: AndroidNotificationDetails(
          'focus_clock',
          '专注倒计时',
          icon: '@mipmap/ic_launcher',
          importance: Importance.low,
          silent: true,
          onlyAlertOnce: true,
          when: end.millisecondsSinceEpoch,
          usesChronometer: true,
          chronometerCountDown: true,
          timeoutAfter: ms,
        ),
      );
    }
    return true;
  }

  Future<bool> get precise async =>
      await _android?.canScheduleExactNotifications() ?? false;
}
