import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:xmu_hub/core/network/campus_cas_client.dart';
import 'package:xmu_hub/core/network/campus_cas_session.dart';
import 'package:xmu_hub/core/network/campus_failure.dart';

DioException dioError({
  int? status,
  DioExceptionType type = DioExceptionType.badResponse,
  String method = 'GET',
  String? retry,
}) {
  final options = RequestOptions(path: '/private', method: method);
  return DioException(
    requestOptions: options,
    type: type,
    response: status == null
        ? null
        : Response(
            requestOptions: options,
            statusCode: status,
            headers: Headers.fromMap({
              if (retry != null) 'retry-after': [retry],
            }),
          ),
  );
}

void main() {
  test('IDS captcha challenge is typed even during passwordless renewal', () {
    final response = Response<String>(
      requestOptions: RequestOptions(),
      data: 'var needCaptcha = "true"',
    );
    expect(
      () => CampusCasSession.checkChallenge(
        CampusSsoCookiePool.idsLoginUri,
        response,
      ),
      throwsA(isA<CampusCaptchaRequiredFailure>()),
    );
  });

  test('classifies failures without exposing request details', () {
    final now = DateTime.utc(2026);
    final rate =
        CampusFailure.fromDioException(
              dioError(status: 429, retry: '12'),
              now: now,
            )
            as CampusRateLimitedFailure;
    expect(rate.retryAt, now.add(const Duration(seconds: 12)));
    expect(
      (CampusFailure.fromDioException(dioError(status: 429, retry: 'bad'))
              as CampusRateLimitedFailure)
          .retryAt,
      isNull,
    );
    final failures = <Type, CampusFailure>{
      CampusOfflineFailure: CampusFailure.fromDioException(
        dioError(type: DioExceptionType.connectionError),
      ),
      CampusTimeoutFailure: CampusFailure.fromDioException(
        dioError(type: DioExceptionType.receiveTimeout),
      ),
      CampusRateLimitedFailure: rate,
      CampusAuthExpiredFailure: CampusFailure.fromDioException(
        dioError(status: 401),
      ),
      CampusPermissionDeniedFailure: CampusFailure.fromDioException(
        dioError(status: 403),
      ),
      CampusCaptchaRequiredFailure: CampusCasSession.authError(
        const FormatException('需要验证码'),
      ),
      CampusProtocolChangedFailure: CampusFailure.fromDioException(
        dioError(status: 404),
      ),
      CampusWriteOutcomeUnknownFailure: CampusFailure.fromDioException(
        dioError(type: DioExceptionType.receiveTimeout, method: 'POST'),
      ),
      CampusStorageFailure: CampusFailure.fromDioException(
        DioException(
          requestOptions: RequestOptions(),
          error: const CampusStorageFailure(),
        ),
      ),
    };
    for (final entry in failures.entries) {
      expect(entry.value.runtimeType, entry.key);
      expect(entry.value.toString(), entry.value.userMessage);
      expect(entry.value.userMessage, isNot(contains('/private')));
    }
    expect(failures.values.map((f) => f.userMessage).toSet(), hasLength(9));
  });

  Future<void> noop() async {}
  test('singleflight binds identity before login', () async {
    final session = CampusCasSession();
    var calls = 0;
    final gate = Completer<void>();
    Future<void> connect(String user) => session.connect(
      username: user,
      login: () async {
        calls++;
        await gate.future;
      },
      renew: noop,
    );
    final first = connect('A');
    final second = connect('A');
    await expectLater(connect('B'), throwsA(isA<AccountSwitchedException>()));
    expect(calls, 1);
    gate.complete();
    await Future.wait([first, second]);
    await connect('A');
    expect(calls, 1);
    expect(session.revision, 1);
  });

  test(
    'failed login can be retried and close revokes in-flight login',
    () async {
      final session = CampusCasSession();
      await expectLater(
        session.connect(
          username: 'A',
          login: () async => throw dioError(status: 403),
          renew: noop,
        ),
        throwsA(isA<CampusPermissionDeniedFailure>()),
      );
      final started = Completer<void>();
      final done = Completer<void>();
      final pending = session.connect(
        username: 'A',
        login: () async {
          started.complete();
          await done.future;
        },
        renew: noop,
      );
      await started.future;
      session.close();
      done.complete();
      await expectLater(pending, throwsA(isA<AccountSwitchedException>()));
      expect(session.connected, isFalse);
    },
  );

  test(
    'identity change cancels a response before renewal or publication',
    () async {
      var active = true;
      final session = CampusCasSession(identityGuard: () async => active);
      var renewals = 0;
      await session.connect(
        username: 'A',
        login: noop,
        renew: () async {
          renewals++;
        },
      );
      await expectLater(
        session.read(() async {
          active = false;
          throw dioError(status: 401);
        }),
        throwsA(isA<AccountSwitchedException>()),
      );
      expect(renewals, 0);
      expect(session.connected, isFalse);
    },
  );

  test('parallel expiry and late 401 share one new session revision', () async {
    final session = CampusCasSession();
    var renewals = 0;
    final late = Completer<void>();
    final allStarted = Completer<void>();
    var started = 0;
    await session.connect(
      username: 'A',
      login: noop,
      renew: () async {
        renewals++;
      },
    );
    Future<int> fetch(bool slow) => session.read(() async {
      final revision = session.revision;
      if (revision == 1) {
        if (++started == 3) allStarted.complete();
        await allStarted.future;
        if (slow) await late.future;
        throw dioError(status: 401);
      }
      return revision;
    });
    final delayed = fetch(true);
    expect(await Future.wait([fetch(false), fetch(false)]), [2, 2]);
    late.complete();
    expect(await delayed, 2);
    expect(renewals, 1);
    expect(session.connected, isTrue);
  });

  test('only expiry retries, and only once', () async {
    final session = CampusCasSession();
    var renewals = 0;
    await session.connect(
      username: 'A',
      login: noop,
      renew: () async {
        renewals++;
      },
    );
    await expectLater(
      session.read(() async => throw dioError(status: 403)),
      throwsA(isA<CampusPermissionDeniedFailure>()),
    );
    await expectLater(
      session.read(() async => throw const FormatException()),
      throwsA(isA<CampusProtocolChangedFailure>()),
    );
    expect(renewals, 0);
    var attempts = 0;
    await expectLater(
      session.read(() async {
        attempts++;
        throw const CampusAuthExpiredFailure();
      }),
      throwsA(isA<CampusAuthExpiredFailure>()),
    );
    expect(renewals, 1);
    expect(attempts, 2);
    expect(session.connected, isFalse);
  });
}
