import 'dart:convert';

/// Each round ends exactly once. A break or another round needs a fresh tap.
class FocusSession {
  int focusMinutes = 25;
  int breakMinutes = 5;
  int longBreakMinutes = 15;
  bool strict = true;
  String task = '';
  bool _locked = false;
  bool get locked => _locked && running && !resting;
  bool _longBreakDue = false;
  bool get longBreak => resting && _longBreakDue;
  int round(DateTime now) =>
      resting && _count > 0 ? (_count - 1) % 4 + 1 : countOn(now) % 4 + 1;
  bool resting = false;
  DateTime? _deadline;
  int? _pausedMs;
  DateTime? _lastFinish;
  int _count = 0;
  int _minutes = 0;

  DateTime? get deadline => _deadline;
  bool get running => _deadline != null;
  bool get paused => _pausedMs != null;
  bool get active => running || paused;
  int get duration => !resting
      ? focusMinutes
      : longBreak
      ? longBreakMinutes
      : breakMinutes;
  int get totalMs => duration * Duration.millisecondsPerMinute;
  String get label => resting ? '休息' : '专注';

  int remainingMs(DateTime now) =>
      (_deadline?.difference(now).inMilliseconds ?? _pausedMs ?? totalMs).clamp(
        0,
        totalMs,
      );

  String clock(DateTime now) {
    final seconds = (remainingMs(now) + 999) ~/ 1000;
    String digits(int value) => value.toString().padLeft(2, '0');
    return '${digits(seconds ~/ 60)}:${digits(seconds % 60)}';
  }

  bool _sameDay(DateTime date) =>
      _lastFinish?.year == date.year &&
      _lastFinish?.month == date.month &&
      _lastFinish?.day == date.day;

  int countOn(DateTime day) => _sameDay(day) ? _count : 0;
  int minutesOn(DateTime day) => _sameDay(day) ? _minutes : 0;

  void configure({bool? rest, int? minutes, bool? strictMode, String? goal}) {
    if (active) return;
    resting = rest ?? resting;
    strict = strictMode ?? strict;
    if (goal != null) task = goal.trim();
    if (minutes == null || minutes < 1 || minutes > 120) return;
    if (longBreak) {
      longBreakMinutes = minutes;
    } else if (resting) {
      breakMinutes = minutes;
    } else {
      focusMinutes = minutes;
    }
  }

  void start(DateTime now) {
    if (running) return;
    _locked = strict && !resting && !paused;
    _deadline = now.add(Duration(milliseconds: _pausedMs ?? totalMs));
    _pausedMs = null;
  }

  void pause(DateTime now) {
    if (!running || settle(now) || locked) return;
    _pausedMs = remainingMs(now);
    _deadline = null;
  }

  void reset() {
    _locked = false;
    _pausedMs = null;
    _deadline = null;
  }

  /// Use the original finish date even if Android suspended us overnight.
  bool settle(DateTime now) {
    final end = _deadline;
    if (end == null || now.isBefore(end)) return false;
    if (!resting) {
      _count = countOn(end) + 1;
      _minutes = minutesOn(end) + duration;
      _lastFinish = end;
      _longBreakDue = _count % 4 == 0;
      task = '';
    } else {
      _longBreakDue = false;
    }
    reset();
    resting = !resting;
    return true;
  }

  String encode() => jsonEncode({
    'focus': focusMinutes,
    'break': breakMinutes,
    'longBreak': longBreakMinutes,
    'longBreakDue': _longBreakDue,
    'strict': strict,
    'locked': locked,
    'task': task,
    'resting': resting,
    'end': _deadline?.millisecondsSinceEpoch,
    'paused': _pausedMs,
    'last': _lastFinish?.millisecondsSinceEpoch,
    'count': _count,
    'minutes': _minutes,
  });

  static FocusSession restore(String? raw) {
    if (raw == null) return FocusSession();
    try {
      final data = jsonDecode(raw) as Map<String, dynamic>;
      DateTime? date(String key) => data[key] == null
          ? null
          : DateTime.fromMillisecondsSinceEpoch(data[key] as int);
      final session = FocusSession()
        ..focusMinutes = (data['focus'] as int).clamp(1, 120)
        ..breakMinutes = (data['break'] as int).clamp(1, 120)
        ..longBreakMinutes = ((data['longBreak'] as int?) ?? 15).clamp(1, 120)
        .._longBreakDue = data['longBreakDue'] == true
        ..strict = (data['strict'] as bool?) ?? true
        .._locked = data['locked'] == true
        ..task = (data['task'] as String?) ?? ''
        ..resting = data['resting'] as bool
        .._deadline = date('end')
        .._lastFinish = date('last')
        .._count = data['count'] as int
        .._minutes = data['minutes'] as int;
      if (!session.running && data['paused'] is int) {
        session._pausedMs = (data['paused'] as int).clamp(1, session.totalMs);
      }
      return session;
    } on Object {
      return FocusSession();
    }
  }
}
