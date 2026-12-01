import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:xmu_rollcall/app/app_page_routes.dart';
import 'package:xmu_rollcall/core/theme/app_theme.dart';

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
    'mobile touch transition preserves destination state without remounting',
    (tester) async {
      tester.view.physicalSize = const Size(412, 915);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      var mounts = 0;
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light().copyWith(platform: TargetPlatform.android),
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () => AppPageRoutes.push<void>(
                  context,
                  _MountCounterPage(onMount: () => mounts++),
                ),
                child: const Text('打开移动详情'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('打开移动详情'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      final page = find.byKey(const ValueKey('mobile-mount-counter'));
      final midLeft = tester.getTopLeft(page).dx;
      expect(midLeft, greaterThan(20));
      expect(midLeft, lessThan(390));
      expect(mounts, 1);
      await tester.pumpAndSettle();
      expect(tester.getTopLeft(page).dx, closeTo(0, .1));
      expect(mounts, 1);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );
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
  const _MountCounterPage({required this.onMount});
  final VoidCallback onMount;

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
  Widget build(BuildContext context) => const Scaffold(
    key: ValueKey('mobile-mount-counter'),
    body: Center(child: Text('移动详情')),
  );
}
