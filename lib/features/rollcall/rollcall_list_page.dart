import 'package:xmu_hub/features/assist/assist_overview.dart';
import 'package:xmu_hub/features/location/course_meeting.dart';
import 'package:xmu_hub/features/location/course_radar_store.dart';
import 'package:xmu_hub/features/location/location_providers.dart';
import 'package:xmu_hub/features/location/place_providers.dart';
import 'package:xmu_hub/features/location/location_validation_store.dart';
import 'package:xmu_hub/features/rollcall/rollcall_account.dart';
import 'package:xmu_hub/platform/platform_hooks.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:xmu_hub/app/app_toast.dart';
import 'package:xmu_hub/app/app_dialogs.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:xmu_hub/app/app_page_routes.dart';
import 'package:xmu_hub/app/chrome.dart';
import 'package:xmu_hub/app/pull_to_refresh.dart';
import 'package:xmu_hub/app/refresh_feedback.dart';
import 'package:xmu_hub/core/network/request_failure.dart';
import 'package:xmu_hub/core/theme/app_tokens.dart';
import 'package:xmu_hub/features/auth/auth_controller.dart';
import 'package:xmu_hub/features/auth/login_page.dart';
import 'package:xmu_hub/features/rollcall/qr_answer_page.dart';
import 'package:xmu_hub/features/rollcall/attendance_count_row.dart';
import 'package:xmu_hub/features/rollcall/rollcall_answer_page.dart';
import 'package:xmu_hub/features/rollcall/rollcall_models.dart';
import 'package:xmu_hub/features/rollcall/rollcall_providers.dart';
import 'package:xmu_hub/features/campus/campus_summary.dart';
import 'package:xmu_hub/features/schedule/academic_schedule.dart';
import 'rollcall_tile_logic.dart';
import 'rollcall_tile_controller.dart';

class RollcallListPage extends ConsumerWidget {
  const RollcallListPage({
    super.key,
    this.embedded = false,
    this.contentInsets = EdgeInsets.zero,
    this.showUpdatedAt = true,
    this.assistUserId,
    this.enableAssistMulti = true,
    this.footer,
    this.academicSchedule,
    this.at,
    this.onRefresh,
  });

  /// When true, omit outer [PageScaffold] (used inside hub pages).
  final bool embedded;
  final EdgeInsets contentInsets;
  final bool showUpdatedAt;

  /// `null` = owner; otherwise assist identity userId.
  final int? assistUserId;

  /// When false (assist hub), QR page has no multi-person assist UI.
  final bool enableAssistMulti;

  /// Contextual, non-task content follows the tasks in the same scroll surface.
  final Widget? footer;
  final AcademicSchedule? academicSchedule;
  final DateTime? at;
  final Future<void> Function()? onRefresh;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final auth = ref.watch(authControllerProvider);
    final palette = AppPalette.of(context);
    final wide = MediaQuery.sizeOf(context).width >= AppLayout.shellBreakpoint;
    final desktop = PlatformHooks.isDesktop && !AppDensity.isTouch(context);
    final forAssist = assistUserId != null;

    if (!forAssist && !auth.isSignedIn) {
      final body = EmptyHint(
        icon: Icons.lock_outline,
        title: '尚未登录',
        detail: auth.errorMessage ?? '使用学号与统一身份认证密码登录',
        action: FilledButton.icon(
          onPressed: () => showLoginDialog(context),
          icon: const Icon(Icons.login, size: 18),
          label: const Text('登录'),
        ),
      );
      if (embedded) return body;
      return PageScaffold(
        title: '进行中签到',
        subtitle: '登录后即可查看课堂签到',
        showHeader: wide,
        child: body,
      );
    }

