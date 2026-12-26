import 'dart:io' show Platform;

import 'package:flutter_riverpod/flutter_riverpod.dart';

enum DevicePlatform { windows, macos, linux, android, ios, web, unknown }

/// Native integrations available in this app, independent of theme and account.
final class DeviceCapabilities {
  const DeviceCapabilities(this.platform);

  factory DeviceCapabilities.current() {
    if (const bool.fromEnvironment('dart.library.js_interop')) {
      return const DeviceCapabilities(DevicePlatform.web);
    }
    return DeviceCapabilities(
      DevicePlatform.values.firstWhere(
        (value) => value.name == Platform.operatingSystem,
        orElse: () => DevicePlatform.unknown,
      ),
    );
  }

  final DevicePlatform platform;
  bool get isWindows => platform == DevicePlatform.windows;
  bool get isMacOS => platform == DevicePlatform.macos;
  bool get isLinux => platform == DevicePlatform.linux;
  bool get isAndroid => platform == DevicePlatform.android;
  bool get isIOS => platform == DevicePlatform.ios;
  bool get isWeb => platform == DevicePlatform.web;
  bool get isDesktop => isWindows || isMacOS || isLinux;

  bool get hasSystemTray => isDesktop;
  bool get supportsMultiWindow => isWindows;
  bool get supportsCameraScan => isAndroid || isIOS;
  bool get supportsAutoStart => isWindows;
  bool get supportsForegroundMonitor => isAndroid || isDesktop;

  @override
  bool operator ==(Object other) =>
      other is DeviceCapabilities && other.platform == platform;
  @override
  int get hashCode => platform.hashCode;
}

final deviceCapabilitiesProvider = Provider<DeviceCapabilities>(
  (ref) => DeviceCapabilities.current(),
);
