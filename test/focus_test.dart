import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:xmu_hub/app/campus_service_routes.dart';
import 'package:xmu_hub/core/theme/app_theme.dart';
import 'package:xmu_hub/features/campus/campus_search_index.dart';
import 'package:xmu_hub/features/focus/focus_controller.dart';
import 'package:xmu_hub/features/focus/focus_page.dart';
import 'package:xmu_hub/features/focus/focus_session.dart';
import 'package:xmu_hub/platform/android_focus_reminders.dart';
import 'package:xmu_hub/platform/android_focus_pin.dart';

class _Reminders implements AndroidFocusReminders {
  DateTime? deadline;
  bool enabled = true;
  @override
  Future<bool> schedule(DateTime end, String label, {bool ask = false}) async {
    if (enabled) deadline = end;
    return enabled;
  }

  @override
  Future<bool> get precise async => false;
  @override
  Future<bool> requestExact() async => false;
  @override
  Future<void> cancel() async => deadline = null;
}

void main() {
  final start = DateTime(2026, 12, 31, 23, 45);
  test('restores a paused round to the millisecond', () {
    final s = FocusSession()
      ..configure(strictMode: false)
      ..start(start);
    final pause = start.add(const Duration(milliseconds: 1250));
    s.pause(pause);
    final restored = FocusSession.restore(s.encode());
    expect(restored.clock(start), '24:59');
    restored.start(start);
    expect(restored.deadline!.difference(start).inMilliseconds, 1498750);
    restored.configure(rest: true, minutes: 80);
    expect(restored.duration, 25);
    restored.reset();
    expect(restored.clock(start), '25:00');
    expect(restored.countOn(start), 0);
  });

  test('suspended past midnight counts the end day once, never a break', () {
    final s = FocusSession()..start(start);
    final end = s.deadline!;
    final later = end.add(const Duration(days: 2));
    final restored = FocusSession.restore(s.encode());
    expect(restored.settle(later), isTrue);
    expect(restored.settle(later), isFalse);
    expect(restored.minutesOn(start), 0);
    expect(restored.minutesOn(end), 25);
    expect(restored.minutesOn(later), 0);
    expect(restored.resting, isTrue);
    expect(restored.running, isFalse);
    restored.start(end);
    restored.settle(restored.deadline!);
    expect(restored.resting, isFalse);
    expect(restored.countOn(end), 1);
    restored.configure(minutes: 45);
    restored.start(end);
    restored.pause(restored.deadline!);
    final done = FocusSession.restore(restored.encode());
    expect(done.minutesOn(end), 70);
    expect(done.countOn(end), 2);
    expect(done.active, isFalse);
  });

  test('corrupt state and invalid minutes fall back safely', () {
    final s = FocusSession.restore('{"end":42}')..configure(minutes: 0);
    expect(s.focusMinutes, 25);
    s.configure(rest: true, minutes: 121);
    expect(s.duration, 5);
    s.configure(minutes: 120);
    expect(s.clock(start), '120:00');
    expect(FocusSession.restore('bad json').active, isFalse);
  });

  test('Android search resolves to the timer', () {
    final entry = campusSearchFeatures(null).matching('番茄钟').single;
    expect(buildCampusService(entry.action!), isA<FocusPage>());
  });

  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('four completed rounds earn a separate long break, never a pin', () {
    var now = DateTime(2027, 1, 1, 9);
    var s = FocusSession();
    for (var n = 1; n <= 5; n++) {
      expect(s.round(now), (n - 1) % 4 + 1);
      s.configure(goal: '复习');
      s.start(now);
      expect(s.locked, isTrue);
      s.pause(now);
      expect(s.running, isTrue);
      now = s.deadline!;
      s.settle(now);
      s = FocusSession.restore(s.encode());
      expect(s.task, isEmpty);
      expect(s.countOn(now), n);
      expect(s.minutesOn(now), n * 25);
      expect(s.duration, n == 4 ? 15 : 5);
      if (n == 4) s.configure(minutes: 20);
      s.start(now);
      expect(s.locked, isFalse);
      now = s.deadline!;
      s.settle(now);
      expect(s.resting, isFalse);
    }
    expect(s.longBreakMinutes, 20);
    expect(s.breakMinutes, 5);
  });

  test('a running timer from the previous build never locks retroactively', () {
    final s = FocusSession.restore(
      '{"focus":25,"break":5,"resting":false,"count":0,"minutes":0,"end":${start.millisecondsSinceEpoch}}',
    );
    expect(s.running, isTrue);
    expect(s.locked, isFalse);
    expect(s.strict, isTrue);
  });

  group('strict focus', () {
    const channel = MethodChannel('xmu_hub/focus_pin');
    late String status;
    late DateTime time;
    late _Reminders reminders;
    late List<MethodCall> calls;
    FocusController create() =>
        FocusController(reminders: reminders, clock: () => time);
    setUp(() {
      status = 'pending';
      time = start;
      reminders = _Reminders();
      calls = [];
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(channel, (call) async {
        calls.add(call);
        return status;
      });
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    });

    testWidgets(
      'only confirmed pins are shown and expiry releases just this session',
      (t) async {
        final c = create();
        await t.pump();
        await c.toggle();
        expect(c.pinState, PinState.pending);
        final end = c.session.deadline!;
        await c.toggle();
        await c.toggle(reset: true);
        c.configure(strictMode: false, rest: true);
        expect(c.session.locked, isTrue);
        expect(c.session.deadline, end);
        status = 'pinned';
        await t.pump(const Duration(seconds: 1));
        expect(c.pinState, PinState.pinned);
        c.beginUnlock();
        time = end;
        await t.pump(const Duration(seconds: 1));
        expect(c.session.locked, isFalse);
        expect(c.unlocking, isFalse);
        expect(c.session.resting, isTrue);
        expect(c.session.countOn(end), 1);
        expect(
          calls.singleWhere((m) => m.method == 'release').arguments,
          end.millisecondsSinceEpoch,
        );
        await c.toggle();
        expect(c.session.locked, isFalse);
        expect(calls.where((m) => m.method == 'request'), hasLength(1));
        c.dispose();
      },
    );

    testWidgets(
      'restores shield, never automatically re-pins; clock rollback cannot prolong it',
      (t) async {
        var c = create();
        await t.pump();
        c.configure(goal: '高数');
        await c.toggle();
        c.dispose();
        c = create();
        await t.pump();
        expect(c.session.task, '高数');
        expect(c.session.locked, isTrue);
        expect(calls.where((m) => m.method == 'request'), hasLength(1));
        time = start.subtract(const Duration(hours: 1));
        await t.pump(const Duration(seconds: 1));
        expect(c.session.active, isFalse);
        expect(c.session.countOn(time), 0);
        expect(reminders.deadline, isNull);
        c.dispose();
      },
    );

    testWidgets(
      'hidden pin interruption wins over a later resume after expiry',
      (t) async {
        status = 'pinned';
        final c = create();
        await t.pump();
        await c.toggle();
        t.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
        t.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
        t.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
        status = 'interrupted';
        time = c.session.deadline!.add(const Duration(minutes: 1));
        await t.pump(const Duration(seconds: 1));
        t.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
        t.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
        t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
        await t.pump();
        expect(c.session.active, isFalse);
        expect(c.session.countOn(time), 0);
        expect(c.session.resting, isFalse);
        expect(reminders.deadline, isNull);
        c.dispose();
      },
    );

    testWidgets('system escape interrupts without credit or re-pinning', (
      t,
    ) async {
      status = 'pinned';
      final c = create();
      await t.pump();
      await c.toggle();
      status = 'interrupted';
      await t.pump(const Duration(seconds: 1));
      expect(c.session.active, isFalse);
      expect(c.session.countOn(time), 0);
      expect(reminders.deadline, isNull);
      expect(calls.where((m) => m.method == 'request'), hasLength(1));
      c.dispose();
    });

    testWidgets(
      'missing platform support permits local challenge but never claims a pin',
      (t) async {
        status = 'unknown';
        final c = create();
        await t.pump();
        await c.toggle();
        expect(c.pinState, PinState.unavailable);
        c.beginUnlock();
        expect(c.confirmUnlock(''), isFalse);
        time = start.add(const Duration(seconds: 14));
        expect(c.challenge, isNull);
        c.cancelUnlock();
        c.beginUnlock();
        time = time.add(const Duration(seconds: 15));
        expect(c.challenge, matches(RegExp(r'^\d{6}$')));
        expect(c.confirmUnlock('bad'), isFalse);
        expect(c.confirmUnlock(c.challenge!), isTrue);
        await t.pump();
        expect(c.session.active, isFalse);
        expect(c.session.countOn(time), 0);
        expect(reminders.deadline, isNull);
        c.dispose();
      },
    );

    testWidgets(
      'narrow dark UI covers root routes and requires all three exit steps',
      (t) async {
        t.view.physicalSize = const Size(320, 640);
        t.view.devicePixelRatio = 1;
        addTearDown(t.view.resetPhysicalSize);
        addTearDown(t.view.resetDevicePixelRatio);
        status = 'unavailable';
        final c = create();
        final nav = GlobalKey<NavigatorState>();
        await t.pumpWidget(
          ProviderScope(
            overrides: [focusProvider.overrideWith((_) => c)],
            child: MaterialApp(
              navigatorKey: nav,
              theme: AppTheme.dark(),
              builder: (_, child) => FocusShield(child: child!),
              home: const FocusPage(),
            ),
          ),
        );
        await t.pumpAndSettle();
        Future<void> tap(String label) async {
          if (find.text(label).evaluate().isEmpty && label == '开始专注') {
            await t.drag(find.byType(ListView), const Offset(0, -320));
            await t.pumpAndSettle();
          }
          expect(find.text(label), findsWidgets);
          final f = find.text(label).last;
          await t.ensureVisible(f);
          await t.tap(f);
          await t.pumpAndSettle();
        }

        await tap('开始专注');
        await tap('返回');
        expect(c.session.active, isFalse);
        await tap('开始专注');
        await tap('开始并请求固定');
        expect(find.text('仅应用内锁定'), findsOneWidget);
        expect(find.text('暂停'), findsNothing);
        status = 'pinned';
        await tap('重新请求固定');
        expect(find.text('屏幕已固定'), findsOneWidget);
        nav.currentState!.push(
          MaterialPageRoute<void>(
            builder: (_) => const Scaffold(body: Text('通知跳转')),
          ),
        );
        await t.pumpAndSettle();
        expect(find.text('通知跳转'), findsNothing);
        await tap('提前结束');
        expect(find.text('15 秒'), findsOneWidget);
        expect(find.byKey(const ValueKey('unlock-code')), findsNothing);
        time = start.add(const Duration(seconds: 15));
        await t.pump(const Duration(seconds: 1));
        final code = c.challenge!;
        for (final digit in code.split('')) {
          await tap(digit);
        }
        expect(c.session.locked, isTrue);
        await tap('确认结束并解锁');
        expect(c.session.active, isFalse);
        expect(find.text('通知跳转'), findsOneWidget);
        expect(t.takeException(), isNull);
        await t.pumpWidget(const SizedBox.shrink());
      },
    );
  });

  testWidgets('Android schedules the right alarm and cancels only focus IDs', (
    tester,
  ) async {
    AndroidFlutterLocalNotificationsPlugin.registerWith();
    const channel = MethodChannel('dexterous.com/flutter/local_notifications');
    final messenger = tester.binding.defaultBinaryMessenger;
    final calls = <MethodCall>[];
    bool exact = false;
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call);
      return switch (call.method) {
        'areNotificationsEnabled' => true,
        'canScheduleExactNotifications' => exact,
        _ => null,
      };
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    final reminders = AndroidFocusReminders();
    final end = DateTime.now().add(const Duration(minutes: 10));
    for (final precise in [false, true]) {
      exact = precise;
      calls.clear();
      expect(await reminders.schedule(end, '专注'), isTrue);
      final alarm = calls
          .singleWhere((c) => c.method == 'zonedSchedule')
          .arguments;
      final timer = calls.singleWhere((c) => c.method == 'show').arguments;
      expect(
        alarm['platformSpecifics']['scheduleMode'],
        precise ? 'exactAllowWhileIdle' : 'inexactAllowWhileIdle',
      );
      expect(timer['platformSpecifics']['when'], end.millisecondsSinceEpoch);
      expect(timer['platformSpecifics']['chronometerCountDown'], true);
      expect(alarm['id'], isNot(timer['id']));
      expect(alarm['id'], lessThan(2602));
      expect(timer['id'], lessThan(2602));
      calls.clear();
      await reminders.cancel();
      expect(calls.map((c) => c.method), ['cancel', 'cancel']);
      expect(calls.map((c) => c.arguments['id']), [alarm['id'], timer['id']]);
    }
  });

  testWidgets('controller persists, cancels reminders and tolerates denial', (
    tester,
  ) async {
    var time = start;
    final reminders = _Reminders();
    FocusController create() =>
        FocusController(reminders: reminders, clock: () => time);
    var timer = create();
    await tester.pump();
    timer.configure(strictMode: false);
    await timer.toggle();
    expect(reminders.deadline, start.add(const Duration(minutes: 25)));
    time = start.add(const Duration(minutes: 2));
    await timer.toggle();
    expect(reminders.deadline, isNull);
    timer.dispose();
    timer = create();
    await tester.pump();
    expect(timer.session.clock(time), '23:00');
    reminders.enabled = false;
    await timer.toggle();
    expect(timer.scheduled, isFalse);
    expect(timer.session.running, isTrue);
    timer.dispose();
    time = time.add(const Duration(minutes: 24));
    timer = create();
    await tester.pump();
    expect(timer.session.countOn(time), 1);
    expect(timer.session.resting, isTrue);
    timer.dispose();
  });

  testWidgets('narrow Android screen permits custom, pause, reset and break', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 720);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          focusProvider.overrideWith(
            (ref) =>
                FocusController(reminders: _Reminders(), clock: () => start),
          ),
        ],
        child: MaterialApp(theme: AppTheme.light(), home: const FocusPage()),
      ),
    );
    await tester.pumpAndSettle();
    Future<void> tap(String text) async {
      final target = find.text(text).last;
      await tester.ensureVisible(target);
      await tester.tap(target);
      await tester.pumpAndSettle();
    }

    expect(find.text('25:00'), findsOneWidget);
    await tap('45 分');
    expect(find.text('45:00'), findsOneWidget);
    await tap('自定');
    await tester.enterText(find.byType(EditableText), '12');
    await tap('保存');
    expect(find.text('12:00'), findsOneWidget);
    await tester.ensureVisible(find.byKey(const ValueKey('focus-strict')));
    await tester.tap(find.byKey(const ValueKey('focus-strict')));
    await tester.pumpAndSettle();
    await tap('开始专注');
    await tap('暂停');
    await tap('继续');
    await tap('结束本轮');
    await tap('结束本轮');
    await tap('休息');
    expect(find.text('05:00'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
