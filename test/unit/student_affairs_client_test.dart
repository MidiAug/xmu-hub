import 'dart:convert';
import 'dart:async';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:xmu_hub/core/network/campus_failure.dart';
import 'package:xmu_hub/core/cache/cache_policy.dart';
import 'package:xmu_hub/core/cache/cache_registry.dart';
import 'package:xmu_hub/core/network/rate_limiter.dart';
import 'package:xmu_hub/features/academic/academic_access.dart';
import 'package:xmu_hub/features/academic/academic_identity.dart';
import 'package:xmu_hub/features/browser/browser_session.dart';
import 'package:xmu_hub/features/student_affairs/student_affairs_providers.dart';

class _Wire implements HttpClientAdapter {
  final calls = <RequestOptions>[];
  String? casRedirect;
  int? todoStatusOverride;
  Object? Function(RequestOptions)? reply;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? body,
    Future<void>? cancel,
  ) async {
    calls.add(options);
    if (options.uri.host == 'ids.xmu.edu.cn' &&
        options.uri.path == '/authserver/login') {
      return ResponseBody.fromString(
        '',
        302,
        headers: {
          'location': [
            casRedirect ?? 'https://xmuxg.xmu.edu.cn/login/cas/xmu?ticket=ST-1',
          ],
        },
      );
    }
    if (options.uri.path == '/login/cas/xmu') {
      return ResponseBody.fromString(
        '',
        302,
        headers: {
          'location': [casRedirect ?? 'https://xmuxg.xmu.edu.cn/mobile'],
        },
      );
    }
    if (options.uri.path == '/mobile') {
      return ResponseBody.fromString('<html>ok</html>', 200);
    }
    if (options.uri.path == '/api/processEngine/tasks/todo/transfer/page' &&
        todoStatusOverride != null) {
      return ResponseBody.fromString('error', todoStatusOverride!);
    }

    final value =
        reply?.call(options) ??
        switch (options.uri.path) {
          '/table-data/processEngine/myProcessInstances' => {
            'state': true,
            'total': 2,
            'data': [
              {
                'id': 'proc-running',
                'appId': 'app-leave',
                'businessId': 'biz-1001',
                'appName': '请假申请',
                'businessName': '事假审批',
                'currentNode': {
                  'id': 'node-1',
                  'category': 'APPROVE',
                  'name': '辅导员审核',
                  'isAgree': null,
                },
                'status': 'RUNNING',
                'result': null,
                'lastAction': 'submit',
                'lastMessage': '已提交审批',
                'createTime': '2026-11-30 09:00:00',
                'updateTime': '2026-11-30 09:15:00',
              },
              {
                'id': 'proc-ended',
                'appId': 'app-cert',
                'businessId': 'biz-1002',
                'appName': '在校证明办理',
                'businessName': '证明申请',
                'currentNode': {
                  'id': 'node-2',
                  'category': 'END',
                  'name': '已归档',
                  'isAgree': true,
                },
                'status': 'END',
                'result': 'SUCCESS',
                'lastAction': 'agree',
                'lastMessage': '同意办理',
                'createTime': '2026-11-20 10:00:00',
                'updateTime': '2026-11-21 14:30:00',
              },
            ],
          },
          '/api/processEngine/tasks/todo/transfer/page' => {
            'state': true,
            'data': {
              'content': [
                {
                  'id': 'todo-1',
                  'appId': 'app-sign',
                  'appName': '宿舍信息确认',
                  'businessName': '学期信息核对',
                  'nodeName': '本人确认',
                  'createTime': '2026-12-01 08:30:00',
                  'url': '/app/dormConfirm',
                },
              ],
              'totalElements': 1,
              'totalPages': 1,
              'size': 20,
              'number': 0,
            },
          },
          '/api/currentUser/menus' => {
            'state': true,
            'data': [
              {
                'id': 'm-root-2',
                'code': 'CAMPUS_LIFE',
                'name': '日常服务',
                'url': null,
                'level': 1,
                'sort': 2,
                'subMenus': [
                  {
                    'id': 'm-work',
                    'code': 'WORK_STUDY',
                    'name': '勤工助学',
                    'url': '/workStudy/home',
                    'level': 2,
                    'sort': 2,
                    'subMenus': [],
                  },
                  {
                    'id': 'm-mental',
                    'code': 'MENTALITY_RESERVATION',
                    'name': '心理预约',
                    'url': '/mental/reserve',
                    'level': 2,
                    'sort': 1,
                    'subMenus': [],
                  },
                ],
              },
              {
                'id': 'm-msg',
                'code': 'MESSAGE_BOX',
                'name': '消息盒子',
                'url': '/messageBox/myMessage',
                'level': 1,
                'sort': 1,
                'subMenus': [],
              },
            ],
          },
          _ => {'state': true, 'data': []},
        };

    return ResponseBody.fromString(
      value is String ? value : jsonEncode(value),
      200,
      headers: {
        Headers.contentTypeHeader: [Headers.jsonContentType],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

class _FakeStudentAffairsClient extends StudentAffairsClient {
  _FakeStudentAffairsClient({required this.onFetch})
    : super(limiter: RateLimiter(minInterval: Duration.zero));

  final Future<StudentAffairsSnapshot> Function() onFetch;
  int fetchCalls = 0;
  Future<({List<XmuxgProcessInstance> items, int total})> Function(int)?
  applications;
  Future<({List<XmuxgTodoTask> items, int total})> Function(int)? todos;

  @override
  Future<({List<XmuxgProcessInstance> items, int total})>
  fetchApplicationsPage({int page = 1, int size = 20}) => applications!(page);
  @override
  Future<({List<XmuxgTodoTask> items, int total})> fetchTodosPage({
    int page = 1,
    int size = 20,
  }) => todos!(page);

  @override
  Future<void> connect({
    required String username,
    String? password,
    dynamic sso,
  }) async {}

  @override
  Future<StudentAffairsSnapshot> fetchSnapshot() {
    fetchCalls++;
    return onFetch();
  }
}

void main() {
  group('XMUXG JSON parsers and models', () {
    test('parseXmuxgProcesses parses running, approved, and rejected items', () {
      final parsed = parseXmuxgProcesses({
        'state': true,
        'total': 3,
        'data': [
          {
            'id': 'p1',
            'appId': 'a1',
            'businessId': 'b1',
            'appName': '外出请假',
            'businessName': '请假流程',
            'currentNode': {
              'id': 'n1',
              'category': 'APPROVE',
              'name': '辅导员审批',
              'isAgree': null,
            },
            'status': 'RUNNING',
            'result': null,
            'lastAction': 'submit',
            'lastMessage': '待审核',
            'createTime': '2026-12-01 08:00:00',
            'updateTime': '2026-12-01 08:05:00',
          },
          {
            'id': 'p2',
            'appId': 'a2',
            'businessId': 'b2',
            'appName': '资助申请',
            'businessName': '补助流程',
            'currentNode': {
              'id': 'n2',
              'category': 'END',
              'name': '办结',
              'isAgree': true,
            },
            'status': 'END',
            'result': 'SUCCESS',
            'lastAction': 'agree',
            'lastMessage': '审核通过',
            'createTime': '2026-11-10 10:00:00',
            'updateTime': '2026-11-12 16:00:00',
          },
          {
            'id': 'p3',
            'appId': 'a3',
            'businessId': 'b3',
            'appName': '材料补交',
            'businessName': '材料审批',
            'status': 'END',
            'result': 'REJECT',
            'lastMessage': '附件不清晰',
          },
        ],
      });

      expect(parsed.total, 3);
      expect(parsed.items, hasLength(3));

      expect(parsed.items[0].isRunning, isTrue);
      expect(parsed.items[0].statusLabel, '办理中');
      expect(parsed.items[0].currentNodeName, '辅导员审批');

      expect(parsed.items[1].isRunning, isFalse);
      expect(parsed.items[1].isApproved, isTrue);
      expect(parsed.items[1].statusLabel, '已通过');

      expect(parsed.items[2].isRunning, isFalse);
      expect(parsed.items[2].isRejected, isTrue);
      expect(parsed.items[2].statusLabel, '已驳回');
    });

    test('parseXmuxgTodos parses Spring Page payload', () {
      final parsed = parseXmuxgTodos({
        'state': true,
        'data': {
          'content': [
            {
              'id': 't1',
              'appId': 'app-1',
              'appName': '奖学金评定确认',
              'businessName': '2026学年评定',
              'nodeName': '学生确认',
              'createTime': '2026-12-01 09:00:00',
            },
          ],
          'totalElements': 4,
          'totalPages': 1,
          'size': 20,
          'number': 0,
        },
      });

      expect(parsed.total, 4);
      expect(parsed.items, hasLength(1));
      expect(parsed.items.first.displayTitle, '奖学金评定确认');
      expect(parsed.items.first.nodeName, '学生确认');
    });

    test('parseXmuxgMenus parses nested menu tree sorted by sort field', () {
      final menus = parseXmuxgMenus({
        'state': true,
        'data': [
          {
            'id': '2',
            'code': 'SERVICES',
            'name': '学生服务',
            'level': 1,
            'sort': 2,
            'subMenus': [
              {
                'id': '22',
                'code': 'I_SIGN',
                'name': 'i签到',
                'url': '/iSign/index',
                'level': 2,
                'sort': 2,
                'subMenus': [],
              },
              {
                'id': '21',
                'code': 'WORK_STUDY',
                'name': '勤工助学',
                'url': '/workStudy/home',
                'level': 2,
                'sort': 1,
                'subMenus': [],
              },
            ],
          },
          {
            'id': '1',
            'code': 'MESSAGE_BOX',
            'name': '消息盒子',
            'url': '/messageBox/myMessage',
            'level': 1,
            'sort': 1,
            'subMenus': [],
          },
        ],
      });

      expect(menus.map((m) => m.code), ['MESSAGE_BOX', 'SERVICES']);
      expect(menus[1].subMenus.map((m) => m.code), ['WORK_STUDY', 'I_SIGN']);
      expect(
        menus[0].resolveUri(StudentAffairsClient.origin),
        Uri.parse('https://xmuxg.xmu.edu.cn/messageBox/myMessage'),
      );
    });

    test('StudentAffairsSnapshot JSON round-trip and adaptive TTL', () {
      const activeSnapshot = StudentAffairsSnapshot(
        processes: [
          XmuxgProcessInstance(
            id: 'p1',
            appName: '请假申请',
            currentNodeName: '学院审批',
            status: 'RUNNING',
          ),
        ],
        processTotal: 1,
        todos: [
          XmuxgTodoTask(id: 't1', appName: '信息核对', nodeName: '本人确认'),
        ],
        todoTotal: 1,
        menus: [
          XmuxgMenuItem(
            id: 'm1',
            code: 'MESSAGE_BOX',
            name: '消息盒子',
            url: '/messageBox/myMessage',
          ),
        ],
      );

      final roundTripped = StudentAffairsSnapshot.fromJson(
        jsonDecode(jsonEncode(activeSnapshot.toJson())) as Map<String, dynamic>,
      );
      expect(roundTripped.processes.first.displayTitle, '请假申请');
      expect(roundTripped.processes.first.currentNodeName, '学院审批');
      expect(roundTripped.todos.first.displayTitle, '信息核对');
      expect(roundTripped.findMenuByCode('MESSAGE_BOX')?.name, '消息盒子');
      expect(roundTripped.hasActiveItems, isTrue);
      expect(
        CachePolicy.studentAffairsFreshFor(
          hasActiveItems: roundTripped.hasActiveItems,
        ),
        const Duration(minutes: 5),
      );

      const idleSnapshot = StudentAffairsSnapshot(
        processes: [
          XmuxgProcessInstance(
            id: 'p2',
            appName: '在校证明',
            status: 'END',
            result: 'SUCCESS',
          ),
        ],
        processTotal: 1,
      );
      expect(idleSnapshot.hasActiveItems, isFalse);
      expect(
        CachePolicy.studentAffairsFreshFor(
          hasActiveItems: idleSnapshot.hasActiveItems,
        ),
        const Duration(minutes: 20),
      );
    });
  });

  group('StudentAffairsClient', () {
    late _Wire wire;
    late StudentAffairsClient client;

    setUp(() {
      wire = _Wire();
      client = StudentAffairsClient(
        dio: Dio()..httpClientAdapter = wire,
        limiter: RateLimiter(minInterval: Duration.zero),
      );
    });

    tearDown(() => client.close());

    test('connects via CAS and fetches all three endpoints serially', () async {
      await client.connect(username: '20260000000001');
      final snapshot = await client.fetchSnapshot();

      expect(snapshot.processTotal, 2);
      expect(snapshot.processes, hasLength(2));
      expect(snapshot.todoTotal, 1);
      expect(snapshot.todos, hasLength(1));
      expect(snapshot.menus, hasLength(2));
      expect(snapshot.partialWarnings, isEmpty);
      expect(wire.calls.map((c) => c.uri.path), [
        '/authserver/login',
        '/login/cas/xmu',
        '/mobile',
        '/table-data/processEngine/myProcessInstances',
        '/api/processEngine/tasks/todo/transfer/page',
        '/api/currentUser/menus',
      ]);
    });

    test('tolerates partial secondary endpoint failure', () async {
      wire.todoStatusOverride = 500;
      await client.connect(username: '20260000000001');
      final snapshot = await client.fetchSnapshot();

      expect(snapshot.processes, hasLength(2));
      expect(snapshot.menus, hasLength(2));
      expect(snapshot.todos, isEmpty);
      expect(snapshot.partialWarnings, isNotEmpty);
    });

    test(
      'page APIs transmit page and size and expose totals over twenty',
      () async {
        wire.reply = (o) {
          final items = List.generate(
            15,
            (i) => {'id': 'page2-$i', 'appName': '记录$i'},
          );
          return o.path.contains('/tasks/')
              ? {
                  'state': true,
                  'data': {'content': items, 'totalElements': 35},
                }
              : {'state': true, 'total': 35, 'data': items};
        };
        await client.connect(username: '20260000000001');
        final applications = await client.fetchApplicationsPage(page: 2);
        final todos = await client.fetchTodosPage(page: 2, size: 10);
        expect(applications.items, hasLength(15));
        expect(applications.total, 35);
        expect(todos.total, 35);
        expect(wire.calls[wire.calls.length - 2].uri.queryParameters, {
          'page': '2',
          'size': '20',
        });
        expect(wire.calls.last.uri.queryParameters, {
          'page': '2',
          'size': '10',
        });
      },
    );

    test('403 denies access without invalidating the CAS session', () async {
      await client.connect(username: 'student');
      wire.todoStatusOverride = 403;
      final before = wire.calls.length;
      await expectLater(
        client.fetchTodosPage(),
        throwsA(isA<CampusPermissionDeniedFailure>()),
      );
      await client.connect(username: 'student');
      expect(wire.calls.length, before + 1);
    });

    test('rejects redirects outside allowlisted hosts', () async {
      wire.casRedirect = 'https://evil.example.com/phish';
      await expectLater(
        client.connect(username: '20260000000001'),
        throwsA(isA<CampusProtocolChangedFailure>()),
      );
    });
  });

  for (final failed in ['processes', 'todos', 'menus']) {
    test('partial student affairs preserves $failed while successful empty lists replace old data', () {
      const old = StudentAffairsSnapshot(
        processes: [XmuxgProcessInstance(id: 'old-p', status: 'RUNNING')], processTotal: 35,
        todos: [XmuxgTodoTask(id: 'old-t')], todoTotal: 36,
        menus: [XmuxgMenuItem(id: 'old-m', code: 'OLD', name: '旧服务')],
      );
      final next = StudentAffairsFetchResult(const StudentAffairsSnapshot(partialWarnings: ['部分读取失败']), {
        'processes': failed != 'processes', 'todos': failed != 'todos', 'menus': failed != 'menus',
      });
      final merged = mergeStudentAffairsSnapshot(next, old);
      expect(merged.toJson()[failed], old.toJson()[failed]);
      expect(merged.processes.length + merged.todos.length + merged.menus.length, 1);
      expect(merged.processTotal, failed == 'processes' ? 35 : 0);
      expect(merged.todoTotal, failed == 'todos' ? 36 : 0);
    });
  }

  group('snapshot merge and pagination', () {
    const identity = (ownerId: 1, userId: 42, assistId: null);
    final identitySource = StateProvider<BrowserIdentity>((ref) => identity);
    final stamp = DateTime(2026, 12, 3, 9);
    StudentAffairsSnapshot initial() => StudentAffairsSnapshot(
      processes: List.generate(
        20,
        (i) => XmuxgProcessInstance(id: 'p$i', status: 'RUNNING'),
      ),
      processTotal: 35,
      todos: List.generate(20, (i) => XmuxgTodoTask(id: 't$i')),
      todoTotal: 35,
    );
    Future<ProviderContainer> setup(_FakeStudentAffairsClient client) async {
      SharedPreferences.setMockInitialValues({
        studentAffairsCacheKey(identity): jsonEncode({
          'snapshot': initial().toJson(),
          'fetchedAt': stamp.toIso8601String(),
        }),
      });
      final container = ProviderContainer(
        overrides: [
          browserIdentityProvider.overrideWith(
            (ref) => ref.watch(identitySource),
          ),
          cacheClockProvider.overrideWithValue(() => stamp),
          studentAffairsClientFactoryProvider.overrideWithValue(() => client),
          academicIdentityResolverProvider.overrideWithValue(
            (uid) async =>
                AcademicIdentity(username: 'test', isCurrent: () async => true),
          ),
        ],
      );
      addTearDown(container.dispose);
      await container.read(studentAffairsProvider.future);
      return container;
    }

    test(
      'partial response preserves failed lists, totals, success time and disk',
      () async {
        final client = _FakeStudentAffairsClient(
          onFetch: () async => StudentAffairsFetchResult(
            const StudentAffairsSnapshot(
              partialWarnings: ['申请读取失败', '待办读取失败'],
              menus: [XmuxgMenuItem(id: 'new', code: 'NEW', name: '新服务')],
            ),
            {'processes': false, 'todos': false, 'menus': true},
          ),
        );
        final container = await setup(client);
        final notifier = container.read(studentAffairsProvider.notifier);
        await notifier.refresh();
        final value = container.read(studentAffairsProvider).requireValue;
        expect(value.processes, hasLength(20));
        expect(value.todos, hasLength(20));
        expect(value.processTotal, 35);
        expect(value.todoTotal, 35);
        expect(value.menus.single.id, 'new');
        expect(value.hasActiveItems, isTrue);
        expect(notifier.fetchedAt, stamp);
        final prefs = await SharedPreferences.getInstance();
        final disk =
            jsonDecode(prefs.getString(studentAffairsCacheKey(identity))!)
                as Map;
        expect(disk['fetchedAt'], stamp.toIso8601String());
        final saved = StudentAffairsSnapshot.fromJson(
          Map<String, dynamic>.from(disk['snapshot'] as Map),
        );
        expect(saved.todos, hasLength(20));
        expect(saved.partialWarnings, isNotEmpty);
      await notifier.ensureFresh();
      expect(
        client.fetchCalls,
        1,
      ); // Partial results respect short cooldown instead of storming on resume.
      },
    );

    test(
      'appends both second pages, preserves success time and handles retry',
      () async {
        final client = _FakeStudentAffairsClient(
          onFetch: () async => initial(),
        );
        var fail = true;
        client.applications = (page) async {
          expect(page, 2);
          if (fail) throw const FormatException('分页失败');
          return (
            items: List.generate(
              15,
              (i) => XmuxgProcessInstance(id: 'p${i + 20}'),
            ),
            total: 35,
          );
        };
        client.todos = (page) async {
          expect(page, 2);
          return (
            items: List.generate(15, (i) => XmuxgTodoTask(id: 't${i + 20}')),
            total: 35,
          );
        };
        final container = await setup(client);
        final notifier = container.read(studentAffairsProvider.notifier);
        await notifier.loadMoreApplications();
        expect(notifier.applicationsError, '分页失败');
        expect(
          container.read(studentAffairsProvider).requireValue.processes,
          hasLength(20),
        );
        fail = false;
        await notifier.loadMoreApplications();
        await notifier.loadMoreTodos();
        final next = container.read(studentAffairsProvider).requireValue;
        expect(next.processes, hasLength(35));
        expect(next.todos, hasLength(35));
        expect(notifier.applicationsError, isNull);
        expect(notifier.fetchedAt, stamp);
        final prefs = await SharedPreferences.getInstance();
        final saved =
            jsonDecode(prefs.getString(studentAffairsCacheKey(identity))!)
                as Map;
        expect((saved['snapshot'] as Map)['processes'], hasLength(35));
        expect(saved['fetchedAt'], stamp.toIso8601String());
      },
    );

    for (final switchAccount in [false, true]) {
      for (final applications in [true, false]) {
        test(
          '${switchAccount ? 'switch' : 'refresh'} discards late ${applications ? 'application' : 'todo'} page before disk write',
          () async {
            final page =
                Completer<({List<XmuxgProcessInstance> items, int total})>();
            final todoPage =
                Completer<({List<XmuxgTodoTask> items, int total})>();
            final started = Completer<void>();
            final client = _FakeStudentAffairsClient(
              onFetch: () async => const StudentAffairsSnapshot(),
            );
            client.applications = (_) {
              started.complete();
              return page.future;
            };
            client.todos = (_) {
              started.complete();
              return todoPage.future;
            };
            final container = await setup(client);
            final notifier = container.read(studentAffairsProvider.notifier);
            final flight = applications
                ? notifier.loadMoreApplications()
                : notifier.loadMoreTodos();
            await started.future;
            if (switchAccount) {
              container.read(identitySource.notifier).state = (
                ownerId: 1,
                userId: 99,
                assistId: null,
              );
              await container.read(studentAffairsProvider.future);
            } else {
              await notifier.refresh();
            }
            if (applications) {
              page.complete((
                items: const [XmuxgProcessInstance(id: 'late')],
                total: 35,
              ));
            } else {
              todoPage.complete((
                items: const [XmuxgTodoTask(id: 'late')],
                total: 35,
              ));
            }
            await flight;
            final next = container.read(studentAffairsProvider).requireValue;
            expect(next.processes, isEmpty);
            expect(next.todos, isEmpty);
            final prefs = await SharedPreferences.getInstance();
            expect(
              prefs.getString(studentAffairsCacheKey(identity)),
              isNot(contains('late')),
            );
          },
        );
      }
    }
  });

  group('StudentAffairsNotifier SWR behavior', () {
    test('serves cached snapshot first and preserves cache on remote failure', () async {
      const identity = (ownerId: 1, userId: 42, assistId: null);
      final cachedAt = DateTime(2026, 12, 1, 8, 0);
      final now = DateTime(2026, 12, 1, 9, 0); // stale (> 20m)

      const cachedSnapshot = StudentAffairsSnapshot(
        processes: [
          XmuxgProcessInstance(
            id: 'cached-1',
            appName: '缓存中的申请',
            status: 'END',
            result: 'SUCCESS',
          ),
        ],
        processTotal: 1,
      );

      SharedPreferences.setMockInitialValues({
        studentAffairsCacheKey(identity): jsonEncode({
          'snapshot': cachedSnapshot.toJson(),
          'fetchedAt': cachedAt.toIso8601String(),
        }),
      });

      final fakeClient = _FakeStudentAffairsClient(
        onFetch: () async => throw const FormatException('学工平台暂时不可用'),
      );

      final container = ProviderContainer(
        overrides: [
          browserIdentityProvider.overrideWithValue(identity),
          cacheClockProvider.overrideWithValue(() => now),
          studentAffairsClientFactoryProvider.overrideWithValue(
            () => fakeClient,
          ),
          academicIdentityResolverProvider.overrideWithValue(
            (uid) async => AcademicIdentity(
              username: '20260000000001',
              isCurrent: () async => true,
            ),
          ),
        ],
      );
      addTearDown(container.dispose);

      final initial = await container.read(studentAffairsProvider.future);
      expect(initial.processes.first.displayTitle, '缓存中的申请');

      // Allow background revalidation to finish and fail gracefully.
      await Future<void>.delayed(const Duration(milliseconds: 50));

      final afterFailure = container.read(studentAffairsProvider);
      expect(fakeClient.fetchCalls, 1);
      expect(afterFailure.valueOrNull?.processes.first.displayTitle, '缓存中的申请');
      expect(
        container.read(studentAffairsProvider.notifier).warning,
        contains('学工平台暂时不可用'),
      );
    });
  });

  group('StudentAffairsClient session expiry recovery', () {
    test('HTTP 200 HTML login bounce clears authenticated flag for reconnect', () async {
      final wire = _Wire();
      final client = StudentAffairsClient(
        dio: Dio()..httpClientAdapter = wire,
        limiter: RateLimiter(minInterval: Duration.zero),
      );
      addTearDown(client.close);

      await client.connect(username: '20260000000001');
      wire.reply = (o) => o.uri.path == '/table-data/processEngine/myProcessInstances'
          ? '<!doctype html><html><title>统一身份认证</title><input id="pwdEncryptSalt" value="x"></html>'
          : null;
      await expectLater(
        client.fetchApplicationsPage(page: 1),
        throwsA(isA<CampusAuthExpiredFailure>()),
      );

      wire.reply = null;
      final callsBeforeReconnect = wire.calls.length;
      await client.connect(username: '20260000000001');
      expect(
        wire.calls.skip(callsBeforeReconnect).map((c) => c.uri.path),
        contains('/authserver/login'),
      );
    });
  });
}
