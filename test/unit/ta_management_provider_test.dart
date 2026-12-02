import 'dart:async';
import 'dart:convert';

import 'package:cookie_jar/cookie_jar.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:xmu_rollcall/core/cache/cache_policy.dart';
import 'package:xmu_rollcall/core/cache/cache_registry.dart';
import 'package:xmu_rollcall/core/storage/secure_store.dart';
import 'package:xmu_rollcall/features/academic/academic_access.dart';
import 'package:xmu_rollcall/features/academic/academic_identity.dart';
import 'package:xmu_rollcall/features/academic/academic_session.dart';
import 'package:xmu_rollcall/features/browser/browser_session.dart';
import 'package:xmu_rollcall/features/ta_management/ta_management_providers.dart';

class _Session extends AcademicSession {
  _Session() : super(store: SecureStore.memory());
  int closes = 0;
  @override
  void close() {
    closes++;
    super.close();
  }
}

typedef _Query = ({
  int uid,
  int page,
  int size,
  String? keyword,
  String? batch,
  String? source,
  String? department,
});

class _Client extends TaManagementClient {
  _Client() : super(_Session());
  final overviewCalls = <int>[];
  final queries = <_Query>[];
  Future<TaManagementSnapshot> Function(int, DateTime)? overview;
  Future<TaTeachingClassPage> Function(_Query)? classes;
  @override
  Future<TaManagementSnapshot> fetchOverview({
    required int uid,
    CookieJar? sso,
    String? username,
    String? password,
    DateTime? now,
  }) {
    overviewCalls.add(uid);
    return overview?.call(uid, now!) ?? Future.value(_snapshot(now!, '$uid'));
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
  }) {
    final q = (
      uid: uid,
      page: pageNumber,
      size: pageSize,
      keyword: keyword,
      batch: batchWid,
      source: source,
      department: department,
    );
    queries.add(q);
    return classes?.call(q) ??
        Future.value(_page('$keyword-$pageNumber', pageNumber));
  }
}

