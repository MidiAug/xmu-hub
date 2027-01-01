import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:xmu_hub/app/shell_chrome.dart';
import 'package:xmu_hub/app/destinations.dart';
import 'package:xmu_hub/core/cache/course_catalog_store.dart';
import 'package:xmu_hub/core/theme/app_theme.dart';
import 'package:xmu_hub/core/theme/app_tokens.dart';
import 'package:xmu_hub/features/agenda/agenda_models.dart';
import 'package:xmu_hub/features/agenda/agenda_nudge_bar.dart';
import 'package:xmu_hub/features/agenda/agenda_providers.dart';
import 'package:xmu_hub/features/auth/auth_controller.dart';
import 'package:xmu_hub/features/auth/auth_models.dart';
import 'package:xmu_hub/features/auth/auth_repository.dart';
import 'package:xmu_hub/features/campus/campus_alert_provider.dart';
import 'package:xmu_hub/features/campus/study_hub_page.dart';
import 'package:xmu_hub/features/campus_card/campus_card_providers.dart';
import 'package:xmu_hub/features/campus_card/electricity_provider.dart';
import 'package:xmu_hub/features/homework/homework_badge.dart';
import 'package:xmu_hub/features/homework/homework_providers.dart';

class _FakeAuthRepo extends Fake implements AuthRepository {}

class _TestAuth extends AuthController {
  _TestAuth({required bool signedIn}) : super(_FakeAuthRepo()) {
    state = signedIn
        ? const AuthState(
            status: AuthStatus.signedIn,
            profile: UserProfile(id: 1, name: 'Test'),
          )
        : const AuthState(status: AuthStatus.signedOut);
  }
}

CardElectricRoom _room() => const CardElectricRoom(
  application: CardChoice('1', '水电'),
  area: CardChoice('2', '思明校区'),
  building: CardChoice('3', '芙蓉一'),
  id: '101',
  name: '101',
);

ElectricReading _reading({
  required double balance,
  required double kwh,
  List<ElectricDailyUsage> dailyUsage = const [],
}) => ElectricReading(
  room: _room(),
  balance: balance,
  kwh: kwh,
  checkedAt: DateTime(2026, 12, 20),
  dailyUsage: dailyUsage,
);

CampusCardInfo _card({required int balanceCents}) => CampusCardInfo(
  account: '10001',
  cardName: '校园卡',
  balanceCents: balanceCents,
  unsettledCents: 0,
  electricityCents: 0,
  expiryDate: '20280101',
  createdDate: '20240901',
  lost: false,
  frozen: false,
);

