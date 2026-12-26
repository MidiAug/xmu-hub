import 'dart:collection';

import 'package:flutter/widgets.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'browser_environment.dart';
import 'browser_session.dart';

/// Keep the account's WebView profile alive across campus pages.
class CampusWebProfile {
  const CampusWebProfile._(this._environment);
  final WebViewEnvironment? _environment;

  static Future<CampusWebProfile> prepare(
    WidgetRef ref,
    BrowserIdentity identity,
  ) async {
    return CampusWebProfile._(await prepareBrowserEnvironment(ref, identity));
  }
}

class CampusWebController {
  CampusWebController._(this._view);
  final InAppWebViewController _view;

  Future<Uri?> getUrl() async => await _view.getUrl();
  Future<void> loadUrl(Uri url) =>
      _view.loadUrl(urlRequest: URLRequest(url: WebUri(url.toString())));
  Future<Object?> evaluateJavascript({required String source}) =>
      _view.evaluateJavascript(source: source);
  Future<bool> canGoBack() => _view.canGoBack();
  Future<void> goBack() => _view.goBack();
  Future<void> reload() => _view.reload();
}

/// Embedded page with an origin-scoped script. Validate the current URL
/// again inside the handler before processing any privileged operation.
class CampusEmbeddedWebView extends StatelessWidget {
  const CampusEmbeddedWebView({
    super.key,
    required this.profile,
    required this.entry,
    required this.script,
    required this.origins,
    required this.handlerName,
    required this.onBridge,
    required this.onCreated,
    required this.onProgress,
    required this.onStart,
    required this.onStop,
    required this.onMainFrameError,
    required this.allowNavigation,
    required this.allowPopup,
  });

  final CampusWebProfile profile;
  final Uri entry;
  final String script;
  final Set<String> origins;
  final String handlerName;
  final Future<Object?> Function(List<dynamic>) onBridge;
  final ValueChanged<CampusWebController> onCreated;
  final ValueChanged<double> onProgress;
  final VoidCallback onStart, onStop, onMainFrameError;
  final Future<bool> Function(Uri) allowNavigation;
  final bool Function(Uri) allowPopup;

  @override
  Widget build(BuildContext context) => InAppWebView(
    webViewEnvironment: profile._environment,
    initialUrlRequest: URLRequest(url: WebUri(entry.toString())),
    initialSettings: InAppWebViewSettings(
      javaScriptEnabled: true,
      domStorageEnabled: true,
      databaseEnabled: true,
      thirdPartyCookiesEnabled: true,
      sharedCookiesEnabled: true,
      useShouldOverrideUrlLoading: true,
      supportMultipleWindows: true,
      javaScriptCanOpenWindowsAutomatically: false,
      isInspectable: false,
    ),

    initialUserScripts: UnmodifiableListView([
      UserScript(
        source: script,
        injectionTime: UserScriptInjectionTime.AT_DOCUMENT_START,
        allowedOriginRules: origins,
      ),
    ]),
    onWebViewCreated: (controller) {
      controller.addJavaScriptHandler(
        handlerName: handlerName,
        callback: onBridge,
      );
      onCreated(CampusWebController._(controller));
    },
    onProgressChanged: (_, value) => onProgress(value / 100),
    onLoadStart: (_, _) => onStart(),
    onLoadStop: (_, _) => onStop(),
    onReceivedError: (_, request, error) {
      if (request.isForMainFrame == true &&
          !error.description.contains('ERR_ABORTED')) {
        onMainFrameError();
      }
    },
    shouldOverrideUrlLoading: (_, action) async {
      final uri = action.request.url;
      return uri != null && await allowNavigation(uri)
          ? NavigationActionPolicy.ALLOW
          : NavigationActionPolicy.CANCEL;
    },
    onCreateWindow: (controller, action) async {
      final uri = action.request.url;
      if (uri != null && allowPopup(uri)) {
        await CampusWebController._(controller).loadUrl(uri);
      }
      return false;
    },
  );
}
