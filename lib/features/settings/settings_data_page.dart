import 'dart:async';
import 'dart:convert';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:xmu_hub/features/grades/grade_models.dart';
import 'package:xmu_hub/features/grades/grade_providers.dart';
import 'package:xmu_hub/features/exams/exam_cache.dart';
import 'package:xmu_hub/features/exams/exam_providers.dart';
import 'package:xmu_hub/features/schedule/semester_preferences.dart';
import 'package:file_selector/file_selector.dart' as file_selector;
import 'package:xmu_hub/features/rollcall/rollcall_account.dart';
import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:xmu_hub/app/app_page_routes.dart';
import 'package:xmu_hub/app/app_service_symbol.dart';
import 'package:xmu_hub/app/app_settings_glyph.dart';
import 'package:xmu_hub/app/app_toast.dart';
import 'package:xmu_hub/app/app_dialogs.dart';
import 'package:xmu_hub/app/chrome.dart';
import 'package:xmu_hub/app/providers.dart';
import 'package:xmu_hub/app/session_lifecycle.dart';
import 'package:xmu_hub/core/logging/app_log.dart';
import 'package:xmu_hub/features/schedule/academic_providers.dart';
import 'package:xmu_hub/core/theme/app_tokens.dart';
import 'package:xmu_hub/features/rollcall/radar_preview.dart';
import 'package:xmu_hub/features/rollcall/rollcall_preview_page.dart';
import 'package:xmu_hub/features/rollcall/session_prior_preview.dart';
import 'package:xmu_hub/features/settings/recent_logs_page.dart';
import 'package:xmu_hub/features/schedule/timetable_preview.dart';
import 'package:xmu_hub/platform/platform_hooks.dart';
import 'package:xmu_hub/platform/shell_debug_preview.dart';
import 'package:share_plus/share_plus.dart';
import 'package:xmu_hub/features/auth/auth_controller.dart';
import 'package:xmu_hub/features/assist/assist_controller.dart';
import 'package:xmu_hub/features/monitor/monitor_controller.dart';
import 'package:xmu_hub/features/rollcall/rollcall_providers.dart';
import 'package:xmu_hub/features/rollcall/desktop_qr_preview.dart';
import 'package:xmu_hub/features/lifestyle/card_capture_page.dart';
import 'package:xmu_hub/features/update/update_preview_page.dart';

Widget _dataLeading(
  BuildContext context, {
  required AppSettingsGlyphKind glyph,
  required IconData mobileIcon,
  required AppServiceTone tone,
  Color? desktopColor,
}) {
  if (AppMobileUi.useTouchChrome(context)) {
    return AppServiceSymbol(icon: mobileIcon, size: 30, tone: tone);
  }
  return AppSettingsGlyph(glyph, color: desktopColor);
}

/// 我的 → 数据与诊断。
class SettingsDataPage extends ConsumerWidget {
  const SettingsDataPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final deviceFuture = ref.watch(deviceIdentityProvider).getId();
    final p = AppPalette.of(context);
    final auth = ref.watch(authControllerProvider);
    final scope = ref.watch(selectedRollcallAccountProvider);
    final uid = scope ?? auth.profile?.id;

