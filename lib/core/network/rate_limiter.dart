import 'dart:async';
import 'dart:collection';
import 'package:dio/dio.dart';
import 'package:dio/io.dart';
import 'package:flutter/foundation.dart';
import 'package:xmu_hub/core/logging/app_log_dio_interceptor.dart';

enum RequestPriority { background, normal, submission }

class _ActiveSlot {
  _ActiveSlot(this.background);
  final bool background;
  bool held = true;
}

/// Shared start-rate gate with bounded concurrency and priority for submissions.
class RateLimiter {
  static final Object _slotZoneKey = Object();

  RateLimiter({
    this.maxPerMinute = 30,
    this.minInterval = const Duration(milliseconds: 200),
    this.maxConcurrent = 3,
    this.foregroundReserve = 5,
    this.window = const Duration(minutes: 1),
  }) : assert(maxPerMinute > 0),
       assert(maxConcurrent > 0),
       assert(foregroundReserve >= 0),
       assert(window > Duration.zero);
  final int maxPerMinute;
  final Duration minInterval;
  final int maxConcurrent;
  final int foregroundReserve;
  final Duration window;
  final Queue<DateTime> _starts = Queue<DateTime>();
  final List<_PendingRequest> _pending = [];
  DateTime? _lastStart;
  int _active = 0;
  int _activeBackground = 0;
  int get _backgroundConcurrency => maxConcurrent > 1 ? maxConcurrent - 1 : 1;
  int get _backgroundBudget =>
      maxPerMinute - foregroundReserve.clamp(0, maxPerMinute - 1);

  Future<T> schedule<T>(
    Future<T> Function() action, {
    RequestPriority priority = RequestPriority.normal,
    CancelToken? cancelToken,
  }) {
    final result = Completer<T>();
    final request = _PendingRequest(priority, () async {
      try {
        await waitForStart(cancelToken: cancelToken, priority: priority);
        final value = await action();
        if (!result.isCompleted) result.complete(value);
      } catch (error, stack) {
        if (!result.isCompleted) result.completeError(error, stack);
      }
    });
    final cancellation = cancelToken?.whenCancel.asStream().listen((error) {
      _pending.remove(request);
      if (!result.isCompleted) result.completeError(error);
    });
    _pending.add(request);
    _drain();
    return result.future.whenComplete(() {
      unawaited(cancellation?.cancel());
    });
  }

  void _drain() {
    while (_active < maxConcurrent && _pending.isNotEmpty) {
      int? index;
      for (var i = 0; i < _pending.length; i++) {
        if (_pending[i].priority == RequestPriority.background &&
            _activeBackground >= _backgroundConcurrency) {
          continue;
        }
        if (index == null ||
            _pending[i].priority.index > _pending[index].priority.index) {
          index = i;
        }
      }
      if (index == null) return;
      final request = _pending.removeAt(index);
      final background = request.priority == RequestPriority.background;
      final slot = _ActiveSlot(background);
      _active++;
      if (background) _activeBackground++;
      unawaited(
        runZoned(
          request.run,
          zoneValues: {_slotZoneKey: (limiter: this, slot: slot)},
        ).whenComplete(() {
          if (slot.held) {
            slot.held = false;
            _active--;
            if (background) _activeBackground--;
          }
          _drain();
        }),
      );
    }
  }

