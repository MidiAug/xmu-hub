import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:xmu_hub/app/app_service_symbol.dart';
import 'package:xmu_hub/core/theme/app_tokens.dart';

/// Identifiers for editable Quick Shortcuts on the Today dashboard.
enum TodayShortcutId {
  rollcall,
  classrooms,
  campusMap,
  lifeServices,
  timetable,
  homework,
  shuttle,
  courseware,
  gpa,
  logistics,
  agenda,
}

/// Static descriptor for a Today Quick Shortcut tile.
class TodayShortcutDef {
  const TodayShortcutDef({
    required this.id,
    required this.actionKey,
    required this.label,
    required this.hint,
    required this.icon,
    required this.tone,
  });

  final TodayShortcutId id;
  final String actionKey;
  final String label;
  final String hint;
  final IconData icon;
  final AppServiceTone tone;
}

/// Default shortcuts enabled out of the box on Today.
const List<TodayShortcutId> defaultTodayShortcuts = <TodayShortcutId>[
  TodayShortcutId.rollcall,
  TodayShortcutId.classrooms,
];

/// Full catalog of optional Quick Shortcuts users can toggle and reorder.
const List<TodayShortcutDef> todayShortcutCatalog = <TodayShortcutDef>[
  TodayShortcutDef(
    id: TodayShortcutId.rollcall,
    actionKey: 'today-action-rollcall',
    label: '课堂签到',
    hint: '数字 扫码 雷达',
    icon: AppIcons.rollcallSelected,
    tone: AppServiceTone.primary,
  ),
  TodayShortcutDef(
    id: TodayShortcutId.classrooms,
    actionKey: 'today-action-classrooms',
    label: '空教室',
    hint: '实时自习空位',
    icon: AppIcons.serviceClassrooms,
    tone: AppServiceTone.teal,
  ),
  TodayShortcutDef(
    id: TodayShortcutId.campusMap,
    actionKey: 'today-action-map',
    label: '校园地图',
    hint: '楼宇教室定位',
    icon: AppIcons.serviceMap,
    tone: AppServiceTone.emerald,
  ),
  TodayShortcutDef(
    id: TodayShortcutId.lifeServices,
    actionKey: 'today-action-life-services',
    label: '校园卡与电费',
    hint: '余额 充值 宿舍电费',
    icon: AppIcons.serviceCard,
    tone: AppServiceTone.emerald,
  ),
  TodayShortcutDef(
    id: TodayShortcutId.timetable,
    actionKey: 'today-action-timetable',
    label: '完整课表',
    hint: '本周与学期课表',
    icon: AppIcons.serviceCalendar,
    tone: AppServiceTone.primary,
  ),
  TodayShortcutDef(
    id: TodayShortcutId.homework,
    actionKey: 'today-action-homework',
    label: '待办作业',
    hint: '截止提醒与提交',
    icon: AppIcons.homeworkSelected,
    tone: AppServiceTone.amber,
  ),
  TodayShortcutDef(
    id: TodayShortcutId.shuttle,
    actionKey: 'today-action-shuttle',
    label: '跨校区班车',
    hint: '思明 翔安时刻表',
    icon: AppIcons.serviceShuttle,
    tone: AppServiceTone.indigo,
  ),
  TodayShortcutDef(
    id: TodayShortcutId.courseware,
    actionKey: 'today-action-courseware',
    label: '畅课课件',
    hint: '章节讲义与公告',
    icon: AppIcons.serviceCourseware,
    tone: AppServiceTone.teal,
  ),
  TodayShortcutDef(
    id: TodayShortcutId.gpa,
    actionKey: 'today-action-gpa',
    label: '成绩与 GPA',
    hint: '绩点统计与试算',
    icon: AppIcons.serviceGpa,
    tone: AppServiceTone.indigo,
  ),
  TodayShortcutDef(
    id: TodayShortcutId.logistics,
    actionKey: 'today-action-logistics',
    label: '后勤报修',
    hint: '报修与服务反馈',
    icon: AppIcons.serviceLogistics,
    tone: AppServiceTone.amber,
  ),
  TodayShortcutDef(
    id: TodayShortcutId.agenda,
    actionKey: 'today-action-agenda',
    label: '日程与时间',
    hint: '课表作业考试轴',
    icon: AppIcons.serviceAgenda,
    tone: AppServiceTone.primary,
  ),
];

final Map<TodayShortcutId, TodayShortcutDef> _catalogById = {
  for (final def in todayShortcutCatalog) def.id: def,
};

final Map<String, TodayShortcutId> _idByName = {
  for (final id in TodayShortcutId.values) id.name: id,
};

/// Returns the catalog descriptor for [id].
TodayShortcutDef todayShortcutDefOf(TodayShortcutId id) => _catalogById[id]!;

/// Riverpod provider managing the user's ordered Today Quick Shortcuts.
final todayShortcutsProvider =
    StateNotifierProvider<TodayShortcutsController, List<TodayShortcutId>>(
      (ref) => TodayShortcutsController(),
    );

/// Persists and mutates the user's ordered Today Quick Shortcuts.
class TodayShortcutsController extends StateNotifier<List<TodayShortcutId>> {
  TodayShortcutsController({List<TodayShortcutId>? initial})
    : super(List<TodayShortcutId>.unmodifiable(initial ?? defaultTodayShortcuts)) {
    ready = _load();
  }

  static const String storageKey = 'today_shortcuts_v1';

  late final Future<void> ready;
  bool _edited = false;

  Future<void> _load() async {
    final prefs = await SharedPreferences.getInstance();
    if (!mounted || _edited) return;
    final stored = prefs.getStringList(storageKey);
    if (stored == null) return;
    final parsed = _dedupe(
      stored.map((name) => _idByName[name]).whereType<TodayShortcutId>(),
    );
    state = List<TodayShortcutId>.unmodifiable(parsed);
  }

  Future<void> toggle(TodayShortcutId id) async {
    final next = List<TodayShortcutId>.of(state);
    if (!next.remove(id)) {
      next.add(id);
    }
    await setAll(next);
  }

  Future<void> reorder(int oldIndex, int newIndex) async {
    if (oldIndex < 0 || oldIndex >= state.length) return;
    final next = List<TodayShortcutId>.of(state);
    final moved = next.removeAt(oldIndex);
    final target = newIndex.clamp(0, next.length);
    next.insert(target, moved);
    await setAll(next);
  }

  Future<void> setAll(List<TodayShortcutId> ids) async {
    _edited = true;
    final normalized = List<TodayShortcutId>.unmodifiable(_dedupe(ids));
    state = normalized;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setStringList(
      storageKey,
      [for (final id in normalized) id.name],
    );
  }

  Future<void> resetDefault() => setAll(defaultTodayShortcuts);

  static List<TodayShortcutId> _dedupe(Iterable<TodayShortcutId> ids) {
    final seen = <TodayShortcutId>{};
    final result = <TodayShortcutId>[];
    for (final id in ids) {
      if (seen.add(id)) {
        result.add(id);
      }
    }
    return result;
  }
}
