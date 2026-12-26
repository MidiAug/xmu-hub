import 'dart:async';

import 'package:dio/dio.dart';
import 'package:dio/io.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:xmu_hub/core/network/backoff_interceptor.dart';
import 'package:xmu_hub/core/network/rate_limiter.dart';

class Adapter implements HttpClientAdapter {
  int calls = 0;
  String? retryAfter;
  int failures = 1;
  int status = 503;
  final starts = <RequestOptions>[];
  Future<void> Function()? onRetry;
  @override
  void close({bool force = false}) {}
  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<List<int>>? stream,
    Future<void>? cancel,
  ) async {
    calls++;
    starts.add(options);
    if (calls > 1) await onRetry?.call();
    return ResponseBody.fromString(
      '{}',
      calls <= failures ? status : 200,
      headers: {
        Headers.contentTypeHeader: [Headers.jsonContentType],
        if (retryAfter != null) 'retry-after': [retryAfter!],
      },
    );
  }
}

class _SocketAdapter extends IOHttpClientAdapter {
  final delegate = Adapter();

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<List<int>>? stream,
    Future<void>? cancel,
  ) => delegate.fetch(options, stream, cancel);
}

class _RecordingLimiter extends RateLimiter {
  final delays = <Duration>[];

  @override
  Future<void> pauseDuringBackoff(
    Duration delay, {
    CancelToken? cancelToken,
    RequestPriority priority = RequestPriority.normal,
  }) async {
    delays.add(delay);
  }
}

