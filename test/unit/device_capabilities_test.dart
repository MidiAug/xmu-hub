import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:xmu_hub/core/capabilities/device_capabilities.dart';
import 'package:xmu_hub/features/update/app_update_controller.dart';

void main() {
  const matrix = {
    DevicePlatform.windows: {
      'windows',
      'desktop',
      'tray',
      'multiWindow',
      'autoStart',
      'monitor',
    },
    DevicePlatform.macos: {'macos', 'desktop', 'tray', 'monitor'},
    DevicePlatform.linux: {'linux', 'desktop', 'tray', 'monitor'},
    DevicePlatform.android: {'android', 'camera', 'monitor'},
    DevicePlatform.ios: {'ios', 'camera'},
    DevicePlatform.web: {'web'},
    DevicePlatform.unknown: <String>{},
  };

  for (final platform in DevicePlatform.values) {
    test('capabilities on ${platform.name}', () {
      final device = DeviceCapabilities(platform);
      expect({
        if (device.isWindows) 'windows',
        if (device.isMacOS) 'macos',
        if (device.isLinux) 'linux',
        if (device.isAndroid) 'android',
        if (device.isIOS) 'ios',
        if (device.isWeb) 'web',
        if (device.isDesktop) 'desktop',
        if (device.hasSystemTray) 'tray',
        if (device.supportsMultiWindow) 'multiWindow',
        if (device.supportsCameraScan) 'camera',
        if (device.supportsAutoStart) 'autoStart',
        if (device.supportsForegroundMonitor) 'monitor',
      }, matrix[platform]);
    });
  }

  test('provider defaults to this device', () {
    final container = ProviderContainer();
    addTearDown(container.dispose);
    expect(
      container.read(deviceCapabilitiesProvider),
      DeviceCapabilities.current(),
    );
  });

  for (final platform in [
    DevicePlatform.android,
    DevicePlatform.windows,
    DevicePlatform.web,
  ]) {
    test('device override drives updates on ${platform.name}', () {
      final container = ProviderContainer(
        overrides: [
          deviceCapabilitiesProvider.overrideWithValue(
            DeviceCapabilities(platform),
          ),
        ],
      );
      addTearDown(container.dispose);
      final update = container.read(appUpdateControllerProvider);
      expect(update.automaticDownload, platform == DevicePlatform.windows);
      expect(
        update.target?.name,
        platform == DevicePlatform.web ? null : platform.name,
      );
    });
  }
}
