import 'dart:async';
import 'dart:convert';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:xmu_hub/app/providers.dart';
import 'package:xmu_hub/core/cache/cache_revisions.dart';
import 'package:xmu_hub/core/cache/cache_registry.dart';
import 'package:xmu_hub/core/cache/cache_invalidation.dart';
import 'package:xmu_hub/features/assist/identity_cache.dart';
import 'package:xmu_hub/features/browser/browser_session.dart';
import 'academic_identity.dart';
import 'package:xmu_hub/features/auth/auth_controller.dart';
import 'package:xmu_hub/features/rollcall/rollcall_account.dart';
import 'package:xmu_hub/features/grades/grade_release_policy.dart';
import 'academic_access.dart';
import 'academic_progress.dart';
import 'academic_session.dart';
import 'academic_student_profile_provider.dart';
export 'academic_progress.dart';

String academicProgressCacheKey(int owner, int uid) =>
    'academic_progress_v1_${owner}_$uid';

bool academicProgressRefreshDue(
  AcademicProgressSnapshot snapshot,
  DateTime now,
) {
  if (!snapshot.detailsAvailable) return true;
  final age = now.difference(snapshot.fetchedAt);
  return age >=
      (gradeReleaseWindow(now)
          ? const Duration(hours: 24)
          : const Duration(days: 7));
}

final academicProgressClockProvider = Provider<DateTime Function()>(
  (ref) => ref.watch(cacheClockProvider),
);
final academicProgressReaderProvider =
    Provider<AcademicProgressReader Function()>((ref) {
      final create = ref.watch(academicSessionFactoryProvider);
      return () => AcademicProgressReader(create());
    });
final academicProgressProvider =
    AsyncNotifierProvider.autoDispose<
      AcademicProgressNotifier,
      AcademicProgressSnapshot
    >(AcademicProgressNotifier.new);

/// Disk-cache-only summary for directory tiles; never triggers network or login.
final academicProgressCachedSummaryProvider =
    FutureProvider.autoDispose<AcademicProgressSnapshot?>((ref) async {
      ref.watch(academicProgressCacheRevisionProvider);
      final auth = ref.watch(authControllerProvider);
      final selected = ref.watch(selectedRollcallAccountProvider);
      if (!auth.isSignedIn || auth.profile == null) return null;
      final owner = auth.profile!.id;
      final uid = selected ?? owner;
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(academicProgressCacheKey(owner, uid));
      if (raw == null) return null;
      try {
        return AcademicProgressSnapshot.fromJson(
          jsonDecode(raw) as Map<String, dynamic>,
        );
      } catch (_) {
        return null;
      }
    });

/// Compatibility adapter for the three academic readers. The SWR base owns
/// flights, generations, throttling and telemetry; readers retain their public
/// error contract and the academic 30-minute automatic failure window.
abstract class AcademicCacheNotifier<T> extends ScopedSwrNotifier<T> {
  late int _busRevision;
  bool _revalidateAfterInvalidation = false;
  Object? _refreshError;
  bool _automaticRefresh = false;
  StackTrace? _refreshStack;

  @override
  Future<T> build() async {
    // A new identity or invalidation must not carry the prior AsyncValue.
    state = AsyncLoading<T>();
    return super.build();
  }

  @override
  bool get keepAliveOnBuild => false;
  @override
  bool get showLoadingDuringRefresh => !state.hasValue;

  @override
  void watchExtraDependencies() {
    ref.watch(selectedRollcallAccountProvider);
    final bus = ref.read(cacheInvalidationBusProvider);
    _busRevision = bus.revisionFor(domain);
    // Domain invalidations supersede old requests even when an active refresh
    // was requested. Register before the base listener can coalesce that flight.
    final sub = bus.streamFor(domain).listen((event) {
      _revalidateAfterInvalidation = event.refreshActive;
      if (!event.refreshActive) return;
      advanceRevision();
      state = AsyncLoading<T>();
      ref.invalidateSelf();
    });
    ref.onDispose(() => unawaited(sub.cancel()));
  }

  Future<ScopedCacheHit<T>?> readAcademicCache(BrowserIdentity identity);

  @override
  Future<ScopedCacheHit<T>?> readCache(BrowserIdentity identity) async {
    final revision = currentRevision;
    final hit = await readAcademicCache(identity);
    if (!isCurrent(revision)) throw StateError('账号已切换');
    final revalidate = _revalidateAfterInvalidation;
    _revalidateAfterInvalidation = false;
    if (hit == null || !revalidate) return hit;
    return ScopedCacheHit(
      value: hit.value,
      fetchedAt: hit.fetchedAt,
      contentHash: hit.contentHash,
      forceRevalidate: true,
    );
  }

  @override
  bool isCurrent(int revision) =>
      super.isCurrent(revision) &&
      ref.read(cacheInvalidationBusProvider).revisionFor(domain) ==
          _busRevision &&
      revision == currentRevision;

  Future<AcademicIdentity> resolveAccess(
    int revision,
    BrowserIdentity scope,
  ) async {
    final access = await ref.read(academicIdentityResolverProvider)(
      scope.userId!,
    );
    if (!isCurrent(revision)) throw StateError('账号已切换');
    if (access == null) {
      throw AcademicLoginRequired(
        scope.userId == scope.ownerId ? '请重新登录账号以连接教务' : '请重新导入该协助账号以连接教务',
      );
    }
    if (!await access.isCurrent() || !isCurrent(revision)) {
      throw StateError('账号已切换');
    }
    return access;
  }

