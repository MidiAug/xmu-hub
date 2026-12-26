import 'dart:convert';
import 'package:cookie_jar/cookie_jar.dart';
import 'package:dio/dio.dart';
import 'package:dio_cookie_manager/dio_cookie_manager.dart';
import 'package:xmu_hub/core/identity/account_credential_keys.dart';
import 'package:xmu_hub/core/logging/app_log.dart';
import 'package:xmu_hub/core/logging/log_redactor.dart';
import 'package:xmu_hub/core/network/campus_cas_client.dart';
import 'package:xmu_hub/core/network/rate_limiter.dart';
import 'package:xmu_hub/core/network/tron_endpoints.dart';
import 'package:xmu_hub/core/session/cookie_codec.dart';
import 'package:xmu_hub/core/storage/secure_store.dart';

class AcademicApplicationDenied extends FormatException {
  const AcademicApplicationDenied() : super('当前账号无该成绩应用权限');
}

class AcademicSessionRequired implements Exception {
  const AcademicSessionRequired();
}

class AcademicLoginRequired extends FormatException {
  const AcademicLoginRequired([super.message = '请重新登录账号以连接教务课表']);
}

class _AccountWriter {
  int generation = 0;
  Future<void> _tail = Future.value();

  Future<void> run(Future<void> Function() action) {
    final result = _tail.then((_) => action());
    _tail = result.catchError((Object _) {});
    return result;
  }
}

typedef _CookieKey = (String, String?, String);
_CookieKey _key(Cookie c) => (c.name, c.domain, c.path ?? '/');

/// Independent, per-identity JW/IDS jar. No TronClass access token is forwarded.
class AcademicSession {
  AcademicSession({required this.store, Dio? dio, RateLimiter? limiter})
    : dio = dio ?? Dio(),
      limiter = limiter ?? RateLimiter() {
    this.dio.options.connectTimeout = const Duration(seconds: 20);
    this.dio.options.receiveTimeout = const Duration(seconds: 30);
    this.dio.interceptors.add(CookieManager(jar));
    attachCampusHttpGuards(this.dio, logRequests: false);
  }
  final SecureStore store;
  final Dio dio;
  final RateLimiter limiter;
  final CookieJar jar = CookieJar();
  final Set<String> _jwPaths = {'/', '/gsapp/sys/wdkbapp/'};
  int? _boundUid;
  Future<bool> Function()? identityGuard;
  Future<bool> _identityCurrent(int uid) async => identityGuard != null
      ? identityGuard!()
      : await store.read(SecureStore.keyUserId) == '$uid';
  static final jw = Uri.parse('https://jw.xmu.edu.cn');
  static final ids = Uri.parse('https://ids.xmu.edu.cn');
  static String credentialKey(int uid) => academicCredentialKey(uid);

  static final _writers = Expando<Map<int, _AccountWriter>>();
  static _AccountWriter _writer(SecureStore store, int uid) =>
      (_writers[store] ??= {}).putIfAbsent(uid, _AccountWriter.new);

  static Future<void> deleteCredentials(SecureStore store, int uid) {
    final writer = _writer(store, uid);
    writer.generation++;
    return writer.run(() => store.delete(credentialKey(uid)));
  }

  int? _generation;
  final _baseline = <String, Map<_CookieKey, Cookie>>{};

  Future<Response<dynamic>> hop(
    String method,
    Uri uri, {
    Object? data,
    String? contentType,
    Map<String, dynamic>? headers,
  }) {
    if (uri.scheme != 'https' || !{jw.host, ids.host}.contains(uri.host)) {
      throw const FormatException('教务登录跳转地址异常');
    }
    if (uri.host == jw.host) _jwPaths.add(uri.path);
    final watch = Stopwatch()..start();
    return limiter
        .schedule(() async {
          if (_boundUid != null && !await _identityCurrent(_boundUid!)) {
            throw AccountSwitchedException();
          }
          return dio.requestUri<dynamic>(
            uri,
            data: data,
            options: Options(
              method: method,
              followRedirects: false,
              maxRedirects: 0,
              responseType: ResponseType.plain,
              contentType: contentType,
              validateStatus: (s) => s != null && s < 500,
              headers: {'User-Agent': TronEndpoints.userAgent, ...?headers},
            ),
          );
        }, priority: RequestPriority.background)
        .then(
          (response) {
            AppLog.event(
              'academic.http.result',
              fields: {
                'method': method,
                'host': uri.host,
                'path': uri.path,
                'status': response.statusCode,
                'elapsedMs': watch.elapsedMilliseconds,
              },
            );
            return response;
          },
          onError: (Object error, StackTrace stack) {
            AppLog.event(
              'academic.http.error',
              level: 'W',
              fields: {
                ...LogRedactor.exceptionFields(error: error),
                'host': uri.host,
                'path': uri.path,
                'elapsedMs': watch.elapsedMilliseconds,
              },
            );
            Error.throwWithStackTrace(error, stack);
          },
        );
  }

  Future<Uri> open(
    Uri uri, {
    String? username,
    String? password,
  }) => runCampusCasRedirectLoop(
    initialUri: uri,
    hop: hop,
    username: username,
    password: password,
    requireIdsHostForLoginForm: false,
    tooManyRedirectsMessage: '教务登录跳转过多',
    onLoginRequired: () => const AcademicLoginRequired(),
    onAuthError: (error) =>
        error.source == null &&
            const {
              '需要验证码，请在统一认证中完成登录',
              '统一认证未通过，请检查账号密码',
            }.contains(error.message)
        ? AcademicLoginRequired(error.message)
        : null,
    onResponse: (current, response) {
      // Anonymous appShow currently returns 404. Only this entry permits CAS bootstrap.
      if (response.statusCode == 404 &&
          current.host == jw.host &&
          current.path == '/appShow') {
        throw const AcademicSessionRequired();
      }
      if (response.statusCode == 429 || response.statusCode == 403) {
        throw const FormatException('教务暂时拒绝访问，请稍后重试');
      }
    },
    onRedirect: (next) {
      if (next.host == jw.host && next.path == '/resources/html/403.html') {
        // A denied application is not an expired CAS session; never fetch its HTTP error page.
        throw const AcademicApplicationDenied();
      }
    },
    onNonRedirect: (current, response, _) {
      if (response.statusCode != 200 || current.host == ids.host) {
        throw const FormatException('教务会话未建立');
      }
      return CasLoopDone(current);
    },
  );

