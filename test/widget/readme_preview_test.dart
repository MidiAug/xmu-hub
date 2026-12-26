import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart'
    show debugDefaultTargetPlatformOverride;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:xmu_hub/app/adaptive_shell.dart';
import 'package:xmu_hub/app/app_brand.dart';
import 'package:xmu_hub/app/chrome.dart';
import 'package:xmu_hub/app/destinations.dart';
import 'package:xmu_hub/app/providers.dart';
import 'package:xmu_hub/app/shell_tab_scope.dart';
import 'package:xmu_hub/core/cache/cache_policy.dart';
import 'package:xmu_hub/core/storage/secure_store.dart';
import 'package:xmu_hub/core/theme/app_theme.dart';
import 'package:xmu_hub/core/theme/app_tokens.dart';
import 'package:xmu_hub/features/agenda/agenda_models.dart';
import 'package:xmu_hub/features/agenda/agenda_providers.dart';
import 'package:xmu_hub/features/assist/assist_controller.dart';
import 'package:xmu_hub/features/auth/auth_controller.dart';
import 'package:xmu_hub/features/auth/auth_models.dart';
import 'package:xmu_hub/features/auth/auth_repository.dart';
import 'package:xmu_hub/features/campus/campus_summary_providers.dart';
import 'package:xmu_hub/features/campus/today_home_page.dart';
import 'package:xmu_hub/features/campus_card/campus_card_providers.dart';
import 'package:xmu_hub/features/campus_card/electricity_provider.dart';
import 'package:xmu_hub/features/grades/gpa_page.dart';
import 'package:xmu_hub/features/grades/grade_models.dart';
import 'package:xmu_hub/features/grades/grade_providers.dart';
import 'package:xmu_hub/features/homework/homework_cache.dart';
import 'package:xmu_hub/features/homework/homework_hub_page.dart';
import 'package:xmu_hub/features/homework/homework_models.dart';
import 'package:xmu_hub/features/homework/homework_overview.dart';
import 'package:xmu_hub/features/homework/homework_providers.dart';
import 'package:xmu_hub/features/homework/homework_submission.dart';
import 'package:xmu_hub/features/rollcall/rollcall_models.dart';
import 'package:xmu_hub/features/rollcall/rollcall_providers.dart';
import 'package:xmu_hub/features/schedule/academic_providers.dart';
import 'package:xmu_hub/features/schedule/academic_schedule.dart';
import 'package:xmu_hub/features/settings/courses_page.dart';
import 'package:xmu_hub/features/settings/timetable_grid_view.dart';
import 'package:xmu_hub/features/update/app_release.dart';
import 'package:xmu_hub/features/update/app_update_controller.dart';

import '../fixtures/preview_fonts.dart';
import '../fixtures/update_fakes.dart';

class _PreviewAuthRepo extends Fake implements AuthRepository {}

class _PreviewAuth extends AuthController {
  _PreviewAuth() : super(_PreviewAuthRepo()) {
    state = const AuthState(
      status: AuthStatus.signedIn,
      profile: UserProfile(id: 1, name: '林同学'),
    );
  }
}

class _PreviewRollcalls extends ActiveRollcallsNotifier {
  @override
  Future<List<RollcallItem>> build(int? id) async => const [
    RollcallItem(
      rollcallId: 501,
      courseTitle: '软件工程与系统架构',
      createdByName: '陈老师',
      type: RollcallType.radar,
      status: 'absent',
      rollcallStatus: 'on',
      isExpired: false,
      scored: false,
      raw: {'course_id': 'c1'},
    ),
  ];

  @override
  Future<void> refresh({bool manual = true}) async {}
}

class _PreviewTodos extends HomeworkTodosNotifier {
  @override
  Future<List<HomeworkItem>> build() async => _todayHomework;

  @override
  Future<void> ensureFresh({
    EnsureFreshReason reason = EnsureFreshReason.appear,
  }) async {}
}

class _PreviewOverview extends HomeworkOverviewNotifier {
  @override
  Future<HomeworkOverview> build() async => HomeworkOverview(_todayHomework);

  @override
  Future<bool> ensureFresh({bool force = false}) async => true;
}

