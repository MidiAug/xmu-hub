import 'dart:async';
import 'dart:io' show SocketException, TlsException;
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:xmu_hub/core/logging/app_log.dart';
import 'package:xmu_hub/core/network/request_failure.dart';
import 'package:xmu_hub/core/theme/app_tokens.dart';
import 'app_form_controls.dart';
import 'chrome_base.dart' show Panel;

// Only log types and protocol metadata. Dio payloads may contain credentials.
String campusFailureMessage(
  Object error, {
  Type? source,
  bool campusNetworkHint = true,
}) {
  final dio = error is DioException ? error : null;
  final status = dio?.response?.statusCode;
  if (source != null) {
    AppLog.event(
      'campus.failure',
      level: 'W',
      fields: {
        'source': source.toString(),
        'exception': error.runtimeType.toString(),
        if (dio != null) 'type': dio.type.name,
        'status': ?status,
        if (dio?.error != null) 'cause': dio!.error.runtimeType.toString(),
      },
    );
  }
  if (error is FormatException && error.message.trim().isNotEmpty) {
    return error.message;
  }
  if (status != null &&
      status >= 400 &&
      status < 500 &&
      !isSessionExpired(error) &&
      status != 429) {
    return '校园服务拒绝了请求，请检查账号权限或重新登录';
  }
  if (error is TimeoutException ||
      dio?.error is TimeoutException ||
      const {
        DioExceptionType.connectionTimeout,
        DioExceptionType.receiveTimeout,
        DioExceptionType.sendTimeout,
      }.contains(dio?.type)) {
    return campusNetworkHint
        ? '连接超时，如在校外请确认网络或校园网环境后重试'
        : '连接超时，请检查当前网络后重试';
  }
  final cause = dio?.error ?? error;
  if (cause is SocketException ||
      cause is TlsException ||
      dio?.type == DioExceptionType.connectionError ||
      dio?.type == DioExceptionType.badCertificate) {
    return campusNetworkHint
        ? '无法连接到校园服务，请检查网络或校园网连接后重试'
        : '无法连接到校园服务，请检查当前网络后重试';
  }
  return requestFailureMessage(error);
}

class AppErrorState extends StatelessWidget {
  const AppErrorState({
    super.key,
    required this.message,
    required this.onRetry,
    this.title = '暂时无法加载',
    this.busy = false,
    this.hint,
  });
  final String title, message;
  final VoidCallback onRetry;
  final bool busy;
  final String? hint;
  @override
  Widget build(BuildContext context) {
    final p = AppPalette.of(context);
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 420),
        child: Panel(
          outlined: true,
          padding: const EdgeInsets.all(AppSpace.xl),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              CircleAvatar(
                radius: 24,
                backgroundColor: p.primary.withValues(alpha: 0.09),
                child: Icon(AppIcons.info, color: p.primary),
              ),
              const SizedBox(height: AppSpace.md),
              Text(
                title,
                textAlign: TextAlign.center,
                style: AppTypography.cardTitle.copyWith(color: p.ink),
              ),
              const SizedBox(height: AppSpace.sm),
              Text(
                message,
                textAlign: TextAlign.center,
                style: AppTypography.body.copyWith(color: p.muted),
              ),
              const SizedBox(height: AppSpace.lg),
              AppButton(
                label: '重试',
                icon: AppIcons.refresh,
                onPressed: onRetry,
                busy: busy,
              ),
              if (hint != null) ...[
                const SizedBox(height: AppSpace.sm),
                Text(
                  hint!,
                  textAlign: TextAlign.center,
                  style: AppTypography.caption.copyWith(color: p.muted),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
