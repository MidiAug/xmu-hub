enum AnswerWaitMode { none, count, percent }

/// Poll interval presets and jitter helpers (KB-01).
enum MonitorPreset { classroom, eco, custom }

class MonitorConfig {
  const MonitorConfig({
    this.enabled = false,
    this.preset = MonitorPreset.eco,
    this.intervalSeconds = 60,
    this.jitterRatio = 0.2,
    this.autoAnswer = false,
    this.courseWatch = false,
    this.completeProbe = false,
    this.resumeWatch = false,
    this.answerWaitMode = AnswerWaitMode.percent,
    this.answerWaitCount = 10,
    this.answerWaitPercent = 10,
    this.attendanceIntervalSeconds = 20,
  });

  final bool enabled;
  final MonitorPreset preset;
  final int intervalSeconds;
  final double jitterRatio;

  /// Always default false (KB-01).
  final bool autoAnswer;
  final bool courseWatch;
  final bool completeProbe;
  final bool resumeWatch;
  final AnswerWaitMode answerWaitMode;
  final int answerWaitCount;
  final int answerWaitPercent;
  final int attendanceIntervalSeconds;

  int get effectiveAttendanceIntervalSeconds =>
      attendanceIntervalSeconds.clamp(15, 120);

  static const minIntervalSeconds = 10;
  static const maxIntervalSeconds = 300;
  static const intervalStepSeconds = 10;

  /// Keep saved values and legacy five-second steps on the same slider grid.
  static int normalizeIntervalSeconds(int seconds) {
    final bounded = seconds.clamp(minIntervalSeconds, maxIntervalSeconds);
    return (bounded / intervalStepSeconds).round() * intervalStepSeconds;
  }

  int get effectiveIntervalSeconds => normalizeIntervalSeconds(intervalSeconds);

  MonitorConfig copyWith({
    bool? enabled,
    MonitorPreset? preset,
    int? intervalSeconds,
    double? jitterRatio,
    bool? autoAnswer,
    bool? courseWatch,
    bool? completeProbe,
    bool? resumeWatch,
    AnswerWaitMode? answerWaitMode,
    int? answerWaitCount,
    int? answerWaitPercent,
    int? attendanceIntervalSeconds,
  }) {
    return MonitorConfig(
      enabled: enabled ?? this.enabled,
      preset: preset ?? this.preset,
      intervalSeconds: intervalSeconds ?? this.intervalSeconds,
      jitterRatio: jitterRatio ?? this.jitterRatio,
      autoAnswer: autoAnswer ?? this.autoAnswer,
      courseWatch: courseWatch ?? this.courseWatch,
      completeProbe: completeProbe ?? this.completeProbe,
      resumeWatch: resumeWatch ?? this.resumeWatch,
      answerWaitMode: answerWaitMode ?? this.answerWaitMode,
      answerWaitCount: (answerWaitCount ?? this.answerWaitCount).clamp(1, 200),
      answerWaitPercent: (answerWaitPercent ?? this.answerWaitPercent).clamp(
        1,
        100,
      ),
      attendanceIntervalSeconds:
          (attendanceIntervalSeconds ?? this.attendanceIntervalSeconds).clamp(
            15,
            120,
          ),
    );
  }
}