TaManagementSnapshot _snapshot(
  DateTime at,
  String name, {
  bool active = false,
}) => TaManagementSnapshot(
  fetchedAt: at,
  activeBatch: active ? const TaBatchSetting(wid: 'active') : null,
  applications: [TaApplicationRecord(courseName: name)],
);
TaTeachingClassPage _page(String code, int number) => TaTeachingClassPage(
  items: [TaTeachingClassItem(classCode: code)],
  totalSize: 2,
  pageNumber: number,
  pageSize: 1,
);
Future<void> _tick() => Future<void>.delayed(Duration.zero);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final now = DateTime(2026, 12, 3, 12);
  const first = (ownerId: 1, userId: 1, assistId: null);
  const second = (ownerId: 1, userId: 2, assistId: 2);
  final selected = StateProvider<BrowserIdentity>((ref) => first);
  late List<_Client> clients;
  late _Client Function() createClient;

  ProviderContainer container() {
    final c = ProviderContainer(
      overrides: [
        browserIdentityProvider.overrideWith((ref) => ref.watch(selected)),
        cacheClockProvider.overrideWithValue(() => now),
        academicIdentityResolverProvider.overrideWithValue(
          (uid) async =>
              AcademicIdentity(username: 'test', isCurrent: () async => true),
        ),
        taManagementClientFactoryProvider.overrideWithValue(() {
          final client = createClient();
          clients.add(client);
          return client;
        }),
      ],
    );
    addTearDown(c.dispose);
    return c;
  }

  void keepOverview(ProviderContainer c) {
    final sub = c.listen(taManagementProvider, (_, _) {});
    addTearDown(sub.close);
  }

  void keepSearch(ProviderContainer c) {
    final sub = c.listen(taTeachingClassesProvider, (_, _) {});
    addTearDown(sub.close);
  }

  Future<void> seed(BrowserIdentity id, TaManagementSnapshot value) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(taManagementCacheKey(id), jsonEncode(value.toJson()));
  }

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    clients = [];
    createClient = _Client.new;
  });

  test('domain and adaptive policy are registered', () {
    final descriptor = CacheRegistry.descriptorOf(CacheDomain.taManagement);
    expect(descriptor.id, 'ta_management');
    expect(descriptor.label, '助教管理');
    expect(CacheRegistry.allRemoteDiskPrefixes, contains('ta_management_v1_'));
    expect(
      CachePolicy.taManagementFreshFor(hasActiveBatch: true),
      const Duration(minutes: 10),
    );
    expect(
      CachePolicy.taManagementFreshFor(hasActiveBatch: false),
      const Duration(minutes: 30),
    );
  });

  test('fresh disk cache skips overview and teaching class requests', () async {
    await seed(
      first,
      _snapshot(
        now.subtract(const Duration(minutes: 9)),
        'cached',
        active: true,
      ),
    );
    final c = container();
    keepOverview(c);
    expect(
      (await c.read(
        taManagementProvider.future,
      )).applications.single.courseName,
      'cached',
    );
    await _tick();
    expect(clients, isEmpty);
    final notifier = c.read(taManagementProvider.notifier);
    expect(
      notifier.computeContentHash(_snapshot(now, 'same')),
      notifier.computeContentHash(
        _snapshot(now.add(const Duration(hours: 1)), 'same'),
      ),
    );
    expect(
      notifier.computeContentHash(_snapshot(now, 'changed')),
      isNot(notifier.computeContentHash(_snapshot(now, 'same'))),
    );
  });

  test(
    'stale cache appears before revalidation and survives failure with original timestamp',
    () async {
      final old = _snapshot(
        now.subtract(const Duration(minutes: 11)),
        'cached',
        active: true,
      );
      await seed(first, old);
      final gate = Completer<TaManagementSnapshot>();
      createClient = () => _Client()..overview = (_, _) => gate.future;
      final c = container();
      keepOverview(c);
      expect(
        (await c.read(taManagementProvider.future)).fetchedAt,
        old.fetchedAt,
      );
      await _tick();
      expect(clients.single.overviewCalls, [1]);
      expect(clients.single.queries, isEmpty);
      gate.completeError(Exception('offline'));
      await _tick();
      expect(
        c
            .read(taManagementProvider)
            .requireValue
            .applications
            .single
            .courseName,
        'cached',
      );
      final notifier = c.read(taManagementProvider.notifier);
      expect(notifier.fetchedAt, old.fetchedAt);
      expect(notifier.warning, '助教管理信息更新失败，请稍后重试');
      final prefs = await SharedPreferences.getInstance();
      expect(
        prefs.getString(taManagementCacheKey(first)),
        jsonEncode(old.toJson()),
      );
    },
  );

  test(
    'switching accounts closes old session and rejects its late disk write',
    () async {
      final gate = Completer<TaManagementSnapshot>();
      createClient = () =>
          _Client()
            ..overview = (uid, at) =>
                uid == 1 ? gate.future : Future.value(_snapshot(at, 'second'));
      final c = container();
      keepOverview(c);
      final initial = c.read(taManagementProvider.future);
      // Riverpod may retarget the original future on a dependency rebuild.
      unawaited(
        initial.then<void>((_) {}, onError: (Object _, StackTrace _) {}),
      );
      await _tick();
      final old = clients.single;
      c.read(selected.notifier).state = second;
      expect(
        (await c.read(
          taManagementProvider.future,
        )).applications.single.courseName,
        'second',
      );
      expect((old.session as _Session).closes, greaterThanOrEqualTo(1));
      gate.complete(_snapshot(now, 'late-first'));
      await _tick();
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getString(taManagementCacheKey(first)), isNull);
      expect(prefs.getString(taManagementCacheKey(second)), contains('second'));
      expect(
        taManagementCacheKey((ownerId: 2, userId: 2, assistId: null)),
        isNot(taManagementCacheKey(second)),
      );
      c.read(selected.notifier).state = first;
      await c.read(taManagementProvider.future);
      c.read(selected.notifier).state = second;
      await c.read(taManagementProvider.future);
      expect(clients.last.overviewCalls, [1]); // second account came from disk
    },
  );

  test(
    'permission denied is formatted and recognizable without conflating other errors',
    () async {
      createClient = () =>
          _Client()
            ..overview = (_, _) async =>
                throw const AcademicApplicationDenied();
      final c = container();
      keepOverview(c);
      await expectLater(
        c.read(taManagementProvider.future),
        throwsA(isA<AcademicApplicationDenied>()),
      );
      final error = c.read(taManagementProvider).error;
      expect(isTaManagementPermissionDenied(error), isTrue);
      final notifier = c.read(taManagementProvider.notifier);
      expect(notifier.formatError(error!), '当前账号暂无研究生助教管理权限');
      expect(
        notifier.formatError(const AcademicLoginRequired()),
        '请重新登录所选账号以连接研究生助教管理',
      );
      expect(
        notifier.formatError(const FormatException('bad data')),
        'bad data',
      );
      expect(
        isTaManagementPermissionDenied(const AcademicLoginRequired()),
        isFalse,
      );
      expect(isTaManagementPermissionDenied(null), isFalse);
    },
  );

  test(
    'search is lazy, paginates server side and resets filters and page',
    () async {
      final c = container();
      keepSearch(c);
      final notifier = c.read(taTeachingClassesProvider.notifier);
      expect(clients, isEmpty);
      expect(c.read(taTeachingClassesProvider).initialized, isFalse);
      await notifier.loadMore();
      expect(clients, isEmpty);
      await notifier.search(
        keyword: 'math',
        batchWid: 'batch',
        source: 'source',
        department: 'dept',
        pageSize: 1,
      );
      expect(
        c.read(taTeachingClassesProvider).items.single.classCode,
        'math-1',
      );
      expect(c.read(taTeachingClassesProvider).hasMore, isTrue);
      await notifier.loadMore();
      expect(c.read(taTeachingClassesProvider).items.map((e) => e.classCode), [
        'math-1',
        'math-2',
      ]);
      expect(c.read(taTeachingClassesProvider).hasMore, isFalse);
      await notifier.loadMore();
      expect(clients.single.queries.map((e) => e.page), [1, 2]);
      expect(clients.single.queries.last.batch, 'batch');
      expect(clients.single.queries.last.source, 'source');
      expect(clients.single.queries.last.department, 'dept');
      await notifier.search(keyword: 'new', pageSize: 1);
      final state = c.read(taTeachingClassesProvider);
      expect(state.items.single.classCode, 'new-1');
      expect(state.pageNumber, 1);
      expect(state.keyword, 'new');
      expect(state.batchWid, isNull);
      expect(state.initialized, isTrue);
      expect(() => state.items.clear(), throwsUnsupportedError);
    },
  );

  test(
    'late searches and loadMore cannot overwrite a new search, duplicate loads are ignored',
    () async {
      final oldSearch = Completer<TaTeachingClassPage>();
      final oldMore = Completer<TaTeachingClassPage>();
      createClient = () => _Client()
        ..classes = (q) {
          if (q.keyword == 'old') return oldSearch.future;
          if (q.keyword == 'middle' && q.page == 2) return oldMore.future;
          return Future.value(_page(q.keyword!, q.page));
        };
      final c = container();
      keepSearch(c);
      final notifier = c.read(taTeachingClassesProvider.notifier);
      final old = notifier.search(keyword: 'old', pageSize: 1);
      await _tick();
      await notifier.loadMore();
      await notifier.search(keyword: 'middle', pageSize: 1);
      oldSearch.complete(_page('obsolete-search', 1));
      await old;
      expect(
        c.read(taTeachingClassesProvider).items.single.classCode,
        'middle',
      );
      final more = notifier.loadMore();
      await _tick();
      expect(c.read(taTeachingClassesProvider).loadingMore, isTrue);
      await notifier.loadMore();
      await notifier.search(keyword: 'latest', pageSize: 1);
      oldMore.complete(_page('obsolete-more', 2));
      await more;
      expect(
        c.read(taTeachingClassesProvider).items.single.classCode,
        'latest',
      );
      expect(clients.single.queries.where((q) => q.page == 2).length, 1);
    },
  );

  test(
    'switch resets search and closes session; late response cannot resurrect results',
    () async {
      final gate = Completer<TaTeachingClassPage>();
      createClient = () =>
          _Client()
            ..classes = (q) =>
                q.uid == 1 ? gate.future : Future.value(_page('second', 1));
      final c = container();
      keepSearch(c);
      final notifier = c.read(taTeachingClassesProvider.notifier);
      final search = notifier.search(keyword: 'first');
      await _tick();
      final old = clients.single;
      c.read(selected.notifier).state = second;
      expect(c.read(taTeachingClassesProvider).initialized, isFalse);
      expect(c.read(taTeachingClassesProvider).keyword, isNull);
      expect(c.read(taTeachingClassesProvider).items, isEmpty);
      expect((old.session as _Session).closes, greaterThanOrEqualTo(1));
      await notifier.search(keyword: 'second', pageSize: 1);
      gate.complete(_page('old', 1));
      await search;
      expect(
        c.read(taTeachingClassesProvider).items.single.classCode,
        'second',
      );
      c.invalidate(taTeachingClassesProvider);
      c.read(taTeachingClassesProvider);
      expect(
        (clients.last.session as _Session).closes,
        greaterThanOrEqualTo(1),
      );
    },
  );

  test('pagination failure retains existing items and permits retry', () async {
    final c = container();
    keepSearch(c);
    final notifier = c.read(taTeachingClassesProvider.notifier);
    await notifier.search(keyword: 'test', pageSize: 1);
    clients.single.classes = (_) async =>
        throw const AcademicApplicationDenied();
    await notifier.loadMore();
    final state = c.read(taTeachingClassesProvider);
    expect(state.items.single.classCode, 'test-1');
    expect(state.pageNumber, 1);
    expect(state.loadingMore, isFalse);
    expect(state.error, '当前账号暂无研究生助教管理权限');
    clients.single.classes = (_) async => _page('retry', 2);
    await notifier.loadMore();
    expect(c.read(taTeachingClassesProvider).items.length, 2);
    expect(c.read(taTeachingClassesProvider).error, isNull);
  });
}
