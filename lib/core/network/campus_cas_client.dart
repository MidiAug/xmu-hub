import 'dart:async';
import 'package:cookie_jar/cookie_jar.dart';
import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:xmu_hub/core/network/ids_auth_protocol.dart';

/// Thrown when the active account switches during an in-flight campus request.
///
/// Extends [StateError] so existing `isA<StateError>()` and `on StateError`
/// handlers remain 100% compatible while providing a typed exception.
class AccountSwitchedException extends StateError {
  AccountSwitchedException() : super('账号已切换');
}

/// Process-wide, per-identity in-memory cache of `ids.xmu.edu.cn` TGT cookies.
///
/// Once any campus client completes `ids.xmu.edu.cn` SSO, subsequent campus
/// clients for the same identity inherit the live TGT cookies silently without
/// repeating credential login. Strictly isolated per `uid` / `username`.
class CampusSsoCookiePool {
  CampusSsoCookiePool._();

  static const idsHost = 'ids.xmu.edu.cn';
  static final Uri idsLoginUri = Uri.parse(
    'https://ids.xmu.edu.cn/authserver/login',
  );

  static final Map<int, List<Cookie>> _byUid = <int, List<Cookie>>{};
  static final Map<String, List<Cookie>> _byAccount = <String, List<Cookie>>{};

  static bool _isUnexpired(Cookie cookie, DateTime now) =>
      (cookie.expires == null || cookie.expires!.isAfter(now)) &&
      (cookie.maxAge == null || cookie.maxAge! > 0);

  static Cookie _cloneCookie(Cookie cookie) {
    final copy = Cookie(cookie.name, cookie.value);
    if (cookie.domain != null) copy.domain = cookie.domain;
    if (cookie.path != null) copy.path = cookie.path;
    if (cookie.expires != null) copy.expires = cookie.expires;
    if (cookie.maxAge != null) copy.maxAge = cookie.maxAge;
    copy.secure = cookie.secure;
    copy.httpOnly = cookie.httpOnly;
    return copy;
  }

  static List<Cookie> _liveCookies(Iterable<Cookie> cookies) {
    final now = DateTime.now().toUtc();
    return [
      for (final cookie in cookies)
        if (_isUnexpired(cookie, now)) _cloneCookie(cookie),
    ];
  }

  /// Seeds cached `ids.xmu.edu.cn` cookies for [uid] into [target].
  static Future<void> seedTo(int uid, CookieJar target) async {
    final cached = _byUid[uid];
    if (cached == null || cached.isEmpty) return;
    final live = _liveCookies(cached);
    if (live.isEmpty) {
      _byUid.remove(uid);
      return;
    }
    await target.saveFromResponse(idsLoginUri, live);
  }

  /// Captures live `ids.xmu.edu.cn` cookies from [source] for [uid].
  static Future<void> captureFrom(int uid, CookieJar source) async {
    final live = _liveCookies(await source.loadForRequest(idsLoginUri));
    if (live.isEmpty) return;
    _byUid[uid] = live;
  }

  /// Seeds cached `ids.xmu.edu.cn` cookies for [username] into [target].
  static Future<void> seedToAccount(String username, CookieJar target) async {
    if (username.isEmpty) return;
    final cached = _byAccount[username];
    if (cached == null || cached.isEmpty) return;
    final live = _liveCookies(cached);
    if (live.isEmpty) {
      _byAccount.remove(username);
      return;
    }
    await target.saveFromResponse(idsLoginUri, live);
  }

  /// Captures live `ids.xmu.edu.cn` cookies from [source] for [username].
  static Future<void> captureFromAccount(
    String username,
    CookieJar source,
  ) async {
    if (username.isEmpty) return;
    final live = _liveCookies(await source.loadForRequest(idsLoginUri));
    if (live.isEmpty) return;
    _byAccount[username] = live;
  }

  /// Seeds [target] from the pool (preferring [uid], falling back to
  /// [username]) and overlays any explicit [sso] jar cookies on top.
  static Future<void> seedFromSso(
    CookieJar target, {
    int? uid,
    String? username,
    CookieJar? sso,
  }) async {
    var seededFromUid = false;
    if (uid != null && _byUid.containsKey(uid)) {
      await seedTo(uid, target);
      seededFromUid = _byUid.containsKey(uid);
    }
    if (!seededFromUid && username != null && username.isNotEmpty) {
      await seedToAccount(username, target);
    }
    if (sso != null) {
      final cookies = await sso.loadForRequest(idsLoginUri);
      if (cookies.isNotEmpty) {
        await target.saveFromResponse(idsLoginUri, cookies);
      }
    }
  }

  /// Captures live `ids.xmu.edu.cn` cookies from [source] under [uid] and/or
  /// [username].
  static Future<void> captureFromJar(
    CookieJar source, {
    int? uid,
    String? username,
  }) async {
    final live = _liveCookies(await source.loadForRequest(idsLoginUri));
    if (live.isEmpty) return;
    if (uid != null) _byUid[uid] = live;
    if (username != null && username.isNotEmpty) {
      _byAccount[username] = _liveCookies(live);
    }
  }

