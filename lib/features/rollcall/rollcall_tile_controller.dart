import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:xmu_hub/core/logging/rollcall_log.dart';
import 'package:xmu_hub/features/auth/auth_controller.dart';
import 'package:xmu_hub/features/location/course_meeting.dart';
import 'package:xmu_hub/features/location/location_models.dart';
import 'package:xmu_hub/features/location/location_providers.dart';
import 'package:xmu_hub/features/location/location_validation_store.dart';
import 'package:xmu_hub/features/rollcall/rollcall_account.dart';
import 'package:xmu_hub/features/rollcall/rollcall_models.dart';
import 'package:xmu_hub/features/rollcall/rollcall_providers.dart';
import 'rollcall_tile_logic.dart';

/// One attempt uses one account and task, including the history write and refresh.
class RollcallTileController {
  RollcallTileController({
    required this.ref,
    required this.item,
    required this.assistUserId,
    required this.sameTask,
    required this.onResult,
    required this.feedback,
  }) : owner = ref.read(authControllerProvider).profile?.id,
       selection = ref.read(selectedRollcallAccountProvider);

  final ProviderContainer ref;
  final RollcallItem item;
  final int? assistUserId, owner, selection;
  final bool Function() sameTask;
  final void Function(bool) onResult;
  final void Function(String, {required bool error}) feedback;

  bool get current =>
      sameTask() &&
      ref.read(authControllerProvider).profile?.id == owner &&
      ref.read(selectedRollcallAccountProvider) == selection;

  void requireCurrent() {
    if (!current) throw StateError('账号已切换');
  }

  Future<void> submit({
    String? codeOverride,
    required RadarTaskResolver Function(int, DateTime, void Function())
    resolverFor,
    required bool Function() canSubmit,
    required void Function() missingLocation,
    required Future<void> Function() rejectedLocation,
  }) async {
    if (!current || !canSubmit()) return;
    final code = codeOverride ?? item.numberCode;
    if (item.isRadar && owner == null) return;
    if (!item.isRadar && (code == null || code.isEmpty)) {
      feedback(item.numberCodeError ?? '尚无签到码，请下拉刷新或手填', error: false);
      return;
    }
    final started = DateTime.now();
    final opId = RollcallLog.newOpId();
    bool? ok;
    try {
      late final RadarTaskResolver resolver;
      late final RadarTaskLocation resolved;
      late final CourseRadarPref submitted;
      if (item.isRadar) {
        resolver = resolverFor(
          owner!,
          radarActivityReferenceTime(item, started),
          requireCurrent,
        );
        resolved = await resolver.resolve();
        requireCurrent();
        if (resolved.point == null) {
          missingLocation();
          return;
        }
        submitted = resolved.point!;
      }
      RollcallLog.start(
        opId: opId,
        type: item.isRadar ? 'radar' : 'number',
        rollcallId: item.rollcallId,
        courseTitle: item.courseTitle,
        session: assistUserId == null ? 'owner' : 'assist',
        assistUserId: assistUserId,
      );
      final repo = ref.read(rollcallRepositoryForProvider(assistUserId));
      final AnswerResult result;
      if (item.isRadar) {
        result = await repo.answerRadar(
          rollcallId: item.rollcallId,
          latitude: submitted.latitude,
          longitude: submitted.longitude,
          accuracy: submitted.accuracy,
          opId: opId,
          beforeSend: () => resolver.beforeSend(resolved, canSubmit),
        );
      } else {
        RollcallLog.numberCode(opId: opId, numberCode: code!);
        result = await repo.answerNumber(
          rollcallId: item.rollcallId,
          numberCode: code,
          opId: opId,
        );
      }
      ok = result.ok;
      if (!current) return;
      onResult(result.ok);
      if (!item.isRadar &&
          result.ok &&
          codeOverride != null &&
          ref.exists(activeRollcallsProvider(assistUserId))) {
        ref
            .read(activeRollcallsProvider(assistUserId).notifier)
            .patchItem(
              item.copyWith(
                numberCode: code,
                clearNumberCodeError: true,
                status: 'on_call_fine',
              ),
            );
      }
      await ref
          .read(ref.read(localHistoryForProvider(assistUserId)).notifier)
          .add(
            RollcallHistoryEntry(
              rollcallId: item.rollcallId,
              courseTitle: item.courseTitle,
              typeLabel: item.isRadar ? '雷达' : '数字',
              ok: result.ok,
              at: DateTime.now(),
              detail: result.message,
            ),
          );

      if (!current) return;
      if (!item.isRadar) {
        feedback(
          result.message ?? (result.ok ? '成功' : '失败'),
          error: !result.ok,
        );
        if (result.ok) await _refresh();
        return;
      }
      if (result.ok) {
        await ref
            .read(courseRadarDefaultsForProvider(assistUserId).notifier)
            .rememberSuccess(
              courseTitle: item.courseTitle,
              courseId: item.courseId,
              latitude: submitted.latitude,
              longitude: submitted.longitude,
              accuracy: submitted.accuracy,
              placeId: submitted.placeId,
              obtainedVia: RadarObtainedVia.values.firstWhere(
                (value) => value.storageKey == submitted.obtainedVia,
                orElse: () => RadarObtainedVia.map,
              ),
              labelSnapshot: submitted.labelSnapshot,
              meetingKey: submitted.meetingKey,
              submittedAtMicros: started.microsecondsSinceEpoch,
            );
        if (!current) return;

        await _refresh();
      } else if (result.isLocationRejected &&
          await resolver.unchanged(resolved)) {
        if (!current) return;
        await recordLocationIssue(owner!, assistUserId ?? owner!, submitted);
        if (!current) return;
        ref.invalidate(locationIssuesProvider);
      }

      if (!current) return;
      if (!result.ok && result.isLocationRejected) {
        await rejectedLocation();
        return;
      }
      feedback(
        result.message ?? (result.ok ? '签到成功' : '签到失败，可更换位置后重试'),
        error: !result.ok,
      );
    } catch (error, stack) {
      RollcallLog.exception(
        opId: opId,
        rollcallId: item.rollcallId,
        error: error,
        stackTrace: stack,
      );

      if (current) {
        feedback(item.isRadar ? '签到未完成，请重试或检查位置' : '签到未完成，请重试', error: true);
      }
    } finally {
      RollcallLog.end(
        opId: opId,
        rollcallId: item.rollcallId,
        durationMs: DateTime.now().difference(started).inMilliseconds,
        ok: ok,
      );
    }
  }

  Future<void> _refresh() async {
    await ref.read(activeRollcallsProvider(assistUserId).notifier).refresh();
  }
}
