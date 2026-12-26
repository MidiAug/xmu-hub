import 'dart:io';
import 'package:flutter/services.dart';
import 'package:xmu_hub/core/capabilities/update_package.dart';
import 'package:xmu_hub/platform/desktop_shell.dart';

export 'package:xmu_hub/core/capabilities/update_package.dart'
    show InstallLaunch, UpdateInstaller, PlatformUpdatePackage;

class AppUpdateInstaller implements UpdateInstaller {
  static const channel = MethodChannel('xmu_hub/update');
  @override
  Future<InstallLaunch> install(PlatformUpdatePackage package) async {
    if (package.target == UpdateTarget.android && Platform.isAndroid) {
      try {
        final result = await channel.invokeMethod<String>('installApk', {
          'path': package.path,
        });
        if (result == 'permission_required') {
          return InstallLaunch.permissionRequired;
        }
        if (result != 'launched') throw const UpdateException('未能打开系统安装器');
      } on PlatformException catch (error) {
        throw UpdateException(error.message ?? '未能打开系统安装器，请查看发布页');
      }
    } else if (package.target == UpdateTarget.windows && Platform.isWindows) {
      // The installer waits for this PID before checking for a running window.
      // No shell interpolation, silent mode, or forced process termination.
      await Process.start(package.path, [
        '/UPDATEPID=$pid',
      ], mode: ProcessStartMode.detached);
      await DesktopShell.instance.quitApp(stopPolling: true);
    } else {
      throw const UpdateException('当前平台请从发布页手动更新');
    }
    return InstallLaunch.launched;
  }
}
