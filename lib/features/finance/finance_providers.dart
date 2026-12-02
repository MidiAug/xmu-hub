import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:xmu_rollcall/core/cache/cache_policy.dart';
import 'package:xmu_rollcall/core/cache/cache_registry.dart';
import 'package:xmu_rollcall/core/cache/scoped_swr_notifier.dart';
import 'package:xmu_rollcall/features/academic/academic_access.dart';
import 'package:xmu_rollcall/features/browser/browser_session.dart';

import 'finance_client.dart';
export 'finance_client.dart';

String financeCacheKey(BrowserIdentity v) =>
    'finance_v1_${v.ownerId}_${v.userId}';

final financeClientFactoryProvider = Provider<FinanceClient Function()>(
  (ref) => FinanceClient.new,
);

final financeProvider =
    AsyncNotifierProvider.autoDispose<FinanceNotifier, FinanceSnapshot>(
      FinanceNotifier.new,
    );

class FinanceNotifier extends ScopedSwrNotifier<FinanceSnapshot> {
  FinanceClient? _client;
  DateTime? _previousSuccessAt;

  @override
  CacheDomain get domain => CacheDomain.finance;

  @override
  String formatError(Object error) =>
      error is FormatException ? error.message : '财务缴费信息更新失败，请稍后重试';

  @override
  void onIdentityReset(BrowserIdentity next) {
    _previousSuccessAt = null;
    _client?.close();
    _client = null;
  }

  @override
  void onDisposeResources() {
    _previousSuccessAt = null;
    _client?.close();
    _client = null;
  }

  @override
  Future<ScopedCacheHit<FinanceSnapshot>?> readCache(
    BrowserIdentity identity,
  ) async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(financeCacheKey(identity));
    if (raw == null || raw.isEmpty) return null;
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map) return null;
      final map = Map<String, dynamic>.from(decoded);
      final snapshotRaw = map['snapshot'];
      final stampRaw = map['fetchedAt'];
      if (snapshotRaw is! Map || stampRaw is! String) return null;
      final snapshot = FinanceSnapshot.fromJson(
        Map<String, dynamic>.from(snapshotRaw),
      );
      final stamp = DateTime.parse(stampRaw);
      return ScopedCacheHit(value: snapshot, fetchedAt: stamp);
    } on FormatException {
      return null;
    } on TypeError {
      return null;
    }
  }

  @override
  Duration freshFor(FinanceSnapshot value, DateTime now) =>
      value.partialWarnings.isEmpty
      ? CachePolicy.financeFreshFor
      : Duration.zero;

  @override
  String? computeContentHash(FinanceSnapshot value) =>
      value.partialWarnings.isNotEmpty
      ? null
      : jsonEncode({
          'currentFees': value.currentFees.map((e) => e.toJson()).toList(),
          'receipts': value.receipts.map((e) => e.toJson()).toList(),
          'bankOrders': value.bankOrders.map((e) => e.toJson()).toList(),
          'partialWarnings': value.partialWarnings,
        });

  @override
  Future<FinanceSnapshot> fetchRemote(
    int revision,
    BrowserIdentity identity,
  ) async {
    final client = await _connected(revision);
    _previousSuccessAt = fetchedAt;
    return mergeFinanceSnapshot(
      await client.fetchSnapshot(),
      state.valueOrNull,
    );
  }

  @override
  Future<void> writeCache(
    int revision,
    BrowserIdentity identity,
    FinanceSnapshot value,
    DateTime fetchedAt,
  ) async {
    final prefs = await SharedPreferences.getInstance();
    if (!isCurrent(revision)) throw StateError('账号已切换');
    await prefs.setString(
      financeCacheKey(identity),
      jsonEncode({
        'snapshot': value.toJson(),
        'fetchedAt': _successStamp(value, fetchedAt).toIso8601String(),
      }),
    );
  }

  DateTime _successStamp(FinanceSnapshot value, DateTime stamp) =>
      value.partialWarnings.isEmpty
      ? stamp
      : _previousSuccessAt ?? DateTime.fromMillisecondsSinceEpoch(0);

  @override
  void onCacheWritten(
    BrowserIdentity identity,
    FinanceSnapshot value,
    DateTime fetchedAt,
  ) {
    // The shared base stamps a completed fetch; partial data is not a complete success.
    this.fetchedAt = _successStamp(value, fetchedAt);
  }

  Future<FinanceClient> _connected(int revision) async {
    final access = await ref.read(academicIdentityResolverProvider)(
      identity.userId!,
    );
    if (!isCurrent(revision)) throw StateError('账号已切换');
    if (access == null || access.username == null) {
      throw const FormatException('请重新登录所选账号以连接财务缴费平台');
    }
    final client = _client ??= ref.read(financeClientFactoryProvider)();
    client.identityGuard = () async =>
        isCurrent(revision) && await access.isCurrent();
    await client.connect(
      username: access.username!,
      password: access.password,
      sso: access.sso,
    );
    if (!isCurrent(revision) || !await access.isCurrent()) {
      throw StateError('账号已切换');
    }
    return client;
  }
}
