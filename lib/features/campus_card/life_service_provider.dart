import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:xmu_hub/core/cache/cache_invalidation.dart';
import 'package:xmu_hub/core/cache/cache_registry.dart';
import 'package:xmu_hub/features/auth/auth_controller.dart';
import 'package:xmu_hub/features/rollcall/rollcall_account.dart';

import 'package:xmu_hub/features/campus_card/life_service_cache.dart';
import 'package:xmu_hub/features/campus_card/life_service_snapshot.dart';

export 'package:xmu_hub/features/campus_card/life_service_snapshot.dart';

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
