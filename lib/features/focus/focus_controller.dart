import 'dart:async';
import 'dart:math';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:xmu_hub/platform/android_focus_reminders.dart';
import 'package:xmu_hub/platform/android_focus_pin.dart';

import 'focus_session.dart';

final focusProvider = ChangeNotifierProvider((ref) => FocusController());

class FocusController extends ChangeNotifier {
  FocusController({
    AndroidFocusReminders? reminders,
    AndroidFocusPin? pin,
    DateTime Function()? clock,
  }) : _reminders = reminders ?? AndroidFocusReminders(),
       _pin = pin ?? AndroidFocusPin(),
       _clock = clock ?? DateTime.now {
    _lifecycle = AppLifecycleListener(
      onResume: () {
        _visible = true;
        if (session.locked && !busy) {
          unawaited(_syncPin().then((_) => _tick()));
        } else {
          _tick();
        }
      },
      onHide: () {
        _visible = false;
        _ticker?.cancel();
      },
    );
    unawaited(_load());
  }

  static const _key = 'focus.local.v1';
  final AndroidFocusReminders _reminders;
  final AndroidFocusPin _pin;
  PinState pinState = PinState.unavailable;
  bool _checkingPin = false;
  bool releaseFailed = false;
  DateTime? _unlockAt;
  String? _challenge;
  bool get unlocking => _unlockAt != null;
  int get cooldown =>
      max(0, ((_unlockAt?.difference(now).inMilliseconds ?? 0) + 999) ~/ 1000);
  String? get challenge => cooldown == 0 ? _challenge : null;
  final _elapsed = Stopwatch();
  int? _limitMs;
  final DateTime Function() _clock;
  late final AppLifecycleListener _lifecycle;
  SharedPreferences? _prefs;
  Timer? _ticker;
  bool _visible = true;
  bool _disposed = false;
  bool busy = true;
  bool ready = false;
  bool storageError = false;
  bool? scheduled;
  bool precise = false;
  String? finished;
  FocusSession session = FocusSession();
  DateTime get now => _clock();

  Future<void> _load() async {
    try {
      _prefs = await SharedPreferences.getInstance();
      session = FocusSession.restore(_prefs?.getString(_key));
    } catch (_) {
      storageError = true;
    }
    if (_disposed) return;
    if (session.locked) _startLimit();
    ready = true;
    busy = false;
    _tick();
    if (session.running) await _updateAlarm();
  }

  // Only redraw while visible. The stored deadline, never ticks, measures time.
  void _tick() {
    if (_disposed || !ready) return;
    _ticker?.cancel();
    final current = now;
    final lockedEnd = session.locked ? session.deadline : null;
    if (lockedEnd != null &&
        current.isBefore(lockedEnd) &&
        (lockedEnd.difference(current).inMilliseconds > session.totalMs ||
            _elapsed.elapsedMilliseconds >=
                (_limitMs ?? session.totalMs) + 1000)) {
      _interrupt('时钟已更改，本轮未计入');
      return;
    }
    if (session.settle(current)) {
      if (lockedEnd != null) _release(lockedEnd);
      finished = session.resting ? '专注完成' : '休息结束';
      scheduled = null;
      unawaited(_save());
    }
    if (_visible) {
      if (session.locked && !busy) {
        unawaited(_syncPin());
      }
      final midnight = DateTime(current.year, current.month, current.day + 1);
      _ticker = Timer(
        session.running
            ? const Duration(seconds: 1)
            : midnight.difference(current),
        _tick,
      );
    }
    notifyListeners();
  }

  Future<void> _save() async {
    try {
      storageError = await _prefs?.setString(_key, session.encode()) != true;
    } catch (_) {
      storageError = true;
    }
    if (!_disposed && storageError) notifyListeners();
  }

  void configure({bool? rest, int? minutes, bool? strictMode, String? goal}) {
    if (busy || session.active) return;
    finished = null;
    session.configure(
      rest: rest,
      minutes: minutes,
      strictMode: strictMode,
      goal: goal,
    );
    unawaited(_save());
    _tick();
  }

