import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:xmu_hub/app/app_glass_surface.dart';
import 'package:xmu_hub/app/app_page_routes.dart';
import 'package:xmu_hub/core/theme/app_theme.dart';

void main() {
  for (final width in [960.0, 1920.0]) {
    for (final rtl in [false, true]) {
      testWidgets('desktop navigation stays local at $width rtl=$rtl', (
        tester,
      ) async {
        tester.view.physicalSize = Size(width, 780);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        String? result;
        final field = TextEditingController(text: '保留的搜索');
        addTearDown(field.dispose);
        await tester.pumpWidget(
          _app(rtl: rtl, field: field, onResult: (value) => result = value),
        );
        await tester.tap(find.text('打开详情'));
        await tester.pump();
        await tester.pump();
        final destination = find.byKey(const ValueKey('route-destination'));
        // Desktop stays centered (no horizontal left-right sweep); micro-scale settles promptly.
        final initialCenter = tester.getCenter(destination);
        expect(initialCenter.dx, closeTo(width / 2, .1));
        await tester.pump(const Duration(milliseconds: 50));
        expect(tester.getCenter(destination).dx, closeTo(width / 2, .1));
        await tester.pumpAndSettle();
        expect(tester.getTopLeft(destination), Offset.zero);
        await tester.tap(find.text('完成并返回'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 50));
        expect(tester.getCenter(destination).dx, closeTo(width / 2, .1));
        await tester.pumpAndSettle();
        expect(result, 'finished');
        expect(find.text('保留的搜索'), findsOneWidget);
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox.shrink());
      });
    }
  }

  testWidgets('an opening subpage can reverse from its current position', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1120, 780);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final field = TextEditingController(text: '保留的输入');
    addTearDown(field.dispose);
    String? result;
    await tester.pumpWidget(_app(field: field, onResult: (v) => result = v));
    await tester.tap(find.text('打开详情'));
    await tester.pump();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    final destination = find.byKey(const ValueKey('route-destination'));
    final before = tester.getSize(destination);
    await tester.tap(find.text('完成并返回'));
    await tester.pump();
    expect(tester.getSize(destination).width, closeTo(before.width, .1));
    await tester.pumpAndSettle();
    expect(destination, findsNothing);
    expect(result, 'finished');
    expect(find.text('保留的输入'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('reduced motion presents and returns without a transition wait', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1120, 780);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final field = TextEditingController(text: '原有输入');
    addTearDown(field.dispose);
    String? result;
    await tester.pumpWidget(
      _app(reduced: true, field: field, onResult: (value) => result = value),
    );
    await tester.tap(find.text('打开详情'));
    await tester.pump();
    final destination = find.byKey(const ValueKey('route-destination'));
    expect(tester.getTopLeft(destination), Offset.zero);
    await tester.pump();
    expect(tester.binding.hasScheduledFrame, false);
    await tester.tap(find.text('完成并返回'));
    await tester.pump();
    await tester.pump();
    expect(destination, findsNothing);
    expect(result, 'finished');
    expect(find.text('原有输入'), findsOneWidget);
    expect(tester.binding.hasScheduledFrame, false);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets(
    'mobile touch transition uses staged micro-slide, snapshot, glass suspension, and preserves state',
    (tester) async {
      tester.view.physicalSize = const Size(412, 915);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      var mounts = 0;
      ValueNotifier<bool>? suspendedNotifier;
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light().copyWith(platform: TargetPlatform.android),
          onGenerateRoute: (settings) => AppPageRoutes.buildRoot<void>(
            (context) => Scaffold(
              key: const ValueKey('mobile-root-page'),
              body: TextButton(
                onPressed: () => AppPageRoutes.push<void>(
                  context,
                  _MountCounterPage(
                    onMount: () => mounts++,
                    onMotionScope: (notifier) => suspendedNotifier = notifier,
                  ),
                ),
                child: const Text('打开移动详情'),
              ),
            ),
            settings: settings,
          ),
        ),
      );
      await tester.tap(find.text('打开移动详情'));
      await tester.pump();
      // 35% of 260ms push: outgoing root has faded out cleanly while incoming
      // is gently sliding in from +8% width (~33px) without double-page ghosting.
      await tester.pump(const Duration(milliseconds: 91));
      final page = find.byKey(const ValueKey('mobile-mount-counter'));
      final midLeft = tester.getTopLeft(page).dx;
      expect(midLeft, greaterThan(1));
      expect(midLeft, lessThanOrEqualTo(412 * kRoutePrimarySlideFraction + 0.5));
      expect(mounts, 1);
      expect(suspendedNotifier?.value, isTrue);
      expect(find.byType(SnapshotWidget), findsWidgets);

      final rootFades = tester.widgetList<FadeTransition>(
        find.ancestor(
          of: find.byKey(const ValueKey('mobile-root-page')),
          matching: find.byType(FadeTransition),
        ),
      );
      final incomingFades = tester.widgetList<FadeTransition>(
        find.ancestor(
          of: page,
          matching: find.byType(FadeTransition),
        ),
      );
      expect(rootFades.first.opacity.value, closeTo(0.0, 1e-3));
      expect(incomingFades.last.opacity.value, lessThan(0.25));

      await tester.pumpAndSettle();
      expect(tester.getTopLeft(page).dx, closeTo(0, .1));
      expect(mounts, 1);
      expect(suspendedNotifier?.value, isFalse);

      // Pop reverse symmetry: 35% into 230ms pop (~81ms), top page has faded
      // to 0.0 before the underlying root page fades back in.
      Navigator.of(tester.element(page)).pop();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 81));
      final poppingFades = tester.widgetList<FadeTransition>(
        find.ancestor(of: page, matching: find.byType(FadeTransition)),
      );
      final returningRootFades = tester.widgetList<FadeTransition>(
        find.ancestor(
          of: find.byKey(const ValueKey('mobile-root-page')),
          matching: find.byType(FadeTransition),
        ),
      );
      expect(poppingFades.last.opacity.value, closeTo(0.0, 1e-3));
      expect(returningRootFades.first.opacity.value, lessThan(0.25));

      await tester.pumpAndSettle();
      expect(page, findsNothing);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets('vertical modal route keeps vertical slide without horizontal shift', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(412, 915);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light().copyWith(platform: TargetPlatform.android),
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () => Navigator.of(context).push<void>(
                AppPageRoutes.buildModal<void>(
                  const Scaffold(
                    key: ValueKey('vertical-modal-page'),
                    body: Center(child: Text('搜索弹窗')),
                  ),
                ),
              ),
              child: const Text('打开搜索'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('打开搜索'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 80));
    final modal = find.byKey(const ValueKey('vertical-modal-page'));
    final topLeft = tester.getTopLeft(modal);
    expect(topLeft.dx, closeTo(0.0, 0.1));
    expect(topLeft.dy, greaterThan(0.5));
    await tester.pumpAndSettle();
    expect(tester.getTopLeft(modal), Offset.zero);
    await tester.pumpWidget(const SizedBox.shrink());
  });
}