  @override
  String formatError(Object error) {
    if (_automaticRefresh && domain != CacheDomain.grades) {
      // The base records the failure and telemetry with the academic retry window.
      final runtime = ref
          .read(cacheTelemetryProvider)
          .runtimeStateFor(
            domain,
            ownerId: identity.ownerId,
            userId: identity.userId,
          );
      // Enter the capped policy tier without lowering an existing failure streak.
      if (runtime.consecutiveAutoFailures < 2) {
        runtime.consecutiveAutoFailures = 2;
      }
    }
    _refreshError = error;
    _refreshStack = StackTrace.current;
    return error is FormatException ? error.message : '更新失败，保留上次成功数据';
  }

  @override
  Future<void> refresh({
    bool manual = true,
    bool automatic = false,
    bool afterMutation = false,
  }) async {
    if (state.isLoading && !state.hasValue) {
      await future;
      return;
    }
    final revision = currentRevision;
    final auto = automatic || !manual;
    if (refreshFlight == null) {
      _refreshError = null;
      _automaticRefresh = auto;
    }
    await super.refresh(automatic: auto, afterMutation: afterMutation);
    if (!isCurrent(revision)) {
      if (auto) return;
      throw StateError('账号已切换');
    }
    if (_refreshError case final error?) {
      if (!auto) Error.throwWithStackTrace(error, _refreshStack!);
    }
    if (!auto && warning == throttleWarning) {
      final error = FormatException(throttleWarning);
      if (!state.hasValue) state = AsyncError(error, StackTrace.current);
      throw error;
    }
  }

  // The base schedules automatic refreshes without awaiting them.
  @override
  Future<void> ensureFresh() async {
    try {
      await super.ensureFresh();
    } catch (_) {
      /* Cached state retains the warning. */
    }
  }
}

class AcademicProgressNotifier
    extends AcademicCacheNotifier<AcademicProgressSnapshot> {
  @override
  CacheDomain get domain => CacheDomain.academicProgress;
  @override
  DateTime now() => ref.read(academicProgressClockProvider)();
  @override
  String get throttleWarning => '请间隔15秒再更新培养进度';

  @override
  Future<ScopedCacheHit<AcademicProgressSnapshot>?> readAcademicCache(
    BrowserIdentity scope,
  ) async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(
      academicProgressCacheKey(scope.ownerId!, scope.userId!),
    );
    if (raw == null) return null;
    try {
      final cache = AcademicProgressSnapshot.fromJson(
        jsonDecode(raw) as Map<String, dynamic>,
      );
      return ScopedCacheHit(
        value: cache,
        fetchedAt: cache.fetchedAt,
        forceRevalidate: !cache.detailsAvailable,
      );
    } catch (_) {
      return null;
    }
  }

  @override
  Duration freshFor(AcademicProgressSnapshot value, DateTime now) =>
      gradeReleaseWindow(now)
      ? const Duration(hours: 24)
      : const Duration(days: 7);

  Future<bool?> _readGraduateHint(BrowserIdentity scope) async {
    final existing = state.valueOrNull;
    if (existing != null) return existing.graduate;
    final uid = scope.userId;
    if (uid == null) return null;
    try {
      final raw = await ref
          .read(secureStoreProvider)
          .read(academicStudentProfileKey(uid));
      if (raw == null || raw.isEmpty) return null;
      final json = jsonDecode(raw) as Map<String, dynamic>;
      final profile = AcademicStudentProfile.fromJson(json);
      return _inferGraduateFromProfile(profile);
    } catch (_) {
      return null;
    }
  }

  @override
  Future<AcademicProgressSnapshot> fetchRemote(
    int revision,
    BrowserIdentity scope,
  ) async {
    final access = await resolveAccess(revision, scope);
    final isGraduateHint = await _readGraduateHint(scope);
    if (!isCurrent(revision)) throw StateError('账号已切换');
    final reader = ref.read(academicProgressReaderProvider)();
    reader.isGraduateHint ??= isGraduateHint;
    reader.session.identityGuard = () async =>
        isCurrent(revision) && await access.isCurrent();
    final next = await reader.fetch(scope.userId!, access, now());
    if (!await access.isCurrent() || !isCurrent(revision)) {
      throw StateError('账号已切换');
    }
    return next;
  }

  @override
  Future<void> writeCache(
    int revision,
    BrowserIdentity scope,
    AcademicProgressSnapshot value,
    DateTime fetchedAt,
  ) async {
    final prefs = await SharedPreferences.getInstance();
    if (!isCurrent(revision)) throw StateError('账号已切换');
    if (!await prefs.setString(
      academicProgressCacheKey(scope.ownerId!, scope.userId!),
      jsonEncode(value.toJson()),
    )) {
      throw StateError('培养进度缓存未能保存');
    }
  }

  @override
  void onCacheWritten(
    BrowserIdentity identity,
    AcademicProgressSnapshot value,
    DateTime fetchedAt,
  ) {
    ref.read(academicProgressCacheRevisionProvider.notifier).state++;
  }

  Future<void> checkForUpdates() => ensureFresh();
}

bool? _inferGraduateFromProfile(AcademicStudentProfile profile) {
  final text =
      '${profile.educationLevel} ${profile.studentCategory}'.trim().toLowerCase();
  if (text.isEmpty) return null;
  if (text.contains('研') ||
      text.contains('硕') ||
      text.contains('博') ||
      text.contains('grad') ||
      text.contains('master') ||
      text.contains('phd')) {
    return true;
  }
  if (text.contains('本') ||
      text.contains('学士') ||
      text.contains('undergrad')) {
    return false;
  }
  return null;
}
