import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:xmu_hub/core/theme/app_theme.dart';
import 'package:xmu_hub/core/theme/app_tokens.dart';

void main() {
  const light = AppPalette.lightPalette;
  const dark = AppPalette.darkPalette;

  test('light and dark themes register their palettes', () {
    expect(AppTheme.light().extension<AppPalette>(), same(light));
    expect(AppTheme.dark().extension<AppPalette>(), same(dark));
  });

  test('copyWith preserves other tokens and lerp blends every field', () {
    List<Color> colors(AppPalette p) => [
      p.canvas,
      p.surface,
      p.surfaceHigh,
      p.content,
      p.ink,
      p.muted,
      p.primary,
      p.danger,
      p.border,
      p.borderStrong,
      p.hover,
      p.cardHover,
      p.selected,
    ];

    final custom = light.copyWith(primary: dark.primary);
    expect(custom.primary, dark.primary);
    expect(colors(custom.copyWith(primary: light.primary)), colors(light));
    expect(light.lerp(null, .5), same(light));
    final from = colors(light);
    final to = colors(dark);
    final middle = light.lerp(dark, .5);
    expect(colors(middle), [
      for (var i = 0; i < from.length; i++) Color.lerp(from[i], to[i], .5),
    ]);
    expect(middle.primary, isNot(anyOf(light.primary, dark.primary)));
  });

  testWidgets('a nested theme overrides only its own palette', (tester) async {
    final theme = AppTheme.light();
    final custom = light.copyWith(primary: const Color(0xFF125634));
    await tester.pumpWidget(
      Theme(
        data: theme,
        child: Builder(
          builder: (outer) {
            expect(AppPalette.of(outer), same(light));
            return Theme(
              data: theme.copyWith(extensions: [custom]),
              child: const SizedBox(),
            );
          },
        ),
      ),
    );
    expect(AppPalette.of(tester.element(find.byType(SizedBox))), same(custom));
  });

  testWidgets('plain themes fall back to brightness', (tester) async {
    for (final theme in [ThemeData.light(), ThemeData.dark()]) {
      await tester.pumpWidget(Theme(data: theme, child: const SizedBox()));
      expect(
        AppPalette.of(tester.element(find.byType(SizedBox))),
        same(theme.brightness == Brightness.dark ? dark : light),
      );
    }
  });

  testWidgets('AnimatedTheme exposes the intermediate palette', (tester) async {
    Widget frame(ThemeData data) => AnimatedTheme(
      data: data,
      duration: const Duration(milliseconds: 200),
      child: const SizedBox(),
    );
    await tester.pumpWidget(frame(AppTheme.light()));
    await tester.pumpWidget(frame(AppTheme.dark()));
    await tester.pump(const Duration(milliseconds: 100));
    expect(
      AppPalette.of(tester.element(find.byType(SizedBox))).primary,
      Color.lerp(light.primary, dark.primary, .5),
    );
    await tester.pumpAndSettle();
  });

  for (final build in [AppTheme.light, AppTheme.dark]) {
    test('${build().brightness} derives typography per platform', () {
      final android = build(platform: TargetPlatform.android);
      final windows = build(platform: TargetPlatform.windows);
      expect(android.platform, TargetPlatform.android);
      expect(windows.platform, TargetPlatform.windows);
      expect(android.appBarTheme.centerTitle, isTrue);
      expect(windows.appBarTheme.centerTitle, isFalse);
      final mobile = android.appBarTheme.titleTextStyle!;
      final desktop = windows.appBarTheme.titleTextStyle!;
      expect(mobile.fontFamily, isNull);
      expect(mobile.fontFamilyFallback, isNull);
      expect(mobile.fontWeight, FontWeight.w500);
      expect(desktop.fontFamily, 'Microsoft YaHei UI');
      expect(desktop.fontFamilyFallback, AppTypography.fallback);
      expect(desktop.fontWeight, FontWeight.w600);
      expect(android.textTheme.titleMedium!.fontWeight, FontWeight.w400);
      expect(windows.textTheme.titleMedium!.fontWeight, FontWeight.w500);
      expect(windows.textTheme.bodyMedium!.fontFamily, desktop.fontFamily);
      expect(build(platform: TargetPlatform.android), same(android));
    });
  }
}
