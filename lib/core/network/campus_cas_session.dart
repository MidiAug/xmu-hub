import 'package:dio/dio.dart';
import 'package:xmu_hub/core/network/campus_cas_client.dart';
import 'package:xmu_hub/core/network/campus_failure.dart';
import 'package:xmu_hub/core/network/ids_password.dart';

/// One cookie jar and one identity per session. Only read operations replay.
final class CampusCasSession {
  CampusCasSession({this.identityGuard});

  Future<bool> Function()? identityGuard;
  String? _username;
  Future<void>? _connecting;
  Future<void> Function()? _renew;
  bool _closed = false;
  bool _connected = false;
  int _revision = 0;

  int get revision => _revision;
  bool get connected => _connected;

  Future<void> guard() async {
    if (_closed) throw AccountSwitchedException();
    final current = await identityGuard?.call() ?? true;
    if (_closed || !current) {
      close();
      throw AccountSwitchedException();
    }
  }

  Future<void> connect({
    required String username,
    required Future<void> Function() login,
    required Future<void> Function() renew,
  }) {
    if (_closed || (_username != null && username != _username)) {
      return Future.error(AccountSwitchedException());
    }
    _username = username;
    if (_connected) return guard();
    return _connecting ??= _authenticate(
      login,
      renew,
    ).whenComplete(() => _connecting = null);
  }

  Future<void> _authenticate(
    Future<void> Function() login,
    Future<void> Function() renew,
  ) async {
    await _guarded(login);
    if (_closed) throw AccountSwitchedException();
    _renew = renew;
    _connected = true;
    _revision++;
  }

  Future<T> _guarded<T>(Future<T> Function() action) async {
    await guard();
    try {
      return await action();
    } catch (error) {
      if (error is DioException) {
        if (error.type == DioExceptionType.cancel) rethrow;
        throw CampusFailure.fromDioException(error, isWrite: false);
      }
      if (error is FormatException || error is TypeError) {
        throw const CampusProtocolChangedFailure();
      }
      rethrow;
    } finally {
      await guard();
    }
  }

  /// A silent SSO renewal may encounter a challenge before any password POST.
  static void checkChallenge(Uri uri, Response<dynamic> response) {
    if (uri.host == CampusSsoCookiePool.idsHost &&
        idsFormLooksLikeCaptcha('${response.data ?? ''}')) {
      throw const CampusCaptchaRequiredFailure();
    }
  }

  /// Called from the IDS form boundary, where these legacy errors originate.
  static CampusFailure authError(FormatException error) {
    if (error.message.contains('验证码')) {
      return const CampusCaptchaRequiredFailure();
    }
    if (error.message.contains('认证未通过')) {
      return const CampusAuthExpiredFailure();
    }
    return const CampusProtocolChangedFailure();
  }

  Future<T> read<T>(Future<T> Function() request) async {
    await guard();
    if (_connecting case final pending?) await pending;
    for (var attempt = 0; ; attempt++) {
      if (!_connected) throw const CampusAuthExpiredFailure();
      final observed = _revision;
      try {
        return await _guarded(request);
      } on CampusAuthExpiredFailure {
        // A late 401 must never invalidate another reader's renewed session.
        if (_closed) throw AccountSwitchedException();
        if (_revision == observed) _connected = false;
        if (attempt != 0) rethrow;
        if (_revision == observed) {
          final renew = _renew!;
          await connect(username: _username!, login: renew, renew: renew);
        }
      }
    }
  }

  void close() {
    if (_closed) return;
    _revision++;
    _closed = true;
    _connected = false;
    _renew = null;
  }
}
