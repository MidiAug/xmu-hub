import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:xmu_hub/core/theme/app_theme.dart';
import 'package:xmu_hub/core/widgets/app_animated_metric.dart';
import 'package:xmu_hub/core/widgets/app_tactile_surface.dart';

void main() {
  group('AppAnimatedMetric', () {
    testWidgets('shrinkDecimal styles fractional part separately', (
      tester,
    ) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light(),
          home: const Scaffold(
            body: AppAnimatedMetric(
              value: '¥128.40',
              shrinkDecimal: true,
              style: TextStyle(fontSize: 28, fontWeight: FontWeight.w700),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final dotText = tester.widget<Text>(find.text('.'));
      final headDigit = tester.widget<Text>(find.text('1'));
      expect(headDigit.style?.fontSize, 28);
      expect(dotText.style?.fontSize, closeTo(28 * 0.72, 0.01));
      expect(tester.takeException(), isNull);
    });

    testWidgets('disableAnimations uses instant Text / Text.rich without crash', (
      tester,
    ) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light(),
          home: const MediaQuery(
            data: MediaQueryData(disableAnimations: true),
            child: Scaffold(
              body: Column(
                children: [
                  AppAnimatedMetric(
                    value: '42',
                    style: TextStyle(fontSize: 24),
                  ),
                  AppAnimatedMetric(
                    value: '¥99.50',
                    shrinkDecimal: true,
                    style: TextStyle(fontSize: 24),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byType(AnimatedSwitcher), findsNothing);
      expect(find.text('42'), findsOneWidget);
      expect(find.text('¥99.50', findRichText: true), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('scales down inside narrow container without overflow', (
      tester,
    ) async {
      for (final align in const [
        TextAlign.start,
        TextAlign.center,
        TextAlign.end,
      ]) {
        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.light(),
            home: Scaffold(
              body: Center(
                child: SizedBox(
                  width: 48,
                  child: AppAnimatedMetric(
                    value: '¥12,345.67',
                    shrinkDecimal: true,
                    textAlign: align,
                    style: const TextStyle(
                      fontSize: 28,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.byType(FittedBox), findsOneWidget);
        expect(tester.takeException(), isNull);
      }
    });
  });

  group('AppMicroGauge', () {
    testWidgets('handles zero and narrow widths with livePulse safely', (
      tester,
    ) async {
      for (final width in const [0.0, 2.0, 6.0, 120.0]) {
        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.light(),
            home: Scaffold(
              body: Center(
                child: SizedBox(
                  width: width,
                  child: const AppMicroGauge(
                    progress: 0.6,
                    height: 4,
                    livePulse: true,
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
      }
    });
  });

  group('AppTactileSurface', () {
    testWidgets(
      'press scales and triggers haptic; drag > kTouchSlop cancels without haptic',
      (tester) async {
        final haptics = <String>[];
        tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          SystemChannels.platform,
          (call) async {
            if (call.method == 'HapticFeedback.vibrate') {
              haptics.add('${call.arguments}');
            }
            return null;
          },
        );
        addTearDown(() {
          tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
            SystemChannels.platform,
            null,
          );
        });

        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.light().copyWith(platform: TargetPlatform.android),
            home: const Scaffold(
              body: Center(
                child: AppTactileSurface(
                  pressedScale: 0.95,
                  haptic: AppHapticTier.light,
                  child: SizedBox(width: 120, height: 60, child: Text('卡片')),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        final target = find.text('卡片');
        final center = tester.getCenter(target);

        // Normal press & release triggers scale and haptic.
        final tapGesture = await tester.startGesture(center);
        await tester.pump();
        expect(
          tester.widget<AnimatedScale>(find.byType(AnimatedScale)).scale,
          0.95,
        );
        await tapGesture.up();
        await tester.pumpAndSettle();
        expect(
          tester.widget<AnimatedScale>(find.byType(AnimatedScale)).scale,
          1.0,
        );
        expect(haptics, hasLength(1));

        // Drag past kTouchSlop cancels press state and suppresses haptic.
        haptics.clear();
        final dragGesture = await tester.startGesture(center);
        await tester.pump();
        expect(
          tester.widget<AnimatedScale>(find.byType(AnimatedScale)).scale,
          0.95,
        );
        await dragGesture.moveBy(const Offset(0, kTouchSlop + 8));
        await tester.pump();
        expect(
          tester.widget<AnimatedScale>(find.byType(AnimatedScale)).scale,
          1.0,
        );
        await dragGesture.up();
        await tester.pumpAndSettle();
        expect(haptics, isEmpty);
      },
      variant: TargetPlatformVariant.only(TargetPlatform.android),
    );

    testWidgets('toggling enabled to false while pressed resets press state', (
      tester,
    ) async {
      var enabled = true;
      late StateSetter setOuterState;
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light(),
          home: Scaffold(
            body: StatefulBuilder(
              builder: (context, setState) {
                setOuterState = setState;
                return Center(
                  child: AppTactileSurface(
                    enabled: enabled,
                    pressedScale: 0.94,
                    child: const SizedBox(
                      width: 120,
                      height: 60,
                      child: Text('按钮'),
                    ),
                  ),
                );
              },
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final gesture = await tester.startGesture(
        tester.getCenter(find.text('按钮')),
      );
      await tester.pump();
      expect(
        tester.widget<AnimatedScale>(find.byType(AnimatedScale)).scale,
        0.94,
      );

      setOuterState(() => enabled = false);
      await tester.pump();
      expect(find.byType(AnimatedScale), findsNothing);

      setOuterState(() => enabled = true);
      await tester.pump();
      expect(
        tester.widget<AnimatedScale>(find.byType(AnimatedScale)).scale,
        1.0,
      );

      await gesture.cancel();
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    });
  });
}
