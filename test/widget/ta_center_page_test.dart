import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:cookie_jar/cookie_jar.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:xmu_rollcall/app/chrome.dart';
import 'package:xmu_rollcall/core/cache/cache_registry.dart';
import 'package:xmu_rollcall/core/storage/secure_store.dart';
import 'package:xmu_rollcall/core/theme/app_theme.dart';
import 'package:xmu_rollcall/core/theme/app_tokens.dart';
import 'package:xmu_rollcall/features/academic/academic_access.dart';
import 'package:xmu_rollcall/features/academic/academic_identity.dart';
import 'package:xmu_rollcall/features/academic/academic_session.dart';
import 'package:xmu_rollcall/features/browser/browser_session.dart';
import 'package:xmu_rollcall/features/browser/browser_preferences.dart';
import 'package:xmu_rollcall/features/homework/homework_providers.dart';
import 'package:xmu_rollcall/features/ta_grading/ta_grading_page.dart';
import 'package:xmu_rollcall/features/ta_grading/ta_providers.dart';
import 'package:xmu_rollcall/features/ta_management/ta_center_page.dart';
import 'package:xmu_rollcall/features/ta_management/ta_management_providers.dart';

import '../fixtures/preview_fonts.dart';
import '../fixtures/desktop_ui_capture.dart';
import '../fixtures/ta_http_fixture.dart';

final _now = DateTime(2026, 12, 3, 12, 30);
DateTime _clock = _now;
const _identity = (ownerId: 1, userId: 1, assistId: null);
final _snapshot = TaManagementSnapshot(
  fetchedAt: _now,
  activeBatch: const TaBatchSetting(
    wid: 'batch-1',
    termLabel: '2026秋季助教批次',
    applyStart: '2026-09-01',
    applyEnd: '2026-09-15',
    assessStart: '2026-12-01',
    assessEnd: '2026-12-31',
    active: true,
  ),
  applications: const [
    TaApplicationRecord(
      courseName: '机器学习与模式识别的长课程名称用于验证单行截断行为',
      className: '一班',
      termLabel: '2026秋季',
      statusLabel: '审核通过',
      appliedAt: '2026-09-03',
    ),
  ],
  assessments: const [
    TaAssessmentRecord(
      courseName: '机器学习考核',
      teacher: '陈老师',
      statusLabel: '考核完成',
      resultLabel: '优秀',
      actualHours: 32,
      recognizedCredits: 2,
      teacherComment: '认真负责',
    ),
  ],
);

typedef _Query = ({int page, String? keyword, String? batch});

class _Client extends TaManagementClient {
  _Client() : super(AcademicSession(store: SecureStore.memory()));
  int overviews = 0;
  Object? failure;
  TaManagementSnapshot? snapshot;
  final queries = <_Query>[];
  Completer<TaTeachingClassPage>? pending;

  @override
  Future<TaManagementSnapshot> fetchOverview({
    required int uid,
    CookieJar? sso,
    String? username,
    String? password,
    DateTime? now,
  }) async {
    overviews++;
    if (failure case final error?) throw error;
    return snapshot ?? _snapshot;
  }

  @override
  Future<TaTeachingClassPage> fetchTeachingClasses({
    required int uid,
    String? batchWid,
    String? keyword,
    String? source,
    String? department,
    int pageNumber = 1,
    int pageSize = 20,
    CookieJar? sso,
    String? username,
    String? password,
  }) async {
    queries.add((page: pageNumber, keyword: keyword, batch: batchWid));
    if (pending case final value?) return value.future;
    return TaTeachingClassPage(
      items: List.generate(
        pageNumber == 1 ? 20 : 1,
        (i) => TaTeachingClassItem(
          courseName:
              '${keyword?.isNotEmpty == true ? keyword : '教学班'}课程${(pageNumber - 1) * 20 + i + 1}',
          department: '信息学院',
          teacher: '林老师',
          credits: 2,
          totalHours: 32,
          enrolledCount: 40,
          applied: i == 0,
        ),
      ),
      totalSize: 21,
      pageNumber: pageNumber,
      pageSize: pageSize,
    );
  }
}

