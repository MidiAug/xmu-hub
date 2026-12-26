import 'dart:async';
import 'package:cookie_jar/cookie_jar.dart';
import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:xmu_hub/app/auth_session.dart';
import 'package:xmu_hub/app/providers.dart';
import 'package:xmu_hub/core/cache/course_catalog_store.dart';
import 'package:xmu_hub/core/identity/account_credential_keys.dart';
import 'package:xmu_hub/core/network/rate_limiter.dart';
import 'package:xmu_hub/core/network/tron_http_client.dart';
import 'package:xmu_hub/core/session/assist_identity.dart';
import 'package:xmu_hub/core/session/assist_identity_store.dart';
import 'package:xmu_hub/core/session/session_client_registry.dart';
import 'package:xmu_hub/core/session/session_credential.dart';
import 'package:xmu_hub/core/session/session_key.dart';
import 'package:xmu_hub/core/storage/secure_store.dart';
import 'package:xmu_hub/features/academic/academic_session.dart';
import 'package:xmu_hub/features/assist/assist_controller.dart';
import 'package:xmu_hub/features/auth/auth_controller.dart';
import 'package:xmu_hub/features/auth/auth_models.dart';
import 'package:xmu_hub/features/auth/auth_repository.dart';
import 'package:xmu_hub/features/monitor/monitor_controller.dart';
import 'package:xmu_hub/features/schedule/academic_sync.dart';
import 'package:xmu_hub/features/schedule/academic_providers.dart';

class _FailOnceStore extends SecureStore {
  _FailOnceStore(this.failedKey) : super.memory();

  final String failedKey;
  bool failed = false;

  @override
  Future<void> delete(String key) async {
    if (key == failedKey && !failed) {
      failed = true;
      throw StateError('temporary deletion failure');
    }
    await super.delete(key);
  }
}

class _PasswordStore extends SecureStore {
  _PasswordStore(this.onPassword) : super.memory();
  final void Function() onPassword;

  @override
  Future<void> write(String key, String value) async {
    await super.write(key, value);
    if (key == SecureStore.keyOwnerPassword) onPassword();
  }
}

class _PausedStore extends SecureStore {
  _PausedStore() : super.memory();
  final writing = Completer<void>();
  final release = Completer<void>();

  @override
  Future<void> write(String key, String value) async {
    if (key == SecureStore.keyUserId) {
      writing.complete();
      await release.future;
    }
    await super.write(key, value);
  }
}

class _Repository extends Fake implements AuthRepository {
  void Function()? onSignOut;
  Future<void> Function()? signOutHandler;
  Future<UserProfile> Function()? signInHandler;
  static const profile = UserProfile(id: 1, name: 'Test');

  @override
  Future<bool> hasStoredCookies() async => true;
  @override
  Future<bool> remembersPassword() async => false;
  @override
  Future<String?> lastUsername() async => null;
  @override
  Future<String?> savedPassword() async => null;
  @override
  Future<UserProfile?> cachedProfile() async => profile;
  @override
  Future<UserProfile?> tryRestoreSession({
    AuthOperationContext? operation,
  }) async => profile;
  @override
  Future<UserProfile> signIn({
    AuthOperationContext? operation,
    required String username,
    required String password,
    bool rememberPassword = false,
  }) async => signInHandler != null ? await signInHandler!() : profile;
  @override
  Future<void> signOut() async {
    onSignOut?.call();
    if (signOutHandler != null) await signOutHandler!();
  }
}

class _FailingAdapter implements HttpClientAdapter {
  _FailingAdapter(this.onFetch);
  final Future<ResponseBody> Function(RequestOptions options) onFetch;

  @override
  void close({bool force = false}) {}

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<List<int>>? stream,
    Future<void>? cancel,
  ) => onFetch(options);
}

class _AcademicSync extends AcademicSync {
  _AcademicSync(super.store);
  final calls = <({int uid, bool force, String? username, String? password})>[];
  Completer<void>? pending;