  /// Clears cached SSO cookies for [uid], or all identities when [uid] is null.
  static void clear([int? uid]) {
    if (uid == null) {
      _byUid.clear();
      _byAccount.clear();
    } else {
      _byUid.remove(uid);
    }
  }

  /// Clears cached SSO cookies for [username], or all username entries if null.
  static void clearAccount([String? username]) {
    if (username == null) {
      _byAccount.clear();
    } else {
      _byAccount.remove(username);
    }
  }
}

/// Process-wide FIFO async mutex serializing `ids.xmu.edu.cn` CAS handshake
/// hops so concurrent campus clients never race on IDS login or TGT issuance.
class CampusCasGate {
  CampusCasGate._();

  static Future<void> _tail = Future<void>.value();

  /// Runs [action] exclusively in FIFO order.
  ///
  /// Exceptions thrown by [action] are propagated to the caller and never
  /// wedge subsequent queued callers.
  static Future<T> run<T>(Future<T> Function() action) async {
    final previous = _tail;
    final current = Completer<void>();
    _tail = current.future;
    await previous;
    try {
      return await action();
    } finally {
      if (!current.isCompleted) {
        current.complete();
      }
    }
  }

  /// Resets queue state for unit tests.
  @visibleForTesting
  static void resetForTest() {
    _tail = Future<void>.value();
  }
}

/// Outcome of inspecting a non-redirect response in [runCampusCasRedirectLoop].
sealed class CasLoopStep {
  const CasLoopStep();
}

/// Marks the CAS redirect loop as complete at [uri] (defaults to current URI).
final class CasLoopDone extends CasLoopStep {
  const CasLoopDone([this.uri]);
  final Uri? uri;
}

/// Continues the CAS redirect loop with [nextUri] (e.g. JS redirect or probe).
final class CasLoopContinue extends CasLoopStep {
  const CasLoopContinue(this.nextUri);
  final Uri nextUri;
}

const _casRedirectStatuses = {301, 302, 303, 307, 308};

/// Executes the shared 16-hop `301/302/303/307/308` + `pwdEncryptSalt` ->
/// [IdsAuth] CAS redirect loop used across XMU campus clients.
Future<Uri> runCampusCasRedirectLoop({
  required Uri initialUri,
  required IdsHop hop,
  String? username,
  String? password,
  int maxHops = 16,
  String tooManyRedirectsMessage = '统一认证登录跳转过多',
  Object Function()? onLoginRequired,
  Object? Function(FormatException error)? onAuthError,
  Uri Function(Uri uri)? normalizeUri,
  bool Function(Uri uri)? isTargetUri,
  void Function(Uri uri, Response<dynamic> response)? onResponse,
  void Function(Uri nextUri)? onRedirect,
  CasLoopStep Function(Uri uri, Response<dynamic> response, String html)?
  onNonRedirect,
  bool requireIdsHostForLoginForm = true,
}) async {
  Future<Response<dynamic>> gatedHop(
    String method,
    Uri target, {
    Object? data,
    String? contentType,
  }) {
    if (target.host == CampusSsoCookiePool.idsHost) {
      return CampusCasGate.run(
        () => hop(method, target, data: data, contentType: contentType),
      );
    }
    return hop(method, target, data: data, contentType: contentType);
  }

  var uri = initialUri;
  var submitted = false;
  for (var i = 0; i < maxHops; i++) {
    if (normalizeUri != null) uri = normalizeUri(uri);
    if (isTargetUri != null && isTargetUri(uri)) return uri;

    final response = await gatedHop('GET', uri);
    onResponse?.call(uri, response);

    final html = '${response.data ?? ''}';
    final isLoginFormHost =
        !requireIdsHostForLoginForm || uri.host == CampusSsoCookiePool.idsHost;
    if (isLoginFormHost && html.contains('pwdEncryptSalt')) {
      if (submitted || username == null || password == null) {
        throw onLoginRequired?.call() ??
            const FormatException('请重新登录所选账号以完成统一认证');
      }
      submitted = true;
      try {
        uri = await IdsAuth(
          gatedHop,
        ).submit(url: uri, html: html, username: username, password: password);
      } on FormatException catch (error) {
        final mapped = onAuthError?.call(error);
        if (mapped != null) throw mapped;
        rethrow;
      }
      continue;
    }

    final location = response.headers.value('location');
    if (location != null &&
        location.isNotEmpty &&
        _casRedirectStatuses.contains(response.statusCode)) {
      uri = uri.resolve(location);
      if (normalizeUri != null) uri = normalizeUri(uri);
      onRedirect?.call(uri);
      continue;
    }

    if (onNonRedirect != null) {
      switch (onNonRedirect(uri, response, html)) {
        case CasLoopDone(uri: final doneUri):
          return doneUri ?? uri;
        case CasLoopContinue(:final nextUri):
          uri = nextUri;
          continue;
      }
    }

    if (response.statusCode == 200 && uri.host != CampusSsoCookiePool.idsHost) {
      return uri;
    }
    throw const FormatException('统一认证登录未完成，请稍后重试');
  }
  throw FormatException(tooManyRedirectsMessage);
}