class _StaticTodos extends HomeworkTodosNotifier {
  _StaticTodos(this._items);
  final List<HomeworkItem> _items;
  @override
  Future<List<HomeworkItem>> build() async => _items;

  @override
  Future<void> ensureFresh({
    EnsureFreshReason reason = EnsureFreshReason.appear,
  }) async {}
}

class _StaticOverview extends HomeworkOverviewNotifier {
  _StaticOverview(this._items);
  final List<HomeworkItem> _items;
  @override
  Future<HomeworkOverview> build() async => HomeworkOverview(_items);

  @override
  Future<bool> ensureFresh({bool force = false}) async => true;
}

class _PreviewGrades extends GradeNotifier {
  @override
  Future<GradeSnapshot> build() async => GradeSnapshot(
    at: DateTime(2026, 11, 20, 10, 15),
    term: '20261',
    records: [
      GradeRecord({
        'WID': 'g1',
        'KCM': '软件工程与系统架构',
        'KCLBDM_DISPLAY': '专业核心课',
        'XNXQDM': '2026-2027-1',
        'XF': 3.5,
        'JDF': 4.0,
        'ZCJ': 95,
      }),
      GradeRecord({
        'WID': 'g2',
        'KCM': '机器学习基础',
        'KCLBDM_DISPLAY': '专业核心课',
        'XNXQDM': '2026-2027-1',
        'XF': 3.0,
        'JDF': 4.0,
        'ZCJ': 93,
      }),
      GradeRecord({
        'WID': 'g3',
        'KCM': '分布式系统原理',
        'KCLBDM_DISPLAY': '专业方向课',
        'XNXQDM': '2026-2027-1',
        'XF': 3.0,
        'JDF': 3.7,
        'ZCJ': 89,
      }),
      GradeRecord({
        'WID': 'g4',
        'KCM': '计算机网络',
        'KCLBDM_DISPLAY': '专业核心课',
        'XNXQDM': '2025-2026-2',
        'XF': 3.5,
        'JDF': 4.0,
        'ZCJ': 94,
      }),
      GradeRecord({
        'WID': 'g5',
        'KCM': '操作系统原理',
        'KCLBDM_DISPLAY': '专业核心课',
        'XNXQDM': '2025-2026-2',
        'XF': 4.0,
        'JDF': 3.7,
        'ZCJ': 88,
      }),
      GradeRecord({
        'WID': 'g6',
        'KCM': '数据库系统概念',
        'KCLBDM_DISPLAY': '专业核心课',
        'XNXQDM': '2025-2026-2',
        'XF': 3.0,
        'JDF': 4.0,
        'ZCJ': 92,
      }),
      GradeRecord({
        'WID': 'g7',
        'KCM': '算法设计与分析',
        'KCLBDM_DISPLAY': '学科基础课',
        'XNXQDM': '2025-2026-1',
        'XF': 3.0,
        'JDF': 4.0,
        'ZCJ': 96,
      }),
      GradeRecord({
        'WID': 'g8',
        'KCM': '海洋文化与厦门大学历史',
        'KCLBDM_DISPLAY': '通识教育课程',
        'XNXQDM': '2025-2026-1',
        'XF': 2.0,
        'JDF': 3.3,
        'ZCJ': 84,
      }),
    ],
  );
}

final _todayNow = DateTime(2026, 11, 20, 10, 30);

final _todaySchedule = AcademicSchedule(
  term: '20261',
  monday: DateTime(2026, 9, 7),
  fetchedAt: _todayNow,
  rows: const [
    AcademicCourseRow(
      courseId: 'c1',
      courseName: '软件工程与系统架构',
      room: '海韵教学楼 204',
      weekday: 5,
      firstPeriod: 3,
      lastPeriod: 4,
      startMinute: 10 * 60 + 10,
      endMinute: 11 * 60 + 50,
      weeks: {11},
    ),
    AcademicCourseRow(
      courseId: 'c2',
      courseName: '分布式系统原理',
      room: '坤銮楼 A206',
      weekday: 5,
      firstPeriod: 7,
      lastPeriod: 8,
      startMinute: 16 * 60 + 40,
      endMinute: 18 * 60 + 20,
      weeks: {11},
    ),
    AcademicCourseRow(
      courseId: 'c3',
      courseName: '高级人工智能',
      room: '学武楼 C201',
      weekday: 5,
      firstPeriod: 9,
      lastPeriod: 11,
      startMinute: 19 * 60 + 10,
      endMinute: 21 * 60 + 45,
      weeks: {11},
    ),
  ],
);