    return SubpageScaffold(
      title: '数据与诊断',
      body: AppPageViewport(
        builder: (context, contentInsets) => ListView(
          padding:
              contentInsets +
              EdgeInsets.fromLTRB(
                AppSpace.pageXOf(context),
                AppSpace.md,
                AppSpace.pageXOf(context),
                AppSpace.xl,
              ),
          children: [
            if (auth.isSignedIn && uid != null)
              SettingsSection(
                padTop: false,
                header: '数据更新',
                dividerIndent: AppMobileUi.useTouchChrome(context)
                    ? AppDensity.rowPadding(context).left +
                          30 +
                          AppDensity.rowInnerGap(context)
                    : null,
                children: [
                  _TimetableRefreshRow(
                    key: ValueKey((auth.profile!.id, uid)),
                    uid: uid,
                  ),
                  for (final kind in _AcademicUpdateKind.values)
                    _AcademicUpdateRow(
                      key: ValueKey((auth.profile!.id, uid, kind)),
                      owner: auth.profile!.id,
                      uid: uid,
                      kind: kind,
                    ),
                ],
              ),
            SettingsSection(
              padTop: auth.isSignedIn,
              header: '本机数据',
              children: [
                SettingsRow(
                  leading: _dataLeading(
                    context,
                    glyph: AppSettingsGlyphKind.trash,
                    mobileIcon: CupertinoIcons.trash_fill,
                    tone: AppServiceTone.amber,
                    desktopColor: p.danger,
                  ),
                  title: '清除本机课程数据',
                  destructive: true,
                  subtitle: '保留手工安排、学期日期、地点与本机设置',
                  trailing: Icon(AppIcons.right, color: p.muted, size: 18),
                  onTap: () => _confirmClearCache(context, ref),
                ),
              ],
            ),
            SettingsSection(
              header: '诊断',
              children: [
                FutureBuilder<String>(
                  future: deviceFuture,
                  builder: (context, snap) {
                    final id = snap.data;
                    Future<void> copyId() async {
                      if (id == null) return;
                      try {
                        await Clipboard.setData(ClipboardData(text: id));
                        if (context.mounted) {
                          AppToast.show(context, '已复制本机标识');
                        }
                      } on PlatformException {
                        if (context.mounted) {
                          AppToast.show(context, '复制失败，请重试', error: true);
                        }
                      }
                    }

                    return SettingsRow(
                      leading: _dataLeading(
                        context,
                        glyph: AppSettingsGlyphKind.window,
                        mobileIcon: CupertinoIcons.device_phone_portrait,
                        tone: AppServiceTone.indigo,
                      ),
                      title: '本机标识',
                      subtitleWidget: Text(
                        id ?? (snap.hasError ? '暂时无法读取' : '…'),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 12,
                          height: 1.35,
                          letterSpacing: -0.2,
                          color: p.muted,
                          fontFamily: 'Consolas',
                          fontFamilyFallback: const ['Menlo', 'monospace'],
                        ),
                      ),
                      trailing: Tooltip(
                        message: '复制本机标识',
                        child: OutlinedButton(
                          style: AppControlStyle.inlineOutlined(context),
                          onPressed: id == null ? null : copyId,
                          child: const Text('复制'),
                        ),
                      ),
                      onTap: id == null ? null : copyId,
                    );
                  },
                ),
                SettingsRow(
                  leading: _dataLeading(
                    context,
                    glyph: AppSettingsGlyphKind.fileText,
                    mobileIcon: CupertinoIcons.doc_text_fill,
                    tone: AppServiceTone.indigo,
                  ),
                  title: '最近日志',
                  trailing: Icon(AppIcons.right, color: p.muted, size: 18),
                  onTap: () =>
                      AppPageRoutes.push(context, const RecentLogsPage()),
                ),
                const _ExportLogsRow(),
              ],
            ),
            if (kDebugMode)
              SettingsSection(
                header: '开发采集',
                children: [
                  SettingsRow(
                    leading: _dataLeading(
                      context,
                      glyph: AppSettingsGlyphKind.wallet,
                      mobileIcon: CupertinoIcons.creditcard_fill,
                      tone: AppServiceTone.amber,
                    ),
                    title: '校园卡数据采集',
                    subtitle: '连接校园网后采集配置与只读接口，保存到本机',
                    trailing: Icon(AppIcons.right, size: 18, color: p.muted),
                    onTap: () => AppPageRoutes.push(
                      context,
                      const CardCapturePage(),
                    ),
                  ),
                ],
              ),
            if (kDebugMode)
              SettingsSection(
                header: '开发预览',
                children: [
                  SettingsRow(
                    leading: _dataLeading(
                      context,
                      glyph: AppSettingsGlyphKind.mapPin,
                      mobileIcon: CupertinoIcons.location_fill,
                      tone: AppServiceTone.primary,
                    ),
                    title: PlatformHooks.isDesktop ? '电脑端签到与状态' : '签到首页',
                    subtitle: '完整首页、多方式与状态组合，模拟提交',
                    trailing: Icon(AppIcons.right, size: 18, color: p.muted),
                    onTap: () => AppPageRoutes.push(
                      context,
                      RollcallPreviewPage(desktop: PlatformHooks.isDesktop),
                    ),
                  ),
                  SettingsRow(
                    leading: _dataLeading(
                      context,
                      glyph: AppSettingsGlyphKind.trayDown,
                      mobileIcon: CupertinoIcons.arrow_down_circle_fill,
                      tone: AppServiceTone.teal,
                    ),
                    title: '更新流程',
                    subtitle: '说明、检查、下载、线路与安装确认',
                    trailing: Icon(AppIcons.right, size: 18, color: p.muted),
                    onTap: () =>
                        AppPageRoutes.push(context, UpdatePreviewPage()),
                  ),
                  if (PlatformHooks.isWindows)
                    SettingsRow(
                      leading: _dataLeading(
                        context,
                        glyph: AppSettingsGlyphKind.window,
                        mobileIcon: CupertinoIcons.qrcode,
                        tone: AppServiceTone.indigo,
                      ),
                      title: '电脑扫码  透明浮窗',
                      subtitle: '屏幕识别  拖入图片  选择图片，不提交签到',
                      trailing: Icon(AppIcons.right, size: 18, color: p.muted),
                      onTap: () => AppPageRoutes.push(
                        context,
                        const DesktopQrPreviewPage(),
                      ),
                    ),
                  SettingsRow(
                    leading: _dataLeading(
                      context,
                      glyph: AppSettingsGlyphKind.mapPin,
                      mobileIcon: CupertinoIcons.location_circle_fill,
                      tone: AppServiceTone.teal,
                    ),
                    title: '雷达签到  空态',
                    subtitle: '无本课记忆，确认卡为空',
                    trailing: Icon(AppIcons.right, color: p.muted, size: 18),
                    onTap: () => openRadarPreview(
                      context,
                      ref,
                      RadarPreviewScenario.empty,
                    ),
                  ),
                  SettingsRow(
                    leading: _dataLeading(
                      context,
                      glyph: AppSettingsGlyphKind.mapPin,
                      mobileIcon: CupertinoIcons.bookmark_fill,
                      tone: AppServiceTone.amber,
                    ),
                    title: '雷达签到  记忆预设',
                    subtitle: '预填「翔安教学楼」',
                    trailing: Icon(AppIcons.right, color: p.muted, size: 18),
                    onTap: () => openRadarPreview(
                      context,
                      ref,
                      RadarPreviewScenario.prefPlace,
                    ),
                  ),
                  SettingsRow(
                    leading: _dataLeading(
                      context,
                      glyph: AppSettingsGlyphKind.mapPin,
                      mobileIcon: CupertinoIcons.compass_fill,
                      tone: AppServiceTone.emerald,
                    ),
                    title: '雷达签到  记忆定位',
                    subtitle: '预填系统定位坐标',
                    trailing: Icon(AppIcons.right, color: p.muted, size: 18),
                    onTap: () => openRadarPreview(
                      context,
                      ref,
                      RadarPreviewScenario.prefDevice,
                    ),
                  ),
                  SettingsRow(
                    leading: _dataLeading(
                      context,
                      glyph: AppSettingsGlyphKind.database,
                      mobileIcon: CupertinoIcons.chart_bar_fill,
                      tone: AppServiceTone.indigo,
                    ),
                    title: '上课段先验',
                    subtitle: '符合 / 突然数字 / 样本不足 / 无课表',
                    trailing: Icon(AppIcons.right, color: p.muted, size: 18),
                    onTap: () => openSessionPriorPreview(context),
                  ),
                  SettingsRow(
                    leading: _dataLeading(
                      context,
                      glyph: AppSettingsGlyphKind.calendar,
                      mobileIcon: CupertinoIcons.calendar,
                      tone: AppServiceTone.primary,
                    ),
                    title: '课表样式',
                    subtitle: '周末列  有无 10–11 节  假数据',
                    trailing: Icon(AppIcons.right, color: p.muted, size: 18),
                    onTap: () => openTimetablePreview(context),
                  ),
                  if (PlatformHooks.isDesktop || PlatformHooks.isAndroid) ...[
                    SettingsRow(
                      leading: _dataLeading(
                        context,
                        glyph: AppSettingsGlyphKind.bell,
                        mobileIcon: CupertinoIcons.bell_fill,
                        tone: AppServiceTone.amber,
                      ),
                      title: PlatformHooks.isDesktop
                          ? '托盘  立即测试通知'
                          : 'Android  立即测试发现通知',
                      subtitle: PlatformHooks.isDesktop
                          ? '最小化后发一条发现通知（L1）'
                          : '直接测试声音与震动，不影响正在进行的检测',
                      trailing: Icon(AppIcons.right, color: p.muted, size: 18),
                      onTap: () =>
                          ShellDebugPreview.notifyNow(context, AppToast.show),
                    ),
                    SettingsRow(
                      leading: _dataLeading(
                        context,
                        glyph: AppSettingsGlyphKind.clock,
                        mobileIcon: CupertinoIcons.clock_fill,
                        tone: AppServiceTone.amber,
                      ),
                      title: PlatformHooks.isDesktop
                          ? '托盘  10s 模拟发现'
                          : 'Android  30s 模拟发现',
                      subtitle: PlatformHooks.isAndroid
                          ? '由后台服务发送，可回桌或锁屏验证'
                          : '延时测试通知，不修改真实签到列表',
                      trailing: Icon(AppIcons.right, color: p.muted, size: 18),
                      onTap: () => ShellDebugPreview.scheduleDiscovery(
                        context,
                        AppToast.show,
                        ref
                            .read(monitorControllerProvider.notifier)
                            .debugScheduleDiscovery,
                        delay: Duration(
                          seconds: PlatformHooks.isAndroid ? 30 : 10,
                        ),
                      ),
                    ),
                  ],
                ],
              ),
          ],
        ),
      ),
    );
  }

  Future<void> _confirmClearCache(BuildContext context, WidgetRef ref) async {
    final ok = await showAppConfirmDialog(
      context,
      title: '清除本机课程数据？',
      showCloseButton: true,
      maxWidth: 420,
      message:
          '将删除已缓存的课表、成绩、作业与签到记录。'
          '手工课程安排、学期日期、地点与本机设置会保留。',
      confirmLabel: '清除',
      destructive: true,
    );
    if (ok != true) return;
    await clearRemoteCourseData(ref);
    if (!context.mounted) return;
    AppToast.show(context, '已清除本机课程数据');
  }
}