Future<void> _pump(
  WidgetTester tester,
  _Client client, {
  bool management = false,
  bool dark = false,
  bool loggedIn = true,
  Size size = const Size(1104, 771),
  Map<String, Object> cache = const {},
  List<Uri>? launched,
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  SharedPreferences.setMockInitialValues({
    ...cache,
    if (launched != null)
      WebsiteOpenModeController.key: WebsiteOpenMode.systemBrowser.name,
  });
  final repo = await TaHttpFixture().repository();
  addTearDown(repo.dispose);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        browserIdentityProvider.overrideWithValue(
          loggedIn ? _identity : (ownerId: null, userId: null, assistId: null),
        ),
        if (launched != null)
          websiteExternalLauncherProvider.overrideWithValue((uri) async {
            launched.add(uri);
            return true;
          }),
        cacheClockProvider.overrideWithValue(() => _clock),
        academicIdentityResolverProvider.overrideWithValue(
          (uid) async =>
              AcademicIdentity(username: 'test', isCurrent: () async => true),
        ),
        taManagementClientFactoryProvider.overrideWithValue(() => client),
        taRepositoryProvider.overrideWith((ref) async => repo),
        currentTeachingCoursesProvider.overrideWith((ref) async => const []),
      ],
      child: MaterialApp(
        theme: desktopCaptureTheme(
          (dark ? AppTheme.dark() : AppTheme.light()).copyWith(
            platform: size.width < 500
                ? TargetPlatform.android
                : TargetPlatform.windows,
          ),
        ),
        home: AppDensityScope(
          child: RepaintBoundary(
            key: const ValueKey('ta-capture'),
            child: TaCenterPage(
              initialTab: management
                  ? TaCenterTab.management
                  : TaCenterTab.grading,
            ),
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

Future<void> _tap(WidgetTester tester, String text) async {
  await tester.ensureVisible(find.text(text).first);
  await tester.pumpAndSettle();
  await tester.tap(find.text(text).first);
  await tester.pumpAndSettle();
}

void main() {
  setUpAll(() async {
    await loadDesktopPreviewFonts();
    await loadDesktopUiCaptureFonts();
  });
  setUp(() => _clock = _now);

  testWidgets(
    'default grading embeds one scaffold and switches to management',
    (tester) async {
      final client = _Client();
      await _pump(tester, client);
      expect(find.text('助教中心'), findsOneWidget);
      expect(find.byType(SubpageScaffold), findsOneWidget);
      expect(
        tester.widget<TaGradingPage>(find.byType(TaGradingPage)).embedded,
        isTrue,
      );
      expect(find.text('还没有助教课程'), findsOneWidget);
      expect(client.overviews, 0);
      await _tap(tester, '助教管理');
      expect(client.overviews, 1);
      expect(client.queries, isEmpty);
      expect(find.text('2026秋季助教批次'), findsOneWidget);
      expect(find.text('申请开始 2026-09-01'), findsOneWidget);
      expect(find.text('考核截止 2026-12-31'), findsOneWidget);
      expect(find.text('最后同步 2026-12-03 12:30'), findsOneWidget);
      expect(find.text('审核通过'), findsOneWidget);
      expect(find.text('申请时间 2026-09-03'), findsOneWidget);
      expect(find.byType(AppTruncatedText), findsWidgets);
      await _tap(tester, '考核与学分');
      expect(find.text('机器学习考核'), findsOneWidget);
      expect(find.text('任课教师 陈老师'), findsOneWidget);
      expect(find.text('考核结果 优秀'), findsOneWidget);
      expect(find.text('实际学时 32.0'), findsOneWidget);
      expect(find.text('认定学分 2.0'), findsOneWidget);
      expect(find.text('评语 认真负责'), findsOneWidget);
      await tester.ensureVisible(find.text('暂无学分认定记录'));
      expect(find.text('暂无学分认定记录'), findsOneWidget);
      await _tap(tester, '作业批改');
      expect(find.text('还没有助教课程'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'permission denied degrades gently and grading remains available',
    (tester) async {
      final client = _Client()..failure = const AcademicApplicationDenied();
      await _pump(tester, client, management: true);
      expect(find.text('当前账号暂无研究生助教管理权限'), findsOneWidget);
      expect(find.text('打开官方页面'), findsOneWidget);
      expect(find.text('重试'), findsOneWidget);
      expect(find.byType(Panel), findsOneWidget);
      await _tap(tester, '作业批改');
      expect(find.text('还没有助教课程'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('classes load on demand, search remotely and append next page', (
    tester,
  ) async {
    final client = _Client();
    await _pump(tester, client, management: true);
    expect(client.queries, isEmpty);
    await _tap(tester, '可申请教学班');
    expect(client.queries, [(page: 1, keyword: '', batch: 'batch-1')]);
    expect(find.text('已加载 20 条，共 21 条'), findsOneWidget);
    await tester.enterText(find.byType(TextField), '算法');
    await _tap(tester, '搜索');
    expect(client.queries.last, (page: 1, keyword: '算法', batch: 'batch-1'));
    expect(find.text('算法课程1'), findsOneWidget);
    await tester.dragUntilVisible(
      find.text('加载更多'),
      find.byType(ListView).first,
      const Offset(0, -600),
    );
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('加载更多'));
    await tester.pumpAndSettle();
    client.pending = Completer<TaTeachingClassPage>();
    await tester.tap(find.text('加载更多'));
    await tester.pump();
    expect(
      tester.widget<AppButton>(find.widgetWithText(AppButton, '加载更多')).busy,
      isTrue,
    );
    expect(client.queries.last, (page: 2, keyword: '算法', batch: 'batch-1'));
    client.pending!.complete(
      TaTeachingClassPage(
        items: const [TaTeachingClassItem(courseName: '算法课程21')],
        totalSize: 21,
        pageNumber: 2,
        pageSize: 20,
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('算法课程1'), findsOneWidget);
    expect(find.text('算法课程21'), findsOneWidget);
    expect(find.text('加载更多'), findsNothing);
    await tester.fling(
      find.byType(ListView).first,
      const Offset(0, 5000),
      10000,
    );
    await tester.pumpAndSettle();
    await _tap(tester, '我的申请');
    await _tap(tester, '可申请教学班');
    expect(client.queries.length, 3);
    expect(find.text('已加载 21 条，共 21 条'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('login and ordinary errors provide recovery', (tester) async {
    await _pump(tester, _Client(), management: true, loggedIn: false);
    expect(find.text('请先登录'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
    final client = _Client()..failure = const FormatException('unavailable');
    await _pump(tester, client, management: true);
    expect(find.text('暂时无法读取助教管理信息'), findsOneWidget);
    client.failure = null;
    _clock = _now.add(const Duration(seconds: 16));
    await _tap(tester, '重试');
    expect(find.text('2026秋季助教批次'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  for (final dark in [false, true]) {
    for (final size in [const Size(390, 844), const Size(1104, 771)]) {
      testWidgets('all sections fit $size dark=$dark', (tester) async {
        await _pump(
          tester,
          _Client(),
          management: true,
          dark: dark,
          size: size,
        );
        for (final section in ['我的申请', '考核与学分', '可申请教学班']) {
          await _tap(tester, section);
          expect(tester.takeException(), isNull);
          if (Platform.environment['CAPTURE_TA_CENTER'] == '1') {
            final boundary = tester.renderObject<RenderRepaintBoundary>(
              find.byKey(const ValueKey('ta-capture')),
            );
            await tester.runAsync(() async {
              final image = await boundary.toImage();
              final bytes = await image.toByteData(
                format: ui.ImageByteFormat.png,
              );
              final path =
                  '${Directory.systemTemp.path}/ta-center-${size.width.toInt()}-$dark-$section.png';
              await File(path).writeAsBytes(bytes!.buffer.asUint8List());
              image.dispose();
            });
          }
        }
      });
    }
  }

  testWidgets(
    'official actions open the management portal and refresh is available',
    (tester) async {
      final launched = <Uri>[];
      final client = _Client();
      await _pump(tester, client, management: true, launched: launched);
      await _tap(tester, '前往官方系统办理');
      await tester.tap(find.byType(AppIconButton).last);
      await tester.pumpAndSettle();
      expect(launched, [taManagementWebUri, taManagementWebUri]);
      _clock = _now.add(const Duration(seconds: 16));
      await tester.tap(find.byType(AppRefreshButton));
      await tester.pumpAndSettle();
      expect(client.overviews, 2);
      expect(client.queries, isEmpty);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('empty batch and applications, populated credit recognition', (
    tester,
  ) async {
    final client = _Client()
      ..snapshot = TaManagementSnapshot(
        fetchedAt: _now,
        creditRecognitions: const [
          TaCreditRecognitionRecord(
            courseName: '助教实践',
            termLabel: '2026秋季',
            recognizedCredits: 1,
            statusLabel: '认定完成',
          ),
        ],
      );
    await _pump(tester, client, management: true);
    expect(find.text('当前无开放批次'), findsOneWidget);
    expect(find.text('暂无助教申请记录'), findsOneWidget);
    await _tap(tester, '考核与学分');
    expect(find.text('暂无考核记录'), findsOneWidget);
    expect(find.text('助教实践'), findsOneWidget);
    expect(find.text('认定学分 1.0'), findsOneWidget);
    expect(find.text('认定完成'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('fresh cached overview is visible without remote class queries', (
    tester,
  ) async {
    final client = _Client();
    await _pump(
      tester,
      client,
      management: true,
      cache: {taManagementCacheKey(_identity): jsonEncode(_snapshot.toJson())},
    );
    expect(find.text('2026秋季助教批次'), findsOneWidget);
    expect(client.overviews, 0);
    expect(client.queries, isEmpty);
  });
}
