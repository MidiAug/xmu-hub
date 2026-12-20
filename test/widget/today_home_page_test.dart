import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:xmu_hub/app/chrome.dart';
import 'package:xmu_hub/core/theme/app_theme.dart';
import 'package:xmu_hub/core/theme/app_tokens.dart';
import 'package:xmu_hub/features/agenda/agenda_models.dart';
import 'package:xmu_hub/features/campus/campus_summary.dart';
import 'package:xmu_hub/features/campus/campus_summary_providers.dart';
import 'package:xmu_hub/features/campus/today_copywriting.dart';
import 'package:xmu_hub/features/campus/today_home_page.dart';
import 'package:xmu_hub/features/homework/homework_cache.dart';
import 'package:xmu_hub/features/homework/homework_models.dart';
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
  await tester.pumpAndSettle();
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
            expect(find.text('11月20日 周五  第11周'), findsOneWidget);
            if (width < 600) {
              expect(find.text('今日'), findsNothing);
              expect(find.byType(AppSettingsActionButton), findsNothing);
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
      expect(find.text('11月20日 周五  第11周'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });

  group('TodayHomeView signed-out state', () {
    testWidgets('shows sign-in hero and triggers callback', (tester) async {
      var signInTaps = 0;
      var mapTaps = 0;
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
          onCampusMap: () => mapTaps++,
        ),
      );

      expect(find.byKey(const ValueKey('today-signed-out')), findsOneWidget);
      expect(find.text('登录厦大账号，开启今日概览'), findsOneWidget);
      expect(find.byKey(const ValueKey('today-homework-card')), findsNothing);

      await tester.tap(find.byKey(const ValueKey('today-sign-in-button')));
      await tester.pumpAndSettle();
      expect(signInTaps, 1);

      await tester.tap(find.byKey(const ValueKey('today-action-map')));
      await tester.pumpAndSettle();
      expect(mapTaps, 1);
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
      expect(find.text('近期无待办作业与考试'), findsOneWidget);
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
      expect(find.text('打开作业同步待办，近期暂无考试'), findsOneWidget);
      expect(find.text('近期无待办作业与考试'), findsNothing);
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
      expect(find.text('近期无待办作业与考试'), findsNothing);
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
      expect(find.text('暂无待办作业'), findsOneWidget);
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
      var mapTaps = 0;
      var searchTaps = 0;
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
          onCampusMap: () => mapTaps++,
          onSearch: () => searchTaps++,
        ),
      );

      expect(find.text('高等数值分析'), findsOneWidget);
      expect(find.text('海韵教学楼 105 12号座'), findsOneWidget);
      expect(find.text('3天后'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('today-open-timetable')));
      await tester.tap(find.byKey(const ValueKey('today-open-homework')));
      await tester.tap(find.byKey(const ValueKey('today-homework-item-42')));
      await tester.tap(find.byKey(const ValueKey('today-open-agenda')));
      await tester.tap(find.byKey(const ValueKey('today-action-rollcall')));
      await tester.tap(find.byKey(const ValueKey('today-action-classrooms')));
      await tester.tap(find.byKey(const ValueKey('today-action-map')));
      await tester.tap(find.byKey(const ValueKey('today-action-search')));
      await tester.tap(find.byKey(const ValueKey('today-header-search')));
      await tester.pumpAndSettle();

      expect(timetableTaps, 1);
      expect(homeworkTaps, 1);
      expect(openedHomework?.id, 42);
      expect(agendaTaps, 1);
      expect(rollcallTaps, 1);
      expect(classroomTaps, 1);
      expect(mapTaps, 1);
      expect(searchTaps, 2);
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
}