    final scope = assistUserId;
    final refresh =
        onRefresh ??
        () => ref.read(activeRollcallsProvider(scope).notifier).refresh();
    final async = ref.watch(activeRollcallsProvider(scope));
    final list = AppPullToRefresh(
      color: palette.primary,
      onRefresh: refresh,
      child: async.when(
        skipError: true,
        skipLoadingOnReload: true,
        skipLoadingOnRefresh: true,
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: contentInsets + const EdgeInsets.all(24),
          children: [
            Panel(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '加载失败',
                    style: TextStyle(
                      fontWeight: FontWeight.w600,
                      color: palette.ink,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    requestFailureMessage(e),
                    style: TextStyle(color: palette.muted),
                  ),
                  const SizedBox(height: 12),
                  FilledButton(onPressed: refresh, child: const Text('重试')),
                ],
              ),
            ),
            ?footer,
          ],
        ),
        data: (items) {
          if (items.isEmpty) {
            if (async.isLoading && !async.hasValue) {
              return const Center(child: CircularProgressIndicator());
            }
            final dayMessage =
                !async.hasError && academicSchedule != null && at != null
                ? selectCampusCourses(academicSchedule!, at!).emptyMessage
                : null;
            return CustomScrollView(
              physics: const AlwaysScrollableScrollPhysics(),
              slivers: [
                SliverFillRemaining(
                  hasScrollBody: false,
                  child: Column(
                    children: [
                      Expanded(
                        child: dayMessage != null
                            ? Center(
                                child: Padding(
                                  padding: const EdgeInsets.all(24),
                                  child: Text(
                                    dayMessage,
                                    key: const ValueKey('rollcall-day-empty'),
                                    textAlign: TextAlign.center,
                                    style: AppTypography.body.copyWith(
                                      color: palette.muted,
                                    ),
                                  ),
                                ),
                              )
                            : assistUserId != null
                            ? Padding(
                                padding:
                                    contentInsets + const EdgeInsets.all(24),
                                child: const Align(
                                  alignment: Alignment.topCenter,
                                  child: AssistEmptyRollcall(),
                                ),
                              )
                            : const EmptyHint(
                                icon: Icons.inbox_outlined,
                                title: '暂无进行中的签到',
                              ),
                      ),
                      if (footer != null)
                        Padding(
                          padding:
                              contentInsets +
                              const EdgeInsets.symmetric(
                                horizontal: 28,
                                vertical: 24,
                              ),
                          child: footer!,
                        ),
                    ],
                  ),
                ),
              ],
            );
          }
          return ListView.separated(
            physics: const AlwaysScrollableScrollPhysics(),
            padding:
                contentInsets +
                EdgeInsets.fromLTRB(
                  desktop ? 24 : AppSpace.pageXOf(context),
                  AppSpace.xxs,
                  desktop ? 24 : AppSpace.pageXOf(context),
                  AppSpace.xl,
                ),
            itemCount: items.length + (footer == null ? 0 : 1),
            separatorBuilder: (context, _) =>
                SizedBox(height: AppSpace.stackOf(context)),
            itemBuilder: (context, i) => i == items.length
                ? footer!
                : RollcallTaskCard(
                    key: ValueKey(items[i].rollcallId),
                    item: items[i],
                    assistUserId: assistUserId,
                    enableAssistMulti: enableAssistMulti,
                    meeting: academicSchedule == null
                        ? null
                        : selectCampusMeetingForTitle(
                            academicSchedule!,
                            radarActivityReferenceTime(
                              items[i],
                              at ?? DateTime.now(),
                            ),
                            items[i].courseTitle,
                          ),
                  ),
          );
        },
      ),
    );

    final content = RefreshFeedback(
      error: async.hasValue ? async.error : null,
      updatedAt: showUpdatedAt
          ? ref.read(activeRollcallsProvider(scope).notifier).lastUpdatedAt
          : null,
      onRetry: refresh,
      child: list,
    );
    if (embedded) return content;

    return PageScaffold(
      title: '进行中签到',
      showHeader: wide,
      trailing: AppRefreshButton(
        visualDensity: VisualDensity.compact,
        color: palette.muted,
        onRefresh: refresh,
      ),
      child: content,
    );
  }
}

class RollcallTaskCard extends ConsumerStatefulWidget {
  const RollcallTaskCard({
    super.key,
    required this.item,
    this.assistUserId,
    this.enableAssistMulti = true,
    this.meeting,
    this.mobileSummary,
  });

  final RollcallItem item;
  final int? assistUserId;
  final bool enableAssistMulti;
  final CampusMeeting? meeting;
  final String? mobileSummary;

