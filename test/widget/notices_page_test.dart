import 'dart:ui' show PointerDeviceKind;

import 'package:flutter/services.dart';
import 'package:xmu_hub/app/chrome.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:xmu_hub/core/theme/app_theme.dart';
import 'package:xmu_hub/core/theme/app_tokens.dart';
import 'package:xmu_hub/features/academic/academic_student_profile_provider.dart';
import 'package:xmu_hub/features/auth/auth_controller.dart';
import 'package:xmu_hub/features/auth/auth_models.dart';
import 'package:xmu_hub/features/auth/auth_repository.dart';
import 'package:xmu_hub/features/notices/notice_client.dart';
import 'package:xmu_hub/features/notices/notice_models.dart';
import 'package:xmu_hub/features/notices/notice_providers.dart';
import 'package:xmu_hub/features/notices/notices_page.dart';

import '../fixtures/preview_fonts.dart';
import '../fixtures/desktop_ui_capture.dart';

class _FakeNoticeClient extends CampusNoticeClient {
  @override
  Future<NoticeListSnapshot> fetchNoticeList(
    NoticeSource source, {
    int limit = 30,
    NoticeListSnapshot? cached,
  }) async => NoticeListSnapshot(_items(source));

  List<CampusNoticeItem> _items(NoticeSource source) {
    switch (source.id) {
      case 'jwc':
        return <CampusNoticeItem>[
          CampusNoticeItem(
            id: 'jwc_1',
            sourceId: 'jwc',
            sourceTitle: '教务处',
            title: '关于2026-2027学年春季学期选课与评教的通知',
            url: 'https://jwc.xmu.edu.cn/info/1002/8891.htm',
            publishedAt: DateTime(2026, 11, 29),
            tags: const <String>['评教', '选课'],
            suggestedAction: '前往教务办理',
          ),
        ];
      case 'xsc':
        return <CampusNoticeItem>[
          CampusNoticeItem(
            id: 'xsc_1',
            sourceId: 'xsc',
            sourceTitle: '学生处',
            title: '关于2026年寒假离留校登记及医保报销截止的通知',
            url: 'https://xsc.xmu.edu.cn/info/1001/5510.htm',
            publishedAt: DateTime(2026, 11, 28),
            tags: const <String>['离留校', '医保', '截止'],
            suggestedAction: '查看学工与指南',
          ),
        ];
      case 'informatics':
        return <CampusNoticeItem>[
          CampusNoticeItem(
            id: 'info_1',
            sourceId: 'informatics',
            sourceTitle: '信息学院',
            title: '信息学院本科生国家奖学金评审公示',
            url: 'https://informatics.xmu.edu.cn/info/1010/3201.htm',
            publishedAt: DateTime(2026, 11, 27),
            tags: const <String>['奖学金'],
            suggestedAction: '查看学工与指南',
          ),
        ];
      default:
        return const <CampusNoticeItem>[];
    }
  }

  @override
  Future<String> fetchNoticeBody(Uri url) async {
    if (url.host.startsWith('jwc')) {
      return '教务处正文内容：请各位同学在规定时间内完成本学期评教与下学期选课。';
    }
    if (url.host.startsWith('xsc')) {
      return '学生处正文内容：请于截止日期前提交寒假离留校登记表。';
    }
    return '信息学院正文内容：现将本年度奖学金拟推荐名单予以公示。';
  }
}

class _StubStudentProfileNotifier extends AcademicStudentProfileNotifier {
  @override
  Future<AcademicStudentProfile?> build(int arg) async =>
      const AcademicStudentProfile(
        college: '信息学院',
        major: '软件工程',
        educationLevel: '本科生',
      );
}

class _FakeAuthRepository extends Fake implements AuthRepository {}

class _StubAuthController extends AuthController {
  _StubAuthController() : super(_FakeAuthRepository()) {
    state = const AuthState(
      status: AuthStatus.signedIn,
      profile: UserProfile(id: 42, name: '测试同学'),
    );
  }
}

Widget _wrap({required Widget child, bool dark = false}) => ProviderScope(
  overrides: [
    authControllerProvider.overrideWith((ref) => _StubAuthController()),
    campusNoticeClientProvider.overrideWithValue(_FakeNoticeClient()),
    academicStudentProfileProvider.overrideWith(
      () => _StubStudentProfileNotifier(),
    ),
  ],
  child: MaterialApp(
    theme: desktopCaptureTheme(dark ? AppTheme.dark() : AppTheme.light()),
    home: RepaintBoundary(
      key: const ValueKey('desktop-ui-capture'),
      child: AppDensityScope(child: child),
    ),
  ),
);

