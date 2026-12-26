import 'package:cookie_jar/cookie_jar.dart';
import 'package:xmu_hub/core/identity/account_credential_keys.dart';
import 'package:xmu_hub/core/identity/device_identity.dart';
import 'package:xmu_hub/core/network/campus_cas_client.dart';
import 'package:xmu_hub/core/session/assist_identity_store.dart';
import 'package:xmu_hub/core/session/session_client_registry.dart';
import 'package:xmu_hub/features/academic/academic_session.dart';
import 'package:dio/dio.dart';
import 'package:xmu_hub/core/logging/app_log.dart';
import 'package:xmu_hub/core/network/tron_endpoints.dart';
import 'package:xmu_hub/core/network/tron_http_client.dart';
import 'package:xmu_hub/core/session/session_key.dart';
import 'package:xmu_hub/core/session/cookie_codec.dart';
import 'package:xmu_hub/core/storage/secure_store.dart';
import 'package:xmu_hub/features/auth/auth_models.dart';
import 'package:xmu_hub/core/network/ids_auth_protocol.dart';

final class AuthOperationContext {
  const AuthOperationContext(this.isCurrent);
  final bool Function() isCurrent;

  void check() {
    if (!isCurrent()) throw AuthException('认证操作已失效');
  }
}

typedef _LoginCredentials = ({String username, String password, bool remember});

typedef _PendingAuth = ({
  UserProfile profile,
  String? cookies,
  String sso,
  bool replace,
  _LoginCredentials? credentials,
});

class AuthRepository {
  AuthRepository({
    required this.http,
    required this.store,
    DeviceIdentity? identity,
    this.registry,
  }) : identity = identity ?? DeviceIdentity(store);
  final DeviceIdentity identity;

  final TronHttpClient http;
  final SecureStore store;
  final SessionClientRegistry? registry;

  int _generation = 0;
  Future<void> _tail = Future.value();

  AuthOperationContext _capture(AuthOperationContext? parent) {
    final generation = _generation;
    return AuthOperationContext(
      () => generation == _generation && (parent?.isCurrent() ?? true),
    );
  }

  Future<void> _serialize(Future<void> Function() action) {
    final result = _tail.then((_) => action());
    _tail = result.catchError((Object _) {});
    return result;
  }

  // TronHttpClient persists every response via its interceptor. Stage those
  // writes in memory until a verified profile is eligible for publication.
  TronHttpClient _stagingClient() => TronHttpClient(
    store: SecureStore.memory(),
    cookieJar: CookieJar(),
    rateLimiter: http.rateLimiter,
    dio: Dio()..httpClientAdapter = http.dio.httpClientAdapter,
  );

  Future<String?> lastUsername() => store.read(SecureStore.keyLastUsername);

  Future<String?> savedPassword() => store.read(SecureStore.keyOwnerPassword);
  Future<bool> remembersPassword() async =>
      await store.read(SecureStore.keyRememberPassword) == 'true' ||
      (await store.read(SecureStore.keyRememberPassword) == null &&
          await savedPassword() != null);

  Future<bool> hasStoredCookies() async {
    final raw = await store.read(SessionKey.owner.secureCookieKey);
    return raw != null && decodeCookies(raw).isNotEmpty;
  }

  /// xmulogin type=3: IDS form POST → OAuth code → token → TronClass session.
  Future<UserProfile> signIn({
    required String username,
    required String password,
    bool rememberPassword = false,
    AuthOperationContext? operation,
  }) async {
    try {
      _generation++;
      final op = _capture(operation);
      op.check();
      final client = _stagingClient();
      await client.init();
      op.check();

      AppLog.event('login.step', fields: {'step': 'fetch_form'});
      final form = await _fetchLoginForm(client, op);
      op.check();
      final Uri next;
      try {
        next = await IdsAuth(client.hop).submit(
          url: form.url,
          html: form.html,
          username: username,
          password: password,
        );
      } on FormatException catch (error) {
        if (error.source == null &&
            const {
              '统一认证地址异常',
              '需要验证码，请在统一认证中完成登录',
              '统一认证页面异常',
              '统一认证未通过，请检查账号密码',
            }.contains(error.message)) {
          throw AuthException(error.message);
        }
        rethrow;
      }

      AppLog.event('login.step', fields: {'step': 'follow_code'});
      final code = await _followToAuthCode(next, client, op);
      AppLog.event('login.step', fields: {'step': 'oauth_token'});
      final profile = await _exchangeCode(
        code,
        op,
        client,
        credentials: (
          username: username,
          password: password,
          remember: rememberPassword,
        ),
      );
      AppLog.event(
        'login.step',
        fields: {'step': 'done', 'userId': profile.id},
      );
      return profile;
    } catch (error) {
      throw _mapSignInError(error);
    }
  }

