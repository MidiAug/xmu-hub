import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:xmu_hub/app/chrome.dart';
import 'package:xmu_hub/core/theme/app_theme.dart';
import '../fixtures/desktop_ui_capture.dart';

void main() {
  initializeDesktopUiCapture();
  setUpAll(loadDesktopUiCaptureFonts);
  Widget screen(Widget child) => MaterialApp(
    theme: desktopCaptureTheme(AppTheme.light()),
    home: Scaffold(
      body: Center(
        child: RepaintBoundary(
          key: const ValueKey('desktop-ui-capture'),
          child: SizedBox(width: 360, child: child),
        ),
      ),
    ),
  );
  testWidgets('retry is disabled during an operation', (tester) async {
    var calls = 0;
    Widget state(bool busy) => screen(
      AppErrorState(
        title: '暂时无法加载电费服务',
        message: '无法连接到校园服务，请检查网络或校园网连接后重试',
        onRetry: () => calls++,
        busy: busy,
        hint: '如已切换账号，请重新登录',
      ),
    );
    await tester.pumpWidget(state(false));
    await captureDesktopUi(tester, 'astra-error');
    await tester.tap(find.text('重试'));
    expect(calls, 1);
    await tester.pumpWidget(state(true));
    await tester.tap(find.byType(AppButton));
    expect(calls, 1);
  });
  testWidgets('skeleton pulse settles and reduced motion is static', (
    tester,
  ) async {
    await tester.pumpWidget(screen(const AppSkeletonList()));
    await tester.pump(const Duration(milliseconds: 800));
    final opacity = find.descendant(
      of: find.byType(AppSkeleton),
      matching: find.byType(Opacity),
    );
    expect(tester.widget<Opacity>(opacity).opacity, lessThan(1));
    await tester.pumpAndSettle();
    await captureDesktopUi(tester, 'astra-loading');
    expect(find.byType(AppSkeletonCard), findsNWidgets(3));
    await tester.pumpWidget(
      screen(
        const MediaQuery(
          data: MediaQueryData(disableAnimations: true),
          child: AppSkeletonList(),
        ),
      ),
    );
    expect(opacity, findsNothing);
    expect(tester.binding.hasScheduledFrame, isFalse);
  });
  testWidgets('mobile app bars center their titles', (tester) async {
    await tester.pumpWidget(screen(const SizedBox()));
    final platform = Theme.of(tester.element(find.byType(Scaffold))).platform;
    expect(
      AppTheme.light().appBarTheme.centerTitle,
      [TargetPlatform.android, TargetPlatform.iOS].contains(platform),
    );
  }, variant: TargetPlatformVariant.all());
}
