import 'dart:async';
import 'dart:convert';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:xmu_hub/core/cache/cache_policy.dart';
import 'package:xmu_hub/core/cache/cache_registry.dart';
import 'package:xmu_hub/core/cache/cache_revisions.dart';
import 'package:xmu_hub/features/academic/academic_access.dart';
import 'package:xmu_hub/features/assist/identity_cache.dart';
import 'package:xmu_hub/features/browser/browser_session.dart';
import 'lecture_requirement.dart';
export 'lecture_requirement.dart';

String lectureRequirementKey(BrowserIdentity v) =>
    'lecture_requirement_v1_${v.ownerId}_${v.userId}';

final lectureRequirementReaderProvider =
    Provider<LectureRequirementReader Function()>((ref) {
      final create = ref.watch(academicSessionFactoryProvider);
      return () => LectureRequirementReader(create());
    });

final lectureRequirementProvider =
    AsyncNotifierProvider.autoDispose<
      LectureRequirementNotifier,
      LectureRequirement?
    >(LectureRequirementNotifier.new);

class LectureRequirementNotifier
    extends ScopedSwrNotifier<LectureRequirement?> {
  @override
  CacheDomain get domain => CacheDomain.lectureRequirement;

  @override
  bool get keepAliveOnBuild => false;

  @override
  bool get returnValueWhenUnauthenticated => true;

  @override
  LectureRequirement? unauthenticatedValue() => null;

  @override
  bool get emitThrottleWarning => false;

  @override
  bool get showLoadingDuringRefresh => false;

  @override
  Future<ScopedCacheHit<LectureRequirement?>?> readCache(
    BrowserIdentity identity,
  ) async {
    final p = await SharedPreferences.getInstance();
    final raw = p.getString(lectureRequirementKey(identity));
    if (raw == null) return null;
    try {
      final map = Map<String, dynamic>.from(jsonDecode(raw) as Map);
      if (map['none'] == true) {
        final stamp = DateTime.tryParse('${map['fetchedAt'] ?? ''}');
        if (stamp != null) {
          return ScopedCacheHit(value: null, fetchedAt: stamp);
        }
        return null;
      }
      final cached = LectureRequirement.fromJson(map);
      return ScopedCacheHit(value: cached, fetchedAt: cached.fetchedAt);
    } on FormatException {
      /* Read damaged cache again from the owning source. */
      return null;
    } on TypeError {
      /* Old cache shape. */
      return null;
    }
  }

  @override
  Duration freshFor(LectureRequirement? value, DateTime now) =>
      CachePolicy.lectureRequirementFreshFor;

  @override
  String? computeContentHash(LectureRequirement? value) =>
      value == null ? null : jsonEncode(value.toJson());

  @override
  Future<LectureRequirement?> fetchRemote(
    int revision,
    BrowserIdentity identity,
  ) async {
    final access = await ref.read(academicIdentityResolverProvider)(
      identity.userId!,
    );
    if (!isCurrent(revision)) throw StateError('账号已切换');
    if (access == null) return null;
    final reader = ref.read(lectureRequirementReaderProvider)();
    reader.session.identityGuard = () async =>
        isCurrent(revision) && await access.isCurrent();
    final value = await reader.fetch(identity.userId!, access);
    if (!isCurrent(revision) || !await access.isCurrent()) {
      throw StateError('账号已切换');
    }
    return value;
  }

  @override
  Future<void> writeCache(
    int revision,
    BrowserIdentity identity,
    LectureRequirement? value,
    DateTime fetchedAt,
  ) async {
    final p = await SharedPreferences.getInstance();
    if (!isCurrent(revision)) throw StateError('账号已切换');
    if (value == null) {
      await p.setString(
        lectureRequirementKey(identity),
        jsonEncode({'none': true, 'fetchedAt': fetchedAt.toIso8601String()}),
      );
      return;
    }
    await p.setString(
      lectureRequirementKey(identity),
      jsonEncode(value.toJson()),
    );
  }

  @override
  void onCacheWritten(
    BrowserIdentity identity,
    LectureRequirement? value,
    DateTime fetchedAt,
  ) {
    ref.read(lectureCacheRevisionProvider.notifier).state++;
  }
}
