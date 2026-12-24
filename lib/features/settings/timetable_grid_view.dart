import 'package:xmu_hub/app/app_settings_glyph.dart';
import 'package:xmu_hub/features/rollcall/rollcall_account.dart';
import 'package:xmu_hub/features/auth/auth_controller.dart';
import 'package:xmu_hub/features/location/course_location_setting.dart';
import 'package:xmu_hub/features/location/course_meeting.dart';
import 'package:xmu_hub/features/location/campus_map.dart';
import 'package:xmu_hub/features/location/campus_places.dart';
import 'package:xmu_hub/features/location/place_matching.dart';
import 'package:xmu_hub/features/location/location_providers.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:xmu_hub/app/chrome.dart';
import 'package:xmu_hub/app/app_dialogs.dart';
import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:latlong2/latlong.dart';
import 'package:xmu_hub/core/cache/course_catalog_store.dart';
import 'package:xmu_hub/core/theme/app_tokens.dart';
import 'package:xmu_hub/features/rollcall/session_block.dart';
import 'package:xmu_hub/features/location/location_picker.dart';
import 'package:xmu_hub/features/location/location_models.dart';
import 'package:xmu_hub/features/settings/timetable_grid.dart';

/// Week × period timetable. Keep readable row sizes; scroll instead of shrinking
/// the text to fit late periods into the viewport. Weekday headers stay visible.
class TimetableGridView extends StatelessWidget {
  const TimetableGridView({
    super.key,
    required this.courses,
    this.assistUserId,
    this.referenceDate,
    this.showDates = false,
  });
  final int? assistUserId;
  final DateTime? referenceDate;
  final bool showDates;

  final List<CatalogCourse> courses;

  @override
  Widget build(BuildContext context) => _ScrollableTimetableGrid(
    courses: courses,
    assistUserId: assistUserId,
    referenceDate: referenceDate,
    showDates: showDates,
  );
}

class _ScrollableTimetableGrid extends StatefulWidget {
  const _ScrollableTimetableGrid({
    required this.courses,
    this.assistUserId,
    this.referenceDate,
    required this.showDates,
  });
  final int? assistUserId;
  final List<CatalogCourse> courses;
  final DateTime? referenceDate;
  final bool showDates;

  @override
  State<_ScrollableTimetableGrid> createState() =>
      _ScrollableTimetableGridState();
}