  AuthException _mapSignInError(Object error) {
    if (error is AuthException) return error;
    if (error is DioException) {
      final status = error.response?.statusCode ?? 0;
      if (status == 429) {
        return AuthException('登录请求过于频繁，请稍后重试');
      }
      if (status >= 500) {
        return AuthException('登录服务暂时不可用，请稍后重试');
      }
      if (error.type == DioExceptionType.connectionTimeout ||
          error.type == DioExceptionType.sendTimeout ||
          error.type == DioExceptionType.receiveTimeout) {
        return AuthException('登录超时，请检查网络后重试');
      }
      if (error.type == DioExceptionType.connectionError) {
        return AuthException('网络连接失败，请检查网络后重试');
      }
      return AuthException('登录失败，请检查网络后重试');
    }
    return AuthException('登录失败，请稍后重试');
  }

  Future<({Uri url, String html})> _fetchLoginForm(
    TronHttpClient client,
    AuthOperationContext op,
  ) async {
    var uri = TronEndpoints.oauthAuthorizeUri();
    for (var i = 0; i < 12; i++) {
      op.check();
      final res = await client.hop('GET', uri);
      final loc = res.headers.value('location');
      final html = res.data?.toString() ?? '';
      if (html.contains('pwdEncryptSalt')) {
        return (url: uri, html: html);
      }
      if (loc != null && loc.isNotEmpty) {
        uri = uri.resolve(loc);
        continue;
      }
      throw AuthException('无法打开统一身份认证，请检查网络后重试');
    }
    throw AuthException('登录跳转次数过多，请稍后重试');
  }

  Future<String> _followToAuthCode(
    Uri start,
    TronHttpClient client,
    AuthOperationContext op,
  ) async {
    var uri = start;
    for (var i = 0; i < 12; i++) {
      final code = uri.queryParameters['code'];
      if (code != null && code.isNotEmpty) return code;

      op.check();
      final res = await client.hop('GET', uri);
      final loc = res.headers.value('location');
      if (loc == null || loc.isEmpty) {
        throw AuthException('登录未完成，请重试');
      }
      uri = uri.resolve(loc);
      final nextCode = uri.queryParameters['code'];
      if (nextCode != null && nextCode.isNotEmpty) return nextCode;
    }
    throw AuthException('登录跳转次数过多，请稍后重试');
  }

  Future<UserProfile> completeOAuthCode(
    String code, {
    AuthOperationContext? operation,
  }) {
    _generation++;
    return _exchangeCode(code, _capture(operation), _stagingClient());
  }

  Future<UserProfile> _exchangeCode(
    String code,
    AuthOperationContext op,
    TronHttpClient client, {
    _LoginCredentials? credentials,
  }) async {
    await client.init();
    op.check();
    final tokenRes = await client.postUri<Map<String, dynamic>>(
      TronEndpoints.tokenUri(),
      data: {
        'client_id': TronEndpoints.clientId,
        'grant_type': 'authorization_code',
        'code': code,
        'redirect_uri': TronEndpoints.mobileCallback,
        'scope': 'openid',
      },
      options: Options(
        contentType: Headers.formUrlEncodedContentType,
        headers: {'User-Agent': TronEndpoints.userAgent},
      ),
    );
    final accessToken = tokenRes.data?['access_token'] as String?;
    if (accessToken == null || accessToken.isEmpty) {
      throw AuthException('登录未完成，请重试');
    }

    op.check();
    await client.postUri<dynamic>(
      TronEndpoints.loginAccessToken(),
      data: {'access_token': accessToken, 'org_id': 1},
    );
    return _fetchProfile(op, client, credentials: credentials);
  }

  Future<UserProfile?> tryRestoreSession({
    AuthOperationContext? operation,
  }) async {
    try {
      return await fetchProfile(operation: operation);
    } on DioException catch (error) {
      if (error.response?.statusCode == 401 ||
          error.response?.statusCode == 403) {
        return null;
      }
      rethrow;
    } on AuthException {
      return null;
    }
  }

  Future<UserProfile?> cachedProfile() async {
    final (rawId, displayName) = await (
      store.read(SecureStore.keyUserId),
      store.read(SecureStore.keyUserDisplayName),
    ).wait;
    final id = int.tryParse(rawId ?? '');
    if (id == null || id == 0) return null;
    return UserProfile(id: id, name: displayName ?? '用户');
  }

  Future<UserProfile> fetchProfile({AuthOperationContext? operation}) =>
      _fetchProfile(_capture(operation), null);