void main() {
  test('equal jitter samples each exponential window independently', () async {
    final adapter = Adapter()
      ..failures = 3
      ..status = 429;
    final dio = Dio()..httpClientAdapter = adapter;
    addTearDown(dio.close);
    final limiter = _RecordingLimiter();
    final samples = [0.0, 0.5, 0.999];
    dio.interceptors.add(
      BackoffInterceptor(
        dio,
        rateLimiter: limiter,
        randomNextDouble: () => samples.removeAt(0),
      ),
    );
    await dio.head('https://example.test/list');
    expect(limiter.delays.map((d) => d.inMilliseconds), [500, 1500, 3998]);
    expect(adapter.calls, 4);
  });

  test(
    'malformed Retry-After falls back to jitter and honors retry cap',
    () async {
      final adapter = Adapter()
        ..retryAfter = 'not a date'
        ..failures = 10;
      final dio = Dio()..httpClientAdapter = adapter;
      addTearDown(dio.close);
      final limiter = _RecordingLimiter();
      dio.interceptors.add(
        BackoffInterceptor(
          dio,
          maxRetries: 2,
          rateLimiter: limiter,
          randomNextDouble: () => 0,
        ),
      );
      await expectLater(
        dio.get('https://example.test/list'),
        throwsA(isA<DioException>()),
      );
      expect(limiter.delays.map((d) => d.inMilliseconds), [500, 1000]);
      expect(adapter.calls, 3);
    },
  );

  testWidgets('retry deadline is shared across consecutive failures', (
    tester,
  ) async {
    final adapter = Adapter()..failures = 10;
    final dio = Dio()..httpClientAdapter = adapter;
    addTearDown(dio.close);
    dio.interceptors.add(
      BackoffInterceptor(
        dio,
        randomNextDouble: () => 0,
        maxTotalRetryDuration: const Duration(milliseconds: 1250),
      ),
    );
    final result = expectLater(
      dio.get('https://example.test/list'),
      throwsA(
        isA<DioException>().having(
          (e) => e.response?.statusCode,
          'status',
          503,
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(adapter.calls, 2);
    await tester.pump(const Duration(seconds: 2));
    await result;
    expect(adapter.calls, 2);
  });

  test('opt-in does not replay consumed multipart data', () async {
    final adapter = Adapter();
    final dio = Dio()..httpClientAdapter = adapter;
    addTearDown(dio.close);
    dio.interceptors.add(BackoffInterceptor(dio, baseDelay: Duration.zero));
    await expectLater(
      dio.post(
        'https://example.test/upload',
        data: FormData(),
        options: Options(extra: {'retrySafe': true}),
      ),
      throwsA(isA<DioException>()),
    );
    expect(adapter.calls, 1);
  });

  test('Retry-After beyond the budget stops before sleeping', () async {
    final adapter = Adapter()..retryAfter = '60';
    final dio = Dio()..httpClientAdapter = adapter;
    addTearDown(dio.close);
    final limiter = _RecordingLimiter();
    dio.interceptors.add(
      BackoffInterceptor(
        dio,
        rateLimiter: limiter,
        maxTotalRetryDuration: const Duration(seconds: 2),
      ),
    );
    await expectLater(
      dio.get('https://example.test/list'),
      throwsA(
        isA<DioException>().having(
          (e) => e.response?.statusCode,
          'status',
          503,
        ),
      ),
    );
    expect(limiter.delays, isEmpty);
    expect(adapter.calls, 1);
  });

  test(
    'one deadline covers in-flight retries without cancelling the caller',
    () async {
      final caller = CancelToken();
      final blocked = Completer<void>();
      final adapter = Adapter()..onRetry = () => blocked.future;
      final dio = Dio()..httpClientAdapter = adapter;
      addTearDown(dio.close);
      dio.interceptors.add(
        BackoffInterceptor(
          dio,
          baseDelay: Duration.zero,
          maxTotalRetryDuration: const Duration(milliseconds: 100),
        ),
      );
      await expectLater(
        dio
            .get('https://example.test/list', cancelToken: caller)
            .timeout(const Duration(seconds: 2)),
        throwsA(
          isA<DioException>().having(
            (e) => e.response?.statusCode,
            'status',
            503,
          ),
        ),
      );
      expect(adapter.calls, 2);
      expect(adapter.starts.last.cancelToken!.isCancelled, isTrue);
      expect(caller.isCancelled, isFalse);
      blocked.complete();
    },
  );

  for (final skip in [false, true]) {
    test('retry reacquires single host slot with initial skip=$skip', () async {
      final gate = HostRateGate.instance..reset();
      addTearDown(gate.reset);
      final adapter = _SocketAdapter();
      final dio = Dio()..httpClientAdapter = adapter;
      addTearDown(dio.close);
      dio.interceptors
        ..add(HostRateLimitInterceptor(dio))
        ..add(
          BackoffInterceptor(
            dio,
            baseDelay: Duration.zero,
            maxTotalRetryDuration: const Duration(seconds: 2),
          ),
        );
      final response = await dio.get(
        'https://${HostRateGate.ssoHost}/test',
        options: Options(extra: {'skipHostRateGate': skip}),
      );
      expect(response.statusCode, 200);
      expect(adapter.delegate.calls, 2);
      expect(
        adapter.delegate.starts.last.extra['skipHostRateGate'],
        isNot(true),
      );
      expect(adapter.delegate.starts.first.extra['skipHostRateGate'], skip);
      await gate
          .acquireHostSlot(HostRateGate.ssoHost)
          .timeout(const Duration(seconds: 1));
      gate.releaseHostSlot(HostRateGate.ssoHost);
    });
  }

  test('deadline cancels a queued host retry before dispatch', () async {
    final gate = HostRateGate.instance..reset();
    addTearDown(gate.reset);
    await gate.acquireHostSlot(HostRateGate.ssoHost);
    final adapter = _SocketAdapter();
    final dio = Dio()..httpClientAdapter = adapter;
    addTearDown(dio.close);
    dio.interceptors
      ..add(HostRateLimitInterceptor(dio))
      ..add(
        BackoffInterceptor(
          dio,
          baseDelay: Duration.zero,
          maxTotalRetryDuration: const Duration(milliseconds: 80),
        ),
      );
    await expectLater(
      dio
          .get(
            'https://${HostRateGate.ssoHost}/test',
            options: Options(extra: {'skipHostRateGate': true}),
          )
          .timeout(const Duration(seconds: 2)),
      throwsA(
        isA<DioException>().having(
          (e) => e.response?.statusCode,
          'status',
          503,
        ),
      ),
    );
    gate.releaseHostSlot(HostRateGate.ssoHost);
    expect(adapter.delegate.calls, 1);
  });

  test(
    'explicit opt-out blocks GET and opt-in permits replayable POST',
    () async {
      final adapter = Adapter();
      final dio = Dio()..httpClientAdapter = adapter;
      addTearDown(dio.close);
      dio.interceptors.add(BackoffInterceptor(dio, baseDelay: Duration.zero));
      await expectLater(
        dio.get(
          'https://example.test/list',
          options: Options(extra: {'retrySafe': false}),
        ),
        throwsA(isA<DioException>()),
      );
      expect(adapter.calls, 1);
      adapter.failures = 2;
      await dio.post(
        'https://example.test/query',
        data: {'page': 1},
        options: Options(extra: {'retrySafe': true}),
      );
      expect(adapter.calls, 3);
    },
  );

  test('GET retries through shared rate gate without deadlock', () async {
    final adapter = Adapter();
    final limiter = RateLimiter(minInterval: Duration.zero, maxConcurrent: 1);
    final dio = Dio()..httpClientAdapter = adapter;
    dio.interceptors.add(
      BackoffInterceptor(dio, baseDelay: Duration.zero, rateLimiter: limiter),
    );
    final response = await limiter.schedule(
      () => dio.get('https://example.test/list'),
    );
    expect(response.statusCode, 200);
    expect(adapter.calls, 2);
    dio.close();
  });

  for (final method in ['PUT', 'POST']) {
    test('$method submissions are not replayed automatically', () async {
      final adapter = Adapter();
      final dio = Dio()..httpClientAdapter = adapter;
      dio.interceptors.add(BackoffInterceptor(dio, baseDelay: Duration.zero));
      await expectLater(
        dio.request(
          'https://example.test/submit',
          options: Options(method: method),
        ),
        throwsA(isA<DioException>()),
      );
      expect(adapter.calls, 1);
      dio.close();
    });
  }

  test('Retry-After minimum is respected', () async {
    final adapter = Adapter()..retryAfter = '1';
    final dio = Dio()..httpClientAdapter = adapter;
    dio.interceptors.add(BackoffInterceptor(dio, baseDelay: Duration.zero));
    final elapsed = Stopwatch()..start();
    await dio.get('https://example.test/list');
    expect(elapsed.elapsedMilliseconds, greaterThanOrEqualTo(950));
    expect(adapter.calls, 2);
    dio.close();
  });

  test('cancellation during backoff prevents replay', () async {
    final adapter = Adapter();
    final dio = Dio()..httpClientAdapter = adapter;
    dio.interceptors.add(
      BackoffInterceptor(dio, baseDelay: const Duration(milliseconds: 100)),
    );
    final token = CancelToken();
    final result = dio.get('https://example.test/list', cancelToken: token);
    final check = expectLater(
      result,
      throwsA(
        isA<DioException>().having(
          (e) => e.type,
          'type',
          DioExceptionType.cancel,
        ),
      ),
    );
    await Future<void>.delayed(const Duration(milliseconds: 20));
    token.cancel();
    await check;
    await Future<void>.delayed(const Duration(milliseconds: 120));
    expect(adapter.calls, 1);
    dio.close();
  });
}