class _ScrollableTimetableGridState extends State<_ScrollableTimetableGrid>
    with WidgetsBindingObserver {
  final _vertical = ScrollController();
  final _horizontal = ScrollController();
  DateTime _now = DateTime.now();
  Timer? _nowTimer;
  AppLifecycleState? _lifecycleState;
  late List<int> _days;
  late List<TimetableAxisRow> _rows;
  late Map<int, int> _seqIndex;
  late List<TimetablePlacedBlock> _blocks;
  late List<List<TimetablePlacedBlock>> _stacks;
  late bool _hasStack;
  late Map<TimetablePlacedBlock, ({int column, int count})> _columns;
  late int _maxColumns;
  late int _breakCount;
  late int _periodCount;

  void _recomputeGridData() {
    _days = visibleWeekdays(widget.courses);
    _rows = buildTimetableAxisRows(widget.courses);
    _seqIndex = sequenceToRowIndex(_rows);
    _blocks = placeTimetableBlocks(widget.courses);
    _stacks = timetableStacks(_blocks);
    _hasStack = _stacks.any((variants) => variants.length > 1);
    _columns = timetableColumns(_blocks);
    _maxColumns = _columns.values.fold(1, (n, v) => math.max(n, v.count));
    _breakCount = _rows.where((r) => r.isBreak).length;
    _periodCount = _rows.length - _breakCount;
  }

  void _cancelNowTimer() {
    _nowTimer?.cancel();
    _nowTimer = null;
  }

  void _scheduleNowTick() {
    _cancelNowTimer();
    if (!widget.showDates) return;
    if (_lifecycleState != null &&
        _lifecycleState != AppLifecycleState.resumed) {
      return;
    }
    final now = DateTime.now();
    final delayMs = 60000 - now.millisecondsSinceEpoch % 60000;
    _nowTimer = Timer(Duration(milliseconds: delayMs), () {
      if (!mounted) return;
      setState(() => _now = DateTime.now());
      _scheduleNowTick();
    });
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _recomputeGridData();
    _scheduleNowTick();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _lifecycleState = state;
    if (state == AppLifecycleState.resumed) {
      if (mounted && widget.showDates) {
        setState(() => _now = DateTime.now());
      }
      _scheduleNowTick();
    } else {
      _cancelNowTimer();
    }
  }

  @override
  void didUpdateWidget(covariant _ScrollableTimetableGrid oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!listEquals(oldWidget.courses, widget.courses) ||
        oldWidget.referenceDate != widget.referenceDate ||
        oldWidget.showDates != widget.showDates) {
      _recomputeGridData();
    }
    if (oldWidget.showDates != widget.showDates) {
      _now = DateTime.now();
      _scheduleNowTick();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _cancelNowTimer();
    _vertical.dispose();
    _horizontal.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final p = AppPalette.of(context);
    final touch = AppDensity.isTouch(context);
    final scale = math.max(
      1.0,
      MediaQuery.textScalerOf(context).scale(13) / 13,
    );
    final days = _days;
    final rows = _rows;
    final seqIndex = _seqIndex;
    final stacks = _stacks;
    final hasStack = _hasStack;
    final columns = _columns;
    final maxColumns = _maxColumns;
    final axisW = (touch ? 38.0 : 54.0) * scale;
    // Switching the displayed range must not shift the timetable's first row.
    // Reserve the date line even when semester mode omits specific dates.
    final headerH = (touch ? 48.0 : 52.0) * scale;
    final reference = widget.referenceDate ?? _now;
    final monday = DateTime(
      reference.year,
      reference.month,
      reference.day - reference.weekday + 1,
    );
    final today = TimetableSlot.dateKey(_now);
    DateTime dateOf(int day) =>
        DateTime(monday.year, monday.month, monday.day + day - 1);
    bool isToday(int day) =>
        widget.showDates && TimetableSlot.dateKey(dateOf(day)) == today;

    return LayoutBuilder(
      builder: (context, constraints) {
        // Keep 6px trailing/bottom breathing room inside Panel (20px radius):
        // combined with each card's 2px margin, total 8px inset matches 20 - 12 = 8px.
        const gridInset = 6.0;
        final w = constraints.maxWidth;
        final h = constraints.maxHeight;
        final innerW = w - gridInset;
        final innerH = h - gridInset;
        if (!w.isFinite ||
            !h.isFinite ||
            innerW <= axisW ||
            innerH <= headerH) {
          return const SizedBox.shrink();
        }
        final fitMobileScreen = touch && w >= 300 && maxColumns == 1;
        final gridW = fitMobileScreen
            ? innerW
            : math.max(
                innerW,
                // On desktop or ultra-narrow (<360px) / multi-column overlaps,
                // keep horizontal scrolling rather than squeezing targets.
                axisW +
                    days.length *
                        (touch ? (hasStack ? 72.0 : 56.0) : 108.0) *
                        scale *
                        maxColumns,
              );
        final dayW = (gridW - axisW) / days.length;
        final breakCount = _breakCount;
        final periodCount = _periodCount;
        final breakH = (touch ? 18.0 : 22.0) * scale;
        final available = (innerH - headerH - breakCount * breakH) / periodCount;
        final periodH = math.max(
          (touch ? (hasStack ? 48.0 : 44.0) : 56.0) * scale,
          math.min(96.0 * scale, available),
        );
        final bodyH = periodH * periodCount + breakH * breakCount;

        double yOfRow(int index) {
          var y = 0.0;
          for (var i = 0; i < index; i++) {
            y += rows[i].isBreak ? breakH : periodH;
          }
          return y;
        }

        final blockWidgets = <Widget>[];
        for (final variants in stacks) {
          final block = variants.first;
          final start = seqIndex[block.block.startSequence];
          final end = seqIndex[block.block.endSequence];
          final day = days.indexOf(block.weekday);
          if (start == null || end == null || day < 0) continue;
          final top = yOfRow(start) + 2;
          final bottom = yOfRow(end) + periodH - 2;
          blockWidgets.add(
            Positioned(
              left:
                  day * dayW +
                  columns[block]!.column * dayW / columns[block]!.count +
                  2,
              width: dayW / columns[block]!.count - 4,
              top: top,
              height: bottom - top,
              child: _TimetableStack(
                key: ValueKey(
                  'stack-${block.weekday}-${block.block.id}-${variants.map((b) => b.course.id).join('-')}',
                ),
                variants: variants,
                at: reference,
                onOpen: (b) => _showBlockDetail(context, b),
              ),
            ),
          );
        }

        final todayColIndex = days.indexWhere(isToday);
        final nowLineY = todayColIndex >= 0
            ? _timetableNowOffsetY(
                now: _now,
                rows: rows,
                yOfRow: yOfRow,
                periodH: periodH,
                breakH: breakH,
              )
            : null;

        final dayGrid = RepaintBoundary(
          child: SizedBox(
            width: gridW - axisW,
            height: bodyH,
            child: Stack(
              children: [
                Column(
                  children: [
                    for (final row in rows)
                      Container(
                        height: row.isBreak ? breakH : periodH,
                        decoration: BoxDecoration(
                          color: row.isBreak ? p.content : null,
                          border: Border(
                            top: BorderSide(color: p.divider, width: .5),
                          ),
                        ),
                        alignment: Alignment.center,
                        child: row.isBreak
                            ? Text(
                                row.breakLabel ?? '',
                                style: Theme.of(context).textTheme.labelSmall,
                              )
                            : null,
                      ),
                  ],
                ),
                Row(
                  children: [
                    for (final day in days)
                      Expanded(
                        child: Container(
                          height: bodyH,
                          decoration: BoxDecoration(
                            color: isToday(day)
                                ? p.dataAccent.withValues(alpha: .025)
                                : null,
                            border: Border(
                              left: BorderSide(color: p.divider, width: .5),
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
                ...blockWidgets,
                if (nowLineY != null)
                  Positioned(
                    key: const ValueKey('timetable-now-line'),
                    left: todayColIndex * dayW,
                    width: dayW,
                    top: (nowLineY - 5).clamp(0.0, math.max(0.0, bodyH - 10)),
                    height: 10,
                    child: IgnorePointer(
                      child: CustomPaint(
                        painter: _TimetableNowLinePainter(color: p.primary),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        );
        final body = SizedBox(
          height: bodyH,
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SizedBox(
                key: const ValueKey('timetable-periods'),
                width: axisW,
                child: Column(
                  children: [
                    for (final row in rows)
                      _axisLabel(
                        context,
                        row,
                        periodH: periodH,
                        breakH: breakH,
                      ),
                  ],
                ),
              ),
              Expanded(
                child: SingleChildScrollView(
                  key: const ValueKey('timetable-horizontal'),
                  controller: _horizontal,
                  scrollDirection: Axis.horizontal,
                  child: dayGrid,
                ),
              ),
            ],
          ),
        );
        final weekdays = SizedBox(
          width: gridW - axisW,
          height: headerH,
          child: Row(
            children: [
              for (final day in days)
                Expanded(
                  child: DecoratedBox(
                    key: ValueKey('timetable-day-$day'),
                    decoration: const BoxDecoration(),
                    child: Center(
                      child: _TimetableDayHeading(
                        day: day,
                        date: widget.showDates ? dateOf(day) : null,
                        isToday: isToday(day),
                        inline: dayW >= 116 * scale,
                      ),
                    ),
                  ),
                ),
            ],
          ),
        );

        return Align(
          alignment: Alignment.topCenter,
          child: SizedBox(
            width: double.infinity,
            // Sparse weeks should end at the last drawn row rather than leave
            // a blank framed area below the grid. Long weeks still scroll.
            height: math.min(h, headerH + bodyH + gridInset),
            child: Panel(
              key: const ValueKey('timetable-surface'),
              padding: const EdgeInsets.only(
                right: gridInset,
                bottom: gridInset,
              ),
              lifted: true,
              outlined: true,
              child: ScrollConfiguration(
                behavior: ScrollConfiguration.of(
                  context,
                ).copyWith(scrollbars: false),
                child: Scrollbar(
                  controller: _horizontal,
                  thumbVisibility: !touch && gridW > innerW,
                  notificationPredicate: (n) =>
                      n.metrics.axis == Axis.horizontal,
                  child: Column(
                    children: [
                      SizedBox(
                        key: const ValueKey('timetable-weekdays'),
                        height: headerH,
                        child: Row(
                          children: [
                            SizedBox(
                              width: axisW,
                              child: Center(
                                child: Text(
                                  '节次',
                                  style: Theme.of(context).textTheme.labelSmall,
                                ),
                              ),
                            ),
                            Expanded(
                              child: AnimatedBuilder(
                                animation: _horizontal,
                                child: weekdays,
                                builder: (context, child) => ClipRect(
                                  child: OverflowBox(
                                    alignment: Alignment.centerLeft,
                                    minWidth: gridW - axisW,
                                    maxWidth: gridW - axisW,
                                    child: Transform.translate(
                                      offset: Offset(
                                        _horizontal.hasClients
                                            ? -_horizontal.offset
                                            : 0,
                                        0,
                                      ),
                                      child: child,
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                      Expanded(
                        child: Scrollbar(
                          controller: _vertical,
                          thumbVisibility: !touch && bodyH > innerH - headerH,
                          notificationPredicate: (n) =>
                              n.metrics.axis == Axis.vertical,
                          child: SingleChildScrollView(
                            key: const ValueKey('timetable-vertical'),
                            controller: _vertical,
                            child: body,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _axisLabel(
    BuildContext context,
    TimetableAxisRow row, {
    required double periodH,
    required double breakH,
  }) {
    if (row.isBreak) return SizedBox(height: breakH);
    final touch = AppDensity.isTouch(context);
    return SizedBox(
      height: periodH,
      child: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              '${row.sequence}',
              style: AppTypography.tabular(
                Theme.of(context).textTheme.titleSmall ?? AppTypography.control,
              ),
            ),
            if (row.start != null && row.end != null) ...[
              const SizedBox(height: 2),
              Text(
                '${formatHm(row.start!)}\n${formatHm(row.end!)}',
                textAlign: TextAlign.center,
                maxLines: 2,
                softWrap: false,
                style: AppTypography.tabular(
                  Theme.of(context).textTheme.bodySmall ?? AppTypography.caption,
                ).copyWith(
                  fontSize: touch ? 9 : 10,
                  height: 1.25,
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  void _showBlockDetail(BuildContext context, TimetablePlacedBlock block) {
    final detail = _CourseDetailFlow(
      block: block,
      assistUserId: widget.assistUserId,
    );
    if (!AppDensity.isTouch(context)) {
      showDialog<void>(
        context: context,
        barrierColor: Colors.black.withValues(alpha: .40),
        builder: (_) => AppDialogFrame(
          maxWidth: 480,
          child: ConstrainedBox(
            constraints: BoxConstraints(
              maxWidth: 480,
              maxHeight: MediaQuery.sizeOf(context).height * .85,
            ),
            child: detail,
          ),
        ),
      );
    } else {
      showModalBottomSheet<void>(
        context: context,
        useRootNavigator: true,
        useSafeArea: true,
        isScrollControlled: true,
        showDragHandle: false,
        backgroundColor: Colors.transparent,
        builder: (sheetContext) => AppSheetFrame(
          padding: EdgeInsets.zero,
          child: Padding(
            padding: EdgeInsets.only(
              bottom: MediaQuery.viewInsetsOf(sheetContext).bottom,
            ),
            child: ConstrainedBox(
              constraints: BoxConstraints(
                maxHeight:
                    (MediaQuery.sizeOf(sheetContext).height -
                        MediaQuery.viewInsetsOf(sheetContext).bottom) *
                    .8,
              ),
              child: detail,
            ),
          ),
        ),
      );
    }
  }
}

String? _separateClassLabel(CatalogCourse course) {
  final label = course.teachingClassName?.trim();
  if (label == null ||
      label.isEmpty ||
      course.title.contains('($label)') ||
      course.title.contains('（$label）')) {
    return null;
  }
  return label;
}

class _CourseDetailFlow extends ConsumerStatefulWidget {
  const _CourseDetailFlow({required this.block, this.assistUserId});
  final int? assistUserId;
  final TimetablePlacedBlock block;
  @override
  ConsumerState<_CourseDetailFlow> createState() => _CourseDetailFlowState();
}

class _CourseDetailFlowState extends ConsumerState<_CourseDetailFlow> {
  bool _map = false;
  Completer<SavedLocation?>? _pending;
  String? _selectedId;
  LatLng? _initial;

  Future<SavedLocation?> _pick(String? selectedId, LatLng? initial) {
    if (_pending != null) return _pending!.future;
    final result = Completer<SavedLocation?>();
    setState(() {
      _pending = result;
      _selectedId = selectedId;
      _initial = initial;
    });
    return result.future;
  }

  void _finish(SavedLocation? location) {
    final pending = _pending;
    setState(() => _pending = null);
    pending?.complete(location);
  }

  @override
  void dispose() {
    _pending?.complete(null);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final room = widget.block.course.location ?? '';
    final userId =
        widget.assistUserId == ref.watch(selectedRollcallAccountProvider)
        ? null
        : widget.assistUserId ?? ref.watch(authControllerProvider).profile?.id;
    final match = matchCoursePlace(
      room,
      ref.watch(ref.watch(savedLocationsForUserProvider(userId))),
    );
    final point = match == null
        ? null
        : LatLng(match.latitude, match.longitude);
    final touch = AppMobileUi.useTouchChrome(context);
    final mapView = SizedBox(
      height: MediaQuery.sizeOf(context).height * .65,
      child: Column(
        children: [
          AppSheetHeader(
            leading: AppIconButton(
              tooltip: '返回课程',
              padding: EdgeInsets.zero,
              extent: touch ? 44 : 34,
              onPressed: () => setState(() => _map = false),
              icon: const AppSheetCircleGlyph(
                icon: AppIcons.back,
                size: 17,
              ),
            ),
            title: room.isEmpty ? '上课地点' : room,
            subtitle: room.isNotEmpty ? '上课地点' : null,
            maxTitleLines: 2,
            // On mobile bottom sheets, the map is a sub-view of course detail:
            // keep the leading back button and omit the redundant close button.
            showClose: !touch,
          ),
          Expanded(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 4, 20, 20),
              child: _map
                  ? CampusMap(
                      zoom: 17,
                      center:
                          point ??
                          (campusInName(room) ?? Campus.xiangan).center,
                      point: point,
                      places: const [],
                      showTileLabels: true,
                    )
                  : const SizedBox.shrink(),
            ),
          ),
        ],
      ),
    );
    return PopScope(
      canPop: !_map,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && _map) setState(() => _map = false);
      },
      child: SizedBox(
        key: const ValueKey('course-detail-flow'),
        child: Stack(
          children: [
            Offstage(
              offstage: _pending != null,
              child: AnimatedCrossFade(
                duration: const Duration(milliseconds: 240),
                reverseDuration: const Duration(milliseconds: 240),
                sizeCurve: Curves.easeInOutCubic,
                crossFadeState: _map
                    ? CrossFadeState.showSecond
                    : CrossFadeState.showFirst,
                firstChild: SingleChildScrollView(
                  child: _CourseDetail(
                    block: widget.block,
                    pickLocation: _pick,
                    onMap: () => setState(() => _map = true),
                    assistUserId: widget.assistUserId,
                  ),
                ),
                secondChild: mapView,
              ),
            ),
            if (_pending != null)
              LocationPickerContent(
                title: '选择上课地点',
                userId: userId,
                selectedId: _selectedId,
                initial: _initial,
                onSelected: _finish,
                onBack: () => _finish(null),
                onClose: () => Navigator.of(context).pop(),
              ),
          ],
        ),
      ),
    );
  }
}

class _CourseDetail extends StatelessWidget {
  const _CourseDetail({
    required this.block,
    this.pickLocation,
    this.onMap,
    this.assistUserId,
  });
  final int? assistUserId;
  final VoidCallback? onMap;
  final TimetablePlacedBlock block;
  final Future<SavedLocation?> Function(String?, LatLng?)? pickLocation;

  @override
  Widget build(BuildContext context) {
    final c = block.course;
    final p = AppPalette.of(context);
    final touch = AppMobileUi.useTouchChrome(context);
    final valueWeight = touch ? FontWeight.w400 : FontWeight.w500;
    final classLabel = _separateClassLabel(c);
    final hasLocation = c.location?.isNotEmpty == true;
    final canOpenMap = hasLocation && onMap != null;
    Widget value(
      String label,
      String value, {
      required AppSettingsGlyphKind glyph,
      bool singleLine = false,
    }) => SettingsRow(
      title: label,
      expandTitle: false,
      leading: AppSettingsGlyph(glyph),
      trailing: Expanded(
        child: singleLine
            ? AppTruncatedText(
                value,
                textAlign: TextAlign.end,
                style: AppTypography.body.copyWith(
                  color: p.ink,
                  fontWeight: valueWeight,
                ),
              )
            : SelectableText(
                value,
                textAlign: TextAlign.end,
                style: AppTypography.body.copyWith(
                  color: p.ink,
                  fontWeight: valueWeight,
                ),
              ),
      ),
    );
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        AppSheetHeader(
          title: c.title.trim().isEmpty ? '未命名课程' : c.title,
          subtitle: classLabel,
          selectableTitle: true,
          maxTitleLines: 3,
          closeTooltip: '关闭课程详情',
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SettingsSection(
            inset: true,
            padTop: false,
            hasLeading: true,
            children: [
              if (c.instructorsLabel.isNotEmpty)
                value('教师', c.instructorsLabel, glyph: AppSettingsGlyphKind.user, singleLine: true),
              SettingsRow(
                key: const ValueKey('course-location-map-link'),
                title: '地点',
                expandTitle: false,
                leading: const AppSettingsGlyph(AppSettingsGlyphKind.mapPin),
                onTap: canOpenMap ? onMap : null,
                trailing: Expanded(
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.end,
                    children: [
                      Flexible(
                        child: Text(
                          hasLocation ? c.location! : '教务未提供教室',
                          textAlign: TextAlign.end,
                          style: AppTypography.body.copyWith(
                            color: canOpenMap
                                ? p.primary
                                : hasLocation
                                ? p.ink
                                : p.muted,
                            fontWeight: valueWeight,
                          ),
                        ),
                      ),
                      if (canOpenMap) ...[
                        const SizedBox(width: 4),
                        Icon(AppIcons.right, size: 16, color: p.primary),
                      ],
                    ],
                  ),
                ),
              ),
              value(
                '上课时间',
                '${weekdayLabel(block.weekday)} ${block.block.sectionLabel} ${formatHm(block.block.coreStart)}–${formatHm(block.block.coreEnd)}',
                glyph: AppSettingsGlyphKind.clock,
              ),
              if (block.weekLabel != null)
                value('教学周', block.weekLabel!, glyph: AppSettingsGlyphKind.calendar),
            ],
          ),
              if (!c.id.startsWith('academic:')) ...[
                const SizedBox(height: 20),
                Text('签到地点', style: AppTypography.caption.copyWith(color: p.muted)),
                const SizedBox(height: 6),
                CourseLocationSetting(
                  courseId: c.id,
                  courseTitle: c.title,
                  displayLocation: c.location,
                  pickLocation: pickLocation,
                  assistUserId: assistUserId,
                  meetingKey: courseMeetingKey(block.weekday, block.block),
                  meetings: courseMeetingLabels(c),
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }
}

class _TimetableStack extends StatefulWidget {
  const _TimetableStack({
    super.key,
    required this.variants,
    required this.at,
    required this.onOpen,
  });
  final List<TimetablePlacedBlock> variants;
  final DateTime at;
  final ValueChanged<TimetablePlacedBlock> onOpen;
  @override
  State<_TimetableStack> createState() => _TimetableStackState();
}

class _TimetableStackState extends State<_TimetableStack> {
  int? _selected;
  bool current(TimetablePlacedBlock b) {
    final monday = DateTime(
      widget.at.year,
      widget.at.month,
      widget.at.day - widget.at.weekday + 1,
    );
    return b.dates == null ||
        b.dates!.contains(
          TimetableSlot.dateKey(monday.add(Duration(days: b.weekday - 1))),
        );
  }

  @override
  void didUpdateWidget(covariant _TimetableStack oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (TimetableSlot.dateKey(oldWidget.at) !=
            TimetableSlot.dateKey(widget.at) ||
        oldWidget.variants.length != widget.variants.length) {
      _selected = null;
    }
  }

  Future<void> _showVariants(BuildContext context) async {
    final all = widget.variants;
    final heading =
        '${weekdayLabel(all.first.weekday)} ${all.first.block.sectionLabel}';
    Widget contents(BuildContext sheetContext) {
      return Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          AppSheetHeader(
            title: '同一时段的课程',
            subtitle: heading,
          ),
          Flexible(
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(20, 4, 20, 20),
              child: SettingsSection(
                inset: true,
                padTop: false,
                hasLeading: true,
                children: [
                  for (final b in all)
                    SettingsRow(
                      leading: Container(
                        width: 3,
                        height: 40,
                        decoration: BoxDecoration(
                          color: timetableTintForCourseId(
                            b.course.id,
                            brightness: Theme.of(context).brightness,
                          ).accent,
                          borderRadius: BorderRadius.circular(2),
                        ),
                      ),
                      title: b.course.title,
                      subtitle: b.course.location,
                      trailing: Icon(
                        AppIcons.right,
                        color: AppPalette.of(context).muted,
                        size: 18,
                      ),
                      onTap: () => Navigator.pop(sheetContext, b),
                    ),
                ],
              ),
            ),
          ),
        ],
      );
    }
    final TimetablePlacedBlock? chosen;
    if (AppDensity.isTouch(context)) {
      chosen = await showModalBottomSheet<TimetablePlacedBlock>(
        context: context,
        useRootNavigator: true,
        isScrollControlled: true,
        backgroundColor: Colors.transparent,
        builder: (sheetContext) => AppSheetFrame(
          padding: EdgeInsets.zero,
          child: contents(sheetContext),
        ),
      );
    } else {
      chosen = await showDialog<TimetablePlacedBlock>(
        context: context,
        builder: (dialogContext) => AppDialogFrame(
          maxWidth: 440,
          child: ConstrainedBox(
            constraints: BoxConstraints(
              maxHeight: MediaQuery.sizeOf(dialogContext).height * .85,
            ),
            child: contents(dialogContext),
          ),
        ),
      );
    }
    if (mounted && chosen != null) widget.onOpen(chosen);
  }

  @override
  Widget build(BuildContext context) {
    final all = widget.variants;
    final index =
        _selected ??
        (all.indexWhere(current) < 0 ? 0 : all.indexWhere(current));
    final block = all[index % all.length];
    final multiple = all.length > 1;
    final p = AppPalette.of(context);
    final touch = AppDensity.isTouch(context);
    final controlExtent = touch ? 44.0 : 32.0;
    final stackPeek = touch ? 4.0 : 7.0;
    return LayoutBuilder(
      builder: (context, bounds) {
        // On mobile when columns fit one screen cleanly, cells are ~48-68px
        // wide: tapping anywhere on a stacked card opens the variant sheet, so
        // only render the inline corner swap button when there is room for both
        // the button and a readable title.
        final showCornerSwap = multiple && (!touch || bounds.maxWidth >= 82);
        return Stack(
          children: [
            if (multiple)
              Positioned.fill(
                left: stackPeek,
                top: stackPeek,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: timetableTintForCourseId(
                      all[(index + 1) % all.length].course.id,
                      brightness: Theme.of(context).brightness,
                    ).fill,
                    border: Border.all(color: p.primary.withValues(alpha: .25)),
                    borderRadius: BorderRadius.circular(AppRadii.control),
                  ),
                ),
              ),
            Positioned.fill(
              right: multiple ? stackPeek : 0,
              bottom: multiple ? stackPeek : 0,
              child: _CourseBlockChip(
                key: ValueKey(
                  'course-${block.course.id}-${block.weekday}-${block.block.id}${block.weekLabel == null ? '' : '-${block.weekLabel}-$index'}',
                ),
                block: block,
                controlInset: showCornerSwap ? controlExtent : 0,
                tint: timetableTintForCourseId(
                  block.course.id,
                  brightness: Theme.of(context).brightness,
                ),
                onTap: () =>
                    multiple ? _showVariants(context) : widget.onOpen(block),
              ),
            ),
            if (showCornerSwap)
              Positioned(
                top: 0,
                right: 0,
                child: AppIconButton(
                  tooltip: '切换课次（${index + 1}/${all.length}）',
                  extent: controlExtent,
                  padding: EdgeInsets.zero,
                  onPressed: () =>
                      setState(() => _selected = (index + 1) % all.length),
                  icon: Icon(AppIcons.swap, size: 15, color: p.primary),
                ),
              ),
          ],
        );
      },
    );
  }
}

class _CourseBlockChip extends StatelessWidget {
  const _CourseBlockChip({
    super.key,
    required this.block,
    required this.tint,
    required this.onTap,
    this.controlInset = 0,
  });
  final TimetablePlacedBlock block;
  final TimetableCourseTint tint;
  final VoidCallback onTap;
  final double controlInset;

  @override
  Widget build(BuildContext context) {
    final c = block.course;
    final touch = AppDensity.isTouch(context);
    final p = AppPalette.of(context);
    final scaler = MediaQuery.textScalerOf(context);
    final titleStyle = Theme.of(context).textTheme.titleSmall!.copyWith(
      fontSize: touch ? 12 : 14,
      fontWeight: touch ? FontWeight.w500 : FontWeight.w600,
      color: tint.ink,
      height: 1.4,
      letterSpacing: 0,
    );
    final metaStyle = Theme.of(context).textTheme.bodySmall!.copyWith(
      fontSize: touch ? 10 : 11,
      height: 1.35,
      color: tint.ink,
    );
    final titleH = scaler.scale(titleStyle.fontSize!) * 1.4 + 2;
    final metaH = scaler.scale(metaStyle.fontSize!) * 1.35 + 2;
    final week = block.weekLabel;
    final compact = block.block.startSequence == block.block.endSequence;
    final footerGap = compact ? 2.0 : 6.0;
    final footer = c.location?.isNotEmpty == true ? c.location! : '';

    return Semantics(
      button: true,
      label:
          '${timetableCourseTitle(c)}，${weekdayLabel(block.weekday)}，'
          '${block.block.sectionLabel}，${c.instructorsLabel}'
          '${c.location == null ? '' : '，${c.location}'}',
      child: AppHoverSurface(
        backgroundColor: tint.fill,
        hoverColor: Color.alphaBlend(p.hoverOverlay, tint.fill),
        pressedColor: Color.lerp(tint.fill, p.ink, p.isDark ? .10 : .08),
        borderRadius: BorderRadius.circular(AppRadii.control),
        outlined: true,
        borderColor: tint.rim,
        onTap: onTap,
        child: ExcludeSemantics(
          child: Stack(
            fit: StackFit.expand,
            children: [
              if (!touch)
                Positioned(
                  left: 6,
                  top: 10,
                  bottom: 10,
                  width: 3,
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      color: tint.accent,
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                ),
              Padding(
                padding: EdgeInsets.fromLTRB(
                  touch ? 4 : 15,
                  compact ? (touch ? 2 : 4) : (touch ? 5 : 8),
                  touch ? 4 : 10,
                  compact ? (touch ? 2 : 4) : (touch ? 5 : 8),
                ),
                child: LayoutBuilder(
                  builder: (context, bounds) {
                    final showFooter =
                        footer.isNotEmpty &&
                        bounds.maxHeight >= titleH + metaH + (compact ? 0 : 6);
                    final showClass =
                        _separateClassLabel(c) != null &&
                        bounds.maxHeight >=
                            titleH * 2 + metaH * (showFooter ? 2 : 1) + 12;
                    final showWeeks =
                        week != null &&
                        bounds.maxHeight >= titleH + metaH * 2 + 14;
                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Flexible(
                                child: Padding(
                                  padding: EdgeInsets.only(right: controlInset),
                                  child: AppTruncatedText(
                                    c.title.trim().isEmpty ? '未命名课程' : c.title,
                                    style: titleStyle,
                                  ),
                                ),
                              ),
                              if (showClass) ...[
                                const SizedBox(height: 4),
                                Text(
                                  _separateClassLabel(c)!,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: metaStyle,
                                ),
                              ],
                            ],
                          ),
                        ),
                        if (showWeeks) ...[
                          const SizedBox(height: 4),
                          AppTruncatedText(week, style: metaStyle),
                        ],
                        if (showFooter) ...[
                          SizedBox(height: footerGap),
                          Text(
                            footer,
                            maxLines: 1,
                            softWrap: false,
                            overflow: TextOverflow.ellipsis,
                            style: metaStyle,
                          ),
                        ],
                      ],
                    );
                  },
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _TimetableDayHeading extends StatelessWidget {
  const _TimetableDayHeading({
    required this.day,
    required this.date,
    required this.isToday,
    required this.inline,
  });
  final int day;
  final DateTime? date;
  final bool isToday, inline;
  @override
  Widget build(BuildContext context) {
    final p = AppPalette.of(context);
    return Container(
      margin: EdgeInsets.symmetric(horizontal: inline ? 4 : 2),
      padding: EdgeInsets.symmetric(
        horizontal: inline ? 8 : 4,
        vertical: inline ? 4 : 2,
      ),
      decoration: isToday
          ? BoxDecoration(
              color: p.primary,
              borderRadius: BorderRadius.circular(AppRadii.control),
              boxShadow: [
                BoxShadow(
                  color: p.primary.withValues(alpha: p.isDark ? 0.34 : 0.24),
                  blurRadius: 8,
                  offset: const Offset(0, 2),
                ),
              ],
            )
          : null,
      child: Flex(
        direction: inline ? Axis.horizontal : Axis.vertical,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            weekdayLabel(day),
            maxLines: 1,
            softWrap: false,
            style: AppTypography.control.copyWith(
              fontSize: AppDensity.isTouch(context) ? 12 : 13,
              fontWeight: isToday ? FontWeight.w700 : FontWeight.w500,
              color: isToday
                  ? Theme.of(context).colorScheme.onPrimary
                  : p.ink,
            ),
          ),
          if (date != null) ...[
            SizedBox(width: inline ? 8 : 0, height: inline ? 0 : 2),
            Text(
              '${date!.month}/${date!.day}',
              key: ValueKey('timetable-date-$day'),
              maxLines: 1,
              softWrap: false,
              style: AppTypography.caption.copyWith(
                color: isToday
                    ? Theme.of(
                        context,
                      ).colorScheme.onPrimary.withValues(alpha: 0.88)
                    : p.muted,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
          ],
        ],
      ),
    );
  }
}

double? _timetableNowOffsetY({
  required DateTime now,
  required List<TimetableAxisRow> rows,
  required double Function(int) yOfRow,
  required double periodH,
  required double breakH,
}) {
  final nowMin = now.hour * 60 + now.minute;
  int? prevEndMin;
  double? prevEndY;
  for (var i = 0; i < rows.length; i++) {
    final row = rows[i];
    if (row.isBreak || row.start == null || row.end == null) continue;
    final startMin = row.start!.hour * 60 + row.start!.minute;
    final endMin = row.end!.hour * 60 + row.end!.minute;
    final topY = yOfRow(i);
    if (nowMin < startMin) {
      if (prevEndMin == null || prevEndY == null) return null;
      final gap = math.max(1, startMin - prevEndMin);
      final t = ((nowMin - prevEndMin) / gap).clamp(0.0, 1.0);
      return prevEndY + (topY - prevEndY) * t;
    }
    if (nowMin <= endMin) {
      final span = math.max(1, endMin - startMin);
      final t = ((nowMin - startMin) / span).clamp(0.0, 1.0);
      return topY + periodH * t;
    }
    prevEndMin = endMin;
    prevEndY = topY + periodH;
  }
  return null;
}

class _TimetableNowLinePainter extends CustomPainter {
  const _TimetableNowLinePainter({required this.color});

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final cy = size.height / 2;
    canvas.drawLine(
      Offset(3, cy),
      Offset(size.width, cy),
      Paint()
        ..color = color
        ..strokeWidth = 1.5
        ..strokeCap = StrokeCap.round,
    );
    canvas.drawCircle(
      Offset(3.5, cy),
      5.0,
      Paint()..color = color.withValues(alpha: 0.22),
    );
    canvas.drawCircle(
      Offset(3.5, cy),
      3.0,
      Paint()..color = color,
    );
  }

  @override
  bool shouldRepaint(_TimetableNowLinePainter old) => old.color != color;
}
