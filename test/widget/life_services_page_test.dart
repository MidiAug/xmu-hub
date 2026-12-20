import 'package:xmu_hub/features/campus_card/campus_card_power_page.dart';
import 'dart:async';
import 'dart:convert';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:xmu_hub/app/app_skeleton.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:xmu_hub/app/app_dialogs.dart';
import 'package:xmu_hub/app/app_form_controls.dart';
import 'package:xmu_hub/core/theme/app_theme.dart';
import 'package:xmu_hub/features/academic/academic_access.dart';
import 'package:xmu_hub/features/academic/academic_identity.dart';
import 'package:xmu_hub/features/browser/browser_session.dart';
import 'package:xmu_hub/features/campus_card/campus_card_providers.dart';
import 'package:xmu_hub/features/campus_card/campus_card_forms.dart';
import 'package:xmu_hub/features/campus_card/campus_card_records.dart';
import 'package:xmu_hub/features/campus_card/campus_card_cashier.dart';
import 'package:xmu_hub/features/lifestyle/life_services_page.dart';
import '../fixtures/campus_card_fixture.dart';
import 'package:xmu_hub/features/campus_card/electricity_provider.dart';
import '../fixtures/desktop_ui_capture.dart';

class _Directory extends ElectricityFixtureClient {
  @override
  Future<List<CardChoice>> areas() async => [
    const CardChoice('publicArea', '思明校区芙蓉区'),
  ];
  @override
  Future<List<CardChoice>> buildings(CardChoice area) async => [
    const CardChoice('publicBuilding', '测试楼'),
  ];
}

class _AreaRetryClient extends _Directory {
  int attempts = 0;
  final retry = Completer<void>();

  @override
  Future<List<CardChoice>> areas() async {
    if (++attempts == 1) {
      throw DioException(
        requestOptions: RequestOptions(path: '/fixture'),
        type: DioExceptionType.receiveTimeout,
      );
    }
    await retry.future;
    return super.areas();
  }
}