  Future<UserProfile> _fetchProfile(
    AuthOperationContext op,
    TronHttpClient? client, {
    _LoginCredentials? credentials,
  }) async {
    String? original;
    final staged = client ?? _stagingClient();
    if (client == null) {
      original = await http.exportCookiesJson();
      op.check();
      await staged.importCookiesJson(original ?? '[]');
    }
    op.check();
    final res = await staged.getUri<Map<String, dynamic>>(
      TronEndpoints.profile(),
    );
    final data = res.data;
    if (data == null) {
      throw AuthException('资料接口无数据');
    }
    final profile = UserProfile.fromJson(data);
    if (profile.id == 0) throw AuthException('资料接口返回无效账号');
    final cookies = await staged.exportCookiesJson();
    final idsUri = AcademicSession.ids.resolve('/authserver/login');
    final sso = await staged.cookieJar!.loadForRequest(idsUri);
    final _PendingAuth pending = (
      profile: profile,
      cookies: client != null || cookies != original ? cookies ?? '[]' : null,
      sso: encodeCookies(sso),
      replace: client != null,
      credentials: credentials,
    );
    await _serialize(() => _commit(pending, op));
    return profile;
  }

  Future<void> _commit(_PendingAuth pending, AuthOperationContext op) async {
    op.check();
    final profile = pending.profile;
    final credentials = pending.credentials;
    try {
      if (pending.replace) {
        await http.clearSession();
        op.check();
      }
      if (pending.cookies case final cookies?) {
        await http.importCookiesJson(cookies);
        op.check();
      }
      final sso = decodeCookies(pending.sso);
      if (sso.isNotEmpty) {
        await http.cookieJar!.saveFromResponse(
          AcademicSession.ids.resolve('/authserver/login'),
          sso,
        );
        op.check();
      }
      await store.write(SecureStore.keyUserDisplayName, profile.name);
      op.check();
      await store.write(SecureStore.keyUserId, '${profile.id}');
      if (credentials != null) {
        op.check();
        await store.write(SecureStore.keyLastUsername, credentials.username);
        op.check();
        await store.write(
          SecureStore.keyRememberPassword,
          '${credentials.remember}',
        );
        op.check();
        if (credentials.remember) {
          await store.write(SecureStore.keyOwnerPassword, credentials.password);
        } else {
          await store.delete(SecureStore.keyOwnerPassword);
        }
      }
      final student = profile.studentNo ?? credentials?.username;
      if (student != null) {
        op.check();
        await identity.bindStudentNumber(student);
      }
      if (pending.replace) op.check();
    } catch (_) {
      // Stay on the same queue until every compensation has settled.
      if (pending.replace) {
        await Future.wait([
          http.clearSession(),
          for (final key in [
            SessionKey.owner.secureCookieKey,
            SecureStore.keyUserId,
            SecureStore.keyUserDisplayName,
            SecureStore.keyOwnerPassword,
            SecureStore.keyLastUsername,
            SecureStore.keyRememberPassword,
          ])
            store.delete(key),
        ]);
      }
      rethrow;
    }
  }

  Future<void> signOut() {
    _generation++;
    return _serialize(_cleanup);
  }

  Future<void> _cleanup() async {
    Object? failure;
    Future<void> attempt(Future<void> Function() action) async {
      try {
        await action();
      } catch (error) {
        failure ??= error;
      }
    }

    int? uid;
    await attempt(() async {
      uid = int.tryParse(await store.read(SecureStore.keyUserId) ?? '');
    });
    // Keep both lookup keys until all account-scoped deletions succeed.
    await attempt(() => http.clearSession(retainUserId: true));
    Future<void> clearAccount(int id) async {
      await attempt(() => AcademicSession.deleteCredentials(store, id));
      if (uid != null) {
        await attempt(() => store.delete('lecture_session_v1_${uid}_$id'));
      }
      await attempt(() => store.delete('academic_student_profile_v1_$id'));
    }

    if (uid != null) await clearAccount(uid!);
    final roster = AssistIdentityStore(store);
    await attempt(() async {
      for (final assist in await roster.list()) {
        final id = assist.userId;
        if (registry != null) await attempt(() => registry!.disposeAssist(id));
        await attempt(
          () => store.delete(SessionKey.assist(id).secureCookieKey),
        );
        await attempt(() => store.delete(accountCredKey(id)));
        await clearAccount(id);
      }
      if (failure == null) await roster.clear();
    });
    CampusSsoCookiePool.clear();
    for (final key in [
      SessionKey.owner.secureCookieKey,
      SecureStore.keyUserDisplayName,
      if (failure == null) SecureStore.keyUserId,
      SecureStore.keyOwnerPassword,
      SecureStore.keyGithubAccessToken,
      SecureStore.keyGithubLogin,
      SecureStore.keyGithubAvatarUrl,
    ]) {
      await attempt(() => store.delete(key));
    }
    if (failure != null) throw failure!;
  }
}

class AuthException implements Exception {
  AuthException(this.message);
  final String message;

  @override
  String toString() => message;
}