  @override
  ConsumerState<RollcallTaskCard> createState() => _RollcallTileState();
}

class _RollcallTileState extends ConsumerState<RollcallTaskCard> {
  final _display = RadarDisplayCache();
  bool _numberFailed = false;
  bool _radarLocationRejected = false;

  @override
  void didUpdateWidget(covariant RollcallTaskCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.assistUserId != widget.assistUserId ||
        oldWidget.item.rollcallId != widget.item.rollcallId ||
        oldWidget.item.courseId != widget.item.courseId) {
      _display.clear();
      _numberFailed = false;
      _radarLocationRejected = false;
    } else if (oldWidget.item.numberCode != widget.item.numberCode) {
      _numberFailed = false;
    }
  }

  RadarTaskResolver _resolver(
    int owner,
    DateTime at,
    VoidCallback requireCurrent,
  ) {
    final item = widget.item;
    final assist = widget.assistUserId;
    final user = assist ?? owner;
    return RadarTaskResolver(
      item: item,
      at: at,
      classroom: () => widget.meeting,
      readMeeting: () => resolveRadarMeeting(
        ownerId: owner,
        assistUserId: assist,
        courseId: item.courseId,
        at: at,
      ),
      readPreference: (meeting) => readAutomaticRadarLocation(
        ownerId: owner,
        assistUserId: assist,
        courseId: item.courseId,
        meetingKey: meeting,
        at: at,
      ),
      ready: () async {
        await ref
            .read(ref.read(savedLocationsForUserProvider(user)).notifier)
            .ready;
      },
      places: () => ref.read(knownLocationsForUserProvider(user)),
      rejected: (point) => isRejectedLocation(owner, user, point),
      requireCurrent: requireCurrent,
    );
  }

  Widget _radarLocationSummary(AppPalette p) {
    final owner = ref.watch(authControllerProvider).profile?.id;
    final user = widget.assistUserId ?? owner;
    final preferences = ref.watch(
      courseRadarDefaultsForProvider(widget.assistUserId),
    );
    final places = ref.watch(ref.watch(savedLocationsForUserProvider(user)));
    final issues = ref.watch(locationIssuesForUserProvider(user));

    _display.update(
      owner: owner,
      assistUserId: widget.assistUserId,
      item: widget.item,
      classroom: widget.meeting,
      preferences: preferences,
      places: places,
      issues: issues,
      resolve: (id) => _resolver(
        id,
        radarActivityReferenceTime(widget.item, DateTime.now()),
        () {
          if (!mounted) throw StateError('页面已关闭');
        },
      ).resolve(),
    );
    return FutureBuilder<RadarTaskLocation>(
      future: _display.future,
      initialData: _display.last,
      builder: (context, snapshot) {
        final loading =
            snapshot.connectionState == ConnectionState.waiting &&
            !snapshot.hasData;
        final point = loading ? null : snapshot.data?.point;
        return Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            Icon(
              AppIcons.location,
              size: MediaQuery.textScalerOf(context).scale(18),
              color: p.ink,
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                loading
                    ? '正在确认签到位置…'
                    : _radarLocationRejected &&
                          !_answered &&
                          !widget.item.isExpired
                    ? '位置不在范围内，请重选'
                    : point == null
                    ? (_answered ? '未保存签到位置' : '需补充签到位置')
                    : point.labelSnapshot.isNotEmpty
                    ? point.labelSnapshot
                    : '已保存的签到位置',
                style: _taskMethodTextStyle(p).copyWith(
                  color:
                      _radarLocationRejected &&
                          !_answered &&
                          !widget.item.isExpired
                      ? p.danger
                      : p.ink,
                ),
              ),
            ),
          ],
        );
      },
    );
  }

  bool get _desktop => PlatformHooks.isDesktop && !AppDensity.isTouch(context);
  bool _submitting = false;
  bool _openingRadar = false;
  (int?, int?, int)? _submittedFor;
  bool get _answered =>
      widget.item.isAnswered ||
      _submittedFor ==
          (
            ref.read(authControllerProvider).profile?.id,
            widget.assistUserId,
            widget.item.rollcallId,
          );

  Future<void> _manualNumberDialog() async {
    if (_submitting || _answered || widget.item.isExpired) return;
    final owner = ref.read(authControllerProvider).profile?.id;
    final scope = ref.read(selectedRollcallAccountProvider);
    final activity = widget.item.rollcallId;
    final code = await showAppPromptDialog(
      context,
      title: '输入签到码',
      message: widget.item.courseTitle,
      initialValue: widget.item.numberCode,
      hintText: '老师提供的签到码',
      inputIcon: AppIcons.number,
      keyboardType: TextInputType.number,
      confirmLabel: '签到',
      validator: (value) => value.trim().isEmpty ? '请输入签到码' : null,
    );
    if (code == null || !mounted) return;
    if (ref.read(authControllerProvider).profile?.id != owner ||
        ref.read(selectedRollcallAccountProvider) != scope ||
        widget.item.rollcallId != activity) {
      AppToast.show(context, '账号或签到已变化，请重新打开');
      return;
    }
    await _submitDirect(codeOverride: code.trim());
  }

  Future<void> _submitDirect({String? codeOverride}) async {
    if (_submitting || _answered || widget.item.isExpired) return;
    final item = widget.item;
    final assist = widget.assistUserId;
    final owner = ref.read(authControllerProvider).profile?.id;
    final attempt = RollcallTileController(
      ref: ProviderScope.containerOf(context, listen: false),
      item: item,
      assistUserId: assist,
      sameTask: () =>
          mounted &&
          widget.assistUserId == assist &&
          widget.item.rollcallId == item.rollcallId &&
          widget.item.courseId == item.courseId,
      onResult: (ok) => setState(() {
        if (!item.isRadar) _numberFailed = !ok;
        if (ok) _submittedFor = (owner, assist, item.rollcallId);
      }),
      feedback: (message, {required error}) {
        if (item.isRadar && !error) {
          setState(() => _radarLocationRejected = false);
        }
        AppToast.show(context, message, error: error);
      },
    );
    setState(() => _submitting = true);
    try {
      await attempt.submit(
        codeOverride: codeOverride,
        resolverFor: _resolver,
        canSubmit: () => !widget.item.isExpired && !_answered,
        missingLocation: _openSecondary,
        rejectedLocation: () async {
          setState(() => _radarLocationRejected = true);
          AppToast.show(context, '位置不在范围内，请重新选择位置', error: true);
          await _openRadarPicker();
        },
      );
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  void _submitTask() {
    if (_submitting) return;

    switch (rollcallAction(
      widget.item,
      directNumber:
          _desktop || Theme.of(context).platform == TargetPlatform.android,
      numberFailed: _numberFailed,
      locationRejected: _radarLocationRejected,
    )) {
      case RollcallAction.picker:
        _openRadarPicker();
      case RollcallAction.radar:
      case RollcallAction.number:
        _submitDirect();
      case RollcallAction.secondary:
        _openSecondary(prefillNumber: true);
    }
  }

  void _openSecondary({bool prefillNumber = false}) {
    final item = widget.item;
    if (item.isRadar) {
      _openRadarPicker();
      return;
    }
    if ((_desktop || Theme.of(context).platform == TargetPlatform.android) &&
        item.isNumber) {
      _manualNumberDialog();
      return;
    }
    if (item.type == RollcallType.qrcode) {
      AppPageRoutes.push(
        context,
        QrAnswerPage(
          item: item,
          assistUserId: widget.assistUserId,
          enableAssistMulti: widget.enableAssistMulti,
        ),
      );
      return;
    }
    AppPageRoutes.push(
      context,
      RollcallAnswerPage(
        item: item,
        assistUserId: widget.assistUserId,
        initialNumberCode: prefillNumber ? item.numberCode : null,
      ),
    ).then((_) {
      if (mounted) setState(() => _display.invalidate());
    });
  }

  Future<void> _openRadarPicker() async {
    if (_openingRadar || _answered || widget.item.isExpired) return;
    final owner = ref.read(authControllerProvider).profile?.id;
    final selected = ref.read(selectedRollcallAccountProvider);
    final activity = widget.item.rollcallId;
    _openingRadar = true;
    try {
      final success = await showRadarAnswerDialog(
        context,
        item: widget.item,
        assistUserId: widget.assistUserId,
      );
      if (!mounted) return;
      if (ref.read(authControllerProvider).profile?.id != owner ||
          ref.read(selectedRollcallAccountProvider) != selected ||
          widget.item.rollcallId != activity) {
        return;
      }
      setState(() {
        _display.invalidate();
        if (success == true) {
          _submittedFor = (owner, widget.assistUserId, activity);
        }
      });
    } finally {
      _openingRadar = false;
    }
  }

  Future<void> _copyCode(String code) async {
    await Clipboard.setData(ClipboardData(text: code));
    if (!mounted) return;
    AppToast.show(context, '已复制签到码');
  }

  @override
  Widget build(BuildContext context) {
    final p = AppPalette.of(context);
    final item = widget.item;
    final title = item.courseTitle.isEmpty ? '未命名课程' : item.courseTitle;
    if (_desktop) return _desktopCard(p, item, title);
    return _mobileCard(p, item, title);
  }

  TextStyle _taskMethodTextStyle(AppPalette p) => TextStyle(
    fontSize: 18,
    fontWeight: FontWeight.w400,
    height: 1.4,
    leadingDistribution: TextLeadingDistribution.even,
    color: p.ink,
  );

  Widget _taskMethod(AppPalette p, RollcallItem item) => item.isNumber
      ? Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            Icon(
              AppIcons.number,
              size: MediaQuery.textScalerOf(context).scale(
                item.numberCode?.isNotEmpty == true ? (_desktop ? 28 : 30) : 18,
              ),
              color: p.ink,
            ),
            const SizedBox(width: 8),
            Expanded(child: _codeAnchor(p, item, wide: false)),
          ],
        )
      : item.isRadar
      ? _radarLocationSummary(p)
      : Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            Icon(
              item.isQrcode ? AppIcons.qr : AppIcons.info,
              size: MediaQuery.textScalerOf(context).scale(18),
              color: p.ink,
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                item.isQrcode ? '二维码' : '暂不支持此签到类型',
                style: _taskMethodTextStyle(p),
              ),
            ),
          ],
        );

  Widget _taskStrip(AppPalette p, RollcallItem item) {
    final method = _taskMethod(p, item);
    return _TaskStrip(
      method: method,
      item: item,
      desktop: _desktop,
      done: _answered,
      submitting: _submitting,
      numberFailed: _numberFailed,
      locationRejected: _radarLocationRejected,
      onSubmit: _submitTask,
      display: _display,
    );
  }

  Widget _mobileCard(AppPalette p, RollcallItem item, String title) {
    final done = _answered;
    final unavailable = item.isExpired || item.type == RollcallType.unknown;
    final active = activeRollcallsProvider(widget.assistUserId);
    final fetchedAt = ref.exists(active)
        ? ref.read(active.notifier).lastUpdatedAt?.toLocal()
        : null;
    final updatedLabel = fetchedAt == null
        ? null
        : '更新于 ${fetchedAt.hour.toString().padLeft(2, '0')}:${fetchedAt.minute.toString().padLeft(2, '0')}';
    return AppGlassSurface(
      key: ValueKey('mobile-rollcall-${item.rollcallId}'),
      blur: 0,
      opacity: 1,
      hero: !done && !unavailable,
      borderRadius: BorderRadius.circular(AppRadii.hero),
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          AppTruncatedText(
            title,
            style: TextStyle(
              fontSize: 19,
              height: 1.4,
              fontWeight: FontWeight.w600,
              color: p.ink,
            ),
          ),
          const SizedBox(height: 8),
          LayoutBuilder(
            builder: (context, bounds) {
              final available = (bounds.maxWidth - 8).clamp(0.0, 400.0);
              return Row(
                children: [
                  Expanded(
                    child: AppTruncatedText(
                      item.createdByName.trim(),
                      style: AppTypography.body.copyWith(color: p.muted),
                    ),
                  ),
                  const SizedBox(width: 8),
                  ConstrainedBox(
                    constraints: BoxConstraints(maxWidth: available * 0.68),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        _attendance(item, compact: true),
                        if (updatedLabel != null) ...[
                          const SizedBox(height: 4),
                          Text(
                            updatedLabel,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: AppTypography.tabular(
                              AppTypography.caption.copyWith(color: p.muted),
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                ],
              );
            },
          ),
          const SizedBox(height: 16),
          Divider(
            height: 1,
            color: !done && !unavailable ? p.heroRim : p.divider,
          ),
          const SizedBox(height: 18),
          _taskStrip(p, item),
        ],
      ),
    );
  }

  Widget _attendance(RollcallItem item, {bool compact = false}) =>
      AttendanceCountRow(
        key: ValueKey((
          ref.watch(authControllerProvider).profile?.id,
          widget.assistUserId,
          item.rollcallId,
        )),
        rollcallId: item.rollcallId,
        assistUserId: widget.assistUserId,
        expired: item.isExpired,
        completed: _answered,
        compact: compact,
        prominent: _desktop,
      );

  Widget _desktopCard(AppPalette p, RollcallItem item, String title) {
    final active =
        !_answered && !item.isExpired && item.type != RollcallType.unknown;
    return AppGlassSurface(
      blur: 0,
      opacity: 1,
      hero: active,
      borderRadius: BorderRadius.circular(AppRadii.hero),
      padding: const EdgeInsets.all(28),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    AppTruncatedText(title, style: _titleStyle(p)),
                    if (item.createdByName.trim().isNotEmpty) ...[
                      const SizedBox(height: 10),
                      AppTruncatedText(
                        item.createdByName.trim(),
                        style: AppTypography.body.copyWith(color: p.muted),
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(width: 16),
              _attendance(item, compact: true),
            ],
          ),
          const SizedBox(height: 24),
          Divider(height: 1, color: active ? p.heroRim : p.divider),
          const SizedBox(height: 24),
          _taskStrip(p, item),
        ],
      ),
    );
  }

  TextStyle _titleStyle(AppPalette palette) {
    return TextStyle(
      fontSize: _desktop ? 22 : 19,
      fontWeight: FontWeight.w600,
      letterSpacing: -0.2,
      height: 1.25,
      color: palette.ink,
    );
  }

  Widget _codeAnchor(
    AppPalette palette,
    RollcallItem item, {
    required bool wide,
  }) {
    final code = item.numberCode;
    final err = item.numberCodeError;
    if (_numberFailed && !_answered && !item.isExpired) {
      return Text(
        '签到失败，请手动输入',
        style: _taskMethodTextStyle(palette).copyWith(color: palette.danger),
      );
    }
    if (code == null || code.isEmpty) {
      return Text(
        (Theme.of(context).platform == TargetPlatform.android || _desktop) &&
                !_answered &&
                !item.isExpired
            ? (err != null ? '获取签到码失败' : '无法获取签到码')
            : _answered || item.isExpired
            ? '暂无可用签到码'
            : err == null
            ? '正在获取签到码…'
            : '无法获取签到码，请手动输入',
        style: _taskMethodTextStyle(palette).copyWith(
          color: err != null && !_answered && !item.isExpired
              ? palette.danger
              : palette.ink,
        ),
      );
    }
    final text = Text(
      code,
      style: TextStyle(
        fontSize: _desktop
            ? 44
            : wide
            ? 32
            : 30,
        fontFamily: _desktop && defaultTargetPlatform == TargetPlatform.windows
            ? 'Segoe UI'
            : null,
        fontWeight: _desktop ? FontWeight.w700 : FontWeight.w600,
        letterSpacing: _desktop
            ? -.7
            : wide
            ? 4
            : 2.5,
        height: 1.15,
        color: palette.ink,
        fontFeatures: const [FontFeature.tabularFigures()],
      ),
    );
    return Tooltip(
      message: '点击复制',
      child: AppHoverSurface(
        outlined: false,
        backgroundColor: Colors.transparent,
        hoverColor: palette.hover,
        pressedColor: palette.controlPressed,
        borderRadius: BorderRadius.circular(AppRadii.control),
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
        onTap: () => _copyCode(code),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Flexible(child: text),
            if (!_desktop &&
                Theme.of(context).platform != TargetPlatform.android) ...[
              const SizedBox(width: AppSpace.xs),
              Icon(Icons.copy_rounded, size: 15, color: palette.muted),
            ],
          ],
        ),
      ),
    );
  }
}

