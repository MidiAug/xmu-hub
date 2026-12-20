import 'package:xmu_hub/features/campus_card/electricity_provider.dart';
import 'package:xmu_hub/core/cache/cache_registry.dart';
import 'package:flutter/material.dart';
import 'package:xmu_hub/core/theme/app_theme.dart';
import 'package:xmu_hub/core/cache/feature_session_cache.dart';
import 'package:xmu_hub/features/campus_card/campus_card_records.dart';
import 'dart:async';
import 'dart:convert';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:xmu_hub/core/cache/remote_course_cache.dart';
import 'package:xmu_hub/features/academic/academic_access.dart';
import 'package:xmu_hub/features/academic/academic_identity.dart';
import 'package:xmu_hub/features/browser/browser_session.dart';
import 'package:xmu_hub/features/campus_card/campus_card_providers.dart';
import '../fixtures/campus_card_fixture.dart';

class _RecordClient extends CampusCardFixtureClient {
  final gates = <int, Completer<CardRecordPage>>{};
  @override
  Future<CardRecordPage> records(CardRecordKind kind, int page) {
    pages.add(page);
    return gates.putIfAbsent(page, Completer<CardRecordPage>.new).future;
  }
}

final selection = StateProvider<BrowserIdentity>(
  (ref) => (ownerId: 1, userId: 1, assistId: null),
);
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => SharedPreferences.setMockInitialValues({}));
  ProviderContainer container(
    CampusCardFixtureClient Function() factory, {
    DateTime Function()? clock,
  }) => ProviderContainer(
    overrides: [
      if (clock != null) cacheClockProvider.overrideWithValue(clock),
      browserIdentityProvider.overrideWith((ref) => ref.watch(selection)),
      campusCardClientFactoryProvider.overrideWithValue(factory),
      academicIdentityResolverProvider.overrideWithValue(
        (uid) async => AcademicIdentity(
          username: '20260000000001',
          isCurrent: () async => true,
        ),
      ),
    ],
  );
  Future<void> seed(DateTime stamp) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
      'campus_card_v1_1_1',
      jsonEncode({
        'card': cardFixture().toJson(),
        'fetchedAt': stamp.toIso8601String(),
      }),
    );
  }

  for (final homepageFirst in [false, true]) {
    testWidgets(
      'record pagination supersedes cached homepage, first=$homepageFirst',
      (tester) async {
        final client = _RecordClient();
        var time = DateTime.now().subtract(const Duration(hours: 1));
        final c = container(() => client, clock: () => time);
        addTearDown(c.dispose);
        await seed(DateTime.now());
        await c.read(campusCardInfoProvider.future);
        final cache = c.read(featureSessionCacheProvider);
        cache.put('card:records:transactions', (
          rows: [recordFixture(0)],
          nextPage: 2 as int?,
        ));
        time = time.add(const Duration(hours: 1));
        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: c,
            child: MaterialApp(
              theme: AppTheme.light(),
              home: const CampusCardRecordsPage(
                kind: CardRecordKind.transactions,
              ),
            ),
          ),
        );
        await tester.pump();
        expect(client.pages, [1]);
        await tester.tap(find.text('加载更多'));
        await tester.pump();
        expect(client.pages, [1, 2]);
        if (homepageFirst) {
          client.gates[1]!.complete(CardRecordPage([recordFixture(99)], 2));
          await tester.pump();
        }
        client.gates[2]!.complete(CardRecordPage([recordFixture(15)], null));
        await tester.pump();
        if (!homepageFirst) {
          client.gates[1]!.complete(CardRecordPage([recordFixture(99)], 2));
          await tester.pump();
        }
        expect(find.text('测试食堂0'), findsOneWidget);
        expect(find.text('测试食堂15'), findsOneWidget);
        expect(find.text('测试食堂99'), findsNothing);
        final stored = cache.get<({List<CardRecord> rows, int? nextPage})>(
          'card:records:transactions',
        )!;
        expect(stored.data.rows.map((r) => r.number), ['test-0', 'test-15']);
        expect(stored.data.nextPage, isNull);
        await tester.pumpWidget(const SizedBox.shrink());
      },
    );
  }

  test(
    'fresh cache is shown without a request and manual failure preserves it',
    () async {
      final stamp = DateTime.now();
      await seed(stamp);
      final client = CampusCardFixtureClient()..fail = true;
      final c = container(() => client);
      addTearDown(c.dispose);
      final sub = c.listen(campusCardInfoProvider, (_, _) {});
      addTearDown(sub.close);
      expect((await c.read(campusCardInfoProvider.future)).balanceCents, 12850);
      expect(client.fetchCount, 0);
      final notifier = c.read(campusCardInfoProvider.notifier);
      await notifier.refresh();
      expect(c.read(campusCardInfoProvider).requireValue.balanceCents, 12850);
      expect(notifier.fetchedAt, stamp);
      expect(notifier.warning, '网络暂不可用');
      final before = client.fetchCount;
      await notifier.refresh();
      expect(client.fetchCount, before);
      final prefs = await SharedPreferences.getInstance();
      expect(
        cardMap(prefs.getString('campus_card_v1_1_1'))['fetchedAt'],
        stamp.toIso8601String(),
      );
    },
  );
  test(
    'stale cache starts one opening check; cache-only directory never queries',
    () async {
      await seed(DateTime.now().subtract(const Duration(hours: 1)));
      final client = CampusCardFixtureClient()..fail = true;
      final c = container(() => client);
      addTearDown(c.dispose);
      expect(
        (await c.read(campusCardCachedInfoProvider.future))?.account,
        '900001',
      );
      expect(client.fetchCount, 0);
      final sub = c.listen(campusCardInfoProvider, (_, _) {});
      addTearDown(sub.close);
      await c.read(campusCardInfoProvider.future);
      while (client.fetchCount == 0) {
        await Future<void>.delayed(Duration.zero);
      }
      await Future<void>.delayed(Duration.zero);
      expect(client.fetchCount, 1);
      expect(c.read(campusCardInfoProvider).valueOrNull?.account, '900001');
    },
  );
  test(
    'switching identity during connection cannot dispatch a write or overwrite cache',
    () async {
      await seed(DateTime.now());
      final previous = CampusCardFixtureClient()
        ..pending = Completer<CampusCardInfo>();
      final next = CampusCardFixtureClient()
        ..value = cardFixture(account: '900002');
      var count = 0;
      final c = container(() => count++ == 0 ? previous : next);
      addTearDown(c.dispose);
      final sub = c.listen(campusCardInfoProvider, (_, _) {});
      addTearDown(sub.close);
      await c.read(campusCardInfoProvider.future);
      final old = c
          .read(campusCardInfoProvider.notifier)
          .run((client) => client.recharge(1000));
      final assertion = expectLater(old, throwsStateError);
      while (previous.fetchCount == 0) {
        await Future<void>.delayed(Duration.zero);
      }
      c.read(selection.notifier).state = (ownerId: 1, userId: 2, assistId: 2);
      await c.read(campusCardInfoProvider.future);
      previous.pending!.complete(cardFixture());
      await assertion;
      expect(previous.writes, isEmpty);
      expect(next.writes, isEmpty);
      expect(c.read(campusCardInfoProvider).requireValue.account, '900002');
      final prefs = await SharedPreferences.getInstance();
      expect(
        cardMap(
          cardMap(prefs.getString('campus_card_v1_1_1'))['card'],
        )['account'],
        '900001',
      );
      expect(
        cardMap(
          cardMap(prefs.getString('campus_card_v1_1_2'))['card'],
        )['account'],
        '900002',
      );
    },
  );
  test(
    'personal and shared rooms persist separately and never cross identities',
    () async {
      final c = container(CampusCardFixtureClient.new);
      addTearDown(c.dispose);
      final sub = c.listen(electricityProvider, (_, _) {});
      addTearDown(sub.close);
      await c.read(electricityProvider.future);
      var notifier = c.read(electricityProvider.notifier);
      await notifier.rememberElectricRoom(
        CardElectricRoomKind.personal,
        await ElectricityFixtureClient().read(electricRoomFixture('0301')),
      );
      await c.pump();
      await c.read(electricityProvider.future);
      await notifier.rememberElectricRoom(
        CardElectricRoomKind.shared,
        await ElectricityFixtureClient().read(electricRoomFixture('0300')),
      );
      await c.pump();
      await c.read(electricityProvider.future);
      final saved = await notifier.savedElectricRooms();
      expect(saved[CardElectricRoomKind.personal]!.id, '0301');
      expect(saved[CardElectricRoomKind.shared]!.id, '0300');
      c.read(selection.notifier).state = (ownerId: 1, userId: 2, assistId: 2);
      await c.read(electricityProvider.future);
      notifier = c.read(electricityProvider.notifier);
      expect(await notifier.savedElectricRooms(), isEmpty);
      c.read(selection.notifier).state = (
        ownerId: 1,
        userId: 1,
        assistId: null,
      );
      await c.read(electricityProvider.future);
      expect(
        (await c
                .read(electricityProvider.notifier)
                .savedElectricRooms())[CardElectricRoomKind.personal]!
            .id,
        '0301',
      );
    },
  );
  test(
    'clear action removes new and legacy card caches while keeping handwritten data',
    () async {
      SharedPreferences.setMockInitialValues({
        'campus_card_v1_1_1': 'snapshot',
        'campus_card_rooms_v1_1_1': 'rooms',
        'life_v1_1': 'old',
        'personal_meeting': 'keep',
      });
      await clearRemoteCourseCache();
      final p = await SharedPreferences.getInstance();
      expect(p.getString('campus_card_v1_1_1'), isNull);
      expect(p.getString('life_v1_1'), isNull);
      expect(p.getString('campus_card_rooms_v1_1_1'), isNull);
      expect(p.getString('personal_meeting'), 'keep');
    },
  );
}