Widget _app({
  bool rtl = false,
  bool reduced = false,
  required TextEditingController field,
  required ValueChanged<String?> onResult,
}) => MaterialApp(
  theme: AppTheme.light().copyWith(platform: TargetPlatform.windows),
  builder: (context, child) => MediaQuery(
    data: MediaQuery.of(context).copyWith(disableAnimations: reduced),
    child: Directionality(
      textDirection: rtl ? TextDirection.rtl : TextDirection.ltr,
      child: child!,
    ),
  ),
  home: Scaffold(
    body: Builder(
      builder: (context) => Column(
        children: [
          TextField(controller: field),
          TextButton(
            onPressed: () async {
              final result = await AppPageRoutes.push<String>(
                context,
                const _Destination(),
              );
              onResult(result);
            },
            child: const Text('打开详情'),
          ),
        ],
      ),
    ),
  ),
);

class _Destination extends StatelessWidget {
  const _Destination();
  @override
  Widget build(BuildContext context) => Scaffold(
    key: const ValueKey('route-destination'),
    body: Center(
      child: TextButton(
        onPressed: () => Navigator.of(context).pop('finished'),
        child: const Text('完成并返回'),
      ),
    ),
  );
}

class _MountCounterPage extends StatefulWidget {
  const _MountCounterPage({required this.onMount, this.onMotionScope});
  final VoidCallback onMount;
  final ValueChanged<ValueNotifier<bool>?>? onMotionScope;

  @override
  State<_MountCounterPage> createState() => _MountCounterPageState();
}

class _MountCounterPageState extends State<_MountCounterPage> {
  @override
  void initState() {
    super.initState();
    widget.onMount();
  }

  @override
  Widget build(BuildContext context) {
    widget.onMotionScope?.call(AppGlassMotionScope.maybeOf(context));
    return const Scaffold(
      key: ValueKey('mobile-mount-counter'),
      body: Center(child: Text('移动详情')),
    );
  }
}