class _TaskStrip extends StatelessWidget {
  const _TaskStrip({
    required this.method,
    required this.item,
    required this.desktop,
    required this.done,
    required this.submitting,
    required this.numberFailed,
    required this.locationRejected,
    required this.onSubmit,
    required this.display,
  });
  final Widget method;
  final RollcallItem item;
  final bool desktop, done, submitting, numberFailed, locationRejected;
  final VoidCallback onSubmit;
  final RadarDisplayCache display;

  @override
  Widget build(BuildContext context) {
    Widget button({bool resolving = false, bool hasLocation = true}) =>
        _TaskAction(
          item: item,
          desktop: desktop,
          done: done,
          submitting: submitting,
          numberFailed: numberFailed,
          locationRejected: locationRejected,
          onSubmit: onSubmit,
          resolving: resolving,
          hasLocation: hasLocation,
        );
    final action = item.isRadar
        ? FutureBuilder<RadarTaskLocation>(
            future: display.future,
            initialData: display.last,
            builder: (context, snapshot) => button(
              resolving:
                  snapshot.connectionState == ConnectionState.waiting &&
                  !snapshot.hasData,
              hasLocation: snapshot.data?.point != null,
            ),
          )
        : button();
    return LayoutBuilder(
      builder: (context, constraints) {
        final scale = MediaQuery.textScalerOf(context).scale(1);
        final stacked = constraints.maxWidth < (desktop ? 440 : 270) * scale;
        return Flex(
          direction: stacked ? Axis.vertical : Axis.horizontal,
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: stacked
              ? CrossAxisAlignment.stretch
              : desktop
              ? CrossAxisAlignment.end
              : CrossAxisAlignment.center,
          children: [
            Flexible(child: method),
            SizedBox(
              width: stacked
                  ? 0
                  : desktop
                  ? 24
                  : 16,
              height: stacked ? 16 : 0,
            ),
            Align(
              alignment: Alignment.centerRight,
              widthFactor: 1,
              heightFactor: 1,
              child: action,
            ),
          ],
        );
      },
    );
  }
}

