import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:xmu_hub/app/app_checkbox.dart';
import 'package:xmu_hub/app/app_dialogs.dart';
import 'package:xmu_hub/app/app_page_routes.dart';
import 'package:xmu_hub/app/chrome.dart';
import 'package:xmu_hub/app/pull_to_refresh.dart';
import 'package:xmu_hub/core/cache/feature_session_cache.dart';
import 'package:xmu_hub/core/theme/app_tokens.dart';
import 'classroom_providers.dart';
import 'classroom_page_session.dart';

class ClassroomSeatBookingPage extends ConsumerStatefulWidget {
  const ClassroomSeatBookingPage({super.key, required this.room});
  final SeatRoom room;
  @override
  ConsumerState<ClassroomSeatBookingPage> createState() => _SeatBookingState();
}

class _SeatBookingState extends ConsumerState<ClassroomSeatBookingPage>
    with ClassroomPageSession<ClassroomSeatBookingPage> {
  SeatRules? rules;
  List<ClassroomDateStatus> dates = [];
  List<SeatTimeRange> ranges = [];
  List<ClassroomSeat> seats = [];
  String? date, start, end;
  ClassroomSeat? selected;
  bool agreed = false, uncertain = false;
  @override
  void initState() {
    super.initState();
    unawaited(load());
  }

  Future<void> load() => perform(() async {
    final r = await ref
        .read(classroomProvider.notifier)
        .run((c) => c.seatRules(widget.room.id));
    if (!current) return;
    rules = r;
    final ds = await ref
        .read(classroomProvider.notifier)
        .run((c) => c.seatDates(widget.room.id, r.days));
    if (!current) return;
    dates = ds.where((v) => v.status == 1).toList();
    date = dates.firstOrNull?.date;
    if (date != null) await loadTimes();
  });
  List<String> get starts {
    final values = <String>[];
    for (final range in ranges) {
      var t = _minute(range.start);
      final last = _minute(range.end);
      for (; t < last; t += 15) {
        final value = _clock(t);
        if (date == classroomDate(DateTime.now()) &&
            t < DateTime.now().hour * 60 + DateTime.now().minute) {
          continue;
        }
        values.add(value);
      }
    }
    return values;
  }

  List<String> get ends {
    if (start == null) return [];
    final min = rules?.minimum ?? 0;
    final max = rules?.maximum ?? 0;
    final from = _minute(start!);
    final range = ranges
        .where((r) => from >= _minute(r.start) && from < _minute(r.end))
        .firstOrNull;
    if (range == null) return [];
    return [
      for (
        var t = from + (min > 0 ? min : 15);
        t <= _minute(range.end) && (max <= 0 || t - from <= max);
        t += 15
      )
        _clock(t),
    ];
  }

  Future<void> loadTimes() async {
    final result = await ref
        .read(classroomProvider.notifier)
        .run((c) => c.seatTimes(widget.room.id, date!));
    if (!current) return;
    ranges = result;
    start = starts.firstOrNull;
    end = ends.firstOrNull;
    selected = null;
    seats = [];
    if (start != null && end != null) await loadSeats();
  }

  Future<void> loadSeats() async {
    if (date == null || start == null || end == null) return;
    final result = await ref
        .read(classroomProvider.notifier)
        .run((c) => c.seats(widget.room.id, date!, start!, end!));
    if (current) {
      seats = result;
      selected = null;
    }
  }

  Future<void> submit() async {
    if (selected == null || uncertain || busy || !current) return;
    if (rules!.promise.isNotEmpty && !agreed) {
      setState(() => error = '请阅读并同意使用承诺');
      return;
    }
    final seat = selected!;
    final confirmed = await showAppConfirmDialog(
      context,
      title: '确认预约？',
      message:
          '${widget.room.name} ${seat.name}\n$date\n$start—$end\n请按学校规则完成现场签到。',
      confirmLabel: '确认预约',
    );
    if (!mounted || !current || !confirmed) return;
    await perform(() async {
      try {
        await ref
            .read(classroomProvider.notifier)
            .run(
              (c) => c.bookSeat(widget.room.id, seat.id, date!, start!, end!),
            );
        if (current) {
          ref.read(featureSessionCacheProvider).invalidate(_bookingsCacheKey);
        }
        if (mounted && current) Navigator.of(context).pop(true);
      } on ClassroomWriteUncertain {
        uncertain = true;
        rethrow;
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    watchSession();
    final p = AppPalette.of(context);
    final pageX = AppSpace.pageXOf(context);
    final avail = seats.where((s) => s.status == 1).length;
    final hasSlot = date != null && start != null && end != null;
    final canBook = rules != null && rules!.open && dates.isNotEmpty;
    final slotSummary = hasSlot
        ? '${formatRelativeDateOption(date!, DateTime.now())} $start—$end'
        : null;
    return SubpageScaffold(
      title: widget.room.name,
      isBusy: () => busy,
      body: Column(
        children: [
          Expanded(
            child: AppPageViewport(
              maxWidth: AppLayout.readingMaxWidth,
              builder: (context, insets) => ListView(
                padding:
                    insets +
                    EdgeInsets.fromLTRB(
                      pageX,
                      pageX,
                      pageX,
                      canBook ? AppSpace.xl : pageX,
                    ),
                children: [
                  AppGlassSurface(
                    hero: true,
                    blur: 0,
                    opacity: 1,
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Expanded(
                              child: AppTruncatedText(
                                widget.room.name,
                                style: AppTypography.cardTitle.copyWith(
                                  fontSize: 18,
                                  fontWeight: FontWeight.w700,
                                  color: p.ink,
                                ),
                              ),
                            ),
                            if (seats.isNotEmpty) ...[
                              const SizedBox(width: AppSpace.sm),
                              AppStatusBadge(
                                '可选 $avail / ${seats.length}',
                                tone: avail > 0
                                    ? AppStatusTone.success
                                    : AppStatusTone.neutral,
                              ),
                            ] else if (widget.room.total > 0) ...[
                              const SizedBox(width: AppSpace.sm),
                              AppStatusBadge(
                                '共 ${widget.room.total} 座',
                                tone: AppStatusTone.neutral,
                              ),
                            ],
                          ],
                        ),
                        if (slotSummary != null) ...[
                          const SizedBox(height: AppSpace.sm),
                          Row(
                            children: [
                              Icon(AppIcons.clock, size: 14, color: p.muted),
                              const SizedBox(width: 6),
                              Expanded(
                                child: Text(
                                  slotSummary,
                                  style: AppTypography.tabular(
                                    AppTypography.caption.copyWith(
                                      color: p.muted,
                                    ),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ],
                      ],
                    ),
                  ),
                  const SizedBox(height: AppSpace.md),
                  if (busy && rules == null) const AppSkeletonList(count: 3),
                  if (error != null) ...[
                    AppErrorState(
                      message: error!,
                      busy: busy,
                      onRetry: rules == null ? load : () => perform(loadSeats),
                    ),
                    const SizedBox(height: AppSpace.md),
                  ],
                  if (rules == null && !busy && error == null)
                    AppButton(label: '重试', onPressed: load),
                  if (rules != null) ...[
                    if (rules!.notice.isNotEmpty) ...[
                      Panel(
                        padding: EdgeInsets.zero,
                        child: AppDisclosure(
                          title: '预约须知',
                          children: [
                            Text(
                              rules!.notice,
                              style: AppTypography.body.copyWith(
                                color: p.muted,
                                height: 1.55,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: AppSpace.md),
                    ],
                    if (!rules!.open || dates.isEmpty)
                      const EmptyHint(icon: AppIcons.calendar, title: '暂无可预约日期')
                    else ...[
                      const AppSectionHeading(child: Text('预约时段')),
                      SettingsSection(
                        padTop: false,
                        hasLeading: false,
                        children: [
                          if (date != null)
                            SettingsRow(
                              title: '预约日期',
                              trailing: AppShellSelect<String>(
                                value: date!,
                                items: dates.map((v) => v.date).toList(),
                                labelOf: (v) =>
                                    formatRelativeDateOption(v, DateTime.now()),
                                onChanged: busy || uncertain
                                    ? null
                                    : (v) {
                                        setState(() => date = v);
                                        unawaited(perform(loadTimes));
                                      },
                              ),
                            ),
                          if (start != null)
                            SettingsRow(
                              title: '开始时间',
                              trailing: AppShellSelect<String>(
                                value: start!,
                                items: starts,
                                labelOf: (v) => v,
                                onChanged: busy || uncertain
                                    ? null
                                    : (v) {
                                        setState(() {
                                          start = v;
                                          end = ends.firstOrNull;
                                        });
                                        unawaited(perform(loadSeats));
                                      },
                              ),
                            ),
                          if (end != null)
                            SettingsRow(
                              title: '结束时间',
                              trailing: AppShellSelect<String>(
                                value: end!,
                                items: ends,
                                labelOf: (v) => v,
                                onChanged: busy || uncertain
                                    ? null
                                    : (v) {
                                        setState(() => end = v);
                                        unawaited(perform(loadSeats));
                                      },
                              ),
                            ),
                        ],
                      ),
                      const SizedBox(height: AppSpace.lg),
                      AppSectionHeading(
                        trailing: seats.isNotEmpty
                            ? Text(
                                '可选 $avail / ${seats.length}',
                                style: AppTypography.tabular(
                                  AppTypography.caption.copyWith(
                                    color: p.subtle,
                                  ),
                                ),
                              )
                            : null,
                        child: const Text('选择座位'),
                      ),
                      if (busy && seats.isEmpty)
                        const AppSkeletonList(count: 2)
                      else if (seats.isEmpty)
                        const EmptyHint(
                          icon: AppIcons.people,
                          title: '该时段暂无可用座位',
                        )
                      else
                        Panel(
                          padding: const EdgeInsets.all(14),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              _SeatLegendRow(palette: p),
                              const SizedBox(height: AppSpace.md),
                              _SeatMatrixGrid(
                                seats: seats,
                                selectedId: selected?.id,
                                disabled: busy || uncertain,
                                onSelect: (seat) =>
                                    setState(() => selected = seat),
                              ),
                            ],
                          ),
                        ),
                      if (rules!.promise.isNotEmpty) ...[
                        const SizedBox(height: AppSpace.lg),
                        Panel(
                          padding: EdgeInsets.zero,
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              AppDisclosure(
                                title: '使用承诺',
                                children: [
                                  Text(
                                    rules!.promise,
                                    style: AppTypography.body.copyWith(
                                      color: p.muted,
                                      height: 1.55,
                                    ),
                                  ),
                                ],
                              ),
                              Divider(height: 1, thickness: 1, color: p.divider),
                              AppCheckboxRow(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 12,
                                  vertical: 4,
                                ),
                                label: '已阅读并同意使用承诺',
                                value: agreed,
                                onChanged: busy || uncertain
                                    ? null
                                    : (v) => setState(() => agreed = v),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ],
                  ],
                ],
              ),
            ),
          ),
          if (canBook)
            Container(
              decoration: BoxDecoration(
                color: p.surface,
                border: Border(top: BorderSide(color: p.divider)),
              ),
              child: SafeArea(
                top: false,
                child: Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(
                      maxWidth: AppLayout.readingMaxWidth,
                    ),
                    child: Padding(
                      padding: EdgeInsets.symmetric(
                        horizontal: pageX,
                        vertical: 12,
                      ),
                      child: Row(
                        children: [
                          Expanded(
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  selected != null
                                      ? '已选座位 ${selected!.name}'
                                      : '请选择座位',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: AppTypography.listTitle.copyWith(
                                    fontSize: 14,
                                    color: selected != null ? p.ink : p.muted,
                                  ),
                                ),
                                if (slotSummary != null) ...[
                                  const SizedBox(height: 2),
                                  Text(
                                    slotSummary,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: AppTypography.tabular(
                                      AppTypography.caption.copyWith(
                                        color: p.muted,
                                      ),
                                    ),
                                  ),
                                ],
                              ],
                            ),
                          ),
                          const SizedBox(width: AppSpace.md),
                          AppButton(
                            label: uncertain ? '查看我的预约' : '确认预约',
                            busy: busy,
                            onPressed: uncertain
                                ? () => AppPageRoutes.push<void>(
                                    context,
                                    const ClassroomBookingsPage(),
                                  )
                                : selected == null
                                ? null
                                : submit,
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _SeatLegendRow extends StatelessWidget {
  const _SeatLegendRow({required this.palette});
  final AppPalette palette;

  @override
  Widget build(BuildContext context) {
    Widget item(String label, Color fill, {Color? border}) => Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 8,
          height: 8,
          decoration: BoxDecoration(
            color: fill,
            borderRadius: BorderRadius.circular(3),
            border: border == null ? null : Border.all(color: border),
          ),
        ),
        const SizedBox(width: 6),
        Text(
          label,
          style: AppTypography.caption.copyWith(color: palette.muted),
        ),
      ],
    );

    return Wrap(
      spacing: AppSpace.md,
      runSpacing: AppSpace.xs,
      children: [
        item('可选', palette.surface, border: palette.divider),
        item('已选', palette.primary),
        item('已占', palette.insetSurface, border: palette.divider),
      ],
    );
  }
}

class _SeatMatrixGrid extends StatelessWidget {
  const _SeatMatrixGrid({
    required this.seats,
    required this.selectedId,
    required this.disabled,
    required this.onSelect,
  });
  final List<ClassroomSeat> seats;
  final int? selectedId;
  final bool disabled;
  final ValueChanged<ClassroomSeat> onSelect;

  @override
  Widget build(BuildContext context) {
    final p = AppPalette.of(context);
    final scheme = Theme.of(context).colorScheme;
    final radius = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(AppRadii.control),
    );
    final selectedTheme = FilledButtonThemeData(
      style: ButtonStyle(
        minimumSize: const WidgetStatePropertyAll(Size.zero),
        padding: const WidgetStatePropertyAll(
          EdgeInsets.symmetric(horizontal: 4, vertical: 4),
        ),
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
        shape: WidgetStatePropertyAll(radius),
        backgroundColor: WidgetStatePropertyAll(p.primary),
        foregroundColor: WidgetStatePropertyAll(scheme.onPrimary),
        textStyle: WidgetStatePropertyAll(
          AppTypography.tabular(
            AppTypography.control.copyWith(fontWeight: FontWeight.w600),
          ),
        ),
      ),
    );
    final availableTheme = OutlinedButtonThemeData(
      style: ButtonStyle(
        minimumSize: const WidgetStatePropertyAll(Size.zero),
        padding: const WidgetStatePropertyAll(
          EdgeInsets.symmetric(horizontal: 4, vertical: 4),
        ),
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
        shape: WidgetStatePropertyAll(radius),
        backgroundColor: WidgetStateProperty.resolveWith(
          (states) => states.contains(WidgetState.disabled)
              ? p.insetSurface
              : states.contains(WidgetState.hovered)
              ? p.cardHover
              : p.surface,
        ),
        foregroundColor: WidgetStateProperty.resolveWith(
          (states) =>
              states.contains(WidgetState.disabled) ? p.subtle : p.ink,
        ),
        side: WidgetStatePropertyAll(BorderSide(color: p.divider)),
        textStyle: WidgetStateProperty.resolveWith(
          (states) => AppTypography.tabular(
            AppTypography.control.copyWith(
              fontWeight: FontWeight.w500,
              decoration: states.contains(WidgetState.disabled)
                  ? TextDecoration.lineThrough
                  : TextDecoration.none,
            ),
          ),
        ),
      ),
    );

    return LayoutBuilder(
      builder: (context, bounds) {
        final cols = bounds.maxWidth < 320
            ? 4
            : bounds.maxWidth < 520
            ? 5
            : bounds.maxWidth < 720
            ? 6
            : 8;
        return Theme(
          data: Theme.of(context).copyWith(
            filledButtonTheme: selectedTheme,
            outlinedButtonTheme: availableTheme,
          ),
          child: GridView.builder(
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            itemCount: seats.length,
            gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: cols,
              crossAxisSpacing: 8,
              mainAxisSpacing: 8,
              childAspectRatio: 1.55,
            ),
            itemBuilder: (context, index) {
              final seat = seats[index];
              final isSelected = selectedId == seat.id;
              return AppButton(
                label: seat.name,
                kind: isSelected
                    ? AppButtonKind.primary
                    : AppButtonKind.secondary,
                onPressed: disabled || seat.status != 1
                    ? null
                    : () => onSelect(seat),
              );
            },
          ),
        );
      },
    );
  }
}

int _minute(String value) {
  final parts = value.split(':');
  return int.parse(parts[0]) * 60 + int.parse(parts[1]);
}

String _clock(int value) =>
    '${(value ~/ 60).toString().padLeft(2, '0')}:${(value % 60).toString().padLeft(2, '0')}';

const _bookingsCacheKey = 'classroom:bookings';

class ClassroomBookingsPage extends ConsumerStatefulWidget {
  const ClassroomBookingsPage({super.key});
  @override
  ConsumerState<ClassroomBookingsPage> createState() => _BookingsState();
}

class _BookingsState extends ConsumerState<ClassroomBookingsPage>
    with ClassroomPageSession<ClassroomBookingsPage> {
  static const _bookingsTtl = Duration(minutes: 2);

  List<ClassroomBooking> rows = [];
  int? nextPage, seminarNext;
  bool loaded = false;
  @override
  void initState() {
    super.initState();
    final cache = ref.read(featureSessionCacheProvider);
    final cached = cache
        .get<
          ({List<ClassroomBooking> rows, int? nextPage, int? seminarNext})
        >(_bookingsCacheKey);
    if (cached != null) {
      rows = List<ClassroomBooking>.of(cached.data.rows);
      nextPage = cached.data.nextPage;
      seminarNext = cached.data.seminarNext;
      loaded = true;
      if (!cache.isFresh(_bookingsCacheKey, _bookingsTtl)) {
        unawaited(_revalidate());
      }
    } else {
      unawaited(load());
    }
  }

  Future<void> _revalidate() async {
    try {
      await readRows();
      if (current) setState(() {});
    } catch (_) {
      // Keep cached bookings on background refresh failure.
    }
  }

  Future<void> readRows({bool more = false}) async {
    final result = await ref
        .read(classroomProvider.notifier)
        .run(
          (c) async => (
            seats: !more || nextPage != null
                ? await c.bookings(more ? nextPage! : 1)
                : null,
            rooms: !more || seminarNext != null
                ? await c.seminarBookings(more ? seminarNext! : 1)
                : null,
          ),
        );
    if (!current) return;
    final combined = [
      if (more) ...rows,
      ...?result.seats?.items,
      ...?result.rooms?.items,
    ];
    rows = {
      for (final row in combined)
        '${row.seminar ? 'room' : 'seat'}:${row.id}': row,
    }.values.toList();
    rows.sort(
      (a, b) =>
          (b.periods.firstOrNull ?? '').compareTo(a.periods.firstOrNull ?? ''),
    );
    if (result.seats != null) nextPage = result.seats!.nextPage;
    if (result.rooms != null) seminarNext = result.rooms!.nextPage;
    loaded = true;
    ref.read(featureSessionCacheProvider).put(_bookingsCacheKey, (
      rows: List<ClassroomBooking>.of(rows),
      nextPage: nextPage,
      seminarNext: seminarNext,
    ));
  }

  Future<void> load({bool more = false}) => perform(() => readRows(more: more));
  Future<void> cancel(ClassroomBooking row) async {
    final ok = await showAppConfirmDialog(
      context,
      title: '取消这项预约？',
      message:
          '${row.room} ${row.seat}\n${row.periods.join('\n')}\n取消后该时段会重新开放。',
      confirmLabel: '取消预约',
    );
    if (!mounted || !current || !ok) return;
    await perform(() async {
      await ref
          .read(classroomProvider.notifier)
          .run(
            (c) =>
                row.seminar ? c.cancelSeminar(row.id) : c.cancelBooking(row.id),
          );
      if (current) {
        ref.read(featureSessionCacheProvider).invalidate(_bookingsCacheKey);
      }
      await readRows();
    });
  }

  @override
  Widget build(BuildContext context) {
    watchSession();
    final p = AppPalette.of(context);
    final useTouch = AppMobileUi.useTouchChrome(context);
    final viewport = AppPageViewport(
      maxWidth: AppLayout.readingMaxWidth,
      builder: (context, insets) => ListView(
        physics: useTouch ? const AlwaysScrollableScrollPhysics() : null,
        padding: insets + EdgeInsets.all(AppSpace.pageXOf(context)),
        children: [
          if (busy && !loaded) const AppSkeletonList(count: 3),
          if (error != null) ...[
            AppErrorState(message: error!, busy: busy, onRetry: load),
            if (rows.isNotEmpty) const SizedBox(height: AppSpace.md),
          ],
          if (loaded && rows.isEmpty && error == null)
            const EmptyHint(icon: AppIcons.calendar, title: '暂无预约'),
          if (rows.isNotEmpty) ...[
            AppSectionHeading(
              trailing: Text(
                '${rows.length} 条',
                style: AppTypography.tabular(
                  AppTypography.caption.copyWith(color: p.subtle),
                ),
              ),
              child: const Text('预约记录'),
            ),
            for (var i = 0; i < rows.length; i++) ...[
              if (i > 0) const SizedBox(height: AppSpace.sm),
              Panel(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(
                          child: AppTruncatedText(
                            '${rows[i].room} ${rows[i].seat}'.trim(),
                            style: AppTypography.listTitle.copyWith(
                              fontSize: 15,
                              fontWeight: FontWeight.w600,
                              color: p.ink,
                            ),
                          ),
                        ),
                        if (rows[i].status.isNotEmpty) ...[
                          const SizedBox(width: AppSpace.sm),
                          AppStatusBadge(
                            rows[i].status,
                            tone: _bookingStatusTone(rows[i].status),
                          ),
                        ],
                      ],
                    ),
                    if (rows[i].periods.isNotEmpty) ...[
                      const SizedBox(height: AppSpace.sm),
                      for (var j = 0; j < rows[i].periods.length; j++) ...[
                        if (j > 0) const SizedBox(height: 2),
                        Text(
                          rows[i].periods[j],
                          style: AppTypography.tabular(
                            AppTypography.control.copyWith(
                              fontSize: 13,
                              fontWeight: FontWeight.w400,
                              color: p.muted,
                            ),
                          ),
                        ),
                      ],
                    ],
                    if (rows[i].canCancel) ...[
                      const SizedBox(height: AppSpace.sm),
                      Align(
                        alignment: Alignment.centerRight,
                        child: AppButton(
                          label: '取消预约',
                          compact: true,
                          kind: AppButtonKind.secondary,
                          onPressed: busy ? null : () => cancel(rows[i]),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ],
          if (nextPage != null || seminarNext != null) ...[
            if (rows.isNotEmpty) const SizedBox(height: AppSpace.md),
            AppButton(
              label: '加载更多',
              busy: busy,
              kind: AppButtonKind.secondary,
              onPressed: () => load(more: true),
            ),
          ],
        ],
      ),
    );
    return SubpageScaffold(
      title: '我的预约',
      actions: [
        if (!useTouch) AppRefreshButton(busy: busy, onRefresh: load),
      ],
      body: useTouch
          ? AppPullToRefresh(color: p.primary, onRefresh: load, child: viewport)
          : viewport,
    );
  }
}

AppStatusTone _bookingStatusTone(String status) {
  if (status.contains('违约') || status.contains('失败')) {
    return AppStatusTone.danger;
  }
  if (status.contains('取消') ||
      status.contains('失效') ||
      status.contains('过期') ||
      status.contains('结束')) {
    return AppStatusTone.neutral;
  }
  if (status.contains('签到') ||
      status.contains('使用') ||
      status.contains('成功') ||
      status.contains('生效')) {
    return AppStatusTone.success;
  }
  if (status.contains('预约') || status.contains('待')) {
    return AppStatusTone.accent;
  }
  return AppStatusTone.neutral;
}

class ClassroomSeminarBookingPage extends ConsumerStatefulWidget {
  const ClassroomSeminarBookingPage({super.key, required this.room});
  final ClassroomSeminar room;
  @override
  ConsumerState<ClassroomSeminarBookingPage> createState() =>
      _SeminarBookingState();
}

class _SeminarBookingState extends ConsumerState<ClassroomSeminarBookingPage>
    with ClassroomPageSession<ClassroomSeminarBookingPage> {
  final form = GlobalKey<FormState>();
  final start = TextEditingController(text: '18:00'),
      end = TextEditingController(text: '19:00'),
      purpose = TextEditingController(),
      people = TextEditingController(text: '1');
  String? date, rule;
  bool agreed = false, allowMany = true, uncertain = false, submitted = false;
  @override
  void initState() {
    super.initState();
    date = widget.room.dates.firstOrNull;
    unawaited(_loadRule());
  }

  Future<void> _loadRule() => perform(() async {
    final v = await ref
        .read(classroomProvider.notifier)
        .run((c) => c.seminarRule(widget.room.id));
    if (current) rule = v;
  });

  @override
  void dispose() {
    for (final c in [start, end, purpose, people]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> submit() async {
    if (!form.currentState!.validate() || date == null || busy || uncertain) {
      return;
    }
    if (rule == null || rule!.isNotEmpty && !agreed) {
      setState(() => error = '请阅读并同意预约规则');
      return;
    }
    if (_minute(end.text) <= _minute(start.text)) {
      setState(() => error = '结束时间应晚于开始时间');
      return;
    }
    if (DateTime.parse('$date ${start.text}:00').isBefore(DateTime.now())) {
      setState(() => error = '开始时间已过去，请重新选择');
      return;
    }
    int? available;
    await perform(() async {
      available = await ref
          .read(classroomProvider.notifier)
          .run(
            (c) => c.seminarAvailability(
              widget.room.id,
              date!,
              start.text,
              end.text,
            ),
          );
    });
    if (!mounted || !current || available == null) return;
    if (available! < int.parse(people.text)) {
      setState(() => error = '该时段剩余可预约人数不足');
      return;
    }
    final ok = await showAppConfirmDialog(
      context,
      title: '确认预约研讨室？',
      message:
          '${widget.room.name}\n$date ${start.text}—${end.text}\n${people.text} 人\n${purpose.text}',
      confirmLabel: '确认预约',
    );
    if (!mounted || !current || !ok) return;
    await perform(() async {
      try {
        await ref
            .read(classroomProvider.notifier)
            .run(
              (c) => c.bookSeminar(
                widget.room.id,
                date!,
                start.text,
                end.text,
                purpose.text.trim(),
                int.parse(people.text),
                allowMany,
              ),
            );
        if (current) {
          ref.read(featureSessionCacheProvider).invalidate(_bookingsCacheKey);
        }
        if (mounted && current) {
          submitted = true;
          Navigator.of(context).pop(true);
        }
      } on ClassroomWriteUncertain {
        uncertain = true;
        rethrow;
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    watchSession();
    final p = AppPalette.of(context);
    return SubpageScaffold(
      title: widget.room.name,
      isBusy: () => busy,
      hasUnsavedChanges: () =>
          purpose.text.isNotEmpty && !uncertain && !submitted,
      body: AppPageViewport(
        maxWidth: AppLayout.readingMaxWidth,
        builder: (context, insets) => ListView(
          padding: insets + EdgeInsets.all(AppSpace.pageXOf(context)),
          children: [
            AppGlassSurface(
              hero: true,
              blur: 0,
              opacity: 1,
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        child: AppTruncatedText(
                          widget.room.name,
                          style: AppTypography.cardTitle.copyWith(
                            fontSize: 18,
                            fontWeight: FontWeight.w700,
                            color: p.ink,
                          ),
                        ),
                      ),
                      if (widget.room.capacity > 0) ...[
                        const SizedBox(width: AppSpace.sm),
                        AppStatusBadge(
                          '${widget.room.capacity} 人',
                          tone: AppStatusTone.accent,
                        ),
                      ],
                    ],
                  ),
                  if (widget.room.location.isNotEmpty) ...[
                    const SizedBox(height: AppSpace.xs),
                    Text(
                      widget.room.location,
                      style: AppTypography.caption.copyWith(color: p.muted),
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(height: AppSpace.md),
            if (busy && rule == null) ...[
              const AppSkeletonList(count: 3),
              const SizedBox(height: AppSpace.md),
            ],
            if (error != null) ...[
              AppErrorState(message: error!, busy: busy, onRetry: _loadRule),
              const SizedBox(height: AppSpace.md),
            ],
            if (date == null)
              const EmptyHint(icon: AppIcons.calendar, title: '暂无可预约日期')
            else
              Form(
                key: form,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (rule != null && rule!.isNotEmpty) ...[
                      Panel(
                        padding: EdgeInsets.zero,
                        child: AppDisclosure(
                          title: '预约规则',
                          children: [
                            Text(
                              rule!,
                              style: AppTypography.body.copyWith(
                                color: p.muted,
                                height: 1.55,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: AppSpace.md),
                    ],
                    const AppSectionHeading(child: Text('预约时段')),
                    SettingsSection(
                      padTop: false,
                      hasLeading: false,
                      children: [
                        SettingsRow(
                          title: '预约日期',
                          trailing: AppShellSelect<String>(
                            semanticLabel: '预约日期',
                            value: date!,
                            items: widget.room.dates,
                            labelOf: (v) =>
                                formatRelativeDateOption(v, DateTime.now()),
                            onChanged: busy || uncertain
                                ? null
                                : (v) => setState(() => date = v),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: AppSpace.sm),
                    Panel(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          for (final item in [
                            (start, '开始时间', false),
                            (end, '结束时间', true),
                          ])
                            Padding(
                              padding: EdgeInsets.only(
                                bottom: item.$3 ? 0 : AppSpace.md,
                              ),
                              child: TextFormField(
                                controller: item.$1,
                                enabled: !busy && !uncertain,
                                decoration: InputDecoration(
                                  labelText: item.$2,
                                  hintText: 'HH:mm',
                                ),
                                validator: (v) =>
                                    RegExp(
                                      r'^(?:[01]\d|2[0-3]):[0-5]\d$',
                                    ).hasMatch(v ?? '')
                                    ? null
                                    : '请输入有效时间，例如18:00',
                              ),
                            ),
                        ],
                      ),
                    ),
                    const SizedBox(height: AppSpace.lg),
                    const AppSectionHeading(child: Text('预约信息')),
                    Panel(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          TextFormField(
                            controller: purpose,
                            enabled: !busy && !uncertain,
                            decoration: const InputDecoration(
                              labelText: '预约用途',
                            ),
                            validator: (v) => v == null || v.trim().isEmpty
                                ? '请填写预约用途'
                                : null,
                          ),
                          const SizedBox(height: AppSpace.md),
                          TextFormField(
                            controller: people,
                            enabled: !busy && !uncertain,
                            keyboardType: TextInputType.number,
                            decoration: const InputDecoration(
                              labelText: '使用人数',
                            ),
                            validator: (v) {
                              final n = int.tryParse(v ?? '');
                              return n == null ||
                                      n < 1 ||
                                      n > widget.room.capacity
                                  ? '请输入1至${widget.room.capacity}人'
                                  : null;
                            },
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: AppSpace.lg),
                    const AppSectionHeading(child: Text('预约选项')),
                    Panel(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 4,
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          AppCheckboxRow(
                            label: '允许他人预约剩余人数',
                            value: allowMany,
                            onChanged: busy || uncertain
                                ? null
                                : (v) => setState(() => allowMany = v),
                          ),
                          if (rule != null && rule!.isNotEmpty) ...[
                            Divider(height: 1, thickness: 1, color: p.divider),
                            AppCheckboxRow(
                              label: '已阅读并同意预约规则',
                              value: agreed,
                              onChanged: busy || uncertain
                                  ? null
                                  : (v) => setState(() => agreed = v),
                            ),
                          ],
                        ],
                      ),
                    ),
                    const SizedBox(height: AppSpace.lg),
                    AppButton(
                      label: uncertain ? '查看我的预约' : '确认预约',
                      busy: busy,
                      onPressed: uncertain
                          ? () => AppPageRoutes.push<void>(
                              context,
                              const ClassroomBookingsPage(),
                            )
                          : rule == null
                          ? null
                          : submit,
                    ),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }
}