final _todayHomework = [
  HomeworkItem(
    id: 101,
    courseId: 1,
    title: '体系结构设计报告',
    courseName: '软件工程与系统架构',
    dueAt: DateTime(2026, 11, 20, 23, 59),
  ),
  HomeworkItem(
    id: 102,
    courseId: 2,
    title: '实验二：分类模型与评估',
    courseName: '机器学习基础',
    dueAt: DateTime(2026, 11, 22, 23, 59),
  ),
];

final _upcomingExams = [
  AgendaItem(
    id: 'exam:1',
    title: '分布式系统原理',
    subtitle: '期末考试 闭卷',
    location: '海韵教学楼 302 18号座',
    startAt: DateTime(2026, 11, 22, 9, 0),
    endAt: DateTime(2026, 11, 22, 11, 0),
    kind: AgendaItemKind.exam,
    urgent: true,
  ),
];

const _previewCampusCard = CampusCardInfo(
  account: '20260001',
  cardName: '本科生校园卡',
  balanceCents: 12860,
  unsettledCents: 0,
  electricityCents: 4250,
  expiryDate: '20280630',
  createdDate: '20240901',
  lost: false,
  frozen: false,
  studentNo: '24320242200001',
);

final _previewElectricity = <CardElectricRoomKind, ElectricReading>{
  CardElectricRoomKind.personal: ElectricReading(
    room: const CardElectricRoom(
      application: CardChoice('1', '宿舍电费'),
      area: CardChoice('siming', '思明校区'),
      building: CardChoice('hy5', '海韵学生公寓 5 号楼'),
      id: '502',
      name: '502 室',
    ),
    balance: 48.20,
    kwh: 86.4,
    checkedAt: _todayNow,
    dailyUsage: const [
      ElectricDailyUsage(date: '2026-11-17', kwh: 5.8, costYuan: 3.24),
      ElectricDailyUsage(date: '2026-11-18', kwh: 6.4, costYuan: 3.57),
      ElectricDailyUsage(date: '2026-11-19', kwh: 6.1, costYuan: 3.40),
    ],
  ),
};

