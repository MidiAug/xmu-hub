import 'dart:async';
import 'dart:io';

import 'package:dio/dio.dart';

/// Safe to display without exposing request URLs, credentials or response bodies.
sealed class CampusFailure implements Exception {
  const CampusFailure(this.userMessage);
  final String userMessage;

  @override
  String toString() => userMessage;

  /// Set [isWrite] for mutations, including ones sent over GET. A POST may
  /// itself be a read, so callers can override the method-based default.
  factory CampusFailure.fromDioException(
    DioException error, {
    bool? isWrite,
    DateTime? now,
  }) {
    final cause = error.error;
    if (cause is CampusFailure) return cause;
    final response = error.response;
    final status = response?.statusCode;
    if (status == 401) return const CampusAuthExpiredFailure();
    if (status == 403) return const CampusPermissionDeniedFailure();
    if (status == 429) {
      final raw = response!.headers['retry-after']?.firstOrNull?.trim();
      return CampusRateLimitedFailure(_retryAt(raw, now ?? DateTime.now()));
    }
    final write =
        isWrite ??
        !const {
          'GET',
          'HEAD',
          'OPTIONS',
        }.contains(error.requestOptions.method.toUpperCase());
    if (write &&
        (status == 408 ||
            (status ?? 0) >= 500 ||
            (status == null &&
                error.type != DioExceptionType.connectionTimeout &&
                error.type != DioExceptionType.badCertificate))) {
      return const CampusWriteOutcomeUnknownFailure();
    }
    if (status == 408 || status == 504 || cause is TimeoutException) {
      return const CampusTimeoutFailure();
    }
    if (cause is SocketException) return const CampusOfflineFailure();
    return switch (error.type) {
      DioExceptionType.connectionTimeout ||
      DioExceptionType.sendTimeout ||
      DioExceptionType.receiveTimeout => const CampusTimeoutFailure(),
      DioExceptionType.connectionError => const CampusOfflineFailure(),
      _ => const CampusProtocolChangedFailure(),
    };
  }

  static DateTime? _retryAt(String? raw, DateTime now) {
    if (raw == null) return null;
    final seconds = int.tryParse(raw);
    if (seconds != null) {
      if (seconds < 0 ||
          seconds > (8640000000000000 - now.millisecondsSinceEpoch) ~/ 1000) {
        return null;
      }
      return now.add(Duration(seconds: seconds));
    }
    try {
      return HttpDate.parse(raw);
    } on Exception {
      return null;
    }
  }
}

final class CampusRateLimitedFailure extends CampusFailure {
  const CampusRateLimitedFailure(this.retryAt) : super('请求过于频繁，请稍后再试');
  final DateTime? retryAt;
}

final class CampusOfflineFailure extends CampusFailure {
  const CampusOfflineFailure() : super('网络连接失败，请检查网络后重试');
}

final class CampusTimeoutFailure extends CampusFailure {
  const CampusTimeoutFailure() : super('请求超时，请稍后重试');
}

final class CampusAuthExpiredFailure extends CampusFailure {
  const CampusAuthExpiredFailure() : super('登录已过期，请重新登录');
}

final class CampusCaptchaRequiredFailure extends CampusFailure {
  const CampusCaptchaRequiredFailure() : super('请在统一认证页面完成验证码验证');
}

final class CampusPermissionDeniedFailure extends CampusFailure {
  const CampusPermissionDeniedFailure() : super('当前账号无权访问此服务');
}

final class CampusProtocolChangedFailure extends CampusFailure {
  const CampusProtocolChangedFailure() : super('校园服务返回格式异常，请稍后重试或更新应用');
}

final class CampusWriteOutcomeUnknownFailure extends CampusFailure {
  const CampusWriteOutcomeUnknownFailure() : super('提交结果未知，请先核对记录，避免重复提交');
}

final class CampusStorageFailure extends CampusFailure {
  const CampusStorageFailure() : super('本地存储失败，请检查可用空间后重试');
}
