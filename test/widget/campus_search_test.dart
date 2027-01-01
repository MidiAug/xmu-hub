import 'dart:async';
import 'package:flutter/material.dart';
import 'package:xmu_hub/app/campus_service_routes.dart';
import 'package:xmu_hub/core/config/app_capabilities.dart';
import 'package:xmu_hub/features/campus/campus_search_index.dart';
import 'dart:io';
import 'dart:ui' as ui;
import 'package:flutter/rendering.dart';
import '../fixtures/preview_fonts.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:xmu_hub/app/shell_chrome.dart';
import 'package:xmu_hub/app/destinations.dart';
import 'package:xmu_hub/core/theme/app_theme.dart';
import 'package:xmu_hub/features/campus/campus_calendar_page.dart';
import 'package:xmu_hub/features/campus/campus_search_page.dart';
import 'package:xmu_hub/features/campus/campus_summary_providers.dart';
import 'package:xmu_hub/features/rollcall/rollcall_account.dart';
import 'package:xmu_hub/features/rollcall/rollcall_hub_page.dart';
import 'package:xmu_hub/features/schedule/courses_page.dart';
import 'package:xmu_hub/features/study_resources/study_repo_browser_page.dart';

void main() {
  test(
    'service routes cover the catalog and preserve the selected identity',
    () {
      final entries = campusSearchFeatures(
        42,
        capabilities: const AppCapabilities.internalFull(),
      );
      final actions = entries.map((e) => e.action!);
      expect(
        actions.whereType<CampusService>(),
        unorderedEquals(
          CampusService.values.where(
            (action) => action != CampusService.focusTimer || hasFocusTimer,
          ),
        ),
      );
      final page = buildCampusService(
        actions.whereType<TimetableAction>().single,
      );
      expect((page as CoursesPage).assistUserId, 42);
      final repo = actions.whereType<RepositoryAction>().first;
      expect(
        (buildCampusService(repo) as StudyRepoBrowserPage).item,
        same(repo.item),
      );
    },
  );

  test('public campus search matches student requests', () {
    final entries = campusSearchFeatures(
      null,
      capabilities: const AppCapabilities.publicCampus(),
    );
    for (final (query, title) in [
      ('课堂签到', '课堂签到'),
      ('扫码签到', '课堂签到'),
      ('打印成绩单', '学业档案'),
      ('找空教室', '厦大教室'),
      ('缴费', '财务缴费'),
      ('往年卷', '课程与资料'),
      ('补办校园卡', '生活服务'),
    ]) {
      final entry = entries.singleWhere((e) => e.title == title);
      expect(campusSearchMatches(query, entry.keywords), isTrue, reason: query);
    }
    expect(
      campusSearchGuides.where((e) => campusSearchMatches('打印成绩单', e.keywords)),
      isNotEmpty,
    );
  });

  test('search gates monitor and assist entries by edition', () {
    final public = campusSearchFeatures(
      null,
      capabilities: const AppCapabilities.publicCampus(),
    ).map((e) => e.title);
    final internal = campusSearchFeatures(
      null,
      capabilities: const AppCapabilities.internalFull(),
    ).map((e) => e.title);
    for (final title in ['自动检测设置', '协助同学', '后台提醒']) {
      expect(public, isNot(contains(title)));
      expect(internal, contains(title));
    }
  });
  setUpAll(() async {
    if (Platform.environment['CAPTURE_SEARCH_UI'] == '1') {
      await loadDesktopPreviewFonts();
    }
  });
  testWidgets('four tabs, independent search, badge and help/back route', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final container = ProviderContainer(
      overrides: [
        campusServiceRoutes,
        appCapabilitiesProvider.overrideWithValue(
          const AppCapabilities.publicCampus(),
        ),
        campusCachedDataProvider.overrideWith(
          (ref) async => const CampusCachedData(),
        ),
      ],
    );
    addTearDown(container.dispose);
    final captureKey = GlobalKey();
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          builder: (_, child) =>
              RepaintBoundary(key: captureKey, child: child!),
          theme: AppTheme.light().copyWith(
            platform: TargetPlatform.android,
            textTheme: AppTheme.light().textTheme.apply(
              fontFamily: 'Microsoft YaHei UI',
            ),
            listTileTheme: AppTheme.light().listTileTheme.copyWith(
              titleTextStyle: AppTheme.light().listTileTheme.titleTextStyle
                  ?.copyWith(fontFamily: 'Microsoft YaHei UI'),
              subtitleTextStyle: AppTheme.light()
                  .listTileTheme
                  .subtitleTextStyle
                  ?.copyWith(fontFamily: 'Microsoft YaHei UI'),
            ),
          ),
          home: Builder(
            builder: (context) => Scaffold(
              body: const Text('首页'),
              bottomNavigationBar: AppMobileNav(
                current: AppDestination.today,
                onSelect: (_) {},
                homeworkCount: 12,
                onSearch: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => const CampusSearchPage(),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('12'), findsOneWidget);
    for (final label in ['今日', '学习', '校园', '我的']) {
      expect(find.text(label), findsOneWidget);
    }
    await tester.tap(find.byKey(const ValueKey('global-search-button')));
    await tester.pumpAndSettle();
    if (Platform.environment['CAPTURE_SEARCH_UI'] == '1') {
      await tester.runAsync(() async {
        final boundary =
            captureKey.currentContext!.findRenderObject()!
                as RenderRepaintBoundary;
        final rendered = await boundary.toImage(pixelRatio: 1);
        final bytes = await rendered.toByteData(format: ui.ImageByteFormat.png);
        await Directory(
          'build/android-masthead-polish',
        ).create(recursive: true);
        await File(
          'build/android-masthead-polish/search.png',
        ).writeAsBytes(bytes!.buffer.asUint8List());
        rendered.dispose();
      });
    }
    expect(find.text('学年校历'), findsOneWidget);
    expect(find.text('校园官方指南'), findsNothing);
    await tester.tap(find.text('学年校历'));
    await tester.pumpAndSettle();
    expect(find.byType(CampusCalendarPage), findsOneWidget);
    expect(find.byKey(const ValueKey('calendar-summary-card')), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const ValueKey('campus-search-field')),
      '扫码签到',
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('课堂签到'));
    await tester.pumpAndSettle();
    expect(find.byType(RollcallHubPage), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const ValueKey('campus-search-field')),
      '自动签到怎么用',
    );
    await tester.pumpAndSettle();
    expect(find.text('自动检测设置'), findsNothing);
    container.read(selectedRollcallAccountProvider.notifier).state = 2;
    await tester.pumpAndSettle();
    expect(
      tester
          .widget<TextField>(
            find.descendant(
              of: find.byKey(const ValueKey('campus-search-field')),
              matching: find.byType(TextField),
            ),
          )
          .controller!
          .text,
      isEmpty,
    );
    await tester.enterText(
      find.byKey(const ValueKey('campus-search-field')),
      '找不到的词xyz',
    );
    await tester.pumpAndSettle();
    expect(find.text('没有找到结果，试试功能名称或关键词'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('unbound service keeps modal search and shows feedback', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          theme: AppTheme.light().copyWith(platform: TargetPlatform.android),
          home: const Scaffold(),
        ),
      ),
    );
    final host = tester.element(find.byType(Scaffold));
    unawaited(
      Navigator.of(host).push(
        MaterialPageRoute<void>(
          builder: (_) => CampusSearchPage(modal: true, hostContext: host),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const ValueKey('campus-search-field')),
      '扫码签到',
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('课堂签到'));
    await tester.pumpAndSettle();
    expect(find.byType(CampusSearchPage), findsOneWidget);
    expect(find.text('扫码签到'), findsOneWidget);
    expect(find.text('暂时无法打开该功能'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'mobile floating search pill vertically centers EditableText inside 48px capsule',
    (tester) async {
      tester.view.physicalSize = const Size(412, 915);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(
        ProviderScope(
          child: MaterialApp(
            theme: AppTheme.light().copyWith(platform: TargetPlatform.android),
            home: const CampusSearchPage(modal: true),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final pill = find.byKey(const ValueKey('campus-search-field'));
      final editable = find.descendant(
        of: pill,
        matching: find.byType(EditableText),
      );
      final pillRect = tester.getRect(pill);
      final editableRect = tester.getRect(editable);
      expect(pillRect.height, closeTo(48, 0.5));
      expect(editableRect.center.dy, closeTo(pillRect.center.dy, 2.0));
      expect(tester.takeException(), isNull);
    },
  );
}