  Future<Map<String, dynamic>> json(
    String path, {
    Map<String, dynamic>? data,
    Map<String, dynamic>? headers,
  }) async {
    final response = await hop(
      data == null ? 'GET' : 'POST',
      jw.resolve(path),
      data: data,
      contentType: data == null ? null : Headers.formUrlEncodedContentType,
      headers: headers,
    );
    if ({301, 302, 303, 307, 308, 401}.contains(response.statusCode)) {
      throw const AcademicLoginRequired();
    }
    if (response.statusCode == 403) {
      throw const FormatException('教务拒绝访问（403），请稍后重试');
    }
    if (response.statusCode == 429) {
      throw const FormatException('教务请求过于频繁，请稍后重试');
    }
    if (response.statusCode != 200) throw const FormatException('教务会话失效或暂不可用');
    final decoded = jsonDecode('${response.data}');
    if (decoded is! Map<String, dynamic>) {
      throw const FormatException('教务数据格式异常');
    }
    return decoded;
  }

  Future<void> connect(
    int uid, {
    required String applicationId,
    CookieJar? sso,
    String? username,
    String? password,
  }) async {
    _boundUid = uid;
    _generation = _writer(store, uid).generation;
    _baseline.clear();
    final raw = await store.read(credentialKey(uid));
    if (raw != null) {
      final saved = jsonDecode(raw) as Map;
      for (final origin in [jw, ids]) {
        if (saved[origin.host] is String) {
          for (final cookie in decodeCookies(saved[origin.host] as String)) {
            (_baseline[origin.host] ??= {})[_key(cookie)] = cookie;
            final path = cookie.path ?? '/';
            if (origin == jw) _jwPaths.add(path);
            await jar.saveFromResponse(origin.resolve(path), [cookie]);
          }
        }
      }
    }
    await CampusSsoCookiePool.seedFromSso(
      jar,
      uid: uid,
      username: username,
      sso: sso,
    );
    final app = jw
        .resolve('/appShow')
        .replace(queryParameters: {'appId': applicationId});
    try {
      await open(app, username: username, password: password);
    } on AcademicSessionRequired {
      await open(
        ids
            .resolve('/authserver/login')
            .replace(
              queryParameters: {
                'type': 'userNameLogin',
                'service':
                    'https://jw.xmu.edu.cn/login?service=https://jw.xmu.edu.cn/new/index.html',
              },
            ),
        username: username,
        password: password,
      );
      await open(app);
    }
    if (!await _identityCurrent(uid) ||
        _generation != _writer(store, uid).generation) {
      throw AccountSwitchedException();
    }
    await CampusSsoCookiePool.captureFromJar(jar, uid: uid, username: username);
  }

  Future<void> persist(int uid) {
    final writer = _writer(store, uid);
    final generation = _generation ??= writer.generation;
    bool valid() =>
        generation == writer.generation &&
        (_boundUid == null || _boundUid == uid);
    return writer.run(() async {
      if (!valid() || !await _identityCurrent(uid)) {
        throw AccountSwitchedException();
      }
      final raw = await store.read(credentialKey(uid));
      final saved = raw == null ? <String, dynamic>{} : jsonDecode(raw) as Map;
      final now = DateTime.now().toUtc();
      final next = <String, String>{};
      final observed = <String, Map<_CookieKey, Cookie>>{};
      for (final origin in [jw, ids]) {
        final paths = origin == jw ? {..._jwPaths} : {'/authserver/login'};
        final current = observed[origin.host] = <_CookieKey, Cookie>{};
        for (final path in paths) {
          for (final cookie in await jar.loadForRequest(origin.resolve(path))) {
            current[_key(cookie)] = cookie;
          }
        }
        // Apply only this reader's changes. A sibling may have rotated
        // a cookie on a shared path since connect() loaded the jar.
        final baseline = _baseline[origin.host] ?? {};
        final merged = {
          for (final c in decodeCookies(saved[origin.host] as String?))
            _key(c): c,
        };
        for (final entry in baseline.entries) {
          final path = entry.key.$3;
          if (!current.containsKey(entry.key) &&
              merged[entry.key]?.value == entry.value.value &&
              paths.any(
                (p) =>
                    p == path ||
                    p.startsWith(path.endsWith('/') ? path : '$path/'),
              )) {
            merged.remove(entry.key);
          }
        }
        for (final entry in current.entries) {
          final old = baseline[entry.key];
          if (old == null || old.toString() != entry.value.toString()) {
            merged[entry.key] = entry.value;
          }
        }
        next[origin.host] = encodeCookies(
          merged.values.where(
            (cookie) =>
                (cookie.expires == null || cookie.expires!.isAfter(now)) &&
                (cookie.maxAge == null || cookie.maxAge! > 0),
          ),
          now: now,
        );
      }
      final encoded = jsonEncode(next);
      if (!await _identityCurrent(uid) || !valid()) {
        throw AccountSwitchedException();
      }
      await store.write(credentialKey(uid), encoded);
      _baseline.addAll(observed);
    });
  }

  void close() => dio.close();
}
