/// 生活服务卡片上的余额来自「已登录的小灵龙 H5 页面可见文本」。
///
/// 学校 H5 的账户/电费接口字段尚未抓到（校外 400/403，见
/// tasks/2026-11-24-xiaolinglong-re/07-alipay-jump.md），所以这里不猜字段、
/// 也不调接口，只从页面文字里取一个可核对的数；取不到就明确说读不到，
/// 不用 0 或缓存冒充当前值。
library;

import 'package:xmu_hub/features/campus_card/life_service_snapshot.dart';

export 'package:xmu_hub/features/campus_card/life_service_provider.dart';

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