class _TimetableRefreshRow extends ConsumerStatefulWidget {
  const _TimetableRefreshRow({super.key, required this.uid});
  final int uid;
  @override
  ConsumerState<_TimetableRefreshRow> createState() =>
      _TimetableRefreshRowState();
}

class _TimetableRefreshRowState extends ConsumerState<_TimetableRefreshRow> {
  bool _busy = false;
  bool _recentlyUpdated = false;
  Timer? _updatedTimer;
  String? _status;
  bool _error = false;

  @override
  void dispose() {
    _updatedTimer?.cancel();
    super.dispose();
  }

  Future<void> _refresh() async {
    if (_busy) return;
    _updatedTimer?.cancel();
    _updatedTimer = null;
    setState(() {
      _busy = true;
      _recentlyUpdated = false;
      _status = null;
    });
    try {
      final before = await ref.read(
        academicCachedScheduleProvider(widget.uid).future,
      );
      if (!mounted) return;
      final sync = ref.read(academicSyncProvider);
      await sync.sync(widget.uid, force: true);
      if (!mounted) return;
      ref.invalidate(academicCachedScheduleProvider(widget.uid));
      ref.invalidate(academicTimetableProvider(widget.uid));
      final after = await ref.read(
        academicCachedScheduleProvider(widget.uid).future,
      );
      if (!mounted) return;
      final error = sync.errorFor(widget.uid);
      final succeeded = error == null && after?.fetchedAt != before?.fetchedAt;
      setState(() {
        _error = error != null;
        _recentlyUpdated = succeeded;
        _status = succeeded ? null : (error ?? '刚刚检查过，请稍后再试');
      });
      if (succeeded) {
        _updatedTimer = Timer(const Duration(seconds: 3), () {
          if (mounted) setState(() => _recentlyUpdated = false);
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          _error = true;
          _recentlyUpdated = false;
          _status = '更新失败，请稍后重试';
        });
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = AppPalette.of(context);
    final snapshot = ref.watch(academicCachedScheduleProvider(widget.uid));
    final at = snapshot.valueOrNull?.fetchedAt.toLocal();
    final updated = at == null
        ? snapshot.isLoading
              ? '正在读取更新时间…'
              : '尚未缓存课表'
        : '上次更新 ${at.year}/${at.month}/${at.day} ${at.hour.toString().padLeft(2, '0')}:${at.minute.toString().padLeft(2, '0')}';
    final baseStyle = AppControlStyle.inlineOutlined(context);
    final buttonStyle = _recentlyUpdated
        ? baseStyle.copyWith(
            foregroundColor: WidgetStatePropertyAll(p.success),
            backgroundColor: WidgetStatePropertyAll(p.successSurface),
            side: WidgetStatePropertyAll(BorderSide(color: p.successRim)),
          )
        : baseStyle;
    return SettingsRow(
      key: const ValueKey('academic-timetable-update-row'),
      leading: _dataLeading(
        context,
        glyph: AppSettingsGlyphKind.calendar,
        mobileIcon: CupertinoIcons.calendar,
        tone: AppServiceTone.primary,
      ),
      title: '教务课表',
      subtitleWidget: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(updated, style: Theme.of(context).textTheme.bodySmall),
          if (_status != null) ...[
            const SizedBox(height: 4),
            Text(
              _status!,
              style: TextStyle(
                fontSize: 12,
                height: 1.4,
                color: _error ? p.danger : p.muted,
              ),
            ),
          ],
        ],
      ),
      stackSubtitleOnNarrow: true,
      trailing: OutlinedButton(
        key: const ValueKey('academic-timetable-update'),
        style: buttonStyle,
        onPressed: (_busy || _recentlyUpdated) ? null : _refresh,
        child: Text(
          _busy
              ? '更新中'
              : _recentlyUpdated
              ? '已更新'
              : '更新',
        ),
      ),
    );
  }
}

