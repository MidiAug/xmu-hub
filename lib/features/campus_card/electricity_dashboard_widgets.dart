import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:xmu_hub/app/chrome.dart';
import 'package:xmu_hub/core/theme/app_tokens.dart';
import 'electricity_client.dart';

String _shortMonthDay(String isoDate) {
  final parts = isoDate.split('-');
  if (parts.length == 3) {
    return '${parts[1]}-${parts[2]}';
  }
  return isoDate;
}

String _compactDayLabel(String isoDate) {
  final parts = isoDate.split('-');
  if (parts.length == 3) {
    final day = int.tryParse(parts[2]);
    return day == null ? parts[2] : '$day';
  }
  return isoDate;
}

class ElectricityBentoMetrics extends StatelessWidget {
  const ElectricityBentoMetrics({
    super.key,
    required this.reading,
    this.onRecharge,
    this.rechargeBusy = false,
  });

  final ElectricReading reading;
  final VoidCallback? onRecharge;
  final bool rechargeBusy;

  @override
  Widget build(BuildContext context) {
    final p = AppPalette.of(context);
    final estDays = reading.estimatedDays;
    final estWhole = reading.estimatedDaysWhole;
    final isCritical =
        reading.kwh <= 5 ||
        reading.balance <= 5 ||
        (estDays != null && estDays <= 1.0);
    final isLow =
        isCritical ||
        reading.kwh < 15 ||
        reading.balance < 15 ||
        (estDays != null && estDays <= 3.0);

    final heroAccent = p.primary;
    final heroIconBg = p.accentSoft;
    final heroBorder = p.heroRim;

    final daysText = estDays == null
        ? '—'
        : (reading.kwh > 0 && estDays < 1.0)
        ? '< 1 天'
        : '$estWhole 天';

    final recentKwh = reading.recentTotalKwh;
    final recentCost = reading.recentTotalCostYuan;
    final recentText = recentKwh == null
        ? '—'
        : '${recentKwh.toStringAsFixed(2)} 度';
    final recentFootnote = recentCost != null && reading.dailyUsage.isNotEmpty
        ? '近 ${reading.dailyUsage.length} 日 ¥${recentCost.toStringAsFixed(2)}'
        : '暂无用电明细';

    return IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(
            flex: 11,
            child: Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: [p.heroColors.first, p.heroColors.last],
                ),
                borderRadius: BorderRadius.circular(AppMobileUi.panelRadius),
                border: Border.all(color: heroBorder),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        child: Wrap(
                          spacing: 6,
                          runSpacing: 4,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            Text(
                              '剩余电费',
                              style: AppTypography.caption.copyWith(
                                color: p.muted,
                                fontWeight: FontWeight.w500,
                              ),
                            ),
                            if (isCritical || isLow)
                              AppStatusBadge(
                                isCritical ? '低电量' : '偏低',
                                tone: isCritical
                                    ? AppStatusTone.danger
                                    : AppStatusTone.warning,
                              ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 6),
                      Container(
                        width: 28,
                        height: 28,
                        decoration: BoxDecoration(
                          color: heroIconBg,
                          borderRadius: BorderRadius.circular(AppRadii.sm),
                          border: Border.all(color: p.accentRim),
                        ),
                        child: Icon(
                          Icons.bolt_rounded,
                          size: 17,
                          color: heroAccent,
                        ),
                      ),
                    ],
                  ),
                  const Spacer(),
                  const SizedBox(height: 12),
                  FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: Alignment.centerLeft,
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.baseline,
                      textBaseline: TextBaseline.alphabetic,
                      children: [
                        Text(
                          '¥',
                          style: AppTypography.cardTitle.copyWith(
                            height: 1.1,
                            color: p.ink,
                          ),
                        ),
                        const SizedBox(width: 2),
                        Text(
                          reading.balance.toStringAsFixed(2),
                          style: AppTypography.metric.copyWith(
                            fontSize: 34,
                            height: 1.08,
                            fontWeight: FontWeight.w700,
                            letterSpacing: -0.8,
                            color: p.ink,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const Spacer(),
                  Divider(height: 22, thickness: 1, color: p.divider),
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          '剩余 ${reading.kwh.toStringAsFixed(2)} 度',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: AppTypography.caption.copyWith(
                            color: p.muted,
                            fontWeight: FontWeight.w500,
                            fontFeatures: const [FontFeature.tabularFigures()],
                          ),
                        ),
                      ),
                      if (onRecharge != null) ...[
                        const SizedBox(width: 6),
                        Semantics(
                          button: true,
                          label: '充值',
                          child: AppHoverSurface(
                            outlined: true,
                            backgroundColor: p.accentSoft,
                            borderColor: p.accentRim,
                            borderRadius: BorderRadius.circular(AppRadii.pill),
                            padding: const EdgeInsets.symmetric(
                              horizontal: 9,
                              vertical: 4,
                            ),
                            onTap: rechargeBusy ? null : onRecharge,
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                if (rechargeBusy)
                                  SizedBox(
                                    width: 12,
                                    height: 12,
                                    child: CircularProgressIndicator(
                                      strokeWidth: 1.8,
                                      color: p.primary,
                                    ),
                                  )
                                else
                                  Icon(
                                    Icons.add_rounded,
                                    size: 13.5,
                                    color: p.primary,
                                  ),
                                const SizedBox(width: 4),
                                Text(
                                  rechargeBusy ? '准备中' : '充值',
                                  style: AppTypography.caption.copyWith(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w600,
                                    color: p.primary,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(width: AppSpace.sm),
          Expanded(
            flex: 9,
            child: Column(
              children: [
                Expanded(
                  child: _BentoMiniCard(
                    label: '预计可用',
                    icon: Icons.schedule_rounded,
                    value: daysText,
                    footnote: estDays == null ? '暂无日均数据' : '按近 7 日均量',
                    highlightColor: isCritical
                        ? p.danger
                        : (estDays != null && estDays <= 3.0)
                        ? p.warning
                        : null,
                  ),
                ),
                const SizedBox(height: AppSpace.sm),
                Expanded(
                  child: _BentoMiniCard(
                    label: '近期已用',
                    icon: Icons.bar_chart_rounded,
                    value: recentText,
                    footnote: recentFootnote,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _BentoMiniCard extends StatelessWidget {
  const _BentoMiniCard({
    required this.label,
    required this.icon,
    required this.value,
    required this.footnote,
    this.highlightColor,
  });

  final String label;
  final IconData icon;
  final String value;
  final String footnote;
  final Color? highlightColor;

  @override
  Widget build(BuildContext context) {
    final p = AppPalette.of(context);
    final accent = highlightColor;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: accent != null
            ? accent.withValues(alpha: p.isDark ? 0.14 : 0.08)
            : p.surface,
        borderRadius: BorderRadius.circular(AppMobileUi.panelRadius),
        border: Border.all(
          color: accent != null
              ? accent.withValues(alpha: p.isDark ? 0.45 : 0.30)
              : p.border,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Row(
            children: [
              Text(
                label,
                style: AppTypography.caption.copyWith(
                  color: accent ?? p.muted,
                  fontWeight: FontWeight.w500,
                ),
              ),
              const Spacer(),
              Icon(icon, size: 14, color: accent ?? p.subtle),
            ],
          ),
          const SizedBox(height: 6),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(
              value,
              maxLines: 1,
              style: AppTypography.metric.copyWith(
                fontSize: 20,
                height: 1.15,
                fontWeight: FontWeight.w700,
                color: accent ?? p.ink,
              ),
            ),
          ),
          const SizedBox(height: 4),
          Text(
            footnote,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: AppTypography.caption.copyWith(
              fontSize: 11,
              color: p.subtle,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
        ],
      ),
    );
  }
}

class ElectricityTrendCard extends StatefulWidget {
  const ElectricityTrendCard({super.key, required this.reading});

  final ElectricReading reading;

  @override
  State<ElectricityTrendCard> createState() => _ElectricityTrendCardState();
}

class _ElectricityTrendCardState extends State<ElectricityTrendCard> {
  int? _selectedIndex;

  List<ElectricDailyUsage> get _series {
    final all = widget.reading.dailyUsage;
    if (all.length <= 14) return all;
    return all.sublist(all.length - 14);
  }

  @override
  void didUpdateWidget(covariant ElectricityTrendCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.reading.room.id != widget.reading.room.id ||
        oldWidget.reading.dailyUsage.length !=
            widget.reading.dailyUsage.length) {
      _selectedIndex = null;
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = AppPalette.of(context);
    final entries = _series;
    final avg7 = widget.reading.recent7DayAverageKwh;
    final latestDate = widget.reading.latestDate;

    if (entries.isEmpty) {
      return Panel(
        outlined: true,
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              '近期用电趋势',
              style: AppTypography.body.copyWith(
                fontWeight: FontWeight.w600,
                color: p.ink,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              '电费站暂未返回近期每日用电明细，下拉刷新后将自动展示趋势图。',
              style: AppTypography.caption.copyWith(color: p.muted),
            ),
          ],
        ),
      );
    }

    final activeIndex = (_selectedIndex ?? (entries.length - 1)).clamp(
      0,
      entries.length - 1,
    );
    final selected = entries[activeIndex];
    final maxKwh = entries.fold<double>(
      0.5,
      (prev, e) => math.max(prev, e.kwh),
    );

    return Panel(
      outlined: true,
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.baseline,
            textBaseline: TextBaseline.alphabetic,
            children: [
              Expanded(
                child: Text(
                  avg7 == null
                      ? '近 ${entries.length} 日用电趋势'
                      : '近 7 日均量 ${avg7.toStringAsFixed(2)} 度',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppTypography.body.copyWith(
                    fontWeight: FontWeight.w600,
                    color: p.ink,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ),
              if (latestDate != null) ...[
                const SizedBox(width: 8),
                Text(
                  '统计至 ${_shortMonthDay(latestDate)}',
                  style: AppTypography.caption.copyWith(
                    fontSize: 12,
                    color: p.subtle,
                  ),
                ),
              ],
            ],
          ),
          const SizedBox(height: 16),
          SizedBox(
            height: 118,
            child: Stack(
              children: [
                Positioned.fill(
                  bottom: 22,
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Divider(
                        height: 1,
                        thickness: 0.75,
                        color: p.divider.withValues(alpha: 0.75),
                      ),
                      Divider(
                        height: 1,
                        thickness: 0.75,
                        color: p.divider.withValues(alpha: 0.75),
                      ),
                      Divider(
                        height: 1,
                        thickness: 1,
                        color: p.divider,
                      ),
                    ],
                  ),
                ),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    for (var i = 0; i < entries.length; i++)
                      Expanded(
                        child: _TrendBarColumn(
                          entry: entries[i],
                          ratio: (entries[i].kwh / maxKwh).clamp(0.08, 1.0),
                          selected: i == activeIndex,
                          showLabel:
                              entries.length <= 7 ||
                              i == activeIndex ||
                              i == 0 ||
                              i == entries.length - 1 ||
                              i % 3 == 0,
                          onTap: () => setState(() => _selectedIndex = i),
                        ),
                      ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            decoration: BoxDecoration(
              color: p.insetSurface,
              borderRadius: BorderRadius.circular(AppRadii.control),
              border: Border.all(color: p.divider),
            ),
            child: Row(
              children: [
                Text(
                  selected.date,
                  style: AppTypography.caption.copyWith(
                    fontWeight: FontWeight.w600,
                    color: p.ink,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
                const Spacer(),
                Text(
                  '用电 ${selected.kwh.toStringAsFixed(2)} 度 (¥${selected.costYuan.toStringAsFixed(2)})',
                  style: AppTypography.caption.copyWith(
                    color: p.primary,
                    fontWeight: FontWeight.w600,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _TrendBarColumn extends StatelessWidget {
  const _TrendBarColumn({
    required this.entry,
    required this.ratio,
    required this.selected,
    required this.showLabel,
    required this.onTap,
  });

  final ElectricDailyUsage entry;
  final double ratio;
  final bool selected;
  final bool showLabel;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final p = AppPalette.of(context);
    const maxBarHeight = 86.0;
    final barHeight = math.max(8.0, maxBarHeight * ratio);

    final unselectedColor = p.primary.withValues(alpha: p.isDark ? 0.28 : 0.20);

    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 2),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.end,
          children: [
            Expanded(
              child: Align(
                alignment: Alignment.bottomCenter,
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 240),
                  curve: Curves.easeOutCubic,
                  width: selected ? 14 : 10,
                  height: barHeight,
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: selected
                          ? [
                              p.primary,
                              Color.lerp(p.primary, p.accentSoft, 0.25)!,
                            ]
                          : [unselectedColor, unselectedColor],
                    ),
                    borderRadius: BorderRadius.circular(AppRadii.pill),
                  ),
                ),
              ),
            ),
            const SizedBox(height: 8),
            SizedBox(
              height: 14,
              child: showLabel
                  ? Text(
                      _compactDayLabel(entry.date),
                      maxLines: 1,
                      style: AppTypography.tabular(
                        AppTypography.micro.copyWith(
                          height: 1.1,
                          fontWeight: selected
                              ? FontWeight.w700
                              : FontWeight.w400,
                          color: selected ? p.primary : p.subtle,
                        ),
                      ),
                    )
                  : const SizedBox.shrink(),
            ),
          ],
        ),
      ),
    );
  }
}

class ElectricityRechargeCard extends StatelessWidget {
  const ElectricityRechargeCard({
    super.key,
    required this.recharges,
    this.onViewAll,
  });

  final List<ElectricRechargeRecord> recharges;
  final VoidCallback? onViewAll;

  @override
  Widget build(BuildContext context) {
    final p = AppPalette.of(context);
    final sorted = sortElectricRechargesDescending(recharges);
    final visible = sorted.take(5).toList();

    return Panel(
      outlined: true,
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  '近期充值记录',
                  style: AppTypography.body.copyWith(
                    fontWeight: FontWeight.w600,
                    color: p.ink,
                  ),
                ),
              ),
              if (onViewAll != null)
                Semantics(
                  button: true,
                  label: '全部充值记录',
                  child: AppHoverSurface(
                    outlined: false,
                    backgroundColor: Colors.transparent,
                    borderRadius: BorderRadius.circular(AppRadii.sm),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 6,
                      vertical: 3,
                    ),
                    onTap: onViewAll,
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          '全部',
                          style: AppTypography.caption.copyWith(
                            color: p.muted,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                        const SizedBox(width: 2),
                        Icon(AppIcons.right, size: 12, color: p.subtle),
                      ],
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 12),
          if (visible.isEmpty)
            Text(
              '暂无近期充值记录',
              style: AppTypography.caption.copyWith(color: p.muted),
            )
          else
            for (var i = 0; i < visible.length; i++) ...[
              if (i > 0) Divider(height: 18, thickness: 1, color: p.divider),
              _RechargeRow(record: visible[i]),
            ],
        ],
      ),
    );
  }
}

class _RechargeRow extends StatelessWidget {
  const _RechargeRow({required this.record});

  final ElectricRechargeRecord record;

  @override
  Widget build(BuildContext context) {
    final p = AppPalette.of(context);
    return Row(
      children: [
        Container(
          width: 28,
          height: 28,
          decoration: BoxDecoration(
            color: p.successSurface,
            borderRadius: BorderRadius.circular(AppRadii.sm),
          ),
          child: Icon(
            Icons.south_west_rounded,
            size: 14,
            color: p.success,
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                record.time,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: AppTypography.caption.copyWith(
                  color: p.inkBody,
                  fontWeight: FontWeight.w500,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
              if (record.channel.isNotEmpty) ...[
                const SizedBox(height: 2),
                Text(
                  record.channel,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppTypography.caption.copyWith(
                    fontSize: 11,
                    color: p.subtle,
                  ),
                ),
              ],
            ],
          ),
        ),
        const SizedBox(width: 12),
        Text(
          '+¥${record.amountYuan.toStringAsFixed(2)}',
          style: AppTypography.body.copyWith(
            fontWeight: FontWeight.w600,
            color: p.success,
            fontFeatures: const [FontFeature.tabularFigures()],
          ),
        ),
      ],
    );
  }
}

class ElectricityRechargesPage extends StatelessWidget {
  const ElectricityRechargesPage({
    super.key,
    required this.roomAddress,
    required this.recharges,
  });

  final String roomAddress;
  final List<ElectricRechargeRecord> recharges;

  @override
  Widget build(BuildContext context) {
    final p = AppPalette.of(context);
    final sorted = sortElectricRechargesDescending(recharges);
    final total = sorted.fold<double>(0, (sum, e) => sum + e.amountYuan);

    return SubpageScaffold(
      title: '充值记录',
      body: AppPageViewport(
        maxWidth: AppLayout.readingMaxWidth,
        builder: (context, insets) => ListView(
          padding: insets + EdgeInsets.all(AppSpace.pageXOf(context)),
          children: [
            Panel(
              outlined: true,
              padding: const EdgeInsets.all(14),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          roomAddress,
                          style: AppTypography.caption.copyWith(color: p.muted),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          '共 ${recharges.length} 条记录',
                          style: AppTypography.body.copyWith(
                            fontWeight: FontWeight.w600,
                            color: p.ink,
                          ),
                        ),
                      ],
                    ),
                  ),
                  Text(
                    '合计 ¥${total.toStringAsFixed(2)}',
                    style: AppTypography.body.copyWith(
                      fontWeight: FontWeight.w600,
                      color: p.success,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: AppSpace.md),
            if (sorted.isEmpty)
              const EmptyHint(icon: AppIcons.info, title: '暂无充值记录')
            else
              Panel(
                outlined: true,
                padding: const EdgeInsets.all(16),
                child: Column(
                  children: [
                    for (var i = 0; i < sorted.length; i++) ...[
                      if (i > 0)
                        Divider(height: 18, thickness: 1, color: p.divider),
                      _RechargeRow(record: sorted[i]),
                    ],
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }
}
