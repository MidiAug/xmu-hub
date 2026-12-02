import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:xmu_rollcall/core/theme/app_theme.dart';
import 'package:xmu_rollcall/core/theme/app_tokens.dart';
import 'package:xmu_rollcall/features/shuttle/shuttle_page.dart';
import 'package:xmu_rollcall/features/shuttle/shuttle_models.dart';
import 'package:xmu_rollcall/features/shuttle/shuttle_providers.dart';

import '../fixtures/preview_fonts.dart';
import '../fixtures/desktop_ui_capture.dart';

Widget _wrap({
  required DateTime now,
  bool dark = false,
  DateTime Function()? clock,
}) => ProviderScope(
  overrides: [shuttleClockProvider.overrideWithValue(clock ?? () => now)],
  child: MaterialApp(
    theme: desktopCaptureTheme(dark ? AppTheme.dark() : AppTheme.light()),
    home: const RepaintBoundary(
      key: ValueKey('desktop-ui-capture'),
      child: AppDensityScope(child: ShuttlePage()),
    ),
  ),
);

void main() {
  initializeDesktopUiCapture();
  setUpAll(() async {
    await loadDesktopPreviewFonts();
    await loadDesktopUiCaptureFonts();
  });

  testWidgets('automatic rollover and manual preview use distinct schedules', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1120, 860);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    var now = DateTime(2026, 12, 4, 23, 59, 50);
    await tester.pumpWidget(_wrap(now: now, clock: () => now));
    await tester.pumpAndSettle();
    final container = ProviderScope.containerOf(
      tester.element(find.byType(ShuttlePage)),
    );
    expect(container.read(shuttleDayTypeProvider), isNull);
    expect(find.text('明日首班 07:30'), findsOneWidget);
    await captureDesktopUi(tester, 'slice-d-shuttle-friday');
    expect(find.text('工作日发车时刻（共 12 班）'), findsOneWidget);

    now = DateTime(2026, 12, 5, 0, 0, 20);
    await tester.pump(const Duration(seconds: 30));
    await tester.pumpAndSettle();
    expect(find.text('双休及节假日发车时刻（共 6 班）'), findsOneWidget);
    expect(find.text('下一班 07:30'), findsOneWidget);
    expect(container.read(shuttleDayTypeProvider), isNull);

    await tester.tap(find.text('工作日'));
    await tester.pumpAndSettle();
    expect(container.read(shuttleDayTypeProvider), ShuttleDayType.weekday);
    expect(find.text('工作日预览'), findsOneWidget);
    expect(find.text('下一班 06:40'), findsOneWidget);
    now = DateTime(2026, 12, 6, 22);
    await tester.pump(const Duration(seconds: 30));
    await tester.pumpAndSettle();
    expect(find.text('预览次日首班 06:40'), findsOneWidget);
    await tester.tap(find.text('双休及节假日'));
    await tester.pumpAndSettle();
    expect(find.text('预览次日首班 07:30'), findsOneWidget);
    expect(find.textContaining('明日首班'), findsNothing);
    await captureDesktopUi(tester, 'slice-d-shuttle-preview');
    await tester.tap(find.text('自动'));
    await tester.pumpAndSettle();
    expect(container.read(shuttleDayTypeProvider), isNull);
    expect(find.text('明日首班 06:40'), findsOneWidget);
    expect(find.text('预览次日首班'), findsNothing);
    now = DateTime(2026, 12, 7, 0, 0, 20);
    await tester.pump(const Duration(seconds: 30));
    await tester.pumpAndSettle();
    expect(find.text('工作日发车时刻（共 12 班）'), findsOneWidget);
    expect(find.text('下一班 06:40'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  setUp(() {
    SharedPreferences.setMockInitialValues(<String, Object>{});
  });

  testWidgets('wide desktop layout shows two-column routes, countdown, and direction switch', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1120, 860);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    // Monday 07:10 -> Qianpu line 07:20 is soonest (10 min); East line next is 07:30.
    await tester.pumpWidget(
      _wrap(now: DateTime(2026, 11, 30, 7, 10)),
    );
    await tester.pumpAndSettle();

    expect(find.text('跨校区班车'), findsOneWidget);
    expect(find.text('最近一班发车'), findsOneWidget);
    expect(find.text('10 分钟'), findsOneWidget);
    expect(find.text('东区线'), findsOneWidget);
    expect(find.text('前埔线'), findsWidgets);
    expect(find.text('思明东区'), findsOneWidget);
    expect(find.text('新工科大楼'), findsWidgets);

    // Two-column check: East line and Qianpu line share the same top Y offset.
    final eastTop = tester.getTopLeft(find.text('东区线')).dy;
    final qianpuTop = tester.getTopLeft(find.text('前埔线').last).dy;
    expect((eastTop - qianpuTop).abs(), lessThan(4));

    // Switch direction to Xiang'an -> Siming.
    await tester.tap(find.text('翔安回思明'));
    await tester.pumpAndSettle();

    expect(find.text('东区线（返程）'), findsWidgets);
    expect(find.text('前埔线（返程）'), findsOneWidget);
    expect(find.text('即将发车'), findsOneWidget);

    // Switch day type to weekend.
    await tester.tap(find.text('双休及节假日'));
    await tester.pumpAndSettle();
    expect(find.text('1 小时 20 分'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('390px narrow dark mode renders cleanly without overflow and shows ended state', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    // Monday 22:30 -> all departures ended today.
    await tester.pumpWidget(
      _wrap(now: DateTime(2026, 11, 30, 22, 30), dark: true),
    );
    await tester.pumpAndSettle();

    expect(find.text('跨校区班车'), findsOneWidget);
    expect(find.text('明日首班'), findsOneWidget);
    expect(find.text('今日已收班'), findsWidgets);

    // Scroll to bottom to verify disclosure and official button render cleanly.
    final scrollable = find.byType(Scrollable).first;
    await tester.scrollUntilVisible(
      find.text('查看官方最新班车时刻'),
      300,
      scrollable: scrollable,
    );
    await tester.pumpAndSettle();

    expect(find.text('学生乘车须知与说明'), findsOneWidget);
    expect(find.text('查看官方最新班车时刻'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('shuttle-rules-disclosure-header')));
    await tester.pumpAndSettle();
    expect(
      find.textContaining('跨校区班车以教职工优先'),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
  });
}
