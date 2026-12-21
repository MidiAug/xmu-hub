import 'dart:io';
import 'package:xmu_hub/core/logging/ndjson_file_sink.dart';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:xmu_hub/app/app_error_state.dart';
import 'package:xmu_hub/core/logging/app_log.dart';
import 'package:xmu_hub/features/campus_card/campus_card_models.dart';

void main() {
  final request = RequestOptions(
    path: '/private',
    headers: {'Cookie': 'fixture-secret'},
  );
  DioException failure(DioExceptionType type, [int? status]) => DioException(
    requestOptions: request,
    type: type,
    message: 'fixture-secret',
    response: status == null
        ? null
        : Response(requestOptions: request, statusCode: status),
  );
  test('business errors keep their recovery instructions', () {
    expect(campusFailureMessage(const CampusCardException('请更新账户')), '请更新账户');
    expect(campusFailureMessage(const FormatException('请选择楼栋')), '请选择楼栋');
    expect(
      campusFailureMessage(const CampusCardWriteUncertain()),
      contains('避免重复提交'),
    );
  });
  test('distinguishes connectivity, session and service failures', () {
    for (final t in [
      DioExceptionType.connectionTimeout,
      DioExceptionType.receiveTimeout,
    ]) {
      expect(campusFailureMessage(failure(t)), startsWith('连接超时'));
      expect(
        campusFailureMessage(failure(t), campusNetworkHint: false),
        isNot(contains('校园网')),
      );
    }
    for (final t in [
      DioExceptionType.connectionError,
      DioExceptionType.badCertificate,
    ]) {
      expect(campusFailureMessage(failure(t)), startsWith('无法连接到校园服务'));
      expect(
        campusFailureMessage(failure(t), campusNetworkHint: false),
        isNot(contains('校园网')),
      );
    }
    for (final cause in [
      const SocketException('DNS'),
      const HandshakeException('TLS'),
    ]) {
      expect(
        campusFailureMessage(
          DioException(requestOptions: request, error: cause),
        ),
        startsWith('无法连接到校园服务'),
      );
    }
    for (final pair in {
      401: '重新登录',
      403: '重新登录',
      404: '权限',
      429: '频繁',
      503: '暂时不可用',
    }.entries) {
      expect(
        campusFailureMessage(failure(DioExceptionType.badResponse, pair.key)),
        contains(pair.value),
      );
    }
  });
  test('diagnostics exclude request data and exception text', () async {
    final root = await Directory.systemTemp.createTemp('campus_failure_');
    addTearDown(() async {
      await AppLog.resetForTest();
      await root.delete(recursive: true);
    });
    final sink = NdjsonFileSink(logsDir: root);
    await sink.open();
    await AppLog.resetForTest(sink: sink);
    campusFailureMessage(
      failure(DioExceptionType.badResponse, 503),
      source: CampusCardException,
    );
    final event = AppLog.index.recent.first.fields.toString();
    expect(event, contains('badResponse'));
    expect(event, contains('503'));
    expect(event, isNot(contains('fixture-secret')));
    expect(event, isNot(contains('/private')));
  });
}