  /// Releases the current concurrency slot (if held by this limiter) while
  /// sleeping for [delay], then re-acquires a slot and start-rate budget.
  /// Prevents background 429/5xx retries from starving high-priority requests.
  Future<void> pauseDuringBackoff(
    Duration delay, {
    CancelToken? cancelToken,
    RequestPriority priority = RequestPriority.normal,
  }) async {
    final activeEntry =
        Zone.current[_slotZoneKey] as ({RateLimiter limiter, _ActiveSlot slot})?;
    final slot =
        activeEntry != null && identical(activeEntry.limiter, this)
        ? activeEntry.slot
        : null;
    if (slot != null && slot.held) {
      slot.held = false;
      _active--;
      if (slot.background) _activeBackground--;
      _drain();
    }
    if (cancelToken?.isCancelled == true) throw cancelToken!.cancelError!;
    await Future.any<void>([
      Future<void>.delayed(delay),
      if (cancelToken != null)
        cancelToken.whenCancel.then<void>((error) => throw error),
    ]);
    if (cancelToken?.isCancelled == true) throw cancelToken!.cancelError!;
    if (slot != null) {
      final acquired = Completer<void>();
      final effectivePriority =
          slot.background ? RequestPriority.background : priority;
      late final _PendingRequest waiter;
      waiter = _PendingRequest(effectivePriority, () async {
        // Transfer the newly drained slot back to the caller's existing handle.
        slot.held = true;
        if (!acquired.isCompleted) acquired.complete();
        // Wait until the caller finishes; the original schedule() whenComplete
        // will release `slot.held`, so return immediately without double-release.
      });
      final cancellation = cancelToken?.whenCancel.asStream().listen((error) {
        _pending.remove(waiter);
        if (!acquired.isCompleted) acquired.completeError(error);
      });
      _pending.add(waiter);
      _drain();
      try {
        await acquired.future;
      } finally {
        unawaited(cancellation?.cancel());
      }
      // _drain() incremented _active for waiter and will decrement when waiter
      // completes; compensate so slot.held owns exactly 1 active count.
      _active++;
      if (slot.background) _activeBackground++;
    }
    await waitForStart(cancelToken: cancelToken, priority: priority);
  }

  /// Admission checks are synchronous until the sleep, so no lock is held while
  /// a background request waits for its budget. Foreground work can use the
  /// reserved starts without increasing the global per-window cap.
  Future<void> waitForStart({
    CancelToken? cancelToken,
    RequestPriority priority = RequestPriority.normal,
  }) => _waitSlot(cancelToken, priority);

  Future<void> _waitSlot(CancelToken? token, RequestPriority priority) async {
    while (true) {
      if (token?.isCancelled == true) throw token!.cancelError!;
      final now = DateTime.now();
      while (_starts.isNotEmpty && now.difference(_starts.first) >= window) {
        _starts.removeFirst();
      }
      final last = _lastStart;
      final needSpacing = last != null && now.difference(last) < minInterval;
      final cap = priority == RequestPriority.background
          ? _backgroundBudget
          : maxPerMinute;
      final atCap = _starts.length >= cap;
      if (!needSpacing && !atCap) {
        _lastStart = now;
        _starts.addLast(now);
        return;
      }
      final spacing = needSpacing
          ? minInterval - now.difference(last)
          : Duration.zero;
      final rpm = atCap
          ? window - now.difference(_starts.first)
          : Duration.zero;
      final wait = spacing > rpm ? spacing : rpm;
      await Future.any<void>([
        Future<void>.delayed(wait),
        if (token != null) token.whenCancel.then<void>((error) => throw error),
      ]);
    }
  }
}

class _PendingRequest {
  _PendingRequest(this.priority, this.run);
  final RequestPriority priority;
  final Future<void> Function() run;
}

/// Process-wide per-host & XMU Unified Auth (`ids.xmu.edu.cn`) start-rate gate.
///
/// Ensures independent feature clients cannot concurrently hammer SSO or any
/// single campus backend during startup prewarm or rapid page switches.
class HostRateGate {
  HostRateGate._();
  static final HostRateGate instance = HostRateGate._();

  static const String ssoHost = 'ids.xmu.edu.cn';

  final Map<String, RateLimiter> _limiters = {};
  final Map<String, int> _activeByHost = {};
  final Map<String, Queue<Completer<void>>> _waitersByHost = {};

  RateLimiter limiterForHost(String rawHost) {
    final host = rawHost.trim().toLowerCase();
    return _limiters.putIfAbsent(host, () {
      if (host == ssoHost) {
        return RateLimiter(
          maxPerMinute: 20,
          minInterval: const Duration(milliseconds: 350),
          maxConcurrent: 1,
          foregroundReserve: 4,
        );
      }
      if (host.endsWith('.xmu.edu.cn') || host == 'xmu.edu.cn') {
        return RateLimiter(
          maxPerMinute: 45,
          minInterval: const Duration(milliseconds: 150),
          maxConcurrent: 3,
          foregroundReserve: 6,
        );
      }
      return RateLimiter(
        maxPerMinute: 60,
        minInterval: const Duration(milliseconds: 100),
        maxConcurrent: 4,
        foregroundReserve: 6,
      );
    });
  }