AcademicSchedule _currentWeekTimetable(DateTime now) {
  final monday = DateTime(now.year, now.month, now.day - (now.weekday - 1));
  final semesterStart = monday.subtract(const Duration(days: 7 * 10));
  const week = {11};
  return AcademicSchedule(
    term: '20261',
    monday: semesterStart,
    fetchedAt: now,
    rows: const [
      AcademicCourseRow(
        courseId: 't1',
        courseName: '软件工程与系统架构',
        room: '海韵教学楼 204',
        weekday: 1,
        firstPeriod: 1,
        lastPeriod: 2,
        startMinute: 8 * 60,
        endMinute: 9 * 60 + 40,
        weeks: week,
      ),
      AcademicCourseRow(
        courseId: 't2',
        courseName: '机器学习基础',
        room: '海韵实验楼 305',
        weekday: 1,
        firstPeriod: 5,
        lastPeriod: 6,
        startMinute: 14 * 60 + 30,
        endMinute: 16 * 60 + 10,
        weeks: week,
      ),
      AcademicCourseRow(
        courseId: 't3',
        courseName: '分布式系统原理',
        room: '坤銮楼 A206',
        weekday: 2,
        firstPeriod: 3,
        lastPeriod: 4,
        startMinute: 10 * 60 + 10,
        endMinute: 11 * 60 + 50,
        weeks: week,
      ),
      AcademicCourseRow(
        courseId: 't4',
        courseName: '计算机网络',
        room: '集美二 102',
        weekday: 2,
        firstPeriod: 7,
        lastPeriod: 8,
        startMinute: 16 * 60 + 40,
        endMinute: 18 * 60 + 20,
        weeks: week,
      ),
      AcademicCourseRow(
        courseId: 't5',
        courseName: '操作系统原理',
        room: '海韵教学楼 106',
        weekday: 3,
        firstPeriod: 1,
        lastPeriod: 2,
        startMinute: 8 * 60,
        endMinute: 9 * 60 + 40,
        weeks: week,
      ),
      AcademicCourseRow(
        courseId: 't6',
        courseName: '数据库系统概念',
        room: '学武楼 B302',
        weekday: 3,
        firstPeriod: 5,
        lastPeriod: 6,
        startMinute: 14 * 60 + 30,
        endMinute: 16 * 60 + 10,
        weeks: week,
      ),
      AcademicCourseRow(
        courseId: 't7',
        courseName: '算法设计与分析',
        room: '海韵教学楼 308',
        weekday: 4,
        firstPeriod: 3,
        lastPeriod: 4,
        startMinute: 10 * 60 + 10,
        endMinute: 11 * 60 + 50,
        weeks: week,
      ),
      AcademicCourseRow(
        courseId: 't8',
        courseName: '高级人工智能',
        room: '学武楼 C201',
        weekday: 4,
        firstPeriod: 9,
        lastPeriod: 10,
        startMinute: 19 * 60 + 10,
        endMinute: 20 * 60 + 50,
        weeks: week,
      ),
      AcademicCourseRow(
        courseId: 't9',
        courseName: '软件工程与系统架构',
        room: '海韵教学楼 204',
        weekday: 5,
        firstPeriod: 3,
        lastPeriod: 4,
        startMinute: 10 * 60 + 10,
        endMinute: 11 * 60 + 50,
        weeks: week,
      ),
      AcademicCourseRow(
        courseId: 't10',
        courseName: '分布式系统原理',
        room: '坤銮楼 A206',
        weekday: 5,
        firstPeriod: 7,
        lastPeriod: 8,
        startMinute: 16 * 60 + 40,
        endMinute: 18 * 60 + 20,
        weeks: week,
      ),
      AcademicCourseRow(
        courseId: 't11',
        courseName: '人工智能前沿实践',
        room: '海韵实验楼 402',
        weekday: 6,
        firstPeriod: 5,
        lastPeriod: 6,
        startMinute: 14 * 60 + 30,
        endMinute: 16 * 60 + 10,
        weeks: week,
      ),
    ],
  );
}

List<Override> _baseOverrides({
  required UpdateTarget target,
  DateTime? nowOverride,
  AcademicSchedule? scheduleOverride,
}) {
  final effectiveNow = nowOverride ?? _todayNow;
  final effectiveSchedule = scheduleOverride ?? _todaySchedule;
  final update = AppUpdateController(
    service: FakeUpdateService(),
    package: () async => PackageInfo(
      appName: 'xmu_hub',
      packageName: 'io.github.midiaug.xmu_hub',
      version: '0.4.0',
      buildNumber: '12',
    ),
    target: target,
  );
  return [
    secureStoreProvider.overrideWithValue(SecureStore.memory()),
    authControllerProvider.overrideWith((ref) => _PreviewAuth()),
    assistControllerProvider.overrideWith(
      (ref) => AssistController(
        ref,
        bootstrap: false,
        initial: const AssistUiState(ready: true, identities: []),
      ),
    ),
    appUpdateControllerProvider.overrideWith((ref) => update),
    activeRollcallsProvider.overrideWith(_PreviewRollcalls.new),
    activeRollcallClockProvider.overrideWithValue(() => effectiveNow),
    campusCachedDataProvider.overrideWith(
      (ref) async => CampusCachedData(
        schedule: effectiveSchedule,
        homeworkCoverage: HomeworkCacheCoverage.complete,
        homework: _todayHomework,
      ),
    ),
    campusNowProvider.overrideWithValue(() => effectiveNow),
    campusClockProvider.overrideWith((ref) => Stream.value(effectiveNow)),
    agendaItemsProvider.overrideWith((ref) async => _upcomingExams),
    homeworkTodosProvider.overrideWith(_PreviewTodos.new),
    homeworkOverviewProvider.overrideWith(_PreviewOverview.new),
    homeworkClockProvider.overrideWithValue(() => effectiveNow),
    currentTeachingCoursesProvider.overrideWith((ref) async => const []),
    homeworkSubmissionProvider.overrideWith(
      (ref, item) async => const HomeworkSubmissionState(
        submission: HomeworkSubmission.unsubmitted,
        grading: HomeworkGrading.pending,
      ),
    ),
    campusCardCachedInfoProvider.overrideWith((ref) async => _previewCampusCard),
    cachedElectricityProvider.overrideWith((ref) async => _previewElectricity),
    gradeSnapshotProvider.overrideWith(_PreviewGrades.new),
    academicTimetableProvider(1).overrideWith(
      (ref) async => AcademicTimetableState(schedule: effectiveSchedule),
    ),
    academicCachedScheduleProvider(1).overrideWith(
      (ref) async => effectiveSchedule,
    ),
    semesterInfoProvider(1).overrideWith(
      (ref) async =>
          SemesterInfo(term: '20261', start: effectiveSchedule.monday),
    ),
  ];
}

