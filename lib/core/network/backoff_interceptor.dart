import 'dart:async';
import 'dart:io';
import 'dart:math';

import 'package:dio/dio.dart';
import 'package:xmu_hub/core/logging/app_log.dart';
import 'package:xmu_hub/core/network/rate_limiter.dart';

/// Register after [HostRateLimitInterceptor] so a failed attempt releases its
/// host slot before the next fetch (including single-slot SSO hosts).
class BackoffInterceptor extends Interceptor {
  static const maxRetryAfter = Duration(seconds: 60);

  BackoffInterceptor(
    this._dio, {
    this.maxRetries = 3,
    this.baseDelay = const Duration(seconds: 1),
    this.maxTotalRetryDuration = const Duration(seconds: 90),
    this.rateLimiter,
    double Function()? randomNextDouble,
  }) : _randomNextDouble = randomNextDouble ?? Random().nextDouble;

  final Dio _dio;
  final int maxRetries;
  final Duration baseDelay;

  /// From the first retryable error, including queues and in-flight retries.
  final Duration maxTotalRetryDuration;
  final RateLimiter? rateLimiter;
  final double Function() _randomNextDouble;

  bool _retryable(DioException error) {
    final opts = error.requestOptions;
    final status = error.response?.statusCode ?? 0;
    if (status != 429 && (status < 500 || status >= 600)) return false;
    if (opts.data is Stream || opts.data is FormData) return false;
    final explicit = opts.extra['retrySafe'];
    return explicit == true ||
        (explicit != false && (opts.method == 'GET' || opts.method == 'HEAD'));
  }

  Duration _delay(Duration window, Headers headers) {
    // Equal jitter retains at least half the exponential delay.
    final jitter = window * (0.5 + 0.5 * _randomNextDouble());
    final values = headers['retry-after'];
    if (values == null || values.length != 1) return jitter;
    final hint = values.single.trim();
    final seconds = int.tryParse(hint);
    Duration server;
    if (seconds != null) {
      server = Duration(seconds: seconds.clamp(0, maxRetryAfter.inSeconds));
    } else {
      try {
        server = HttpDate.parse(hint).difference(DateTime.now());
      } on HttpException {
        return jitter;
      }
      if (server > maxRetryAfter) server = maxRetryAfter;
    }
    return server > jitter ? server : jitter;
  }

  @override
  Future<void> onError(
    DioException err,
    ErrorInterceptorHandler handler,
  ) async {
    final opts = err.requestOptions;
    // Nested Dio.fetch errors return to the single loop owning this budget.
    if ((opts.extra['backoff_attempt'] as int? ?? 0) > 0 ||
        !_retryable(err) ||
        maxRetries <= 0 ||
        maxTotalRetryDuration <= Duration.zero) {
      return handler.next(err);
    }
    final caller = opts.cancelToken;
    if (caller?.isCancelled == true) return handler.next(caller!.cancelError!);
    final clock = Stopwatch()..start();
    final token = CancelToken()..requestOptions = opts;
    final subscription = caller?.whenCancel.asStream().listen((e) {
      if (!token.isCancelled) token.cancel(e.error);
    });
    final deadline = Timer(maxTotalRetryDuration, () {
      if (!token.isCancelled) token.cancel('Retry deadline exceeded');
    });
    var last = err;
    var window = baseDelay;
    try {
      for (var attempt = 1; attempt <= maxRetries; attempt++) {
        final delay = _delay(window, last.response!.headers);
        if (clock.elapsed + delay >= maxTotalRetryDuration) break;
        AppLog.event(
          'http.retry',
          level: 'W',
          opId: opts.extra['opId'] as String?,
          fields: {
            'requestId': opts.extra['requestId'],
            'attempt': attempt,
            'status': last.response!.statusCode,
            'delayMs': delay.inMilliseconds,
            'method': opts.method,
            'path': opts.uri.path,
          },
        );
        if (rateLimiter != null) {
          await rateLimiter!.pauseDuringBackoff(
            delay,
            cancelToken: token,
            priority:
                opts.extra['requestPriority'] as RequestPriority? ??
                RequestPriority.normal,
          );
        } else {
          await Future.any([Future<void>.delayed(delay), token.whenCancel]);
        }
        if (token.isCancelled || clock.elapsed >= maxTotalRetryDuration) break;
        final retry = opts.copyWith(cancelToken: token);
        retry.extra.remove('skipHostRateGate');
        retry.extra['backoff_attempt'] = attempt;
        token.requestOptions = retry;
        try {
          final response = await _dio.fetch(retry);
          return handler.resolve(response);
        } on DioException catch (error) {
          if (token.isCancelled) break;
          if (!_retryable(error)) return handler.next(error);
          last = error;
        }
        window *= 2;
      }
    } on DioException catch (error) {
      if (!token.isCancelled) return handler.next(error);
    } finally {
      deadline.cancel();
      unawaited(subscription?.cancel());
    }
    // Budget expiry preserves the last HTTP error and never cancels the caller.
    return handler.next(caller?.cancelError ?? last);
  }
}