  Future<void> acquireHostSlot(
    String rawHost, {
    CancelToken? cancelToken,
    RequestPriority priority = RequestPriority.normal,
  }) async {
    final host = rawHost.trim().toLowerCase();
    if (host.isEmpty) return;
    final limiter = limiterForHost(host);
    while ((_activeByHost[host] ?? 0) >= limiter.maxConcurrent) {
      if (cancelToken?.isCancelled == true) throw cancelToken!.cancelError!;
      final waiter = Completer<void>();
      final queue = _waitersByHost.putIfAbsent(host, Queue<Completer<void>>.new);
      queue.addLast(waiter);
      final cancelSub = cancelToken?.whenCancel.then((err) {
        if (!waiter.isCompleted) {
          queue.remove(waiter);
          waiter.completeError(err);
        }
      });
      if (cancelSub != null) unawaited(cancelSub);
      await waiter.future;
    }
    _activeByHost[host] = (_activeByHost[host] ?? 0) + 1;
    try {
      await limiter.waitForStart(cancelToken: cancelToken, priority: priority);
    } catch (_) {
      releaseHostSlot(host);
      rethrow;
    }
  }

  void releaseHostSlot(String rawHost) {
    final host = rawHost.trim().toLowerCase();
    if (host.isEmpty) return;
    final current = _activeByHost[host] ?? 0;
    if (current > 0) {
      _activeByHost[host] = current - 1;
    }
    final queue = _waitersByHost[host];
    if (queue != null && queue.isNotEmpty) {
      final next = queue.removeFirst();
      if (!next.isCompleted) next.complete();
    }
  }

  Future<void> waitForHost(
    String host, {
    CancelToken? cancelToken,
    RequestPriority priority = RequestPriority.normal,
  }) {
    if (host.trim().isEmpty) return Future<void>.value();
    return limiterForHost(
      host,
    ).waitForStart(cancelToken: cancelToken, priority: priority);
  }

  @visibleForTesting
  void reset() {
    _limiters.clear();
    _activeByHost.clear();
    for (final q in _waitersByHost.values) {
      while (q.isNotEmpty) {
        final c = q.removeFirst();
        if (!c.isCompleted) c.complete();
      }
    }
    _waitersByHost.clear();
  }
}

/// Dio interceptor enforcing [HostRateGate] on real IO connections.
class HostRateLimitInterceptor extends Interceptor {
  static const _slotHeldKey = '_hostRateSlotHost';

  HostRateLimitInterceptor(this._dio, {HostRateGate? gate})
    : _gate = gate ?? HostRateGate.instance;

  final Dio _dio;
  final HostRateGate _gate;

  void _release(RequestOptions options) {
    final host = options.extra.remove(_slotHeldKey) as String?;
    if (host != null) {
      _gate.releaseHostSlot(host);
    }
  }

  @override
  Future<void> onRequest(
    RequestOptions options,
    RequestInterceptorHandler handler,
  ) async {
    // Skip synthetic mock adapters in unit tests; enforce on all real sockets.
    if (_dio.httpClientAdapter is! IOHttpClientAdapter ||
        options.extra['skipHostRateGate'] == true) {
      return handler.next(options);
    }
    final host = options.uri.host;
    final priority =
        options.extra['requestPriority'] as RequestPriority? ??
        RequestPriority.normal;
    try {
      await _gate.acquireHostSlot(
        host,
        cancelToken: options.cancelToken,
        priority: priority,
      );
      options.extra[_slotHeldKey] = host;
      handler.next(options);
    } on DioException catch (e) {
      handler.reject(e);
    }
  }

  @override
  void onResponse(Response<dynamic> response, ResponseInterceptorHandler handler) {
    _release(response.requestOptions);
    handler.next(response);
  }

  @override
  void onError(DioException err, ErrorInterceptorHandler handler) {
    _release(err.requestOptions);
    handler.next(err);
  }
}

/// Attaches the shared XMU SSO/host rate gate, `sendTimeout`, and metadata-only
/// [AppLogDioInterceptor] to a campus feature [Dio] instance.
void attachCampusHttpGuards(
  Dio dio, {
  bool logRequests = true,
  Duration sendTimeout = const Duration(seconds: 20),
}) {
  dio.options.sendTimeout ??= sendTimeout;
  if (!dio.interceptors.any((i) => i is HostRateLimitInterceptor)) {
    dio.interceptors.insert(0, HostRateLimitInterceptor(dio));
  }
  if (logRequests && !dio.interceptors.any((i) => i is AppLogDioInterceptor)) {
    dio.interceptors.add(AppLogDioInterceptor(logAllHosts: true));
  }
}