Future<void> _captureIfRequested(
  WidgetTester tester,
  GlobalKey key,
  String filename, {
  double pixelRatio = 2.0,
}) async {
  if (Platform.environment['CAPTURE_README'] != '1') return;
  await tester.runAsync(() async {
    final boundary =
        key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
    final image = await boundary.toImage(pixelRatio: pixelRatio);
    final png = await image.toByteData(format: ui.ImageByteFormat.png);
    final directory = await Directory(
      'assets/screenshots',
    ).create(recursive: true);
    await File(
      '${directory.path}/$filename',
    ).writeAsBytes(png!.buffer.asUint8List());
    image.dispose();
  });
}

class _ReadmeCaptureBinding extends AutomatedTestWidgetsFlutterBinding {
  @override
  bool get disableShadows => false;
}

Future<void> _loadReadmeCaptureFonts() async {
  await loadDesktopPreviewFonts();
  if (Platform.environment['CAPTURE_README'] != '1') return;
  final msyhPaths = const [
    'C:/Windows/Fonts/msyh.ttc',
    'C:/Windows/Fonts/msyhbd.ttc',
  ].where((p) => File(p).existsSync()).toList();
  for (final family in const [
    'FlutterTest',
    'Ahem',
    'Roboto',
    'Segoe UI',
    'Microsoft YaHei UI',
    'Noto Sans CJK SC',
    'PingFang SC',
    'Helvetica Neue',
  ]) {
    final loader = FontLoader(family);
    for (final path in msyhPaths) {
      loader.addFont(File(path).readAsBytes().then(ByteData.sublistView));
    }
    await loader.load();
  }
}

ThemeData _previewTheme(TargetPlatform platform) {
  final base = AppTheme.light().copyWith(platform: platform);
  if (Platform.environment['CAPTURE_README'] != '1') return base;
  const family = 'Microsoft YaHei UI';
  ButtonStyle? applyFont(ButtonStyle? style) => style?.copyWith(
    textStyle: WidgetStatePropertyAll(
      (style.textStyle?.resolve({}) ?? const TextStyle()).copyWith(
        fontFamily: family,
      ),
    ),
  );
  return base.copyWith(
    textTheme: base.textTheme.apply(fontFamily: family),
    primaryTextTheme: base.primaryTextTheme.apply(fontFamily: family),
    filledButtonTheme: FilledButtonThemeData(
      style: applyFont(base.filledButtonTheme.style),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: applyFont(base.outlinedButtonTheme.style),
    ),
    textButtonTheme: TextButtonThemeData(
      style: applyFont(base.textButtonTheme.style),
    ),
  );
}

Future<void> _runWithCaptureFonts(Future<void> Function() body) async {
  final capturing = Platform.environment['CAPTURE_README'] == '1';
  if (capturing) {
    debugDefaultTargetPlatformOverride = TargetPlatform.windows;
  }
  try {
    await body();
  } finally {
    if (capturing) {
      debugDefaultTargetPlatformOverride = null;
    }
  }
}

