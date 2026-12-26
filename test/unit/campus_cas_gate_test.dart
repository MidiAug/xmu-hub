import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:xmu_hub/core/network/campus_cas_client.dart';

const _loginFormHtml =
    '<input id="pwdEncryptSalt" value="1234567890abcdef" />'
    '<input name="execution" value="e1s1" />';

Response<dynamic> _response(
  Uri uri,
  int statusCode, {
  Object? data = '',
  Map<String, List<String>>? headers,
}) => Response<dynamic>(
  requestOptions: RequestOptions(path: uri.toString()),
  statusCode: statusCode,
  data: data,
  headers: Headers.fromMap(headers ?? const <String, List<String>>{}),
);

void main() {
  setUp(CampusCasGate.resetForTest);
  tearDown(CampusCasGate.resetForTest);

  test(
    'concurrent runCampusCasRedirectLoop calls never exceed 1 concurrent IDS hop',
    () async {
      var activeIds = 0;
      var maxConcurrentIds = 0;
      var idsHopCount = 0;
      final idsOrder = <String>[];

      Future<Uri> runFlow(String label, String serviceHost) {
        final serviceUri = Uri.parse('https://$serviceHost/app');
        final idsUri = Uri.parse(
          'https://ids.xmu.edu.cn/authserver/login?service=$label',
        );
        final callbackUri = Uri.parse('https://$serviceHost/done?user=$label');
        return runCampusCasRedirectLoop(
          initialUri: serviceUri,
          username: 'student-$label',
          password: 'secret-$label',
          hop: (method, uri, {data, contentType}) async {
            if (uri.host == CampusSsoCookiePool.idsHost) {
              activeIds++;
              idsHopCount++;
              if (activeIds > maxConcurrentIds) maxConcurrentIds = activeIds;
              idsOrder.add('$label:$method');
              try {
                await Future<void>.delayed(const Duration(milliseconds: 15));
                if (method == 'GET') {
                  return _response(uri, 200, data: _loginFormHtml);
                }
                return _response(
                  uri,
                  302,
                  headers: {
                    'location': [callbackUri.toString()],
                  },
                );
              } finally {
                activeIds--;
              }
            }
            if (uri == serviceUri) {
              return _response(
                uri,
                302,
                headers: {
                  'location': [idsUri.toString()],
                },
              );
            }
            return _response(uri, 200, data: 'ok');
          },
        );
      }

      final results = await Future.wait([
        runFlow('a', 'jw.xmu.edu.cn'),
        runFlow('b', 'ecardpay.xmu.edu.cn'),
        runFlow('c', 'lnt.xmu.edu.cn'),
      ]);

      expect(results, [
        Uri.parse('https://jw.xmu.edu.cn/done?user=a'),
        Uri.parse('https://ecardpay.xmu.edu.cn/done?user=b'),
        Uri.parse('https://lnt.xmu.edu.cn/done?user=c'),
      ]);
      expect(idsHopCount, 6);
      expect(maxConcurrentIds, 1);
      expect(activeIds, 0);
      expect(idsOrder.where((e) => e.endsWith(':GET')).toList(), [
        'a:GET',
        'b:GET',
        'c:GET',
      ]);
    },
  );

  test(
    'concurrent hops to non-IDS business hosts overlap freely in parallel',
    () async {
      var activeBusiness = 0;
      var maxConcurrentBusiness = 0;
      final bothEntered = Completer<void>();

      Future<Uri> runBusiness(Uri uri) => runCampusCasRedirectLoop(
        initialUri: uri,
        hop: (method, target, {data, contentType}) async {
          activeBusiness++;
          if (activeBusiness > maxConcurrentBusiness) {
            maxConcurrentBusiness = activeBusiness;
          }
          if (activeBusiness == 2 && !bothEntered.isCompleted) {
            bothEntered.complete();
          }
          try {
            await bothEntered.future.timeout(const Duration(seconds: 2));
            return _response(target, 200, data: 'ok');
          } finally {
            activeBusiness--;
          }
        },
      );

      final results = await Future.wait([
        runBusiness(Uri.parse('https://jw.xmu.edu.cn/appShow')),
        runBusiness(Uri.parse('https://ecardpay.xmu.edu.cn/home')),
      ]);

      expect(results, [
        Uri.parse('https://jw.xmu.edu.cn/appShow'),
        Uri.parse('https://ecardpay.xmu.edu.cn/home'),
      ]);
      expect(maxConcurrentBusiness, 2);
      expect(activeBusiness, 0);
    },
  );

  test(
    'failing IDS hop releases CampusCasGate cleanly so queued callers proceed',
    () async {
      final firstEntered = Completer<void>();
      final releaseFirst = Completer<void>();
      var secondStarted = false;

      final first = runCampusCasRedirectLoop(
        initialUri: Uri.parse('https://ids.xmu.edu.cn/authserver/login?id=1'),
        hop: (method, uri, {data, contentType}) async {
          firstEntered.complete();
          await releaseFirst.future;
          throw StateError('network boom');
        },
      );

      await firstEntered.future;

      final second = runCampusCasRedirectLoop(
        initialUri: Uri.parse('https://ids.xmu.edu.cn/authserver/login?id=2'),
        hop: (method, uri, {data, contentType}) async {
          if (uri.host == CampusSsoCookiePool.idsHost) {
            secondStarted = true;
            return _response(
              uri,
              302,
              headers: {
                'location': ['https://jw.xmu.edu.cn/home'],
              },
            );
          }
          return _response(uri, 200, data: 'ok');
        },
      );

      await Future<void>.delayed(const Duration(milliseconds: 10));
      expect(secondStarted, isFalse);

      releaseFirst.complete();

      await expectLater(first, throwsStateError);
      expect(await second, Uri.parse('https://jw.xmu.edu.cn/home'));
      expect(secondStarted, isTrue);
    },
  );
}