void main() {
  group('campusLowBalanceAlertProvider', () {
    test('returns false when signed out even if caches are low', () async {
      final container = ProviderContainer(
        overrides: [
          authControllerProvider.overrideWith((_) => _TestAuth(signedIn: false)),
          cachedElectricityProvider.overrideWith(
            (_) async => {
              CardElectricRoomKind.personal: _reading(balance: 5, kwh: 5),
            },
          ),
          campusCardCachedInfoProvider.overrideWith(
            (_) async => _card(balanceCents: 500),
          ),
        ],
      );
      addTearDown(container.dispose);

      expect(container.read(campusLowBalanceAlertProvider), isFalse);
    });

    test('returns true on low electricity balance or kWh', () async {
      final container = ProviderContainer(
        overrides: [
          authControllerProvider.overrideWith((_) => _TestAuth(signedIn: true)),
          cachedElectricityProvider.overrideWith(
            (_) async => {
              CardElectricRoomKind.personal: _reading(balance: 10.0, kwh: 30.0),
            },
          ),
          campusCardCachedInfoProvider.overrideWith(
            (_) async => _card(balanceCents: 8000),
          ),
        ],
      );
      addTearDown(container.dispose);

      await container.read(cachedElectricityProvider.future);
      await container.read(campusCardCachedInfoProvider.future);
      expect(container.read(campusLowBalanceAlertProvider), isTrue);
    });

    test('returns true on low campus card balance (< 20 yuan)', () async {
      final container = ProviderContainer(
        overrides: [
          authControllerProvider.overrideWith((_) => _TestAuth(signedIn: true)),
          cachedElectricityProvider.overrideWith(
            (_) async => {
              CardElectricRoomKind.personal: _reading(balance: 50.0, kwh: 80.0),
            },
          ),
          campusCardCachedInfoProvider.overrideWith(
            (_) async => _card(balanceCents: 1950),
          ),
        ],
      );
      addTearDown(container.dispose);

      await container.read(cachedElectricityProvider.future);
      await container.read(campusCardCachedInfoProvider.future);
      expect(container.read(campusLowBalanceAlertProvider), isTrue);
    });

    test('returns false when electricity and campus card are healthy', () async {
      final container = ProviderContainer(
        overrides: [
          authControllerProvider.overrideWith((_) => _TestAuth(signedIn: true)),
          cachedElectricityProvider.overrideWith(
            (_) async => {
              CardElectricRoomKind.personal: _reading(balance: 50.0, kwh: 80.0),
            },
          ),
          campusCardCachedInfoProvider.overrideWith(
            (_) async => _card(balanceCents: 5000),
          ),
        ],
      );
      addTearDown(container.dispose);

      await container.read(cachedElectricityProvider.future);
      await container.read(campusCardCachedInfoProvider.future);
      expect(container.read(campusLowBalanceAlertProvider), isFalse);
    });
  });

  group('StudyHubPage', () {
    for (final (width, platform) in [
      (390.0, TargetPlatform.android),
      (1104.0, TargetPlatform.windows),
    ]) {
      testWidgets('does not render AgendaNudgeBar at width=$width', (
        tester,
      ) async {
        tester.view.physicalSize = Size(width, 844);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              currentTeachingCoursesProvider.overrideWith(
                (_) async => const [],
              ),
              homeworkBadgeCountProvider.overrideWith((_) async => 2),
              agendaNudgesProvider.overrideWith(
                (_) => const [
                  AgendaNudge(
                    id: 'nudge:electric:personal',
                    title: '个人房间电费偏低',
                    detail: '剩余 5.0 度 余额 5.00 元',
                    kind: AgendaItemKind.alert,
                    urgent: true,
                  ),
                ],
              ),
            ],
            child: MaterialApp(
              theme: AppTheme.light().copyWith(platform: platform),
              home: const Scaffold(body: StudyHubPage()),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.byType(AgendaNudgeBar), findsNothing);
        expect(
          find.byKey(const ValueKey('study-focus')),
          platform == TargetPlatform.android ? findsOneWidget : findsNothing,
        );
        expect(find.text('个人房间电费偏低'), findsNothing);
        expect(tester.takeException(), isNull);
      });
    }

    testWidgets(
      'places TA center as a full-width card below timetable and homework on mobile',
      (tester) async {
        tester.view.physicalSize = const Size(390, 844);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              currentTeachingCoursesProvider.overrideWith(
                (_) async => const [
                  CatalogCourse(
                    id: '99',
                    title: '助教测试课',
                    roles: ['instructor_assistant'],
                  ),
                ],
              ),
              homeworkBadgeCountProvider.overrideWith((_) async => 2),
            ],
            child: MaterialApp(
              theme: AppTheme.light().copyWith(platform: TargetPlatform.android),
              home: const Scaffold(body: StudyHubPage()),
            ),
          ),
        );
        await tester.pumpAndSettle();

        final timetableRect = tester.getRect(
          find.byKey(const ValueKey('study-timetable')),
        );
        final homeworkRect = tester.getRect(
          find.byKey(const ValueKey('study-homework')),
        );
        final taRect = tester.getRect(
          find.byKey(const ValueKey('study-ta-center')),
        );
        final academicRect = tester.getRect(find.text('学业档案'));

        expect(taRect.top, greaterThan(timetableRect.bottom));
        expect(taRect.top, greaterThan(homeworkRect.bottom));
        expect(taRect.bottom, lessThan(academicRect.top));
        expect(taRect.left, closeTo(timetableRect.left, 0.5));
        expect(taRect.right, closeTo(homeworkRect.right, 0.5));
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'places TA section directly below daily study on desktop',
      (tester) async {
        tester.view.physicalSize = const Size(1104, 844);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              currentTeachingCoursesProvider.overrideWith(
                (_) async => const [
                  CatalogCourse(
                    id: '99',
                    title: '助教测试课',
                    roles: ['instructor_assistant'],
                  ),
                ],
              ),
            ],
            child: MaterialApp(
              theme: AppTheme.light().copyWith(platform: TargetPlatform.windows),
              home: const Scaffold(body: StudyHubPage()),
            ),
          ),
        );
        await tester.pumpAndSettle();

        final dailyRect = tester.getRect(find.text('日常学习'));
        final taRect = tester.getRect(
          find.byKey(const ValueKey('study-ta-center')),
        );
        final academicRect = tester.getRect(find.text('学业档案'));

        expect(taRect.top, greaterThan(dailyRect.bottom));
        expect(taRect.bottom, lessThan(academicRect.top));
        expect(tester.takeException(), isNull);
      },
    );
  });

  group('Campus low-balance alert badge in navigation', () {
    testWidgets('AppMobileNav shows alert dot on Campus tab only when true', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final alert = ValueNotifier<bool>(false);
      addTearDown(alert.dispose);

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light().copyWith(platform: TargetPlatform.android),
          home: ValueListenableBuilder<bool>(
            valueListenable: alert,
            builder: (context, hasAlert, _) => Scaffold(
              bottomNavigationBar: AppMobileNav(
                current: AppDestination.today,
                onSelect: (_) {},
                hasCampusAlert: hasAlert,
                homeworkCount: 3,
                hasUpdate: true,
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byTooltip('电费或校园卡余额偏低'), findsNothing);
      expect(find.text('3'), findsOneWidget);
      expect(find.byTooltip('有新版本可更新'), findsOneWidget);

      alert.value = true;
      await tester.pumpAndSettle();

      final tooltip = find.byTooltip('电费或校园卡余额偏低');
      expect(tooltip, findsOneWidget);
      final badge = tester.widget<Badge>(
        find.descendant(of: tooltip, matching: find.byType(Badge)),
      );
      expect(badge.smallSize, 8);
      expect(
        badge.backgroundColor,
        AppPalette.of(tester.element(find.byType(AppMobileNav))).warning,
      );
      expect(find.text('3'), findsOneWidget);
      expect(find.byTooltip('有新版本可更新'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('AppSidebar shows alert dot on Campus item only when true', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(960, 720);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final alert = ValueNotifier<bool>(false);
      addTearDown(alert.dispose);

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light(),
          home: ValueListenableBuilder<bool>(
            valueListenable: alert,
            builder: (context, hasAlert, _) => Scaffold(
              body: Row(
                children: [
                  AppSidebar(
                    current: AppDestination.today,
                    onSelect: (_) {},
                    hasCampusAlert: hasAlert,
                  ),
                  const Expanded(child: SizedBox.shrink()),
                ],
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byKey(const ValueKey('desktop-notice-campus')), findsNothing);
      expect(find.byTooltip('电费或校园卡余额偏低'), findsNothing);

      alert.value = true;
      await tester.pumpAndSettle();

      expect(
        find.byKey(const ValueKey('desktop-notice-campus')),
        findsOneWidget,
      );
      expect(find.byTooltip('电费或校园卡余额偏低'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });
}