void main() {
  initializeDesktopUiCapture();
  setUpAll(() async {
    await loadDesktopPreviewFonts();
    await loadDesktopUiCaptureFonts();
  });

  testWidgets('list rows support Tab, Enter, Space and pointer cancellation', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1180, 820);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(_wrap(child: const NoticesPage()));
    await tester.pumpAndSettle();

    Finder surface(String title) => find
        .ancestor(
          of: find.text(title).first,
          matching: find.byType(AppHoverSurface),
        )
        .first;
    BoxDecoration decoration(Finder row) =>
        tester
                .widget<AnimatedContainer>(
                  find
                      .descendant(
                        of: row,
                        matching: find.byType(AnimatedContainer),
                      )
                      .first,
                )
                .decoration!
            as BoxDecoration;
    final row = surface('关于2026年寒假离留校登记及医保报销截止的通知');
    final idle = decoration(row).color;
    final pointer = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await pointer.addPointer(location: Offset.zero);
    await pointer.moveTo(tester.getCenter(row));
    await tester.pumpAndSettle();
    final hover = decoration(row).color;
    expect(hover, isNot(idle));
    await pointer.down(tester.getCenter(row));
    await tester.pumpAndSettle();
    expect(decoration(row).color, isNot(hover));
    expect(decoration(row).border!.top.color.a, 0);
    await pointer.moveTo(const Offset(1170, 810));
    await pointer.up();
    await tester.pumpAndSettle();
    expect(decoration(row).color, idle);
    expect(find.textContaining('教务处正文内容'), findsOneWidget);

    Future<void> tabTo(Finder target) async {
      final detector = tester.widget<FocusableActionDetector>(
        find
            .descendant(
              of: target,
              matching: find.byType(FocusableActionDetector),
            )
            .first,
      );
      // Start outside the row and traverse with real keyboard events.
      FocusManager.instance.primaryFocus?.unfocus();
      await tester.pump();
      for (var i = 0; i < 40; i++) {
        await tester.sendKeyEvent(LogicalKeyboardKey.tab);
        await tester.pumpAndSettle();
        if (detector.focusNode!.hasFocus) break;
      }
      expect(detector.focusNode!.hasFocus, isTrue);
      expect(
        decoration(target).border!.top.color,
        AppPalette.of(tester.element(target)).focus,
      );
    }

    await tabTo(row);
    await captureDesktopUi(tester, 'slice-d-notices-keyboard-focus');
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(find.textContaining('学生处正文内容'), findsOneWidget);
    await tabTo(surface('关于2026-2027学年春季学期选课与评教的通知'));
    await tester.sendKeyEvent(LogicalKeyboardKey.space);
    await tester.pumpAndSettle();
    expect(find.textContaining('教务处正文内容'), findsOneWidget);

    // Pointer activation keeps actual focus without a keyboard focus ring.
    await pointer.moveTo(tester.getCenter(row));
    await pointer.down(tester.getCenter(row));
    await pointer.up();
    await tester.pumpAndSettle();
    expect(find.textContaining('学生处正文内容'), findsOneWidget);
    expect(decoration(row).border!.top.color.a, 0);
    await captureDesktopUi(tester, 'slice-d-notices-pointer-selected');
    await pointer.removePointer();
    await tabTo(row);
    expect(tester.takeException(), isNull);
  }, variant: TargetPlatformVariant.only(TargetPlatform.windows));

  setUp(() {
    SharedPreferences.setMockInitialValues(<String, Object>{});
  });

  testWidgets('wide desktop layout shows split-pane reader, search, and scope filter', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1180, 820);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(_wrap(child: const NoticesPage()));
    await tester.pumpAndSettle();

    expect(find.text('校内通知'), findsOneWidget);
    expect(find.byKey(const ValueKey('notices-reader-pane')), findsOneWidget);
    // First notice is auto-selected and its body is rendered in the right pane.
    expect(find.textContaining('教务处正文内容'), findsOneWidget);
    expect(find.text('查看原文'), findsOneWidget);

    // Selecting another notice updates the right reading pane.
    await tester.tap(find.text('信息学院本科生国家奖学金评审公示'));
    await tester.pumpAndSettle();
    expect(find.textContaining('信息学院正文内容'), findsOneWidget);

    // Scope filter switches to college-only notices.
    await tester.tap(find.text('学院'));
    await tester.pumpAndSettle();
    expect(find.text('信息学院本科生国家奖学金评审公示'), findsWidgets);
    expect(find.text('关于2026-2027学年春季学期选课与评教的通知'), findsNothing);

    // Switch back to all and filter by search query.
    await tester.tap(find.text('全部'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const ValueKey('notices-search-field')),
      '医保',
    );
    await tester.pumpAndSettle();
    expect(find.text('关于2026年寒假离留校登记及医保报销截止的通知'), findsWidgets);
    expect(find.text('信息学院本科生国家奖学金评审公示'), findsNothing);

    expect(tester.takeException(), isNull);
  });

  testWidgets('390px narrow dark screen renders without overflow and pushes detail page', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(_wrap(child: const NoticesPage(), dark: true));
    await tester.pumpAndSettle();

    // Narrow layout uses single-column list without embedded reader pane.
    expect(find.byKey(const ValueKey('notices-reader-pane')), findsNothing);
    expect(find.text('关于2026-2027学年春季学期选课与评教的通知'), findsOneWidget);
    expect(tester.takeException(), isNull);

    // Tapping a notice opens NoticeDetailPage with plain-text body and action.
    await tester.tap(find.text('关于2026-2027学年春季学期选课与评教的通知'));
    await tester.pumpAndSettle();

    expect(find.text('通知详情'), findsOneWidget);
    expect(find.textContaining('教务处正文内容'), findsOneWidget);
    expect(find.text('查看原文'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
