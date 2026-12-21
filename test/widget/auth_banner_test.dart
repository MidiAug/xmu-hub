import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:xmu_hub/app/app.dart';
import 'package:xmu_hub/core/theme/app_theme.dart';

void main() {
  Widget wrap(Widget child, {ThemeMode mode = ThemeMode.light}) => MaterialApp(
    theme: AppTheme.light(),
    darkTheme: AppTheme.dark(),
    themeMode: mode,
    home: Scaffold(body: child),
  );

  testWidgets('network verification banner invokes retry and dismiss', (
    tester,
  ) async {
    var retried = 0;
    var dismissed = 0;
    await tester.pumpWidget(
      wrap(
        AuthSessionNoticeBanner(
          message: '暂时无法验证登录，请检查网络后重试',
          onRetry: () => retried++,
          onRelogin: () {},
          onDismiss: () => dismissed++,
        ),
      ),
    );

    expect(find.text('暂时无法验证登录，请检查网络后重试'), findsOneWidget);
    expect(find.text('重试'), findsOneWidget);

    await tester.tap(find.text('重试'));
    await tester.pump();
    expect(retried, 1);

    await tester.tap(find.byTooltip('收起提示'));
    await tester.pump();
    expect(dismissed, 1);
  });

  testWidgets('expired session banner offers relogin in dark mode', (
    tester,
  ) async {
    var relogged = 0;
    await tester.pumpWidget(
      wrap(
        AuthSessionNoticeBanner(
          message: '登录已失效，请重新登录',
          onRetry: () {},
          onRelogin: () => relogged++,
          onDismiss: () {},
        ),
        mode: ThemeMode.dark,
      ),
    );

    expect(find.text('重新登录'), findsOneWidget);
    await tester.tap(find.text('重新登录'));
    await tester.pump();
    expect(relogged, 1);
  });
}