class _ExportLogsRow extends ConsumerStatefulWidget {
  const _ExportLogsRow();
  @override
  ConsumerState<_ExportLogsRow> createState() => _ExportLogsRowState();
}

class _ExportLogsRowState extends ConsumerState<_ExportLogsRow> {
  bool _busy = false;

  Future<void> _export() async {
    if (_busy) return;
    setState(() => _busy = true);
    final box = context.findRenderObject() as RenderBox?;
    final origin = box == null
        ? null
        : box.localToGlobal(Offset.zero) & box.size;
    try {
      final auth = ref.read(authControllerProvider);
      final monitor = ref.read(monitorControllerProvider);
      final roster = ref.read(assistControllerProvider);
      final selected = ref.read(selectedRollcallAccountProvider);
      final activeState = ref.read(activeRollcallsProvider(selected));
      final active = activeState.valueOrNull;
      final desktop = PlatformHooks.isDesktop;
      final counts = <String, int>{};
      for (final item in active ?? const []) {
        counts[item.type.name] = (counts[item.type.name] ?? 0) + 1;
      }
      final result = await AppLog.exportLogs(
        share: !desktop,
        sharePositionOrigin: origin,
        diagnostics: {
          'features': {
            'rollcallTypeResolver': 2,
            'qrEncodedPayload': true,
            'numberTimetableApi': true,
          },
          'session': {
            'signedIn': auth.isSignedIn,
            'selectedScope': selected == null ? 'owner' : 'assist',
            'lifecycle': WidgetsBinding.instance.lifecycleState?.name,
            'assistCount': roster.identities.length,
            'rosterReady': roster.ready,
          },
          'monitor': {
            'running': monitor.running,
            'consecutiveFailures': monitor.consecutiveFailures,
            'nextPollAt': monitor.nextPollAt?.toUtc().toIso8601String(),
          },
          'activeRollcalls': {
            'loaded': active != null,
            'loading': activeState.isLoading,
            'hasError': activeState.hasError,
            'count': active?.length,
            'typeCounts': counts,
          },
        },
      );
      if (!mounted) return;
      if (desktop && result != null) {
        final name = Uri.file(result.zipPath).pathSegments.last;
        final location = await file_selector.getSaveLocation(
          suggestedName: name,
          acceptedTypeGroups: const [
            file_selector.XTypeGroup(label: '诊断日志 ZIP', extensions: ['zip']),
          ],
        );
        if (location != null) {
          await file_selector.XFile(result.zipPath).saveTo(location.path);
        }
        if (!mounted) return;
        AppToast.show(
          context,
          location == null ? '已取消另存，日志包仍保留在本机' : '诊断日志已保存',
        );
        return;
      }
      AppToast.show(
        context,
        result == null
            ? '暂无日志可导出'
            : result.shareStatus == ShareResultStatus.dismissed
            ? '已取消分享，日志包已保留'
            : '日志包已生成并交给系统分享',
        error: result == null,
      );
    } catch (error) {
      if (mounted) AppToast.show(context, '导出失败，请重试', error: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => SettingsRow(
    leading: _dataLeading(
      context,
      glyph: AppSettingsGlyphKind.trayUp,
      mobileIcon: CupertinoIcons.share_solid,
      tone: AppServiceTone.teal,
    ),
    title: _busy ? '正在准备诊断日志…' : '导出诊断日志',
    subtitle: PlatformHooks.isDesktop
        ? '打包请求流水和错误详情，另存为 ZIP'
        : '包含请求流水、前后台日志和错误详情',
    trailing: _busy
        ? const SizedBox(
            width: 18,
            height: 18,
            child: CircularProgressIndicator(strokeWidth: 2),
          )
        : Icon(AppIcons.right, size: 18, color: AppPalette.of(context).muted),
    onTap: _busy ? null : _export,
  );
}

enum _AcademicUpdateKind { grades, exams }

/// Opening diagnostics reads only local metadata. Provider mounting is reserved
/// for the explicit update action, so viewing this page cannot start JW reads.
class _AcademicUpdateRow extends ConsumerStatefulWidget {
  const _AcademicUpdateRow({
    super.key,
    required this.owner,
    required this.uid,
    required this.kind,
  });
  final int owner, uid;
  final _AcademicUpdateKind kind;
  @override
  ConsumerState<_AcademicUpdateRow> createState() => _AcademicUpdateRowState();
}

class _AcademicUpdateRowState extends ConsumerState<_AcademicUpdateRow> {
  late Future<DateTime?> _at = _readAt();
  bool _busy = false;
  bool _recentlyUpdated = false;
  Timer? _updatedTimer;
  String? _message;
  bool _failed = false;

  @override
  void dispose() {
    _updatedTimer?.cancel();
    super.dispose();
  }

  bool get _current =>
      mounted &&
      ref.read(authControllerProvider).profile?.id == widget.owner &&
      (ref.read(selectedRollcallAccountProvider) ?? widget.owner) == widget.uid;
  Future<DateTime?> _readAt() async {
    final prefs = await SharedPreferences.getInstance();
    if (!mounted) return null;
    if (widget.kind == _AcademicUpdateKind.exams) {
      return readExamCache(
        prefs,
        widget.owner,
        widget.uid,
        currentSemester(ref.read(examClockProvider)()),
      )?.at;
    }
    try {
      final raw = prefs.getString(gradeCacheKey(widget.owner, widget.uid));
      return raw == null
          ? null
          : GradeSnapshot.fromJson(jsonDecode(raw) as Map<String, dynamic>).at;
    } catch (_) {
      return null;
    }
  }

  Future<void> _refresh() async {
    if (_busy || !_current) return;
    _updatedTimer?.cancel();
    _updatedTimer = null;
    setState(() {
      _busy = true;
      _recentlyUpdated = false;
      _message = null;
    });
    try {
      final before = await _readAt();
      if (!_current) return;
      if (widget.kind == _AcademicUpdateKind.grades) {
        final existed = ref.exists(gradeSnapshotProvider);
        final subscription = ref.listenManual(gradeSnapshotProvider, (_, _) {});
        try {
          if (existed) {
            await ref.read(gradeSnapshotProvider.notifier).refresh();
          } else {
            final initial = await ref.read(gradeSnapshotProvider.future);
            if (!_current) return;
            // A cold provider may already fetch or join an overdue read. Do not
            // immediately repeat it or turn its success into a throttle error.
            if (before != null && initial.at == before) {
              await ref.read(gradeSnapshotProvider.notifier).refresh();
            }
          }
        } finally {
          subscription.close();
        }
      } else {
        final existed = ref.exists(examSnapshotProvider);
        final subscription = ref.listenManual(examSnapshotProvider, (_, _) {});
        try {
          if (existed) {
            await ref.read(examSnapshotProvider.notifier).refresh();
          } else {
            final initial = await ref.read(examSnapshotProvider.future);
            if (!_current) return;
            if (before != null && initial.at == before) {
              await ref.read(examSnapshotProvider.notifier).refresh();
            }
          }
        } finally {
          subscription.close();
        }
      }
      if (_current) {
        setState(() {
          _failed = false;
          _recentlyUpdated = true;
          _message = null;
          _at = _readAt();
        });
        _updatedTimer = Timer(const Duration(seconds: 3), () {
          if (mounted) setState(() => _recentlyUpdated = false);
        });
      }
    } catch (error) {
      if (_current) {
        setState(() {
          _failed = true;
          _recentlyUpdated = false;
          _message = error is FormatException ? error.message : '更新失败，已有数据仍保留';
        });
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final grades = widget.kind == _AcademicUpdateKind.grades;
    final p = AppPalette.of(context);
    final baseStyle = AppControlStyle.inlineOutlined(context);
    final buttonStyle = _recentlyUpdated
        ? baseStyle.copyWith(
            foregroundColor: WidgetStatePropertyAll(p.success),
            backgroundColor: WidgetStatePropertyAll(p.successSurface),
            side: WidgetStatePropertyAll(BorderSide(color: p.successRim)),
          )
        : baseStyle;
    return FutureBuilder<DateTime?>(
      future: _at,
      builder: (context, snapshot) {
        final at = snapshot.data?.toLocal();
        final updated = at == null
            ? '尚未缓存${grades ? '成绩' : '考试安排'}'
            : '上次更新 ${at.year}/${at.month}/${at.day} ${at.hour.toString().padLeft(2, '0')}:${at.minute.toString().padLeft(2, '0')}';
        return SettingsRow(
          leading: _dataLeading(
            context,
            glyph: grades
                ? AppSettingsGlyphKind.chartBar
                : AppSettingsGlyphKind.fileText,
            mobileIcon: grades
                ? CupertinoIcons.chart_bar_fill
                : CupertinoIcons.doc_checkmark_fill,
            tone: grades ? AppServiceTone.emerald : AppServiceTone.amber,
          ),
          title: grades ? '成绩' : '考试安排',
          stackSubtitleOnNarrow: true,
          subtitleWidget: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(updated, style: AppTypography.caption.copyWith(color: p.muted)),
              if (_message != null)
                Text(
                  _message!,
                  style: AppTypography.caption.copyWith(
                    color: _failed ? p.danger : p.muted,
                  ),
                ),
            ],
          ),
          trailing: OutlinedButton(
            key: ValueKey(
              grades ? 'academic-grades-update' : 'academic-exams-update',
            ),
            style: buttonStyle,
            onPressed: (_busy || _recentlyUpdated) ? null : _refresh,
            child: Text(
              _busy
                  ? '更新中'
                  : _recentlyUpdated
                  ? '已更新'
                  : '更新',
            ),
          ),
        );
      },
    );
  }
}