  @override
  Future<void> sync(
    int uid, {
    CookieJar? sso,
    String? username,
    String? password,
    bool force = false,
  }) async {
    calls.add((uid: uid, force: force, username: username, password: password));
    await pending?.future;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late ProviderContainer container;
  late _Repository repo;
  late _AcademicSync sync;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    final store = SecureStore.memory();
    repo = _Repository();
    sync = _AcademicSync(store);
    container = ProviderContainer(
      overrides: [
        secureStoreProvider.overrideWithValue(store),
        authRepositoryProvider.overrideWithValue(repo),
        academicSyncProvider.overrideWithValue(sync),
        authControllerProvider.overrideWith(createAppAuthController),
        assistControllerProvider.overrideWith(
          (ref) => AssistController(
            ref,
            bootstrap: false,
            initial: const AssistUiState(ready: true),
          ),
        ),
      ],
    );
  });
  tearDown(() => container.dispose());

  test(
    'app wiring syncs restored and new sessions, stops before logout',
    () async {
      final auth = container.read(authControllerProvider.notifier);
      await auth.bootstrap();
      expect(sync.calls.single, (
        uid: 1,
        force: false,
        username: null,
        password: null,
      ));

      await auth.signIn(username: 'test-user', password: 'test-password');
      await Future<void>.delayed(Duration.zero);
      expect(sync.calls.last, (
        uid: 1,
        force: false,
        username: 'test-user',
        password: 'test-password',
      ));
      expect(container.read(academicRevisionProvider), 1);

      final monitor = container.read(monitorControllerProvider.notifier);
      await Future<void>.delayed(Duration.zero);
      monitor.debugArmRunning();
      expect(container.read(monitorControllerProvider).running, isTrue);
      repo.onSignOut = () {
        expect(container.read(monitorControllerProvider).running, isFalse);
      };
      await auth.signOut();
      expect(
        container.read(authControllerProvider).status,
        AuthStatus.signedOut,
      );
    },
  );

  test(
    'a sync finishing after session expiry does not signal a logged-in refresh',
    () async {
      sync.pending = Completer<void>();
      final auth = container.read(authControllerProvider.notifier);
      await auth.signIn(username: 'test-user', password: 'test-password');
      auth.expireSession();
      sync.pending!.complete();
      await Future<void>.delayed(Duration.zero);
      expect(container.read(academicRevisionProvider), 0);
    },
  );

  test(
    'assist owner sharing uses persisted catalog without loading its provider',
    () async {
      await container.read(authControllerProvider.notifier).bootstrap();
      await CourseCatalogStore.write(
        1,
        CourseCatalogSnapshot(
          fetchedAt: DateTime(2026, 10, 29),
          courses: const [CatalogCourse(id: '10', title: 'Test course')],
        ),
      );
      final service = await container.read(assistServiceProvider.future);
      final courses = await service.courseCatalog!(
        container.read(sessionClientRegistryProvider).owner(),
      );
      expect(courses.single.id, '10');
      expect(courses.single.title, 'Test course');
    },
  );

  test('logout drains an already submitted user id write', () async {
    final store = _PausedStore();
    final dio = Dio()
      ..httpClientAdapter = _FailingAdapter(
        (_) async => ResponseBody.fromString(
          '{"id":7,"name":"fixture"}',
          200,
          headers: {
            'content-type': ['application/json'],
          },
        ),
      );
    final http = TronHttpClient(store: store, dio: dio, cookieJar: CookieJar());
    final repo = AuthRepository(http: http, store: store);
    final pending = repo.fetchProfile();
    await store.writing.future;
    final logout = repo.signOut();
    store.release.complete();
    await pending;
    await logout;
    expect(await store.read(SecureStore.keyUserId), isNull);
    expect(await store.read(SecureStore.keyUserDisplayName), isNull);
  });

  for (final mode in [
    'revoked',
    'success',
    'password failure',
    'password revoked',
    'password superseded',
  ]) {
    final revoked = mode == 'revoked';
    test('OAuth profile publishes only for a current login ($mode)', () async {
      var current = true;
      var wrotePassword = false;
      late final AuthRepository repository;
      Future<UserProfile>? replacement;
      final store = _PasswordStore(() {
        wrotePassword = true;
        if (mode == 'password failure') throw StateError('write failed');
        if (mode == 'password revoked') current = false;
        if (mode == 'password superseded') {
          replacement ??= repository.signIn(
            username: 'replacement',
            password: 'second',
            rememberPassword: true,
          );
        }
      });
      final started = Completer<void>();
      final release = Completer<void>();
      var step = 0;
      final dio = Dio()
        ..httpClientAdapter = _FailingAdapter((options) async {
          ResponseBody redirect(String target) => ResponseBody.fromString(
            '',
            302,
            headers: {
              'location': [target],
            },
          );
          ResponseBody json(String body) => ResponseBody.fromString(
            body,
            200,
            headers: {
              'content-type': ['application/json'],
              'set-cookie': [
                step <= 6
                    ? 'session=fixture; Path=/'
                    : 'session=second; Path=/',
              ],
            },
          );
          switch ((step++ % 6) + 1) {
            case 1:
              return redirect('https://ids.xmu.edu.cn/authserver/login');
            case 2:
              return ResponseBody.fromString(
                '<input id="pwdEncryptSalt" value="1234567890123456"><input name="execution" value="fixture">',
                200,
              );
            case 3:
              return redirect(
                'https://c-mobile.xmu.edu.cn/callback?code=fixture',
              );
            case 4:
              return json('{"access_token":"fixture"}');
            case 5:
              return json('{}');
            default:
              if (step > 6) return json('{"id":8,"name":"replacement"}');
              started.complete();
              await release.future;
              return json('{"id":7,"name":"fixture"}');
          }
        });
      final http = TronHttpClient(
        store: store,
        dio: dio,
        cookieJar: CookieJar(),
        rateLimiter: RateLimiter(minInterval: Duration.zero),
      );
      repository = AuthRepository(http: http, store: store);
      final auth = AuthController(repository);
      addTearDown(auth.dispose);
      final duringCommit = mode.startsWith('password');
      final pending = duringCommit
          ? expectLater(
              repository.signIn(
                username: 'test',
                password: 'fixture',
                rememberPassword: true,
                operation: AuthOperationContext(() => current),
              ),
              throwsA(isA<AuthException>()),
            )
          : auth.signIn(
              username: 'test',
              password: 'fixture',
              rememberPassword: true,
            );
      await started.future;
      expect(await store.read(SessionKey.owner.secureCookieKey), isNull);
      if (revoked) await auth.signOut();
      release.complete();
      await pending;
      if (duringCommit) expect(wrotePassword, isTrue);
      if (mode == 'password superseded') {
        expect((await replacement!).id, 8);
        expect(await store.read(SecureStore.keyUserId), '8');
        expect(await store.read(SecureStore.keyLastUsername), 'replacement');
        expect(await store.read(SecureStore.keyOwnerPassword), 'second');
        expect(await http.exportCookiesJson(), contains('second'));
        return;
      }
      if (mode == 'success') {
        expect(auth.state.status, AuthStatus.signedIn);
        expect(await store.read(SecureStore.keyUserId), '7');
        expect(await store.read(SecureStore.keyOwnerPassword), 'fixture');
        expect(
          await store.read(SessionKey.owner.secureCookieKey),
          contains('session'),
        );
        return;
      }
      if (revoked) expect(auth.state.status, AuthStatus.signedOut);
      for (final key in [
        SessionKey.owner.secureCookieKey,
        SecureStore.keyUserId,
        SecureStore.keyUserDisplayName,
        SecureStore.keyOwnerPassword,
        SecureStore.keyLastUsername,
        SecureStore.keyRememberPassword,
      ]) {
        expect(await store.read(key), isNull, reason: key);
      }
      expect(await http.exportCookiesJson(), isNull);
    });
  }

  test(
    'signOut continues cleanup when beforeSignOut or repo.signOut throws and reports incomplete cleanup',
    () async {
      var repoSignOutCalls = 0;
      final testRepo = _Repository()
        ..signOutHandler = () async {
          repoSignOutCalls++;
          throw StateError('repo signOut failed');
        };
      final auth = AuthController(
        testRepo,
        beforeSignOut: () async => throw StateError('beforeSignOut failed'),
      );
      await auth.signIn(username: 'test-user', password: 'test-password');
      expect(auth.state.status, AuthStatus.signedIn);

      await auth.signOut();
      expect(repoSignOutCalls, 1);
      expect(auth.state.status, AuthStatus.signOutFailed);
      expect(auth.state.errorMessage, contains('清理未完成'));
      auth.dispose();
    },
  );

  test(
    'signIn completing during pending signOut is not overwritten by old signOut',
    () async {
      final signOutGate = Completer<void>();
      final testRepo = _Repository();
      final auth = AuthController(
        testRepo,
        beforeSignOut: () => signOutGate.future,
      );
      await auth.signIn(username: 'test-user', password: 'test-password');
      expect(auth.state.status, AuthStatus.signedIn);

      final pendingSignOut = auth.signOut();
      await Future<void>.delayed(Duration.zero);

      await auth.signIn(username: 'test-user', password: 'test-password');
      expect(auth.state.status, AuthStatus.signedIn);

      signOutGate.complete();
      await pendingSignOut;
      expect(auth.state.status, AuthStatus.signedIn);
      auth.dispose();
    },
  );

  test(
    'signIn maps DioException with URL to friendly Chinese message without leaking URL or Dio',
    () async {
      final secretUrl = 'https://ids.xmu.edu.cn/authserver/login?ticket=st-1';
      Object nextError = DioException(
        requestOptions: RequestOptions(path: secretUrl),
        type: DioExceptionType.connectionTimeout,
      );
      final dio = Dio()
        ..httpClientAdapter = _FailingAdapter((options) async {
          if (nextError case final DioException err) {
            throw DioException(
              requestOptions: options.copyWith(path: secretUrl),
              type: err.type,
              response: err.response == null
                  ? null
                  : Response(
                      requestOptions: options.copyWith(path: secretUrl),
                      statusCode: err.response!.statusCode,
                    ),
            );
          }
          throw nextError;
        });
      final http = TronHttpClient(
        store: SecureStore.memory(),
        dio: dio,
        cookieJar: CookieJar(),
        rateLimiter: RateLimiter(minInterval: Duration.zero),
      );
      final authRepo = AuthRepository(http: http, store: SecureStore.memory());

      final cases = <({Object error, String expected})>[
        (
          error: DioException(
            requestOptions: RequestOptions(path: secretUrl),
            type: DioExceptionType.connectionTimeout,
          ),
          expected: '超时',
        ),
        (
          error: DioException(
            requestOptions: RequestOptions(path: secretUrl),
            type: DioExceptionType.connectionError,
          ),
          expected: '网络连接失败',
        ),
        (
          error: DioException(
            requestOptions: RequestOptions(path: secretUrl),
            type: DioExceptionType.badResponse,
            response: Response(
              requestOptions: RequestOptions(path: secretUrl),
              statusCode: 429,
            ),
          ),
          expected: '频繁',
        ),
        (
          error: DioException(
            requestOptions: RequestOptions(path: secretUrl),
            type: DioExceptionType.badResponse,
            response: Response(
              requestOptions: RequestOptions(path: secretUrl),
              statusCode: 503,
            ),
          ),
          expected: '暂时不可用',
        ),
        (error: StateError('secret internal $secretUrl'), expected: '登录失败'),
      ];

      for (final c in cases) {
        nextError = c.error;
        await expectLater(
          authRepo.signIn(username: 'test-user', password: 'test-password'),
          throwsA(
            isA<AuthException>().having(
              (e) => e.message,
              'message',
              allOf(
                contains(c.expected),
                isNot(contains('ids.xmu.edu.cn')),
                isNot(contains('Dio')),
              ),
            ),
          ),
        );
      }

      final rawDioRepo = _Repository()
        ..signInHandler = () async => throw DioException(
          requestOptions: RequestOptions(path: secretUrl),
          type: DioExceptionType.connectionError,
        );
      final auth = AuthController(rawDioRepo);
      await expectLater(
        auth.signIn(username: 'test-user', password: 'test-password'),
        throwsA(isA<DioException>()),
      );
      expect(auth.state.status, AuthStatus.signedOut);
      expect(auth.state.errorMessage, '登录失败，请检查网络后重试');
      expect(auth.state.errorMessage, isNot(contains('ids.xmu.edu.cn')));
      expect(auth.state.errorMessage, isNot(contains('Dio')));
      auth.dispose();
      dio.close();
    },
  );

  for (final key in [
    accountCredKey(202),
    AcademicSession.credentialKey(202),
    'lecture_session_v1_101_202',
  ]) {
    test(
      'signOut preserves the roster for retry after failing to delete $key',
      () async {
        final store = _FailOnceStore(key);
        await store.write(SecureStore.keyUserId, '101');
        await store.write(SecureStore.keyOwnerPassword, 'owner');
        await store.write(key, 'assist');
        final roster = AssistIdentityStore(store);
        await roster.upsert(
          const AssistIdentity(
            userId: 202,
            displayName: 'Assist',
            kind: AssistCredentialKind.account,
          ),
        );
        final http = TronHttpClient(store: store, cookieJar: CookieJar());
        final auth = AuthController(AuthRepository(http: http, store: store));
        addTearDown(auth.dispose);
        addTearDown(http.dio.close);

        await auth.signOut();
        expect(auth.state.status, AuthStatus.signOutFailed);
        expect((await roster.list()).single.userId, 202);
        expect(await store.read(key), 'assist');
        expect(await store.read(SecureStore.keyOwnerPassword), isNull);

        await auth.signOut();
        expect(auth.state.status, AuthStatus.signedOut);
        expect(auth.state.errorMessage, isNull);
        expect(auth.state.profile, isNull);
        expect(await store.read(AssistIdentityStore.rosterKey), isNull);
        expect(await store.read(SecureStore.keyUserId), isNull);
        expect(await store.read(key), isNull);
      },
    );
  }

  test(
    'AuthRepository.signOut purges assist roster, credentials, cookies, and GitHub tokens',
    () async {
      final store = SecureStore.memory({
        SecureStore.keyUserId: '101',
        SecureStore.keyOwnerPassword: 'owner-secret',
        SecureStore.keyGithubAccessToken: 'ghp_secret',
        SecureStore.keyGithubLogin: 'octocat',
        SecureStore.keyGithubAvatarUrl: 'https://example.com/a.png',
        AcademicSession.credentialKey(101): 'owner-jw',
        'lecture_session_v1_101_101': 'owner-lecture',
        'academic_student_profile_v1_101': 'owner-profile',
        accountCredKey(202): '{"username":"202","password":"p"}',
        SessionKey.assist(202).secureCookieKey: 'assist-cookies',
        AcademicSession.credentialKey(202): 'assist-jw',
        'lecture_session_v1_101_202': 'assist-lecture',
        'academic_student_profile_v1_202': 'assist-profile',
      });
      final roster = AssistIdentityStore(store);
      await roster.upsert(
        const AssistIdentity(
          userId: 202,
          displayName: 'Assist',
          kind: AssistCredentialKind.account,
          studentNo: '20260002',
        ),
      );
      final registry = SessionClientRegistry(
        store: store,
        rateLimiter: RateLimiter(minInterval: Duration.zero),
        createClient:
            ({required store, required sessionKey, required rateLimiter}) =>
                TronHttpClient(
                  store: store,
                  sessionKey: sessionKey,
                  cookieJar: CookieJar(),
                  rateLimiter: rateLimiter,
                ),
      );
      final authRepo = AuthRepository(
        http: registry.owner(),
        store: store,
        registry: registry,
      );

      await authRepo.signOut();

      expect(await roster.list(), isEmpty);
      expect(await store.read(AssistIdentityStore.rosterKey), isNull);
      expect(await store.read(accountCredKey(202)), isNull);
      expect(await store.read(SessionKey.assist(202).secureCookieKey), isNull);
      expect(await store.read(AcademicSession.credentialKey(101)), isNull);
      expect(await store.read(AcademicSession.credentialKey(202)), isNull);
      expect(await store.read('lecture_session_v1_101_101'), isNull);
      expect(await store.read('lecture_session_v1_101_202'), isNull);
      expect(await store.read('academic_student_profile_v1_101'), isNull);
      expect(await store.read('academic_student_profile_v1_202'), isNull);
      expect(await store.read(SecureStore.keyOwnerPassword), isNull);
      expect(await store.read(SecureStore.keyGithubAccessToken), isNull);
      expect(await store.read(SecureStore.keyGithubLogin), isNull);
      expect(await store.read(SecureStore.keyGithubAvatarUrl), isNull);
    },
  );
}
