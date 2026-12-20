import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:xmu_hub/core/theme/app_theme.dart';
import 'package:xmu_hub/features/campus_card/campus_card_models.dart';
import 'package:xmu_hub/features/campus_card/electricity_client.dart';
import 'package:xmu_hub/features/campus_card/electricity_dashboard_widgets.dart';

void main() {
  final sampleReading = ElectricReading(
    room: const CardElectricRoom(
      application: ElectricityClient.directory,
      area: CardChoice('40', '翔安笃行区'),
      building: CardChoice('b1', '笃行1号'),
      id: '0301',
      name: '0301',
    ),
    balance: 10.68,
    kwh: 17.78,
    checkedAt: DateTime(2026, 12, 20, 20, 0),
    reportedAt: '2026-12-20',
    dailyUsage: const [
      ElectricDailyUsage(
        date: '2026-12-18',
        costYuan: 3.60,
        kwh: 6.00,
        remainingKwh: 33.78,
      ),
      ElectricDailyUsage(
        date: '2026-12-19',
        costYuan: 4.80,
        kwh: 8.00,
        remainingKwh: 25.78,
      ),
      ElectricDailyUsage(
        date: '2026-12-20',
        costYuan: 4.80,
        kwh: 8.00,
        remainingKwh: 17.78,
      ),
    ],
    recharges: const [
      ElectricRechargeRecord(time: '2026-12-15 10:30:00', amountYuan: 100.0),
    ],
  );

  testWidgets(
    'Electricity dashboard widgets render Bento metrics, interactive chart, and recharges',
    (tester) async {
      var tappedRecharge = false;
      var tappedViewAll = false;
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light(),
          home: Scaffold(
            body: SingleChildScrollView(
              padding: const EdgeInsets.all(16),
              child: Column(
                children: [
                  ElectricityBentoMetrics(
                    reading: sampleReading,
                    onRecharge: () => tappedRecharge = true,
                  ),
                  const SizedBox(height: 12),
                  ElectricityTrendCard(reading: sampleReading),
                  const SizedBox(height: 12),
                  ElectricityRechargeCard(
                    recharges: sampleReading.recharges,
                    onViewAll: () => tappedViewAll = true,
                  ),
                ],
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('剩余电费'), findsOneWidget);
      expect(find.text('10.68'), findsOneWidget);
      expect(find.text('剩余 17.78 度'), findsOneWidget);
      expect(find.text('充值'), findsOneWidget);
      expect(find.text('2 天'), findsOneWidget);
      expect(find.text('近期已用'), findsOneWidget);
      expect(find.text('22.00 度'), findsOneWidget);
      expect(find.text('统计至 12-20'), findsOneWidget);
      expect(find.text('2026-12-20'), findsOneWidget);
      expect(find.text('+¥100.00'), findsOneWidget);
      expect(find.text('全部'), findsOneWidget);
      expect(find.textContaining('余量'), findsNothing);

      await tester.tap(find.text('充值'));
      await tester.pumpAndSettle();
      expect(tappedRecharge, isTrue);

      await tester.tap(find.text('全部'));
      await tester.pumpAndSettle();
      expect(tappedViewAll, isTrue);

      // Tap day "18" bar to inspect that day's detail.
      await tester.tap(find.text('18'));
      await tester.pumpAndSettle();
      expect(find.text('2026-12-18'), findsOneWidget);
      expect(find.text('用电 6.00 度 (¥3.60)'), findsOneWidget);
    },
  );
}
