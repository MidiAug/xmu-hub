import 'dart:math';
import 'package:xmu_hub/core/capabilities/monitor_config.dart';

export 'package:xmu_hub/core/capabilities/monitor_config.dart';

extension MonitorPresetX on MonitorPreset {
  String get label => switch (this) {
    MonitorPreset.classroom => '课堂',
    MonitorPreset.eco => '省电',
    MonitorPreset.custom => '自定义',
  };

  /// Default seconds for built-in presets.
  int get defaultSeconds => switch (this) {
    MonitorPreset.classroom => 20,
    MonitorPreset.eco => 60,
    MonitorPreset.custom => 30,
  };
}

extension MonitorPolling on MonitorConfig {
  /// Next delay = base ± jitter, never below [MonitorConfig.minIntervalSeconds].
  Duration nextDelay([Random? random]) {
    final rand = random ?? Random();
    final base = effectiveIntervalSeconds;
    final jitter = (base * jitterRatio).round();
    final delta = jitter == 0 ? 0 : rand.nextInt(jitter * 2 + 1) - jitter;
    final seconds = max(MonitorConfig.minIntervalSeconds, base + delta);
    return Duration(seconds: seconds);
  }
}

class PollLogEntry {
  const PollLogEntry({
    required this.at,
    required this.ok,
    required this.message,
    this.nextIn,
  });

  final DateTime at;
  final bool ok;
  final String message;
  final Duration? nextIn;
}