const identity = (ownerId: 1, userId: 1, assistId: null);
void main() {
  initializeDesktopUiCapture();
  setUpAll(loadDesktopUiCaptureFonts);
  Future<void> pump(
    WidgetTester tester,
    CampusCardFixtureClient client, {
    double width = 1104,
    bool dark = false,
    bool seed = true,
    List<Uri>? launched,
    bool launch = true,
    ElectricityClient Function() directory = _Directory.new,
    Map<CardElectricRoomKind, CardElectricRoom> rooms = const {},
    Widget home = const LifeServicesPage(),
  }) async {
    tester.view.physicalSize = Size(width, 840);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    SharedPreferences.setMockInitialValues({
      if (rooms.isNotEmpty)
        'campus_card_rooms_v1_1_1': jsonEncode({
          for (final entry in rooms.entries)
            entry.key.name: entry.value.toJson(),
        }),
      if (seed)
        campusCardCacheKey(identity): jsonEncode({
          'card': client.value.toJson(),
          'fetchedAt': DateTime.now().toIso8601String(),
        }),
    });
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          browserIdentityProvider.overrideWithValue(identity),
          campusCardClientFactoryProvider.overrideWithValue(() => client),
          electricityClientFactoryProvider.overrideWithValue(directory),
          academicIdentityResolverProvider.overrideWithValue(
            (uid) async => AcademicIdentity(
              username: '20260000000001',
              isCurrent: () async => true,
            ),
          ),
          campusCardCashierLauncherProvider.overrideWithValue((uri) async {
            launched?.add(uri);
            return launch;
          }),
        ],
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: desktopCaptureTheme(
            (dark ? AppTheme.dark() : AppTheme.light()).copyWith(
              platform: width < 500
                  ? TargetPlatform.android
                  : TargetPlatform.windows,
            ),
          ),
          builder: (context, child) => RepaintBoundary(
            key: const ValueKey('desktop-ui-capture'),
            child: MediaQuery(
              data: MediaQuery.of(
                context,
              ).copyWith(textScaler: TextScaler.linear(width == 320 ? 1.3 : 1)),
              child: child!,
            ),
          ),
          home: home,
        ),
      ),
    );
    if (client.pending == null || seed) {
      await tester.pumpAndSettle();
    } else {
      await tester.pump();
    }
  }

  Future<void> press(WidgetTester tester, Finder target) async {
    if (target.evaluate().isEmpty) {
      await tester.scrollUntilVisible(
        target,
        250,
        maxScrolls: 30,
        scrollable: find
            .descendant(
              of: find.byType(ListView).last,
              matching: find.byType(Scrollable),
            )
            .first,
      );
    }
    await tester.ensureVisible(target);
    await tester.pumpAndSettle();
    await tester.tap(target);
    await tester.pumpAndSettle();
  }

  Future<void> fill(WidgetTester tester, String label, String value) async {
    final f = find.widgetWithText(TextFormField, label);
    await tester.ensureVisible(f);
    await tester.enterText(f, value);
    await tester.pumpAndSettle();
  }

  Finder confirm(String label) => find.descendant(
    of: find.byType(AppDialogFrame),
    matching: find.widgetWithText(FilledButton, label),
  );
  for (final width in [320.0, 390.0, 1104.0]) {
    for (final dark in [false, true]) {
      testWidgets('native services and cached balance $width $dark', (
        tester,
      ) async {
        final client = CampusCardFixtureClient();
        await pump(tester, client, width: width, dark: dark);
        expect(find.text('¥128.50'), findsOneWidget);
        expect(client.fetchCount, 0);
        expect(find.textContaining('H5'), findsNothing);
        expect(find.text('小灵龙'), findsNothing);
        expect(find.textContaining('电量'), findsNothing);
        await captureDesktopUi(tester, 'native-card-home-$width-$dark');
        await press(tester, find.text('使用记录'));
        expect(find.byType(CampusCardRecordsPage), findsOneWidget);
        expect(client.pages, [1]);
        await captureDesktopUi(tester, 'native-card-records-$width-$dark');
        await press(tester, find.text('加载更多'));
        expect(client.pages, [1, 2]);
        expect(find.text('加载更多'), findsNothing);
        await press(tester, find.text('测试食堂16'));
        expect(find.text('交易详情'), findsOneWidget);
        expect(find.text('交易后余额'), findsOneWidget);
        expect(tester.takeException(), isNull);
      });
    }
  }
  testWidgets('cold error and loading never invent a zero balance', (
    tester,
  ) async {
    final client = CampusCardFixtureClient()..fail = true;
    await pump(tester, client, seed: false);
    expect(find.text('暂时无法读取校园卡'), findsOneWidget);
    expect(find.text('¥0.00'), findsNothing);
    final loading = CampusCardFixtureClient()
      ..pending = Completer<CampusCardInfo>();
    await pump(tester, loading, seed: false);
    expect(find.byType(AppSkeletonList), findsOneWidget);
    expect(find.text('¥0.00'), findsNothing);
    loading.pending!.complete(cardFixture());
    await tester.pumpAndSettle();
    expect(find.text('¥128.50'), findsOneWidget);
  });
  for (final width in [320.0, 1104.0]) {
    testWidgets('top-up confirms exact cents and keeps one order $width', (
      tester,
    ) async {
      final client = CampusCardFixtureClient(), launched = <Uri>[];
      await pump(
        tester,
        client,
        width: width,
        launched: launched,
        launch: false,
      );
      if (width > 500) {
        expect(
          tester
              .widget<AppButton>(find.widgetWithText(AppButton, '充值'))
              .onPressed,
          isNull,
        );
        expect(find.text('请在手机端充值'), findsOneWidget);
        expect(client.writes, isEmpty);
        return;
      }
      await press(tester, find.text('充值'));
      expect(find.byType(CampusCardPaymentPage), findsOneWidget);
      await fill(tester, '金额（元）', '50.25');
      await captureDesktopUi(tester, 'native-card-topup-$width');
      await press(tester, find.widgetWithText(AppButton, '前往支付宝'));
      expect(client.writes, isEmpty);
      await press(tester, find.text('取消'));
      expect(client.writes, isEmpty);
      await press(tester, find.widgetWithText(AppButton, '前往支付宝'));
      await press(tester, confirm('前往支付宝'));
      expect(client.writes, ['recharge']);
      expect(client.cents, 5025);
      expect(launched, hasLength(1));
      await press(tester, find.text('继续支付'));
      expect(client.writes, ['recharge']);
      expect(launched, hasLength(2));
      await press(tester, find.text('付款后核对余额'));
      expect(find.byType(CampusCardPaymentPage), findsNothing);
    });
  }
  testWidgets('anonymous selection, storage and edits survive payment outage', (
    tester,
  ) async {
    final client = CampusCardFixtureClient()..fail = true;
    await pump(
      tester,
      client,
      width: 360,
      seed: false,
      home: const CampusCardPowerPage(),
    );
    for (final label in ['园区', '思明校区', '芙蓉区', '楼栋', '测试楼']) {
      await press(tester, find.text(label));
    }
    await fill(tester, '房间号', '301');
    await press(tester, find.text('查询并保存'));
    expect(client.fetchCount, 0);
    expect(find.textContaining('100.00 度'), findsOneWidget);
    expect(
      (await SharedPreferences.getInstance()).getString(
        'campus_card_rooms_v1_1_1',
      ),
      contains('0301'),
    );
    await press(tester, find.text('修改宿舍'));
    expect(client.fetchCount, 0);
    await press(tester, find.text('个人房间').first);
    await press(tester, find.text('去缴费'));
    expect(find.textContaining('缴费服务暂不可用'), findsOneWidget);
    expect(find.textContaining('42.50'), findsOneWidget);
    expect(client.writes, isEmpty);
  });

  testWidgets('electricity area timeout retries the incomplete directory', (
    tester,
  ) async {
    final client = _AreaRetryClient();
    final card = CampusCardFixtureClient();
    await pump(tester, card, width: 360, directory: () => client);
    await press(tester, find.text('电费缴费'));
    expect(find.textContaining('连接超时'), findsOneWidget);
    expect(tester.getCenter(find.text('宿舍电费')).dx, closeTo(180, 1));
    await captureDesktopUi(tester, 'astra-electric-retry');
    await tester.tap(find.text('重试'));
    await tester.pump();
    expect(tester.widget<AppButton>(find.byType(AppButton)).busy, isTrue);
    client.retry.complete();
    await tester.pumpAndSettle();
    expect(client.attempts, 2);
    expect(find.text('园区'), findsOneWidget);
    expect(find.textContaining('连接超时'), findsNothing);
    expect(card.writes, isEmpty);
  });

  testWidgets('retry a failed next page without resetting the list', (
    tester,
  ) async {
    final client = CampusCardFixtureClient();
    await pump(tester, client, width: 390);
    await press(tester, find.text('使用记录'));
    client.fail = true;
    await press(tester, find.text('加载更多'));
    client.fail = false;
    await press(tester, find.text('重试'));
    // The failed session check never reached the records endpoint.
    expect(client.pages, [1, 2]);
    expect(find.text('加载更多'), findsNothing);
  });

  testWidgets('uncertain top-up cannot create a second order', (tester) async {
    final client = CampusCardFixtureClient()..uncertain = true;
    final launched = <Uri>[];
    await pump(tester, client, width: 390, launched: launched);
    await press(tester, find.text('充值'));
    await fill(tester, '金额（元）', '10');
    await press(tester, find.widgetWithText(AppButton, '前往支付宝'));
    await press(tester, confirm('前往支付宝'));
    expect(client.writes, ['recharge']);
    expect(launched, isEmpty);
    expect(find.text('核对账户'), findsOneWidget);
    expect(find.text('继续支付'), findsNothing);
  });
  for (final width in [320.0, 1104.0]) {
    testWidgets(
      'native electricity hierarchy checks room before payment $width',
      (tester) async {
        final client = CampusCardFixtureClient();
        await pump(tester, client, width: width);
        await press(tester, find.text('电费缴费'));
        await press(tester, find.text('园区'));
        await press(tester, find.text('思明校区'));
        await press(tester, find.text('芙蓉区'));
        await press(tester, find.text('楼栋'));
        await press(tester, find.text('测试楼'));
        await fill(tester, '房间号', '301');
        await press(tester, find.text('查询并保存'));
        expect(find.textContaining('42.50'), findsOneWidget);
        expect(client.electricDirectoryReads, 0);
        expect(client.writes, isEmpty);
        await captureDesktopUi(tester, 'native-card-electricity-$width');
        if (width > 500) {
          expect(
            tester
                .widget<AppButton>(find.widgetWithText(AppButton, '去缴费'))
                .onPressed,
            isNull,
          );
          expect(find.text('请在手机端缴费'), findsOneWidget);
          expect(client.writes, isEmpty);
          return;
        }
        await press(tester, find.text('去缴费'));
        await fill(tester, '金额（元）', '20');
        await press(tester, find.widgetWithText(AppButton, '前往支付宝'));
        await press(tester, confirm('前往支付宝'));
        expect(client.writes, ['electricity']);
        expect(client.cents, 2000);
        await tester.pump(const Duration(seconds: 3));
      },
    );
  }
  testWidgets('select either saved room then pay and allows manual editing', (
    tester,
  ) async {
    final client = CampusCardFixtureClient();
    await pump(
      tester,
      client,
      width: 390,
      rooms: {
        CardElectricRoomKind.personal: electricRoomFixture('0301'),
        CardElectricRoomKind.shared: electricRoomFixture('0300'),
      },
    );
    await press(tester, find.text('电费缴费'));
    expect(find.text('上次选择的宿舍'), findsOneWidget);
    expect(client.electricDirectoryReads, 0);
    expect(find.text('园区'), findsNothing);
    expect(find.text('当前宿舍'), findsOneWidget);
    expect(find.textContaining('42.50'), findsOneWidget);
    expect(find.textContaining('58.25'), findsOneWidget);
    await captureDesktopUi(tester, 'native-electricity-two-rooms');
    await press(tester, find.text('个人房间').first);
    await press(tester, find.text('去缴费'));
    expect(find.byType(CampusCardPaymentPage), findsOneWidget);
    expect(find.textContaining('0301'), findsOneWidget);
    expect(client.writes, isEmpty);
    await press(tester, find.text('修改宿舍'));
    expect(find.byType(CampusCardPaymentPage), findsNothing);
    await press(tester, find.text('公共客厅').first);
    await press(tester, find.text('去缴费'));
    expect(find.byType(CampusCardPaymentPage), findsOneWidget);
    expect(find.textContaining('0300'), findsOneWidget);
    await fill(tester, '金额（元）', '20');
    await press(tester, find.widgetWithText(AppButton, '前往支付宝'));
    expect(find.textContaining('公共客厅'), findsWidgets);
    expect(client.writes, isEmpty);
    await press(tester, find.text('取消'));
  });
  testWidgets('desktop direct payment route cannot create an order', (
    tester,
  ) async {
    final client = CampusCardFixtureClient();
    await pump(
      tester,
      client,
      home: CampusCardPaymentPage(room: electricRoomFixture('0301')),
    );
    await fill(tester, '金额（元）', '20');
    expect(
      tester
          .widget<AppButton>(find.widgetWithText(AppButton, '前往支付宝'))
          .onPressed,
      isNull,
    );
    expect(find.text('请在手机端缴费'), findsOneWidget);
    expect(client.writes, isEmpty);
  });
  testWidgets(
    'directory shows card and personal electricity only, without inventing a balance',
    (tester) async {
      await pump(
        tester,
        CampusCardFixtureClient(),
        home: const Scaffold(
          body: Center(child: LifeServiceBalancesTrailing()),
        ),
      );
      expect(find.text('校园卡'), findsOneWidget);
      expect(find.text('¥128.50'), findsOneWidget);
      expect(find.text('电费'), findsOneWidget);
      expect(find.text('—'), findsOneWidget);
      expect(find.textContaining('公共客厅'), findsNothing);
    },
  );
  testWidgets('native bills use monthly categories and transaction details', (
    tester,
  ) async {
    await pump(tester, CampusCardFixtureClient());
    await press(tester, find.text('我的账单'));
    expect(find.text('本月合计'), findsOneWidget);
    await captureDesktopUi(tester, 'native-card-bills');
    await press(tester, find.text('餐饮'));
    await press(tester, find.text('测试食堂0'));
    expect(find.text('交易详情'), findsOneWidget);
  });
  testWidgets(
    'native loss is confirmed and status comes back from the server',
    (tester) async {
      final client = CampusCardFixtureClient();
      await pump(tester, client);
      await press(tester, find.text('卡片挂失'));
      await fill(tester, '校园卡查询密码', '123456');
      await press(tester, find.widgetWithText(AppButton, '挂失校园卡'));
      await press(tester, find.text('取消'));
      expect(client.writes, isEmpty);
      await press(tester, find.widgetWithText(AppButton, '挂失校园卡'));
      await press(tester, confirm('挂失校园卡'));
      expect(client.writes, ['lost']);
      expect(find.text('已挂失'), findsOneWidget);
      await tester.pump(const Duration(seconds: 3));
    },
  );
  testWidgets(
    'password reset only sends SMS on request and respects cooldown',
    (tester) async {
      final client = CampusCardFixtureClient();
      await pump(tester, client);
      await press(tester, find.text('修改查询密码'));
      expect(client.writes, isEmpty);
      await press(tester, find.text('发送验证码'));
      expect(client.writes, ['sms']);
      expect(find.text('120秒后重发'), findsOneWidget);
      await fill(tester, '新查询密码', '123456');
      await fill(tester, '确认新密码', '123456');
      await fill(tester, '短信验证码', '654321');
      await captureDesktopUi(tester, 'native-card-password');
      await press(tester, find.widgetWithText(AppButton, '修改密码'));
      await press(tester, confirm('修改密码'));
      expect(client.writes, ['sms', 'password']);
      await tester.pump(const Duration(seconds: 3));
    },
  );
}
