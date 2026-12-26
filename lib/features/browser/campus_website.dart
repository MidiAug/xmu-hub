import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:xmu_hub/core/capabilities/device_capabilities.dart';
import 'package:xmu_hub/app/app_page_routes.dart';
import 'package:xmu_hub/app/app_toast.dart';
import 'package:xmu_hub/app/chrome.dart';
import 'browser_preferences.dart';
import 'campus_web_page.dart';

Future<void> openCampusWebsite(
  BuildContext context, {
  required String title,
  required Uri url,
}) async {
  final container = ProviderScope.containerOf(context);
  final prefs = container.read(websiteOpenModeProvider.notifier);
  await prefs.ready;
  if (!context.mounted) return;
  if (container.read(deviceCapabilitiesProvider).isWindows &&
      container.read(websiteOpenModeProvider) == WebsiteOpenMode.inApp) {
    AppShellSelect.closeAll();
    await Navigator.of(context, rootNavigator: true).push<void>(
      AppPageRoutes.build<void>(
        CampusWebPage(title: title, url: url),
        reduceMotion: MediaQuery.disableAnimationsOf(context),
        touch: AppMobileUi.useTouchChrome(context),
      ),
    );
    return;
  }
  try {
    if (await container.read(websiteExternalLauncherProvider)(url)) return;
  } catch (_) {}
  if (context.mounted) AppToast.show(context, '无法打开网页', error: true);
}
