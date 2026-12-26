import 'dart:convert';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:xmu_hub/core/storage/scoped_snapshot_store.dart';
import 'package:xmu_hub/core/network/campus_failure.dart';
import 'package:xmu_hub/core/cache/cache_policy.dart';
import 'package:xmu_hub/core/cache/cache_registry.dart';
import 'package:xmu_hub/features/academic/academic_access.dart';
import 'package:xmu_hub/features/assist/identity_cache.dart';
import 'package:xmu_hub/features/browser/browser_session.dart';
import 'student_affairs_client.dart';
export 'student_affairs_client.dart';

String studentAffairsCacheKey(BrowserIdentity v) =>
    'student_affairs_v1_${v.ownerId}_${v.userId}';

final studentAffairsClientFactoryProvider =
    Provider<StudentAffairsClient Function()>(
      (ref) => StudentAffairsClient.new,
    );

final studentAffairsProvider =
    AsyncNotifierProvider.autoDispose<
      StudentAffairsNotifier,
      StudentAffairsSnapshot
    >(StudentAffairsNotifier.new);

class StudentAffairsNotifier extends ScopedSwrNotifier<StudentAffairsSnapshot> {
  StudentAffairsClient? _client;
  DateTime? _previousSuccessAt;
  int _listGeneration = 0;
  int _applicationsPage = 1;
  int _todosPage = 1;
  bool loadingMoreApplications = false;
  bool loadingMoreTodos = false;
  String? applicationsError;
  String? todosError;

  void _resetPaginationFlights() {
    _listGeneration++;
    loadingMoreApplications = false;
    loadingMoreTodos = false;
    applicationsError = null;
    todosError = null;
  }

  Future<void> loadMoreApplications() => _loadMore(applications: true);
  Future<void> loadMoreTodos() => _loadMore(applications: false);

  Future<void> _loadMore({required bool applications}) async {
    final previous = state.valueOrNull;
    if (previous == null ||
        updating ||
        (loadingMoreApplications || loadingMoreTodos)) {
      return;
    }
    final count = applications
        ? previous.processes.length
        : previous.todos.length;
    final total = applications ? previous.processTotal : previous.todoTotal;
    if (count >= total) return;
    final clearEpoch = ScopedSnapshotStore.captureWriteEpoch();
    final revision = currentRevision;
    final generation = _listGeneration;
    bool active() => isCurrent(revision) && generation == _listGeneration;
    if (applications) {
      loadingMoreApplications = true;
      applicationsError = null;
    } else {
      loadingMoreTodos = true;
      todosError = null;
    }
    state = AsyncData(previous);
    try {
      final client = await _connected(revision);
      if (!active()) return;
      final page = (applications ? _applicationsPage : _todosPage) + 1;
      final processes = applications
          ? await client.fetchApplicationsPage(page: page)
          : null;
      final todos = applications
          ? null
          : await client.fetchTodosPage(page: page);
      if (!active()) return;
      // Use the current snapshot after the request has passed both guards.
      final current = state.requireValue;
      final mergedProcesses = processes == null
          ? current.processes
          : [
              ...{
                for (final item in [...current.processes, ...processes.items])
                  item.id: item,
              }.values,
            ];
      final mergedTodos = todos == null
          ? current.todos
          : [
              ...{
                for (final item in [...current.todos, ...todos.items])
                  item.id: item,
              }.values,
            ];
      final nextProcessTotal = processes == null
          ? current.processTotal
          : processes.items.isEmpty
          ? mergedProcesses.length
          : processes.total;
      final nextTodoTotal = todos == null
          ? current.todoTotal
          : todos.items.isEmpty
          ? mergedTodos.length
          : todos.total;
      final next = StudentAffairsSnapshot(
        processes: mergedProcesses,
        processTotal: nextProcessTotal,
        todos: mergedTodos,
        todoTotal: nextTodoTotal,
        menus: current.menus,
        partialWarnings: current.partialWarnings,
      );
      // Pagination preserves the previous success timestamp.
      final saved =
          await ScopedSnapshotStore.jsonObject(
            studentAffairsCacheKey(identity),
          ).write(
            {
              'snapshot': next.toJson(),
              'applicationsPage': applications ? page : _applicationsPage,
              'todosPage': applications ? _todosPage : page,
              'fetchedAt': (fetchedAt ?? DateTime.fromMillisecondsSinceEpoch(0))
                  .toIso8601String(),
            },
            clearEpoch: clearEpoch,
            isCurrent: active,
          );
      if (!saved || !active()) return;
      if (applications) {
        _applicationsPage = page;
      } else {
        _todosPage = page;
      }
      state = AsyncData(next);
    } catch (error) {
      if (!active()) return;
      if (applications) {
        applicationsError = formatError(error);
      } else {
        todosError = formatError(error);
      }
    } finally {
      if (active()) {
        if (applications) {
          loadingMoreApplications = false;
        } else {
          loadingMoreTodos = false;
        }
        state = AsyncData(state.requireValue);
      }
    }
  }