class _TaskAction extends StatelessWidget {
  const _TaskAction({
    required this.item,
    required this.desktop,
    required this.done,
    required this.submitting,
    required this.numberFailed,
    required this.locationRejected,
    required this.onSubmit,
    required this.resolving,
    required this.hasLocation,
  });
  final RollcallItem item;
  final bool desktop,
      done,
      submitting,
      numberFailed,
      locationRejected,
      resolving,
      hasLocation;
  final VoidCallback onSubmit;
  @override
  Widget build(BuildContext context) {
    final unavailable = item.isExpired || item.type == RollcallType.unknown;
    return SizedBox(
      width: desktop ? 144 : 104,
      child: FilledButton(
        onPressed: done || unavailable || submitting || resolving
            ? null
            : onSubmit,
        style: FilledButton.styleFrom(
          minimumSize: desktop ? const Size(144, 48) : const Size(104, 44),
          disabledBackgroundColor: done
              ? AppPalette.of(context).successSurface
              : null,
          disabledForegroundColor: done ? AppPalette.of(context).success : null,
          tapTargetSize: MaterialTapTargetSize.padded,
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
          ),
        ),
        child: Text(
          done
              ? '已签到'
              : item.isExpired
              ? '已结束'
              : submitting
              ? '提交中…'
              : item.isQrcode
              ? '扫码'
              : item.isNumber &&
                    (item.numberCode?.isNotEmpty != true || numberFailed)
              ? '手动输入'
              : item.isRadar && locationRejected
              ? '重选位置'
              : item.isRadar && !hasLocation && !resolving
              ? '选择位置'
              : '签到',
        ),
      ),
    );
  }
}
