import 'package:xmu_hub/core/capabilities/platform_ports.dart';
import 'package:xmu_hub/platform/platform_hooks.dart';

/// Only visible task phases participate, excluding logs and countdown ticks.
({bool active, String tooltip}) desktopTrayStatus(PlatformTrayStatus? state) {
  if (state == null || (!state.running && !state.starting)) {
    return (
      active: false,
      tooltip: '${PlatformHooks.identity.appName}\n未运行签到任务',
    );
  }
  final task = state.courseWatch ? '课表值守' : '自动检测';
  final phase = !state.running
      ? '正在启动'
      : state.waitingForWindow
      ? '等待课表时段'
      : !state.discovering
      ? '正在处理签到'
      : state.retrying
      ? '获取失败，等待重试'
      : '正在检测签到';
  return (
    active: state.running,
    tooltip: '${PlatformHooks.identity.appName}\n$task：$phase',
  );
}
