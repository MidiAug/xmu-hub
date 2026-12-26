import 'package:cookie_jar/cookie_jar.dart';
import 'package:xmu_hub/core/network/rate_limiter.dart';
import 'package:xmu_hub/core/network/tron_http_client.dart';
import 'package:xmu_hub/core/session/session_key.dart';
import 'package:xmu_hub/core/storage/secure_store.dart';

typedef TronHttpClientFactory = TronHttpClient Function({
  required SecureStore store,
  required SessionKey sessionKey,
  required RateLimiter rateLimiter,
});

/// Caches one [TronHttpClient] per [SessionKey], sharing a [RateLimiter].
class SessionClientRegistry {
  SessionClientRegistry({
    required this.store,
    RateLimiter? rateLimiter,
    TronHttpClientFactory? createClient,
  })  : _limiter = rateLimiter ?? RateLimiter(),
        _hasCustomFactory = createClient != null,
        _createClient = createClient ?? _defaultCreate;

  final SecureStore store;
  final RateLimiter _limiter;
  final bool _hasCustomFactory;
  final TronHttpClientFactory _createClient;
  final Map<String, TronHttpClient> _clients = {};

  static TronHttpClient _defaultCreate({
    required SecureStore store,
    required SessionKey sessionKey,
    required RateLimiter rateLimiter,
  }) {
    return TronHttpClient(
      store: store,
      sessionKey: sessionKey,
      rateLimiter: rateLimiter,
    );
  }

  TronHttpClient owner() => forKey(SessionKey.owner);

  /// Creates an uncached, memory-only client for preflight verification
  /// without mutating persisted credentials or cached session clients.
  TronHttpClient createEphemeral() {
    if (_hasCustomFactory) {
      return _createClient(
        store: SecureStore.memory(),
        sessionKey: SessionKey.owner,
        rateLimiter: _limiter,
      );
    }
    return TronHttpClient(
      store: SecureStore.memory(),
      sessionKey: SessionKey.owner,
      rateLimiter: _limiter,
      cookieJar: CookieJar(),
    );
  }

  TronHttpClient forKey(SessionKey key) {
    return _clients.putIfAbsent(
      key.storageId,
      () => _createClient(
        store: store,
        sessionKey: key,
        rateLimiter: _limiter,
      ),
    );
  }

  /// Drop assist client from cache and clear its cookies / secure blob.
  Future<void> disposeAssist(int userId) async {
    final key = SessionKey.assist(userId);
    final client = _clients.remove(key.storageId);
    if (client != null) {
      await client.clearSession();
      client.dio.close(force: true);
    } else {
      await store.delete(key.secureCookieKey);
    }
  }
}