  Future<void> toggle({bool reset = false}) async {
    if (busy || _disposed || session.locked) return;
    final current = now;
    if (session.running && !current.isBefore(session.deadline!)) {
      _tick();
      return;
    }
    finished = null;
    releaseFailed = false;
    if (reset) {
      session.reset();
    } else if (session.running) {
      session.pause(current);
    } else {
      session.start(current);
    }
    final end = session.deadline;
    if (session.locked) {
      _startLimit();
      pinState = PinState.pending;
    }
    final alarm = _updateAlarm(ask: true);
    _tick();
    await Future.wait([_save(), alarm]);
    if (session.locked && session.deadline == end) await requestPin();
  }

  void _startLimit() {
    _limitMs = session.remainingMs(now);
    _elapsed
      ..reset()
      ..start();
  }

  Future<void> requestPin() async {
    if (!session.locked || busy || _disposed || pinState == PinState.pinned) {
      return;
    }
    final end = session.deadline!;
    pinState = PinState.pending;
    busy = true;
    notifyListeners();
    final result = await _pin.request(end);
    if (_disposed) return;
    busy = false;
    if (session.locked && session.deadline == end) pinState = result;
    _tick();
  }

  Future<void> _syncPin() async {
    if (_checkingPin) return;
    _checkingPin = true;
    final end = session.deadline!;
    final result = await _pin.status(end);
    _checkingPin = false;
    if (_disposed || busy || !session.locked || session.deadline != end) return;
    if (result == PinState.interrupted) {
      _interrupt('已取消固定，本轮未计入');
    } else if (result == PinState.expired) {
      if (!now.isBefore(end)) {
        _tick();
      } else {
        _interrupt('时钟已更改，本轮未计入');
      }
    } else if (pinState != result) {
      pinState = result;
      notifyListeners();
    }
  }

  void beginUnlock() {
    if (!session.locked || unlocking) return;
    _unlockAt = now.add(const Duration(seconds: 15));
    _challenge = Random().nextInt(1000000).toString().padLeft(6, '0');
    notifyListeners();
  }

  void cancelUnlock() {
    _unlockAt = null;
    _challenge = null;
    notifyListeners();
  }

  bool confirmUnlock(String input) {
    if (!session.locked || input != challenge) return false;
    if (!now.isBefore(session.deadline!)) {
      _tick();
      return false;
    }
    _interrupt('提前结束，本轮未计入');
    return true;
  }

  void _interrupt(String reason) {
    final end = session.deadline!;
    session.reset();
    _release(end);
    finished = reason;
    _tick();
    unawaited(_save());
    unawaited(_updateAlarm());
  }

  void _release(DateTime end) {
    _elapsed.stop();
    _unlockAt = null;
    _challenge = null;
    pinState = PinState.unavailable;
    unawaited(
      _pin.release(end).then((result) {
        if (!_disposed && result == PinState.failed && !session.active) {
          releaseFailed = true;
          notifyListeners();
        }
      }),
    );
  }

  Future<void> _updateAlarm({
    bool ask = false,
    bool requestExact = false,
  }) async {
    if (busy || _disposed) return;
    busy = true;
    notifyListeners();
    try {
      if (requestExact) await _reminders.requestExact();
      final end = session.deadline;
      if (end == null) {
        await _reminders.cancel();
        scheduled = null;
      } else {
        scheduled = await _reminders.schedule(end, session.label, ask: ask);
        precise = scheduled == true && await _reminders.precise;
        if (session.deadline != end && now.isBefore(end)) {
          await _reminders.cancel();
          scheduled = null;
        }
      }
    } catch (_) {
      scheduled = false;
    } finally {
      busy = false;
      _tick();
    }
  }

  Future<void> enablePrecise() async {
    if (!session.locked) await _updateAlarm(requestExact: true);
  }

  @override
  void dispose() {
    _disposed = true;
    _ticker?.cancel();
    _lifecycle.dispose();
    super.dispose();
  }
}
