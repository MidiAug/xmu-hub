import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:xmu_hub/app/chrome.dart';
import 'package:xmu_hub/core/theme/app_theme.dart';
import 'package:xmu_hub/core/theme/app_tokens.dart';
import 'package:xmu_hub/features/agenda/agenda_models.dart';
import 'package:xmu_hub/features/campus/campus_summary.dart';
import 'package:xmu_hub/features/campus/campus_summary_providers.dart';
import 'package:xmu_hub/features/campus/today_copywriting.dart';
import 'package:xmu_hub/features/campus/today_home_page.dart';
import 'package:xmu_hub/features/campus/today_shortcuts.dart';
import 'package:xmu_hub/features/campus/today_shortcuts_editor_sheet.dart';
import 'package:xmu_hub/features/homework/homework_cache.dart';
import 'package:xmu_hub/features/homework/homework_models.dart';
import 'package:xmu_hub/features/rollcall/rollcall_models.dart';
import 'package:xmu_hub/features/schedule/academic_schedule.dart';

AcademicSchedule _sampleSchedule() => AcademicSchedule(
  term: '20261',
  monday: DateTime(2026, 9, 7),
  fetchedAt: DateTime(2026, 11, 20),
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

Future<void> _pumpToday(
  WidgetTester tester, {
  required Widget child,
  Size size = const Size(1120, 780),
  bool dark = false,
  TargetPlatform? platform,
  bool settle = true,
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  final effectivePlatform =
      platform ?? (size.width < 600 ? TargetPlatform.iOS : TargetPlatform.windows);
  await tester.pumpWidget(
    RepaintBoundary(
      key: const ValueKey('today-capture-root'),
      child: MaterialApp(
        theme: (dark ? AppTheme.dark() : AppTheme.light()).copyWith(
          platform: effectivePlatform,
        ),
        home: AppDensityScope(child: child),
      ),
    ),
  );
  if (settle) {
    await tester.pumpAndSettle();
  } else {
    await tester.pump();
  }
}

void main() {
  group('TodayHomeView layout and themes', () {
    for (final dark in [false, true]) {
      for (final width in [390.0, 1120.0]) {
        testWidgets(
          'renders cleanly in dark=$dark width=$width without overflow',
          (tester) async {
            final now = DateTime(2026, 11, 20, 10, 30);
            await _pumpToday(
              tester,
              size: Size(width, 844),
              dark: dark,
              child: TodayHomeView(
                data: CampusCachedData(
                  schedule: _sampleSchedule(),
                  homeworkCoverage: HomeworkCacheCoverage.complete,
                  homework: [
                    HomeworkItem(
                      id: 101,
                      title: '体系结构设计报告',
                      courseName: '软件工程与系统架构',
                      dueAt: DateTime(2026, 11, 20, 23, 59),
                    ),
                  ],
                ),
                now: now,
                upcomingExams: [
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
                ],
                accountName: '林同学',
                onTimetable: () {},
                onHomework: () {},
                onOpenHomework: (_) {},
                onAgenda: () {},
                onRollcall: () {},
                onClassrooms: () {},
                onCampusMap: () {},
                onSearch: () {},
              ),
            );

            expect(
              find.byKey(
                ValueKey(
                  width >= 840 ? 'today-wide-layout' : 'today-compact-layout',
                ),
              ),
              findsOneWidget,
            );
            expect(find.text('正在上课'), findsOneWidget);
            expect(find.text('今日课程'), findsNothing);
            if (width < 600) {
              expect(find.text('11月20日'), findsOneWidget);
              expect(find.text('周五  第11周'), findsOneWidget);
              expect(find.text('今日'), findsNothing);
              expect(find.byType(AppSettingsActionButton), findsNothing);
            } else {
              expect(find.text('11月20日 周五  第11周'), findsOneWidget);
            }
            expect(
              find.ancestor(
                of: find.byKey(const ValueKey('today-quick-actions')),
                matching: find.byType(Panel),
              ),
              findsNothing,
            );
            expect(find.text('软件工程与系统架构'), findsWidgets);
            expect(find.text('海韵教学楼 204'), findsOneWidget);
            expect(find.text('体系结构设计报告'), findsOneWidget);
            expect(find.text('近期考试'), findsOneWidget);
            expect(tester.takeException(), isNull);
            if (Platform.environment['CAPTURE_TODAY_UI'] == '1' && width < 600) {
              await tester.runAsync(() async {
                final boundary =
                    tester.renderObject(
                          find.byKey(const ValueKey('today-capture-root')),
                        )
                        as RenderRepaintBoundary;
                final image = await boundary.toImage();
                final bytes = await image.toByteData(
                  format: ui.ImageByteFormat.png,
                );
                await Directory('build/today-preview').create(recursive: true);
                await File(
                  'build/today-preview/mobile-${dark ? 'dark' : 'light'}.png',
                ).writeAsBytes(bytes!.buffer.asUint8List());
                image.dispose();
              });
            }
          },
        );
      }
    }
    testWidgets('hides mobile settings gear even when onSettings is passed', (
      tester,
    ) async {
      await _pumpToday(
        tester,
        size: const Size(390, 844),
        child: TodayHomeView(
          data: CampusCachedData(schedule: _sampleSchedule()),
          now: DateTime(2026, 11, 20, 10, 30),
          onSettings: () {},
          hasUpdate: true,
          onTimetable: () {},
          onHomework: () {},
          onOpenHomework: (_) {},
        ),
      );

      expect(find.byType(AppSettingsActionButton), findsNothing);
      expect(find.text('今日'), findsNothing);
      expect(find.text('11月20日'), findsOneWidget);
      expect(find.text('周五  第11周'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });

  group('TodayHomeView signed-out state', () {
    testWidgets('shows sign-in hero and triggers callback', (tester) async {
      var signInTaps = 0;
      var classroomTaps = 0;
      await _pumpToday(
        tester,
        size: const Size(390, 844),
        child: TodayHomeView(
          data: const CampusCachedData(),
          now: DateTime(2026, 11, 20, 9, 0),
          signedIn: false,
          onSignIn: () => signInTaps++,
          onTimetable: () {},
          onHomework: () {},
          onOpenHomework: (_) {},
          onClassrooms: () => classroomTaps++,
        ),
      );

      expect(find.byKey(const ValueKey('today-signed-out')), findsOneWidget);
      expect(find.text('登录厦大账号，开启今日概览'), findsOneWidget);
      expect(find.byKey(const ValueKey('today-homework-card')), findsNothing);
      expect(find.byKey(const ValueKey('today-action-rollcall')), findsOneWidget);
      expect(
        find.byKey(const ValueKey('today-action-classrooms')),
        findsOneWidget,
      );
      expect(find.text('全局搜索'), findsNothing);

      await tester.tap(find.byKey(const ValueKey('today-sign-in-button')));
      await tester.pumpAndSettle();
      expect(signInTaps, 1);

      await tester.tap(find.byKey(const ValueKey('today-action-classrooms')));
      await tester.pumpAndSettle();
      expect(classroomTaps, 1);
      expect(tester.takeException(), isNull);
    });
  });

  group('TodayHomeView class hero states', () {
    testWidgets('shows active class and secondary next class', (tester) async {
      await _pumpToday(
        tester,
        child: TodayHomeView(
          data: CampusCachedData(schedule: _sampleSchedule()),
          now: DateTime(2026, 11, 20, 10, 40),
          onTimetable: () {},
          onHomework: () {},
          onOpenHomework: (_) {},
        ),
      );

      expect(find.text('正在上课'), findsOneWidget);
      expect(find.text('软件工程与系统架构'), findsOneWidget);
      expect(find.text('海韵教学楼 204'), findsOneWidget);
      expect(
        find.byKey(const ValueKey('today-hero-secondary-class')),
        findsOneWidget,
      );
      expect(find.text('分布式系统原理'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('shows next class when before first class', (tester) async {
      await _pumpToday(
        tester,
        child: TodayHomeView(
          data: CampusCachedData(schedule: _sampleSchedule()),
          now: DateTime(2026, 11, 20, 8, 30),
          onTimetable: () {},
          onHomework: () {},
          onOpenHomework: (_) {},
        ),
      );

      expect(find.text('下一节'), findsOneWidget);
      expect(find.text('软件工程与系统架构'), findsOneWidget);
      final heroSurface = tester.widget<DecoratedBox>(
        find
            .descendant(
              of: find.byKey(const ValueKey('today-class-hero')),
              matching: find.byType(DecoratedBox),
            )
            .first,
      );
      expect((heroSurface.decoration as BoxDecoration).gradient, isNotNull);
      expect(
        find.byKey(const ValueKey('today-hero-secondary-class')),
        findsOneWidget,
      );
      expect(find.text('分布式系统原理'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('shows finished-day calm state after last class', (
      tester,
    ) async {
      final now = DateTime(2026, 11, 20, 22, 0);
      final expected = resolveTodayCalmCopy(
        now: now,
        schedule: _sampleSchedule(),
        summary: const CampusCourseSummary(hasCoursesToday: true),
      );
      await _pumpToday(
        tester,
        child: TodayHomeView(
          data: CampusCachedData(schedule: _sampleSchedule()),
          now: now,
          onTimetable: () {},
          onHomework: () {},
          onOpenHomework: (_) {},
        ),
      );

      expect(find.text(expected.title), findsOneWidget);
      expect(find.text(expected.subtitle), findsOneWidget);
      expect(find.text('今日课程'), findsNothing);
      expect(
        find.byKey(const ValueKey('today-hero-secondary-class')),
        findsNothing,
      );
      expect(tester.takeException(), isNull);
    });

    testWidgets('shows weekend calm state on empty Saturday', (tester) async {
      // Saturday in week 11 has no rows in _sampleSchedule.
      final now = DateTime(2026, 11, 21, 10, 0);
      final expected = resolveTodayCalmCopy(
        now: now,
        schedule: _sampleSchedule(),
        summary: const CampusCourseSummary(),
      );
      await _pumpToday(
        tester,
        child: TodayHomeView(
          data: CampusCachedData(schedule: _sampleSchedule()),
          now: now,
          onTimetable: () {},
          onHomework: () {},
          onOpenHomework: (_) {},
        ),
      );

      expect(expected.scenario, TodayCalmScenario.weekendNoClass);
      expect(find.text(expected.title), findsOneWidget);
      expect(find.text(expected.subtitle), findsOneWidget);
      expect(find.text('今日课程'), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('shows syncing vs missing schedule states', (tester) async {
      await _pumpToday(
        tester,
        child: TodayHomeView(
          data: const CampusCachedData(),
          now: DateTime(2026, 11, 20, 10, 0),
          scheduleSyncing: true,
          onTimetable: () {},
          onHomework: () {},
          onOpenHomework: (_) {},
        ),
      );
      expect(find.text('正在更新课表…'), findsOneWidget);

      await _pumpToday(
        tester,
        child: TodayHomeView(
          data: const CampusCachedData(),
          now: DateTime(2026, 11, 20, 10, 0),
          scheduleSyncing: false,
          onTimetable: () {},
          onHomework: () {},
          onOpenHomework: (_) {},
        ),
      );
      expect(find.text('尚未同步教务课表'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });

  group('TodayHomeView trustworthy homework coverage and collapse states', () {
    final now = DateTime(2026, 11, 20, 12, 0);

    testWidgets('collapses empty homework and exams into single all-clear strip', (
      tester,
    ) async {
      var homeworkTaps = 0;
      var agendaTaps = 0;
      await _pumpToday(
        tester,
        size: const Size(390, 844),
        child: TodayHomeView(
          data: const CampusCachedData(
            homeworkCoverage: HomeworkCacheCoverage.complete,
            homeworkCachedCourses: 5,
            homeworkTotalCourses: 5,
          ),
          now: now,
          upcomingExams: const [],
          onTimetable: () {},
          onHomework: () => homeworkTaps++,
          onOpenHomework: (_) {},
          onAgenda: () => agendaTaps++,
        ),
      );

      expect(find.byKey(const ValueKey('today-all-clear')), findsOneWidget);
      expect(find.text('近期无未交作业与考试'), findsOneWidget);
      expect(find.byKey(const ValueKey('today-homework-card')), findsNothing);
      expect(find.byKey(const ValueKey('today-exams-card')), findsNothing);

      await tester.tap(find.byKey(const ValueKey('today-open-homework')));
      await tester.tap(find.byKey(const ValueKey('today-open-agenda')));
      await tester.pumpAndSettle();
      expect(homeworkTaps, 1);
      expect(agendaTaps, 1);
      expect(tester.takeException(), isNull);
    });

    testWidgets('unknown + empty collapses truthfully without claiming all clear', (
      tester,
    ) async {
      await _pumpToday(
        tester,
        child: TodayHomeView(
          data: const CampusCachedData(
            homeworkCoverage: HomeworkCacheCoverage.unknown,
          ),
          now: now,
          onTimetable: () {},
          onHomework: () {},
          onOpenHomework: (_) {},
        ),
      );
      expect(find.byKey(const ValueKey('today-all-clear')), findsOneWidget);
      expect(find.text('前往同步作业，近期暂无考试'), findsOneWidget);
      expect(find.text('近期无未交作业与考试'), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('partial + empty collapses truthfully without claiming all clear', (
      tester,
    ) async {
      await _pumpToday(
        tester,
        child: TodayHomeView(
          data: const CampusCachedData(
            homeworkCoverage: HomeworkCacheCoverage.partial,
            homeworkCachedCourses: 2,
            homeworkTotalCourses: 6,
          ),
          now: now,
          onTimetable: () {},
          onHomework: () {},
          onOpenHomework: (_) {},
        ),
      );
      expect(find.byKey(const ValueKey('today-all-clear')), findsOneWidget);
      expect(find.text('部分课程尚未同步，近期暂无已知考试'), findsOneWidget);
      expect(find.text('近期无未交作业与考试'), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('partial + non-empty renders items and muted sync notice', (
      tester,
    ) async {
      HomeworkItem? tapped;
      await _pumpToday(
        tester,
        child: TodayHomeView(
          data: CampusCachedData(
            homeworkCoverage: HomeworkCacheCoverage.partial,
            homeworkCachedCourses: 2,
            homeworkTotalCourses: 5,
            homework: [
              HomeworkItem(
                id: 7,
                title: '实验三：并发控制',
                courseName: '操作系统',
                dueAt: DateTime(2026, 11, 21, 23, 59),
              ),
              const HomeworkItem(
                id: 8,
                title: '已提交的作业',
                courseName: '操作系统',
                status: 'submitted',
              ),
            ],
          ),
          now: now,
          onTimetable: () {},
          onHomework: () {},
          onOpenHomework: (item) => tapped = item,
        ),
      );

      expect(find.byKey(const ValueKey('today-all-clear')), findsNothing);
      expect(find.byKey(const ValueKey('today-homework-card')), findsOneWidget);
      expect(find.text('作业'), findsOneWidget);
      expect(find.byKey(const ValueKey('today-exams-card')), findsNothing);
      expect(find.byKey(const ValueKey('today-exams-empty')), findsOneWidget);
      expect(find.text('实验三：并发控制'), findsOneWidget);
      expect(find.text('已提交的作业'), findsNothing);
      expect(find.text('部分课程尚未同步（已同步 2/5 门）'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('today-homework-item-7')));
      await tester.pumpAndSettle();
      expect(tapped?.id, 7);
      expect(tester.takeException(), isNull);
    });

    testWidgets('exams only shows exam card and minimal homework strip', (
      tester,
    ) async {
      await _pumpToday(
        tester,
        child: TodayHomeView(
          data: const CampusCachedData(
            homeworkCoverage: HomeworkCacheCoverage.complete,
            homeworkCachedCourses: 5,
            homeworkTotalCourses: 5,
          ),
          now: now,
          upcomingExams: [
            AgendaItem(
              id: 'exam:5',
              title: '编译原理',
              subtitle: '期末考试',
              location: '海韵 101',
              startAt: DateTime(2026, 11, 23, 9, 0),
              endAt: DateTime(2026, 11, 23, 11, 0),
              kind: AgendaItemKind.exam,
            ),
          ],
          onTimetable: () {},
          onHomework: () {},
          onOpenHomework: (_) {},
          onAgenda: () {},
        ),
      );

      expect(find.byKey(const ValueKey('today-all-clear')), findsNothing);
      expect(find.byKey(const ValueKey('today-homework-card')), findsNothing);
      expect(find.byKey(const ValueKey('today-homework-empty')), findsOneWidget);
      expect(find.text('暂无未交作业'), findsOneWidget);
      expect(find.byKey(const ValueKey('today-exams-card')), findsOneWidget);
      expect(find.text('编译原理'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });

  group('TodayHomeView upcoming exams and all tap callbacks', () {
    testWidgets('renders exams and triggers every navigation callback', (
      tester,
    ) async {
      var timetableTaps = 0;
      var homeworkTaps = 0;
      var agendaTaps = 0;
      var rollcallTaps = 0;
      var classroomTaps = 0;
      var searchTaps = 0;
      var editTaps = 0;
      HomeworkItem? openedHomework;

      final now = DateTime(2026, 11, 20, 12, 0);
      await _pumpToday(
        tester,
        size: const Size(1120, 900),
        child: TodayHomeView(
          data: CampusCachedData(
            schedule: _sampleSchedule(),
            homeworkCoverage: HomeworkCacheCoverage.complete,
            homework: [
              HomeworkItem(
                id: 42,
                title: '期末综述提纲',
                courseName: '科技论文写作',
                dueAt: DateTime(2026, 11, 20, 20, 0),
              ),
            ],
          ),
          now: now,
          upcomingExams: [
            AgendaItem(
              id: 'exam:99',
              title: '高等数值分析',
              subtitle: '期末考试',
              location: '海韵教学楼 105 12号座',
              startAt: DateTime(2026, 11, 23, 14, 30),
              endAt: DateTime(2026, 11, 23, 16, 30),
              kind: AgendaItemKind.exam,
              urgent: true,
            ),
          ],
          onTimetable: () => timetableTaps++,
          onHomework: () => homeworkTaps++,
          onOpenHomework: (item) => openedHomework = item,
          onAgenda: () => agendaTaps++,
          onRollcall: () => rollcallTaps++,
          onClassrooms: () => classroomTaps++,
          onSearch: () => searchTaps++,
          onEditShortcuts: () => editTaps++,
        ),
      );

      expect(find.text('高等数值分析'), findsOneWidget);
      expect(find.text('海韵教学楼 105 12号座'), findsOneWidget);
      expect(find.text('3天后'), findsOneWidget);
      expect(find.text('课堂签到'), findsOneWidget);
      expect(find.text('空教室'), findsOneWidget);
      expect(find.text('全局搜索'), findsNothing);
      expect(find.byKey(const ValueKey('today-action-search')), findsNothing);

      await tester.tap(find.byKey(const ValueKey('today-open-timetable')));
      await tester.tap(find.byKey(const ValueKey('today-open-homework')));
      await tester.tap(find.byKey(const ValueKey('today-homework-item-42')));
      await tester.tap(find.byKey(const ValueKey('today-open-agenda')));
      await tester.tap(find.byKey(const ValueKey('today-action-rollcall')));
      await tester.tap(find.byKey(const ValueKey('today-action-classrooms')));
      await tester.tap(find.byKey(const ValueKey('today-edit-shortcuts')));
      await tester.tap(find.byKey(const ValueKey('today-header-search')));
      await tester.pumpAndSettle();

      expect(timetableTaps, 1);
      expect(homeworkTaps, 1);
      expect(openedHomework?.id, 42);
      expect(agendaTaps, 1);
      expect(rollcallTaps, 1);
      expect(classroomTaps, 1);
      expect(editTaps, 1);
      expect(searchTaps, 1);
      expect(tester.takeException(), isNull);
    });

    testWidgets('shows minimal empty exams strip when homework exists', (
      tester,
    ) async {
      await _pumpToday(
        tester,
        child: TodayHomeView(
          data: CampusCachedData(
            homeworkCoverage: HomeworkCacheCoverage.complete,
            homework: [
              HomeworkItem(
                id: 50,
                title: '算法作业',
                courseName: '算法设计与分析',
                dueAt: DateTime(2026, 11, 22, 23, 59),
              ),
            ],
          ),
          now: DateTime(2026, 11, 20, 12, 0),
          upcomingExams: const [],
          onTimetable: () {},
          onHomework: () {},
          onOpenHomework: (_) {},
          onAgenda: () {},
        ),
      );

      expect(find.byKey(const ValueKey('today-exams-card')), findsNothing);
      expect(find.byKey(const ValueKey('today-exams-empty')), findsOneWidget);
      expect(find.text('近期暂无考试安排'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });

  group('TodayHomeView editable quick shortcuts', () {
    final samples = <String, List<TodayShortcutId>>{
      '0 items': const [],
      '1 item': const [TodayShortcutId.rollcall],
      '2 items': defaultTodayShortcuts,
      '4 items': const [
        TodayShortcutId.rollcall,
        TodayShortcutId.classrooms,
        TodayShortcutId.campusMap,
        TodayShortcutId.shuttle,
      ],
    };

    for (final entry in samples.entries) {
      for (final dark in [false, true]) {
        testWidgets(
          'renders ${entry.key} cleanly in dark=$dark without overflow',
          (tester) async {
            final opened = <TodayShortcutId>[];
            var editTaps = 0;
            await _pumpToday(
              tester,
              size: const Size(390, 844),
              dark: dark,
              child: TodayHomeView(
                data: CampusCachedData(schedule: _sampleSchedule()),
                now: DateTime(2026, 11, 20, 10, 30),
                shortcuts: entry.value,
                onTimetable: () {},
                onHomework: () {},
                onOpenHomework: (_) {},
                onOpenShortcut: opened.add,
                onEditShortcuts: () => editTaps++,
              ),
            );

            expect(find.text('快捷入口'), findsOneWidget);
            expect(
              find.byKey(const ValueKey('today-edit-shortcuts')),
              findsOneWidget,
            );
            expect(
              find.descendant(
                of: find.byKey(const ValueKey('today-quick-actions')),
                matching: find.text('全局搜索'),
              ),
              findsNothing,
            );

            if (entry.value.isEmpty) {
              expect(find.text('暂未添加快捷入口'), findsOneWidget);
              await tester.ensureVisible(
                find.byKey(const ValueKey('today-add-shortcuts')),
              );
              await tester.tap(
                find.byKey(const ValueKey('today-add-shortcuts')),
              );
              await tester.pumpAndSettle();
              expect(editTaps, 1);
            } else {
              for (final id in entry.value) {
                final def = todayShortcutDefOf(id);
                expect(find.byKey(ValueKey(def.actionKey)), findsOneWidget);
              }
              final firstDef = todayShortcutDefOf(entry.value.first);
              await tester.ensureVisible(
                find.byKey(ValueKey(firstDef.actionKey)),
              );
              await tester.tap(find.byKey(ValueKey(firstDef.actionKey)));
              await tester.pumpAndSettle();
              expect(opened, [entry.value.first]);
            }

            expect(tester.takeException(), isNull);
          },
        );
      }
    }
  });

  group('TodayShortcutsController persistence and mutations', () {
    setUp(() {
      SharedPreferences.setMockInitialValues(<String, Object>{});
    });

    test('defaults to rollcall and classrooms, persists toggle/reorder/reset', () async {
      final controller = TodayShortcutsController();
      await controller.ready;
      expect(controller.state, defaultTodayShortcuts);

      await controller.toggle(TodayShortcutId.shuttle);
      expect(controller.state, const [
        TodayShortcutId.rollcall,
        TodayShortcutId.classrooms,
        TodayShortcutId.shuttle,
      ]);

      await controller.reorder(2, 0);
      expect(controller.state, const [
        TodayShortcutId.shuttle,
        TodayShortcutId.rollcall,
        TodayShortcutId.classrooms,
      ]);

      // Reload from SharedPreferences in a fresh controller instance.
      final reloaded = TodayShortcutsController();
      await reloaded.ready;
      expect(reloaded.state, const [
        TodayShortcutId.shuttle,
        TodayShortcutId.rollcall,
        TodayShortcutId.classrooms,
      ]);

      await reloaded.toggle(TodayShortcutId.rollcall);
      expect(reloaded.state, const [
        TodayShortcutId.shuttle,
        TodayShortcutId.classrooms,
      ]);

      await reloaded.resetDefault();
      expect(reloaded.state, defaultTodayShortcuts);
    });

    test('persists empty list and ignores unknown stored IDs', () async {
      SharedPreferences.setMockInitialValues(<String, Object>{
        TodayShortcutsController.storageKey: <String>[
          'gpa',
          'unknown_removed_shortcut',
          'gpa',
          'logistics',
        ],
      });
      final controller = TodayShortcutsController();
      await controller.ready;
      expect(controller.state, const [
        TodayShortcutId.gpa,
        TodayShortcutId.logistics,
      ]);

      await controller.setAll(const []);
      final reloadedEmpty = TodayShortcutsController();
      await reloadedEmpty.ready;
      expect(reloadedEmpty.state, isEmpty);
    });
  });

  group('TodayShortcutsEditor sheet UI', () {
    setUp(() {
      SharedPreferences.setMockInitialValues(<String, Object>{});
    });

    testWidgets('adds, reorders, removes, and resets shortcuts cleanly', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final container = ProviderContainer();
      addTearDown(container.dispose);

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            theme: AppTheme.light().copyWith(platform: TargetPlatform.iOS),
            home: AppDensityScope(
              child: Scaffold(
                body: Builder(
                  builder: (context) => Center(
                    child: FilledButton(
                      key: const ValueKey('open-editor-btn'),
                      onPressed: () => showTodayShortcutsEditor(context),
                      child: const Text('打开编辑'),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const ValueKey('open-editor-btn')));
      await tester.pumpAndSettle();

      expect(find.text('编辑快捷入口'), findsOneWidget);
      expect(find.text('已添加'), findsOneWidget);
      expect(find.text('更多可添加'), findsOneWidget);
      expect(
        find.byKey(const ValueKey('shortcut-enabled-rollcall')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey('shortcut-enabled-classrooms')),
        findsOneWidget,
      );

      // Add campusMap from available list.
      await tester.ensureVisible(
        find.byKey(const ValueKey('shortcut-add-campusMap')),
      );
      await tester.tap(find.byKey(const ValueKey('shortcut-add-campusMap')));
      await tester.pumpAndSettle();
      expect(container.read(todayShortcutsProvider), const [
        TodayShortcutId.rollcall,
        TodayShortcutId.classrooms,
        TodayShortcutId.campusMap,
      ]);

      // Move classrooms up above rollcall.
      await tester.ensureVisible(
        find.byKey(const ValueKey('shortcut-up-classrooms')),
      );
      await tester.tap(find.byKey(const ValueKey('shortcut-up-classrooms')));
      await tester.pumpAndSettle();
      expect(container.read(todayShortcutsProvider), const [
        TodayShortcutId.classrooms,
        TodayShortcutId.rollcall,
        TodayShortcutId.campusMap,
      ]);

      // Remove rollcall.
      await tester.ensureVisible(
        find.byKey(const ValueKey('shortcut-remove-rollcall')),
      );
      await tester.tap(find.byKey(const ValueKey('shortcut-remove-rollcall')));
      await tester.pumpAndSettle();
      expect(container.read(todayShortcutsProvider), const [
        TodayShortcutId.classrooms,
        TodayShortcutId.campusMap,
      ]);

      // Reset to defaults.
      final resetSize = tester.getSize(
        find.byKey(const ValueKey('today-shortcuts-reset')),
      );
      expect(resetSize.height, lessThanOrEqualTo(40));
      await tester.tap(find.byKey(const ValueKey('today-shortcuts-reset')));
      await tester.pumpAndSettle();
      expect(container.read(todayShortcutsProvider), defaultTodayShortcuts);
      expect(tester.takeException(), isNull);
    });
  });

  group('TodayHomeView vertical fit and scroll behavior', () {
    testWidgets(
      'does not scroll when typical mobile content fits above bottom nav',
      (tester) async {
        final now = DateTime(2026, 11, 20, 10, 30);
        await _pumpToday(
          tester,
          size: const Size(390, 844),
          platform: TargetPlatform.iOS,
          child: MediaQuery(
            data: const MediaQueryData(
              size: Size(390, 844),
              // Simulates status bar (47px) + AppMobileNav (122px) in AdaptiveShell.
              padding: EdgeInsets.only(top: 47, bottom: 122),
            ),
            child: TodayHomeView(
              data: CampusCachedData(
                schedule: _sampleSchedule(),
                homeworkCoverage: HomeworkCacheCoverage.complete,
                homework: [
                  HomeworkItem(
                    id: 101,
                    title: '体系结构设计报告',
                    courseName: '软件工程与系统架构',
                    dueAt: DateTime(2026, 11, 20, 23, 59),
                  ),
                ],
              ),
              now: now,
              upcomingExams: const [],
              onTimetable: () {},
              onHomework: () {},
              onOpenHomework: (_) {},
              onAgenda: () {},
              onRollcall: () {},
              onClassrooms: () {},
            ),
          ),
        );

        final scrollable = tester.state<ScrollableState>(
          find.byType(Scrollable),
        );
        expect(scrollable.position.maxScrollExtent, 0.0);

        await tester.drag(
          find.byKey(const ValueKey('today-compact-layout')),
          const Offset(0, -120),
        );
        await tester.pump();
        expect(scrollable.position.pixels, 0.0);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'scrolls normally when mobile content exceeds viewport height',
      (tester) async {
        final now = DateTime(2026, 11, 20, 10, 30);
        await _pumpToday(
          tester,
          size: const Size(390, 844),
          platform: TargetPlatform.iOS,
          child: MediaQuery(
            data: const MediaQueryData(
              size: Size(390, 844),
              padding: EdgeInsets.only(top: 47, bottom: 122),
            ),
            child: TodayHomeView(
              data: CampusCachedData(
                schedule: _sampleSchedule(),
                homeworkCoverage: HomeworkCacheCoverage.complete,
                homework: [
                  for (var i = 1; i <= 3; i++)
                    HomeworkItem(
                      id: 200 + i,
                      title: '课程作业 $i',
                      courseName: '软件工程与系统架构',
                      dueAt: DateTime(2026, 11, 20 + i, 23, 59),
                    ),
                ],
              ),
              now: now,
              upcomingExams: [
                for (var i = 1; i <= 3; i++)
                  AgendaItem(
                    id: 'exam:$i',
                    title: '期末考试 $i',
                    subtitle: '闭卷',
                    location: '海韵教学楼 30$i',
                    startAt: DateTime(2026, 11, 22 + i, 9, 0),
                    endAt: DateTime(2026, 11, 22 + i, 11, 0),
                    kind: AgendaItemKind.exam,
                  ),
              ],
              shortcuts: const [
                TodayShortcutId.rollcall,
                TodayShortcutId.classrooms,
                TodayShortcutId.campusMap,
                TodayShortcutId.lifeServices,
                TodayShortcutId.shuttle,
                TodayShortcutId.gpa,
              ],
              onTimetable: () {},
              onHomework: () {},
              onOpenHomework: (_) {},
              onAgenda: () {},
              onRollcall: () {},
              onClassrooms: () {},
            ),
          ),
        );

        final scrollable = tester.state<ScrollableState>(
          find.byType(Scrollable),
        );
        expect(scrollable.position.maxScrollExtent, greaterThan(0.0));

        await tester.drag(
          find.byKey(const ValueKey('today-compact-layout')),
          const Offset(0, -240),
        );
        await tester.pumpAndSettle();
        expect(scrollable.position.pixels, greaterThan(0.0));
        expect(tester.takeException(), isNull);
      },
    );
  });

  group('TodayHomeView rollcall states and refresh controls', () {
    RollcallItem makeRollcall({
      required int id,
      required String courseTitle,
      String? courseId,
      RollcallType type = RollcallType.number,
      String status = 'absent',
      bool isExpired = false,
    }) {
      return RollcallItem(
        rollcallId: id,
        courseTitle: courseTitle,
        createdByName: '教师',
        type: type,
        status: status,
        rollcallStatus: 'on',
        isExpired: isExpired,
        scored: false,
        raw: {'course_id': ?courseId},
      );
    }

    testWidgets(
      'State 1: pending rollcall matching Hero class shows inline CTA and opens item',
      (tester) async {
        RollcallItem? opened;
        final pending = makeRollcall(
          id: 501,
          courseId: 'c1',
          courseTitle: '软件工程与系统架构',
          type: RollcallType.radar,
        );
        await _pumpToday(
          tester,
          size: const Size(390, 844),
          child: TodayHomeView(
            data: CampusCachedData(schedule: _sampleSchedule()),
            now: DateTime(2026, 11, 20, 10, 30),
            activeRollcalls: [pending],
            onTimetable: () {},
            onHomework: () {},
            onOpenHomework: (_) {},
            onOpenRollcallItem: (item) => opened = item,
          ),
        );

        expect(
          find.byKey(const ValueKey('today-hero-rollcall-pending')),
          findsOneWidget,
        );
        expect(find.text('雷达签到'), findsOneWidget);
        expect(find.text('立即签到'), findsOneWidget);
        expect(
          find.byKey(const ValueKey('today-other-rollcalls-strip')),
          findsNothing,
        );

        await tester.tap(find.byKey(const ValueKey('today-hero-rollcall-cta')));
        await tester.pump();
        expect(opened?.rollcallId, 501);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'State 2: pending rollcall for another course shows compact strip below Hero',
      (tester) async {
        RollcallItem? opened;
        final other = makeRollcall(
          id: 602,
          courseId: 'c99',
          courseTitle: '操作系统原理',
          type: RollcallType.qrcode,
        );
        await _pumpToday(
          tester,
          size: const Size(390, 844),
          child: TodayHomeView(
            data: CampusCachedData(schedule: _sampleSchedule()),
            now: DateTime(2026, 11, 20, 10, 30),
            activeRollcalls: [other],
            onTimetable: () {},
            onHomework: () {},
            onOpenHomework: (_) {},
            onOpenRollcallItem: (item) => opened = item,
          ),
        );

        expect(
          find.byKey(const ValueKey('today-hero-rollcall-pending')),
          findsNothing,
        );
        expect(
          find.byKey(const ValueKey('today-other-rollcalls-strip')),
          findsOneWidget,
        );
        expect(find.text('操作系统原理'), findsOneWidget);
        expect(find.text('二维码签到'), findsOneWidget);
        expect(find.text('扫码签到'), findsOneWidget);

        await tester.tap(
          find.byKey(const ValueKey('today-other-rollcall-cta-602')),
        );
        await tester.pump();
        expect(opened?.rollcallId, 602);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'State 3: answered rollcall for Hero class shows calm 已签到 badge',
      (tester) async {
        final answered = makeRollcall(
          id: 703,
          courseId: 'c1',
          courseTitle: '软件工程与系统架构',
          status: 'on_call_fine',
        );
        await _pumpToday(
          tester,
          size: const Size(390, 844),
          child: TodayHomeView(
            data: CampusCachedData(schedule: _sampleSchedule()),
            now: DateTime(2026, 11, 20, 10, 30),
            activeRollcalls: [answered],
            onRefreshRollcalls: () async {},
            onScanQr: () {},
            onTimetable: () {},
            onHomework: () {},
            onOpenHomework: (_) {},
          ),
        );

        expect(
          find.byKey(const ValueKey('today-hero-rollcall-answered')),
          findsOneWidget,
        );
        expect(find.text('已签到'), findsOneWidget);
        expect(
          find.byKey(const ValueKey('today-hero-rollcall-actions')),
          findsNothing,
        );
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'State 4: no active rollcall shows inline actions inside class window and stays clean outside',
      (tester) async {
        var checkTaps = 0;
        var scanTaps = 0;

        // 10 minutes before next class (10:10): inside 15-min window.
        await _pumpToday(
          tester,
          size: const Size(390, 844),
          child: TodayHomeView(
            data: CampusCachedData(schedule: _sampleSchedule()),
            now: DateTime(2026, 11, 20, 10, 0),
            onRefreshRollcalls: () async => checkTaps++,
            onScanQr: () => scanTaps++,
            onTimetable: () {},
            onHomework: () {},
            onOpenHomework: (_) {},
          ),
        );

        expect(
          find.byKey(const ValueKey('today-hero-rollcall-actions')),
          findsOneWidget,
        );
        await tester.tap(
          find.byKey(const ValueKey('today-hero-check-rollcall')),
        );
        await tester.tap(find.byKey(const ValueKey('today-hero-scan-qr')));
        await tester.pump();
        expect(checkTaps, 1);
        expect(scanTaps, 1);

        // 2 hours before class (08:00): outside class window -> clean Hero card.
        await _pumpToday(
          tester,
          size: const Size(390, 844),
          child: TodayHomeView(
            data: CampusCachedData(schedule: _sampleSchedule()),
            now: DateTime(2026, 11, 20, 8, 0),
            onRefreshRollcalls: () async => checkTaps++,
            onScanQr: () => scanTaps++,
            onTimetable: () {},
            onHomework: () {},
            onOpenHomework: (_) {},
          ),
        );

        expect(
          find.byKey(const ValueKey('today-hero-rollcall-actions')),
          findsNothing,
        );
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'touch pull-to-refresh, desktop refresh button, and inline feedback pill work',
      (tester) async {
        var mobileRefreshes = 0;
        await _pumpToday(
          tester,
          size: const Size(390, 844),
          platform: TargetPlatform.iOS,
          child: TodayHomeView(
            data: CampusCachedData(schedule: _sampleSchedule()),
            now: DateTime(2026, 11, 20, 10, 30),
            rollcallFeedback: const TodayRollcallFeedback(
              message: '已刷新，暂无进行中的签到',
            ),
            onRefreshRollcalls: () async => mobileRefreshes++,
            onTimetable: () {},
            onHomework: () {},
            onOpenHomework: (_) {},
          ),
        );

        expect(
          find.byKey(const ValueKey('today-pull-to-refresh')),
          findsOneWidget,
        );
        expect(
          find.byKey(const ValueKey('today-rollcall-feedback')),
          findsOneWidget,
        );
        expect(find.text('已刷新，暂无进行中的签到'), findsOneWidget);

        await tester.fling(
          find.byKey(const ValueKey('today-compact-layout')),
          const Offset(0, 320),
          1000,
        );
        await tester.pumpAndSettle();
        expect(mobileRefreshes, 1);

        // Desktop header refresh button next to search.
        var desktopRefreshes = 0;
        await _pumpToday(
          tester,
          size: const Size(1120, 780),
          platform: TargetPlatform.windows,
          child: TodayHomeView(
            data: CampusCachedData(schedule: _sampleSchedule()),
            now: DateTime(2026, 11, 20, 10, 30),
            onRefreshRollcalls: () async => desktopRefreshes++,
            onSearch: () {},
            onTimetable: () {},
            onHomework: () {},
            onOpenHomework: (_) {},
          ),
        );

        expect(
          find.byKey(const ValueKey('today-header-refresh-rollcall')),
          findsOneWidget,
        );
        expect(
          find.byKey(const ValueKey('today-header-search')),
          findsOneWidget,
        );
        await tester.tap(
          find.byKey(const ValueKey('today-header-refresh-rollcall')),
        );
        await tester.pump();
        expect(desktopRefreshes, 1);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'initialSyncing pill shows only when signed in and initialSyncing is true',
      (tester) async {
        // Hidden by default (warm start).
        await _pumpToday(
          tester,
          size: const Size(390, 844),
          platform: TargetPlatform.iOS,
          child: TodayHomeView(
            data: CampusCachedData(schedule: _sampleSchedule()),
            now: DateTime(2026, 11, 20, 10, 30),
            onTimetable: () {},
            onHomework: () {},
            onOpenHomework: (_) {},
          ),
        );
        expect(
          find.byKey(const ValueKey('today-initial-sync-pill')),
          findsNothing,
        );

        // Visible on cold signed-in start (compact layout).
        await _pumpToday(
          tester,
          size: const Size(390, 844),
          platform: TargetPlatform.iOS,
          settle: false,
          child: TodayHomeView(
            data: const CampusCachedData(),
            now: DateTime(2026, 11, 20, 10, 30),
            initialSyncing: true,
            onTimetable: () {},
            onHomework: () {},
            onOpenHomework: (_) {},
          ),
        );
        expect(
          find.byKey(const ValueKey('today-initial-sync-pill')),
          findsOneWidget,
        );
        expect(find.text('正在同步课表、作业与校园信息'), findsOneWidget);

        // Visible on cold signed-in start (wide layout).
        await _pumpToday(
          tester,
          size: const Size(1120, 780),
          platform: TargetPlatform.windows,
          settle: false,
          child: TodayHomeView(
            data: const CampusCachedData(),
            now: DateTime(2026, 11, 20, 10, 30),
            initialSyncing: true,
            onTimetable: () {},
            onHomework: () {},
            onOpenHomework: (_) {},
          ),
        );
        expect(
          find.byKey(const ValueKey('today-initial-sync-pill')),
          findsOneWidget,
        );

        // Hidden when signed out even if initialSyncing is passed as true.
        await _pumpToday(
          tester,
          size: const Size(390, 844),
          platform: TargetPlatform.iOS,
          child: TodayHomeView(
            data: const CampusCachedData(),
            now: DateTime(2026, 11, 20, 10, 30),
            signedIn: false,
            initialSyncing: true,
            onTimetable: () {},
            onHomework: () {},
            onOpenHomework: (_) {},
          ),
        );
        expect(
          find.byKey(const ValueKey('today-initial-sync-pill')),
          findsNothing,
        );
        expect(tester.takeException(), isNull);
      },
    );
  });
}
