import 'dart:async';
import 'dart:io';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path_provider/path_provider.dart';
import 'package:xmu_hub/core/capabilities/device_capabilities.dart';
import 'package:xmu_hub/core/identity/identity_scope.dart';

import 'browser_session.dart';

IdentityScope? _lastNonWindowsWebViewIdentity;

/// Clears shared WebView cookies and web storage on non-Windows platforms
/// (Android/iOS/macOS share a single WebView cookie/storage store).
Future<void> clearSharedWebViewData() async {
  if (DeviceCapabilities.current().isWindows) return;
  try {
    await CookieManager.instance().deleteAllCookies();
  } catch (_) {}
  try {
    await WebStorageManager.instance().deleteAllData();
  } catch (_) {}
}

/// Ensures non-Windows WebView storage is cleared whenever the active
/// [IdentityScope] changes between WebView opens.
Future<void> ensureNonWindowsWebViewIsolation(IdentityScope identity) async {
  if (_lastNonWindowsWebViewIdentity != null &&
      _lastNonWindowsWebViewIdentity != identity) {
    await clearSharedWebViewData();
  }
  _lastNonWindowsWebViewIdentity = identity;
}

void resetTrackedWebViewIdentity() {
  _lastNonWindowsWebViewIdentity = null;
}

/// Invalidates the cached Windows [WebViewEnvironment] and deletes its
/// on-disk `web_profiles/<profileName>` directory.
Future<void> purgeWindowsBrowserProfile(Ref ref, String profileName) async {
  if (!ref.read(deviceCapabilitiesProvider).isWindows) return;
  ref.invalidate(browserEnvironmentProvider(profileName));
  try {
    final directory = await getApplicationSupportDirectory();
    final profile = Directory('${directory.path}/web_profiles/$profileName');
    if (await profile.exists()) {
      await profile.delete(recursive: true);
    }
  } catch (_) {}
}

/// Invalidates and deletes all Windows WebView profiles owned by [ownerId]
/// (including its owner and assist profiles).
Future<void> purgeWindowsOwnerBrowserProfiles(Ref ref, int ownerId) async {
  if (!ref.read(deviceCapabilitiesProvider).isWindows) return;
  final prefix = 'owner_${ownerId}_';
  ref.invalidate(browserEnvironmentProvider('${prefix}user_$ownerId'));
  try {
    final directory = await getApplicationSupportDirectory();
    final root = Directory('${directory.path}/web_profiles');
    if (!await root.exists()) return;
    await for (final entity in root.list(followLinks: false)) {
      final name = entity.uri.pathSegments
          .where((s) => s.isNotEmpty)
          .lastOrNull;
      if (name != null && name.startsWith(prefix)) {
        ref.invalidate(browserEnvironmentProvider(name));
        try {
          await entity.delete(recursive: true);
        } catch (_) {}
      }
    }
  } catch (_) {}
}

/// Keep each account's browser process for the app session. Disposing it when
/// a page closes would discard session cookies between two campus websites.
final browserEnvironmentProvider =
    FutureProvider.family<WebViewEnvironment, String>((ref, profileName) async {
      var disposed = false;
      WebViewEnvironment? environment;
      ref.onDispose(() {
        disposed = true;
        final value = environment;
        if (value != null) unawaited(value.dispose().catchError((Object _) {}));
      });
      final directory = await getApplicationSupportDirectory();
      final profile = Directory('${directory.path}/web_profiles/$profileName');
      await profile.create(recursive: true);
      final value = await WebViewEnvironment.create(
        settings: WebViewEnvironmentSettings(userDataFolder: profile.path),
      );
      if (disposed) {
        await value.dispose();
        throw StateError('Browser profile was disposed');
      }
      environment = value;
      return value;
    });

/// Initialize browser storage before any page can send requests or run scripts.
Future<WebViewEnvironment?> prepareBrowserEnvironment(
  WidgetRef ref,
  IdentityScope identity,
) async {
  // Redirect URLs and bridge arguments may contain CAS tickets or payment data.
  PlatformInAppWebViewController.debugLoggingSettings.enabled = false;
  PlatformWebViewEnvironment.debugLoggingSettings.enabled = false;
  if (ref.read(deviceCapabilitiesProvider).isWindows) {
    return ref.read(browserEnvironmentProvider(browserProfileName(identity)).future);
  }
  await ensureNonWindowsWebViewIsolation(identity);
  return null;
}