  @override
  CacheDomain get domain => CacheDomain.studentAffairs;

  @override
  String formatError(Object error) => error is CampusFailure
      ? error.userMessage
      : error is FormatException
      ? error.message
      : '学工办事更新失败，请稍后重试';

  @override
  void onIdentityReset(BrowserIdentity next) {
    _resetPaginationFlights();
    _previousSuccessAt = null;
    _applicationsPage = 1;
    _todosPage = 1;
    _client?.close();
    _client = null;
  }

  @override
  void onDisposeResources() {
    _resetPaginationFlights();
    _previousSuccessAt = null;
    _applicationsPage = 1;
    _todosPage = 1;
    _client?.close();
    _client = null;
  }

  @override
  Future<ScopedCacheHit<StudentAffairsSnapshot>?> readCache(
    BrowserIdentity identity,
  ) async {
    final v = await ScopedSnapshotStore.jsonObject(
      studentAffairsCacheKey(identity),
    ).read();
    if (v == null) return null;
    try {
      final snapshot = StudentAffairsSnapshot.fromJson(
        studentAffairsMap(v['snapshot']),
      );
      _applicationsPage =
          v['applicationsPage'] as int? ??
          (snapshot.processes.length + 19) ~/ 20;
      _todosPage = v['todosPage'] as int? ?? (snapshot.todos.length + 19) ~/ 20;
      if (_applicationsPage < 1) _applicationsPage = 1;
      if (_todosPage < 1) _todosPage = 1;
      final stamp = DateTime.parse(v['fetchedAt'] as String);
      return ScopedCacheHit(value: snapshot, fetchedAt: stamp);
    } on FormatException {
      return null;
    } on TypeError {
      return null;
    }
  }

  @override
  Duration freshFor(StudentAffairsSnapshot value, DateTime now) =>
      value.partialWarnings.isNotEmpty
      ? const Duration(minutes: 3)
      : CachePolicy.studentAffairsFreshFor(
          hasActiveItems: value.hasActiveItems,
        );

  @override
  String? computeContentHash(StudentAffairsSnapshot value) =>
      value.partialWarnings.isNotEmpty ? null : jsonEncode(value.toJson());

  @override
  Future<StudentAffairsSnapshot> fetchRemote(
    int revision,
    BrowserIdentity identity,
  ) async {
    _resetPaginationFlights();
    final c = await _connected(revision);
    final previous = state.valueOrNull;
    _previousSuccessAt = fetchedAt;
    final next = await c.fetchSnapshot();
    if (!isCurrent(revision)) throw StateError('账号已切换');
    if (next is! StudentAffairsFetchResult ||
        next.sectionSuccess['processes'] == true) {
      _applicationsPage = 1;
    }
    if (next is! StudentAffairsFetchResult ||
        next.sectionSuccess['todos'] == true) {
      _todosPage = 1;
    }
    return mergeStudentAffairsSnapshot(next, previous);
  }

  @override
  Future<void> writeCache(
    int revision,
    BrowserIdentity identity,
    StudentAffairsSnapshot value,
    DateTime fetchedAt,
  ) async {
    final saved =
        await ScopedSnapshotStore.jsonObject(
          studentAffairsCacheKey(identity),
        ).write(
          {
            'snapshot': value.toJson(),
            'applicationsPage': _applicationsPage,
            'todosPage': _todosPage,
            'fetchedAt': _successStamp(value, fetchedAt).toIso8601String(),
          },
          clearEpoch: ScopedSnapshotStore.captureWriteEpoch(),
          isCurrent: () => isCurrent(revision),
        );
    if (!saved) throw StateError('缓存已失效');
  }

  DateTime _successStamp(StudentAffairsSnapshot value, DateTime stamp) =>
      value.partialWarnings.isEmpty
      ? stamp
      : _previousSuccessAt ?? DateTime.fromMillisecondsSinceEpoch(0);

  @override
  void onCacheWritten(
    BrowserIdentity identity,
    StudentAffairsSnapshot value,
    DateTime fetchedAt,
  ) {
    // The shared base stamps a completed fetch; partial data is not a complete success.
    this.fetchedAt = _successStamp(value, fetchedAt);
  }

  Future<StudentAffairsClient> _connected(int revision) async {
    final access = await ref.read(academicIdentityResolverProvider)(
      identity.userId!,
    );
    if (!isCurrent(revision)) throw StateError('账号已切换');
    if (access == null || access.username == null) {
      throw const CampusAuthExpiredFailure();
    }
    final c = _client ??= ref.read(studentAffairsClientFactoryProvider)();
    c.identityGuard = () async =>
        isCurrent(revision) && await access.isCurrent();
    await c.connect(
      username: access.username!,
      password: access.password,
      sso: access.sso,
    );
    if (!isCurrent(revision) || !await access.isCurrent()) {
      throw StateError('账号已切换');
    }
    return c;
  }
}
