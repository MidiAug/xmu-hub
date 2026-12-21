import 'package:xmu_hub/app/app_error_state.dart';
import 'dart:async';
import 'dart:convert';
import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:xmu_hub/core/cache/cache_invalidation.dart';
import 'package:xmu_hub/core/cache/cache_policy.dart';
import 'package:xmu_hub/core/cache/cache_registry.dart';
import 'package:xmu_hub/core/cache/scoped_swr_notifier.dart';
import 'package:xmu_hub/features/academic/academic_access.dart';
import 'package:xmu_hub/features/browser/browser_session.dart';
import 'campus_card_client.dart';
export 'campus_card_models.dart';

String campusCardCacheKey(BrowserIdentity identity) =>
    'campus_card_v1_${identity.ownerId}_${identity.userId}';

final campusCardClientFactoryProvider = Provider<CampusCardClient Function()>(
  (ref) =>
      () => CampusCardClient(Dio()),
);

final campusCardClientProvider = Provider.autoDispose<CampusCardClient>((ref) {
  ref.watch(browserIdentityProvider);
  final client = ref.watch(campusCardClientFactoryProvider)();
  ref.onDispose(client.close);
  return client;
});

final campusCardInfoProvider =
    AsyncNotifierProvider.autoDispose<CampusCardNotifier, CampusCardInfo>(
      CampusCardNotifier.new,
    );

final campusCardCachedInfoProvider =
    FutureProvider.autoDispose<CampusCardInfo?>((ref) async {
      final identity = ref.watch(browserIdentityProvider);
      if (identity.userId == null) return null;
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(campusCardCacheKey(identity));
      if (raw == null) return null;
      try {
        return CampusCardInfo.fromCardJson(cardMap(cardMap(raw)['card']));
      } catch (_) {
        return null;
      }
    });

class CampusCardNotifier extends ScopedSwrNotifier<CampusCardInfo> {
  late CampusCardClient _client;

  @override
  CacheDomain get domain => CacheDomain.campusCard;

  @override
  Object unauthenticatedError() => const CampusCardException('请先登录');

  @override
  String formatError(Object error) => campusFailureMessage(
    error,
    source: runtimeType,
    campusNetworkHint: false,
  );

  @override
  void watchExtraDependencies() {
    _client = ref.watch(campusCardClientProvider);
  }

  @override
  Future<ScopedCacheHit<CampusCardInfo>?> readCache(
    BrowserIdentity identity,
  ) async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(campusCardCacheKey(identity));
    if (raw == null) return null;
    try {
      final data = cardMap(raw);
      final info = CampusCardInfo.fromCardJson(cardMap(data['card']));
      final stamp = DateTime.parse(data['fetchedAt'] as String);
      return ScopedCacheHit(value: info, fetchedAt: stamp);
    } catch (_) {
      return null;
    }
  }

  @override
  Duration freshFor(CampusCardInfo value, DateTime now) =>
      CachePolicy.campusCardFreshFor(lastMutationAt: lastMutationAt, now: now);

  @override
  String? computeContentHash(CampusCardInfo value) =>
      jsonEncode(value.toJson());

  @override
  Future<CampusCardInfo> fetchRemote(int revision, BrowserIdentity identity) =>
      _connected(revision, force: true);

  @override
  Future<void> writeCache(
    int revision,
    BrowserIdentity identity,
    CampusCardInfo value,
    DateTime fetchedAt,
  ) async {
    final prefs = await SharedPreferences.getInstance();
    if (!isCurrent(revision) || !await _client.identityGuard!()) {
      throw StateError('账号已切换');
    }
    if (!await prefs.setString(
      campusCardCacheKey(identity),
      jsonEncode({
        'card': value.toJson(),
        'fetchedAt': fetchedAt.toIso8601String(),
      }),
    )) {
      throw const CampusCardException('校园卡数据未能保存，请稍后重试');
    }
  }

  @override
  void onCacheWritten(
    BrowserIdentity identity,
    CampusCardInfo value,
    DateTime fetchedAt,
  ) {
    ref.invalidate(campusCardCachedInfoProvider);
  }

  Future<CampusCardInfo> _connected(int revision, {bool force = false}) async {
    final access = await ref.read(academicIdentityResolverProvider)(
      identity.userId!,
    );
    if (!isCurrent(revision)) throw StateError('账号已切换');
    if (access == null || access.username == null) {
      throw const CampusCardException('请重新登录所选账号以连接校园卡');
    }
    _client.identityGuard = () async =>
        isCurrent(revision) && await access.isCurrent();
    return _client.fetch(
      studentNo: access.username!,
      password: access.password,
      sso: access.sso,
      force: force,
    );
  }

  Future<CampusCardInfo> account() async {
    final revision = currentRevision;
    final client = _client;
    final info = await _connected(revision);
    if (!isCurrent(revision) || !await client.identityGuard!()) {
      throw StateError('账号已切换');
    }
    return info;
  }

  Future<T> run<T>(Future<T> Function(CampusCardClient client) action) async {
    final revision = currentRevision;
    final client = _client;
    await _connected(revision);
    if (!isCurrent(revision)) throw StateError('账号已切换');
    final result = await action(client);
    if (!isCurrent(revision) || !await client.identityGuard!()) {
      throw StateError('账号已切换');
    }
    return result;
  }

  @override
  Future<void> refresh({bool automatic = false, bool afterMutation = false}) {
    if (afterMutation) {
      ref
          .read(cacheInvalidationBusProvider)
          .emit(
            const CacheInvalidationEvent(
              domains: {CacheDomain.lifeService},
              bypassThrottle: true,
              reason: 'campus_card_mutated',
            ),
          );
    }
    return super.refresh(automatic: automatic, afterMutation: afterMutation);
  }
}
