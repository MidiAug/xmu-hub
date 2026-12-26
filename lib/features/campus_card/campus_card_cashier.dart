import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:xmu_hub/core/capabilities/device_capabilities.dart';
import 'package:xmu_hub/core/logging/app_log.dart';

bool campusCardCanPayOn(TargetPlatform platform) =>
    platform == TargetPlatform.android || platform == TargetPlatform.iOS;

/// Launches the signed payment-provider cashier returned by the native card
/// client. No school business page or WebView participates in this transition.
final campusCardCashierLauncherProvider = Provider<Future<bool> Function(Uri)>(
  (ref) => launchNativeCardCashier,
);
Future<bool> launchNativeCardCashier(Uri cashier) async {
  final device = DeviceCapabilities.current();
  if (!device.isAndroid && !device.isIOS) return false;
  if (cashier.scheme != 'https' ||
      !(cashier.host == 'alipay.com' || cashier.host.endsWith('.alipay.com'))) {
    AppLog.w(
      'cashier.rejected scheme=${cashier.scheme} host=${cashier.host}',
      tag: 'campus_card',
    );
    return false;
  }
  final app = Uri.parse(
    'alipays://platformapi/startapp',
  ).replace(queryParameters: {'appId': '20000067', 'url': cashier.toString()});
  final openedApp = await _open(app, label: 'alipays');
  if (openedApp) return true;
  final openedHttps = await _open(cashier, label: 'https');
  if (openedHttps) return true;
  return _open(app, label: 'alipays_retry');
}

Future<bool> _open(Uri uri, {required String label}) async {
  try {
    final ok = await launchUrl(uri, mode: LaunchMode.externalApplication);
    AppLog.i(
      'cashier.launch channel=$label scheme=${uri.scheme} host=${uri.host} ok=$ok',
      tag: 'campus_card',
    );
    return ok;
  } catch (e) {
    AppLog.w(
      'cashier.launch.error channel=$label scheme=${uri.scheme} host=${uri.host} errorType=${e.runtimeType}',
      tag: 'campus_card',
    );
    return false;
  }
}