void main() {
  if (Platform.environment['CAPTURE_README'] == '1') {
    _ReadmeCaptureBinding();
  }
  setUpAll(_loadReadmeCaptureFonts);

  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets('README light preview: windows-today and windows-tools', (
    tester,
  ) => _runWithCaptureFonts(() async {
    tester.view.physicalSize = const Size(1200, 780);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final key = GlobalKey();
    await tester.pumpWidget(
      ProviderScope(
        overrides: _baseOverrides(target: UpdateTarget.windows),
        child: RepaintBoundary(
          key: key,
          child: MaterialApp(
            debugShowCheckedModeBanner: false,
            theme: _previewTheme(TargetPlatform.windows),
            home: const AdaptiveShell(),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('today-wide-layout')), findsOneWidget);
    expect(find.text('正在上课'), findsOneWidget);
    expect(find.text('软件工程与系统架构'), findsWidgets);
    expect(find.text('雷达签到'), findsOneWidget);
    expect(find.text('体系结构设计报告'), findsOneWidget);
    expect(find.text('近期考试'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await _captureIfRequested(tester, key, 'windows-today.png');

    await tester.tap(
      find.descendant(of: find.byType(AppSidebar), matching: find.text('校园')),
    );
    await tester.pumpAndSettle();

    expect(find.text('校园卡余额'), findsOneWidget);
    expect(find.text('¥128.60'), findsOneWidget);
    expect(find.text('宿舍电费'), findsWidgets);
    expect(tester.takeException(), isNull);
    await _captureIfRequested(tester, key, 'windows-tools.png');

    await tester.pumpWidget(const SizedBox.shrink());
  }));

  testWidgets(
    'README light preview: windows-gpa',
    (tester) => _runWithCaptureFonts(() async {
    tester.view.physicalSize = const Size(1200, 780);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final key = GlobalKey();
    await tester.pumpWidget(
      ProviderScope(
        overrides: _baseOverrides(target: UpdateTarget.windows),
        child: RepaintBoundary(
          key: key,
          child: MaterialApp(
            debugShowCheckedModeBanner: false,
            theme: _previewTheme(TargetPlatform.windows),
            home: ShellTabScope(
              current: AppDestination.study,
              hasGlobalIdentityControl: true,
              retapEpoch: 0,
              retapDestination: null,
              child: Builder(
                builder: (context) {
                  final p = AppPalette.of(context);
                  return Scaffold(
                    backgroundColor: p.pageBackground(context),
                    body: Column(
                      children: [
                        const AppTitleBar(title: kAppDisplayName),
                        Expanded(
                          child: Row(
                            children: [
                              AppSidebar(
                                current: AppDestination.study,
                                onSelect: (_) {},
                                onSearch: () {},
                                userLabel: '林同学',
                                hasUpdate: false,
                              ),
                              const Expanded(
                                child: ClipRRect(
                                  borderRadius: BorderRadius.only(
                                    topLeft: Radius.circular(16),
                                  ),
                                  child: PageScaffold(
                                    title: 'GPA 计算器',
                                    child: GpaPage(embedded: true),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  );
                },
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.textContaining('GPA'), findsWidgets);
    expect(find.text('软件工程与系统架构'), findsOneWidget);
    expect(find.text('机器学习基础'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await _captureIfRequested(tester, key, 'windows-gpa.png');

    await tester.pumpWidget(const SizedBox.shrink());
  }));

  testWidgets(
    'README light preview: android-today',
    (tester) => _runWithCaptureFonts(() async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    tester.view.padding = const FakeViewPadding(top: 28, bottom: 24);
    tester.view.viewPadding = const FakeViewPadding(top: 28, bottom: 24);
    addTearDown(tester.view.resetPadding);
    addTearDown(tester.view.resetViewPadding);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final key = GlobalKey();
    await tester.pumpWidget(
      ProviderScope(
        overrides: _baseOverrides(target: UpdateTarget.android),
        child: RepaintBoundary(
          key: key,
          child: MaterialApp(
            debugShowCheckedModeBanner: false,
            theme: _previewTheme(TargetPlatform.android),
            home: ShellTabScope(
              current: AppDestination.today,
              hasGlobalIdentityControl: false,
              retapEpoch: 0,
              retapDestination: null,
              child: Scaffold(
                extendBody: true,
                body: const TodayHomePage(),
                bottomNavigationBar: AppMobileNav(
                  current: AppDestination.today,
                  onSelect: (_) {},
                  homeworkCount: 2,
                  onSearch: () {},
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('today-compact-layout')), findsOneWidget);
    expect(find.text('11月20日'), findsOneWidget);
    expect(find.text('正在上课'), findsOneWidget);
    expect(find.text('雷达签到'), findsOneWidget);
    expect(find.text('体系结构设计报告'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await _captureIfRequested(tester, key, 'android-today.png');

    await tester.pumpWidget(const SizedBox.shrink());
  }));

  testWidgets(
    'README light preview: android-homework',
    (tester) => _runWithCaptureFonts(() async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    tester.view.padding = const FakeViewPadding(top: 28, bottom: 24);
    tester.view.viewPadding = const FakeViewPadding(top: 28, bottom: 24);
    addTearDown(tester.view.resetPadding);
    addTearDown(tester.view.resetViewPadding);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final now = DateTime.now();
    final hwItems = [
      HomeworkItem(
        id: 1,
        courseId: 7,
        title: '实验二：分类模型与评估',
        courseName: '机器学习基础',
        dueAt: DateTime(now.year, now.month, now.day + 1, 23, 59),
      ),
      HomeworkItem(
        id: 2,
        courseId: 8,
        title: '软件需求与体系结构报告',
        courseName: '软件工程与系统架构',
        dueAt: DateTime(now.year, now.month, now.day + 3, 23, 59),
      ),
      HomeworkItem(
        id: 3,
        courseId: 7,
        title: '实验一：数据预处理与特征工程',
        courseName: '机器学习基础',
        closed: true,
        dueAt: DateTime(now.year, now.month, now.day - 3, 23, 59),
      ),
    ];

    final key = GlobalKey();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          ..._baseOverrides(target: UpdateTarget.android, nowOverride: now),
          homeworkTodosProvider.overrideWith(() => _StaticTodos(hwItems)),
          homeworkOverviewProvider.overrideWith(() => _StaticOverview(hwItems)),
          homeworkSubmissionProvider.overrideWith(
            (ref, item) async => HomeworkSubmissionState(
              submission: item.activityId == 1
                  ? HomeworkSubmission.unsubmitted
                  : HomeworkSubmission.submitted,
              grading: item.activityId == 3
                  ? HomeworkGrading.graded
                  : HomeworkGrading.pending,
              score: item.activityId == 3 ? 92 : null,
            ),
          ),
        ],
        child: RepaintBoundary(
          key: key,
          child: MaterialApp(
            debugShowCheckedModeBanner: false,
            theme: _previewTheme(TargetPlatform.android),
            home: Scaffold(
              extendBody: true,
              body: const HomeworkHubPage(),
              bottomNavigationBar: AppMobileNav(
                current: AppDestination.study,
                onSelect: (_) {},
                homeworkCount: 2,
                onSearch: () {},
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('实验二：分类模型与评估'), findsOneWidget);
    expect(find.text('进行中 2'), findsOneWidget);
    expect(
      tester.getTopLeft(find.text('全部 3')).dy,
      greaterThanOrEqualTo(28),
    );
    expect(tester.takeException(), isNull);
    await _captureIfRequested(tester, key, 'android-homework.png');

    await tester.pumpWidget(const SizedBox.shrink());
  }));

  testWidgets(
    'README light preview: android-timetable',
    (tester) => _runWithCaptureFonts(() async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    tester.view.padding = const FakeViewPadding(top: 28, bottom: 24);
    tester.view.viewPadding = const FakeViewPadding(top: 28, bottom: 24);
    addTearDown(tester.view.resetPadding);
    addTearDown(tester.view.resetViewPadding);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final now = DateTime.now();
    final schedule = _currentWeekTimetable(now);
    final key = GlobalKey();
    await tester.pumpWidget(
      ProviderScope(
        overrides: _baseOverrides(
          target: UpdateTarget.android,
          nowOverride: now,
          scheduleOverride: schedule,
        ),
        child: RepaintBoundary(
          key: key,
          child: MaterialApp(
            debugShowCheckedModeBanner: false,
            theme: _previewTheme(TargetPlatform.android),
            home: const CoursesPage(),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('课表'), findsOneWidget);
    expect(find.byType(TimetableGridView), findsOneWidget);
    expect(tester.takeException(), isNull);
    await _captureIfRequested(tester, key, 'android-timetable.png');

    await tester.pumpWidget(const SizedBox.shrink());
  }));
}
