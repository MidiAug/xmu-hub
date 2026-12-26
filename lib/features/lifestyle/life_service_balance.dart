/// 生活服务卡片上的余额来自「已登录的小灵龙 H5 页面可见文本」。
///
/// 学校 H5 的账户/电费接口字段尚未抓到（校外 400/403，见
/// tasks/2026-11-24-xiaolinglong-re/07-alipay-jump.md），所以这里不猜字段、
/// 也不调接口，只从页面文字里取一个可核对的数；取不到就明确说读不到，
/// 不用 0 或缓存冒充当前值。
library;

import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:xmu_hub/core/cache/cache_invalidation.dart';
import 'package:xmu_hub/core/cache/cache_registry.dart';
import 'package:xmu_hub/features/auth/auth_controller.dart';
import 'package:xmu_hub/features/rollcall/rollcall_account.dart';

import 'life_service_cache.dart';
import 'life_service_snapshot.dart';

export 'life_service_snapshot.dart';

/// 卡片副标题。有值时给更新时间；过期或失败仍然保留数值，但要把话说清楚。
String lifeServiceHint({
  required Object? value,
  required DateTime? updatedAt,
  required LifeUpdateIssue issue,
  DateTime? now,
}) {
  final clock = now ?? DateTime.now();
  final stamp = updatedAt == null ? null : _stamp(updatedAt, clock);
  if (value == null) {
    return switch (issue) {
      LifeUpdateIssue.unreachable => '需要校园网，未读取',
      LifeUpdateIssue.needsLogin => '登录小灵龙后自动读取',
      LifeUpdateIssue.failed => '更新失败，未读取',
      LifeUpdateIssue.none => '登录后自动读取',
    };
  }
  if (issue == LifeUpdateIssue.unreachable || issue == LifeUpdateIssue.failed) {
    return stamp == null ? '更新失败，显示上次数据' : '更新失败，显示 $stamp 的数据';
  }
  if (stamp == null) return '更新时间未知';
  final stale =
      updatedAt == null || clock.difference(updatedAt) > lifeServiceFreshness;
  return stale ? '更新于 $stamp，可能已过期' : '更新于 $stamp';
}

String _stamp(DateTime value, DateTime now) {
  String two(int v) => v.toString().padLeft(2, '0');
  final clock = '${two(value.hour)}:${two(value.minute)}';
  final sameDay =
      value.year == now.year && value.month == now.month && value.day == now.day;
  return sameDay ? clock : '${two(value.month)}-${two(value.day)} $clock';
}

/// 当前账号标识；生活服务的数值按账号隔离落到磁盘。
final lifeServiceUidProvider = Provider<int?>((ref) {
  final auth = ref.watch(authControllerProvider);
  if (!auth.isSignedIn) return null;
  final scope = ref.watch(selectedRollcallAccountProvider);
  return scope ?? auth.profile?.id;
});

final lifeServiceSnapshotProvider =
    StateNotifierProvider<LifeServiceSnapshotController, LifeServiceSnapshot>((
      ref,
    ) {
      final uid = ref.watch(lifeServiceUidProvider);
      final bus = ref.watch(cacheInvalidationBusProvider);
      return LifeServiceSnapshotController(uid: uid, invalidationBus: bus);
    });

class LifeServiceSnapshotController extends StateNotifier<LifeServiceSnapshot> {
  LifeServiceSnapshotController({
    required this.uid,
    CacheInvalidationBus? invalidationBus,
  }) : super(const LifeServiceSnapshot()) {
    if (invalidationBus != null) {
      _busSub = invalidationBus.streamFor(CacheDomain.lifeService).listen((_) {
        if (!mounted) return;
        _generation++;
        state = const LifeServiceSnapshot();
      });
    }
    unawaited(_restore());
  }

  final int? uid;
  StreamSubscription<CacheInvalidationEvent>? _busSub;
  int _generation = 0;

  @override
  void dispose() {
    unawaited(_busSub?.cancel());
    _busSub = null;
    super.dispose();
  }

  Future<void> _restore() async {
    final id = uid;
    if (id == null) return;
    final gen = _generation;
    final cached = await readLifeServiceCache(id);
    if (!mounted || gen != _generation || cached == null) return;
    // 读盘只补空状态，不覆盖页面已经读到的新值。
    if (state.cardBalance == null && state.electricity == null) {
      state = cached;
    }
  }

  /// 小灵龙 H5 每加载完一页就喂一次可见文本；没有新数值时保持原值。
  void absorbPage(String pageText, {DateTime? now}) {
    final next = state.merge(pageText, now: now);
    if (identical(next, state)) return;
    state = next;
    _persist();
  }

  /// 打开卡片页、请求失败等位置记录一次尝试结果，不覆盖已有数值。
  void markAttempt(LifeUpdateIssue issue, {DateTime? now}) {
    state = state.markAttempt(issue, now: now);
    _persist();
  }

  /// 用 `/User/GetCardInfo` 的返回值刷新（接口优先于页面文本）。
  void applyCardInfo(
    double balanceYuan,
    double electricityYuan, {
    String? account,
    bool lost = false,
    bool frozen = false,
    String? expiry,
    DateTime? now,
  }) {
    state = state.applyCardInfo(
      balanceYuan,
      electricityYuan,
      account: account,
      lost: lost,
      frozen: frozen,
      expiry: expiry,
      now: now,
    );
    _persist();
  }

  void _persist() {
    final id = uid;
    if (id == null) return;
    unawaited(writeLifeServiceCache(id, state));
  }
}



