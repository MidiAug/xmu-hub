import 'package:xmu_hub/features/academic/academic_progress_page.dart';
import 'package:xmu_hub/features/academic/academic_progress_provider.dart';
import 'package:xmu_hub/features/academic/academic_student_profile_provider.dart';
import 'package:xmu_hub/features/campus/today_shortcuts_editor_sheet.dart';
import 'package:xmu_hub/features/campus_card/campus_card_providers.dart';
import 'package:xmu_hub/features/grades/gpa_page.dart';
import 'package:xmu_hub/features/history/history_page.dart';
import 'package:xmu_hub/features/homework/homework_badge.dart';
import 'package:xmu_hub/features/homework/homework_hub_page.dart';
import 'package:xmu_hub/features/lifestyle/life_services_page.dart';
import 'package:xmu_hub/features/schedule/academic_providers.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:xmu_hub/core/config/app_capabilities.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:xmu_hub/app/app_page_routes.dart';
import 'package:xmu_hub/app/app_service_symbol.dart';
import 'package:xmu_hub/app/app_settings_glyph.dart';
import 'package:xmu_hub/app/chrome.dart';
import 'package:xmu_hub/features/auth/auth_models.dart';
import 'package:xmu_hub/app/destinations.dart';
import 'package:xmu_hub/app/shell_tab_scope.dart';
import 'package:xmu_hub/app/theme_reveal.dart';
import 'package:xmu_hub/core/theme/app_tokens.dart';
import 'package:xmu_hub/core/widgets/app_animated_metric.dart';
import 'package:xmu_hub/core/widgets/app_tactile_surface.dart';
import 'package:xmu_hub/features/assist/assist_controller.dart';
import 'package:xmu_hub/features/auth/auth_controller.dart';
import 'package:xmu_hub/features/auth/login_page.dart';
import 'package:xmu_hub/features/location/saved_locations_page.dart';
import 'package:xmu_hub/features/settings/appearance_sheet.dart';
import 'package:xmu_hub/features/settings/close_prefs_controller.dart';
import 'package:xmu_hub/features/settings/courses_page.dart';
import 'package:xmu_hub/features/settings/notification_settings_page.dart';
import 'package:xmu_hub/features/settings/desktop_notification_settings_page.dart';
import 'package:xmu_hub/features/settings/settings_assist_page.dart';
import 'package:xmu_hub/features/settings/settings_data_page.dart';
import 'package:xmu_hub/features/settings/about_settings_row.dart';
import 'package:xmu_hub/features/settings/startup_settings.dart';
import 'package:xmu_hub/platform/close_prefs.dart';
import 'package:xmu_hub/platform/platform_hooks.dart';
import 'package:xmu_hub/features/browser/browser_preferences.dart';

enum ThemePreference { system, dark, light }

final themePreferenceProvider =
    StateNotifierProvider<ThemePreferenceController, ThemePreference>((ref) {
      return ThemePreferenceController();
    });

class ThemePreferenceController extends StateNotifier<ThemePreference> {
  ThemePreferenceController() : super(ThemePreference.dark) {
    _load();
  }

  static const _key = 'theme_preference';

  Future<void> _load() async {
    final prefs = await SharedPreferences.getInstance();
    final i = prefs.getInt(_key) ?? ThemePreference.dark.index;
    state =
        ThemePreference.values[i.clamp(0, ThemePreference.values.length - 1)];
  }

  Future<void> set(ThemePreference value) async {
    state = value;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setInt(_key, value.index);
  }
}

class SettingsPage extends ConsumerStatefulWidget {
  const SettingsPage({super.key});

  @override
  ConsumerState<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends ConsumerState<SettingsPage>
    with ShellTabAware<SettingsPage> {
  final _scroll = ScrollController();

  @override
  AppDestination get shellTab => AppDestination.settings;

  @override
  ScrollController? get shellScrollController => _scroll;

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final auth = ref.watch(authControllerProvider);
    final themePref = ref.watch(themePreferenceProvider);
    final assist = ref.watch(assistControllerProvider);
    final capabilities = ref.watch(appCapabilitiesProvider);
    final p = AppPalette.of(context);
    final platform = Theme.of(context).platform;
    final desktop = switch (platform) {
      TargetPlatform.windows ||
      TargetPlatform.linux ||
      TargetPlatform.macOS => true,
      _ => false,
    };

    final accountSubtitle = !auth.isSignedIn
        ? (auth.errorMessage ?? '使用学号密码登录')
        : (auth.profile?.studentNo ??
              (auth.profile?.email?.isNotEmpty == true
                  ? auth.profile!.email!
                  : '已登录'));

    if (AppMobileUi.useTouchChrome(context)) {
      return _mobilePage(context, auth, themePref, accountSubtitle);
    }

    // Keep the controls independent of the live centering gutter.
    final sections = <Widget>[
      Padding(
        padding: const EdgeInsets.fromLTRB(
          AppSpace.xxs,
          0,
          AppSpace.md,
          AppSpace.md,
        ),
        child: Row(
          children: [
            AppIdentityAvatar(
              name: auth.isSignedIn ? auth.profile?.name : null,
              size: 48,
            ),
            const SizedBox(width: AppSpace.md),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  AppHoverSurface(
                    quiet: true,
                    outlined: false,
                    onTap: () => auth.isSignedIn
                        ? _showAccount(context)
                        : showLoginDialog(context),
                    child: AppTruncatedText(
                      auth.isSignedIn ? (auth.profile?.name ?? '已登录') : '未登录',
                      style: AppTypography.sectionTitle.copyWith(
                        fontSize: 18,
                        color: p.ink,
                      ),
                    ),
                  ),
                  const SizedBox(height: AppSpace.xxs),
                  Text(
                    accountSubtitle,
                    maxLines: 2,
                    style: AppTypography.caption.copyWith(color: p.muted),
                  ),
                ],
              ),
            ),
            const SizedBox(width: AppSpace.md),
            auth.isSignedIn
                ? OutlinedButton(
                    onPressed: () async {
                      await ref.read(authControllerProvider.notifier).signOut();
                    },
                    child: const Text('退出'),
                  )
                : TextButton(
                    onPressed: () => showLoginDialog(context),
                    child: const Text('登录'),
                  ),
          ],
        ),
      ),
      SettingsSection(
        header: desktop ? null : '应用',
        padTop: false,
        children: [
          SettingsRow(
            leading: const AppSettingsGlyph(AppSettingsGlyphKind.sun),
            title: '外观',
            trailing: desktop
                ? AppSegmentedControl<ThemePreference>(
                    compact: true,
                    segments: const [
                      AppSegment(value: ThemePreference.light, label: '浅色'),
                      AppSegment(value: ThemePreference.dark, label: '暗色'),
                      AppSegment(value: ThemePreference.system, label: '跟随系统'),
                    ],
                    value: themePref,
                    onChanged: (value) =>
                        ThemeRevealScope.switchTheme(context, ref, value),
                  )
                : AppShellSelect<ThemePreference>(
                    semanticLabel: '外观模式',
                    value: themePref,
                    items: const [
                      ThemePreference.light,
                      ThemePreference.dark,
                      ThemePreference.system,
                    ],
                    labelOf: (value) => switch (value) {
                      ThemePreference.light => '浅色',
                      ThemePreference.dark => '暗色',
                      ThemePreference.system => '跟随系统',
                    },
                    iconOf: (value) => switch (value) {
                      ThemePreference.light => AppIcons.sun,
                      ThemePreference.dark => AppIcons.moon,
                      ThemePreference.system =>
                        PlatformHooks.systemAppearanceIcon(context),
                    },
                    width: 148,
                    onChanged: (v) {
                      ref.read(themePreferenceProvider.notifier).set(v);
                    },
                  ),
          ),
          if (platform == TargetPlatform.windows)
            SettingsRow(
              leading: const AppSettingsGlyph(AppSettingsGlyphKind.globe),
              title: '常用网站打开方式',
              trailing: AppShellSelect<WebsiteOpenMode>(
                semanticLabel: '常用网站打开方式',
                value: ref.watch(websiteOpenModeProvider),
                plain: true,
                compact: true,
                items: WebsiteOpenMode.values,
                labelOf: (mode) => mode.label,
                width: 148,
                menuWidth: 200,
                onChanged: (mode) =>
                    ref.read(websiteOpenModeProvider.notifier).set(mode),
              ),
            ),
          if (desktop)
            SettingsRow(
              leading: const AppSettingsGlyph(AppSettingsGlyphKind.window),
              title: '关闭窗口时',
              trailing: AppShellSelect<CloseMode>(
                semanticLabel: '关闭窗口时',
                plain: true,
                compact: true,
                value: ref.watch(closePrefsProvider).mode,
                items: CloseMode.values,
                labelOf: (m) => m.label,
                width: 148,
                onChanged: (m) {
                  ref.read(closePrefsProvider.notifier).setMode(m);
                },
              ),
            ),
        ],
      ),
      SettingsSection(
        header: desktop ? null : '常用',
        children: [
          if (!desktop)
            SettingsRow(
              leading: const AppSettingsGlyph(AppSettingsGlyphKind.calendar),
              title: '本学期课表',
              subtitle: auth.isSignedIn ? null : '请先登录',
              trailing: Icon(AppIcons.right, color: p.muted, size: 18),
              onTap: !auth.isSignedIn
                  ? () => showLoginDialog(context)
                  : () => AppPageRoutes.push(context, const CoursesPage()),
            ),
          SettingsRow(
            leading: const AppSettingsGlyph(AppSettingsGlyphKind.mapPin),
            title: '地点管理',
            trailing: Icon(AppIcons.right, color: p.muted, size: 18),
            onTap: () =>
                AppPageRoutes.push(context, const SavedLocationsPage()),
          ),
          if (capabilities.assistIdentities)
            SettingsRow(
              leading: const AppSettingsGlyph(AppSettingsGlyphKind.user),
              title: '协助同学',
              subtitle: assist.ready && assist.identities.isNotEmpty
                  ? '已导入 ${assist.identities.length} 人'
                  : null,
              trailing: Icon(AppIcons.right, color: p.muted, size: 18),
              onTap: () =>
                  AppPageRoutes.push(context, const SettingsAssistPage()),
            ),
          if (!capabilities.assistIdentities && assist.identities.isNotEmpty)
            _legacyAssistCleanup(assist),
        ],
      ),
      if (desktop) const StartupSettings(showHeader: false),
      SettingsSection(
        header: desktop ? null : '通知与数据',
        children: [
          if (capabilities.backgroundMonitor &&
              (platform == TargetPlatform.android || desktop))
            SettingsRow(
              leading: const AppSettingsGlyph(AppSettingsGlyphKind.bell),
              title: desktop ? '桌面提醒' : '后台提醒',
              trailing: Icon(AppIcons.right, color: p.muted, size: 18),
              onTap: () => AppPageRoutes.push(
                context,
                desktop
                    ? const DesktopNotificationSettingsPage()
                    : const NotificationSettingsPage(),
              ),
            ),
          SettingsRow(
            leading: const AppSettingsGlyph(AppSettingsGlyphKind.database),
            title: '数据与诊断',
            trailing: Icon(AppIcons.right, color: p.muted, size: 18),
            onTap: () => AppPageRoutes.push(context, const SettingsDataPage()),
          ),
          const AboutSettingsRow(),
        ],
      ),
    ];

    return PageScaffold(
      title: PlatformHooks.isDesktop && !AppDensity.isTouch(context)
          ? '设置'
          : '我的',
      showHeader: false,
      child: AppPageViewport(
        builder: (context, contentInsets) => ListView(
          controller: _scroll,
          padding:
              contentInsets +
              EdgeInsets.fromLTRB(
                AppSpace.pageXOf(context),
                AppSpace.xl,
                AppSpace.pageXOf(context),
                AppSpace.xl,
              ),
          children: sections,
        ),
      ),
    );
  }

  Widget _mobilePage(
    BuildContext context,
    AuthState auth,
    ThemePreference preference,
    String subtitle,
  ) {
    final p = AppPalette.of(context);
    final platform = Theme.of(context).platform;
    final android = platform == TargetPlatform.android;
    final assist = ref.watch(assistControllerProvider);
    final capabilities = ref.watch(appCapabilitiesProvider);
    final uid = auth.profile?.id;
    final cachedSchedule = auth.isSignedIn && uid != null
        ? ref.watch(academicCachedScheduleProvider(uid)).valueOrNull
        : null;
    final courseCount = cachedSchedule?.rows
        .map((r) => r.courseId)
        .toSet()
        .length;
    final homeworkCount = auth.isSignedIn
        ? ref
              .watch(homeworkBadgeCountProvider)
              .whenOrNull(skipLoadingOnReload: true, data: (count) => count)
        : null;
    final card = auth.isSignedIn
        ? ref.watch(campusCardCachedInfoProvider).valueOrNull
        : null;
    final progressCredit = auth.isSignedIn
        ? ref
              .watch(academicProgressCachedSummaryProvider)
              .valueOrNull
              ?.primaryCredit
        : null;

    void openSignedInPage(Widget page) {
      if (!auth.isSignedIn) {
        showLoginDialog(context);
        return;
      }
      AppPageRoutes.push(context, page);
    }

    Widget row(
      IconData icon,
      AppServiceTone tone,
      String title,
      VoidCallback onTap, {
      Widget? trailing,
    }) => SettingsRow(
      leading: AppServiceSymbol(icon: icon, size: 30, tone: tone),
      title: title,
      trailing: trailing ?? Icon(AppIcons.right, color: p.muted, size: 18),
      onTap: onTap,
    );
    Widget group(List<Widget> rows) => Padding(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
      child: SettingsSection(padTop: false, children: rows),
    );
    final appearance = SettingsRow(
      key: const ValueKey('appearance-row'),
      leading: const AppServiceSymbol(
        icon: CupertinoIcons.sun_max_fill,
        size: 30,
        tone: AppServiceTone.amber,
      ),
      title: '外观',
      onTap: () => showAppearanceSheet(context),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(switch (preference) {
            ThemePreference.light => '浅色',
            ThemePreference.dark => '暗色',
            ThemePreference.system => '跟随系统',
          }, style: AppTypography.body.copyWith(color: p.muted)),
          const SizedBox(width: 8),
          Icon(AppIcons.right, size: 18, color: p.muted),
        ],
      ),
    );
    final isSubpage = !(ModalRoute.of(context)?.isFirst ?? true);
    final radius = BorderRadius.circular(AppMobileUi.panelRadius);
    final body = AppContentColumn(
      child: ColoredBox(
        color: p.mobileCanvas,
        child: ListView(
          controller: _scroll,
          padding: EdgeInsets.only(
            top: 12,
            bottom: 28 + MediaQuery.paddingOf(context).bottom,
          ),
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: DecoratedBox(
                decoration: BoxDecoration(
                  borderRadius: radius,
                  gradient: LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    colors: p.heroColors,
                  ),
                  border: Border.all(color: p.heroRim),
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withValues(
                        alpha: p.isDark ? 0.28 : 0.045,
                      ),
                      blurRadius: 20,
                      offset: const Offset(0, 8),
                    ),
                  ],
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    AppHoverSurface(
                      key: const ValueKey('android-profile-summary'),
                      outlined: false,
                      backgroundColor: Colors.transparent,
                      borderRadius: auth.isSignedIn
                          ? BorderRadius.vertical(top: radius.topLeft)
                          : radius,
                      padding: const EdgeInsets.fromLTRB(16, 16, 14, 16),
                      onTap: () => auth.isSignedIn
                          ? _showAccount(context)
                          : showLoginDialog(context),
                      child: Row(
                        children: [
                          Container(
                            padding: const EdgeInsets.all(2),
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              border: Border.all(
                                color: p.primary.withValues(
                                  alpha: p.isDark ? 0.35 : 0.22,
                                ),
                                width: 1.5,
                              ),
                            ),
                            child: AppIdentityAvatar(
                              name: auth.isSignedIn ? auth.profile?.name : null,
                              size: 50,
                            ),
                          ),
                          const SizedBox(width: 14),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                AppTruncatedText(
                                  auth.isSignedIn ? auth.profile!.name : '未登录',
                                  style: AppTypography.cardTitle.copyWith(
                                    fontSize: 18,
                                    fontWeight: FontWeight.w700,
                                    color: p.ink,
                                  ),
                                ),
                                const SizedBox(height: 3),
                                Text(
                                  auth.isSignedIn
                                      ? ['主账号', auth.profile?.studentNo]
                                            .whereType<String>()
                                            .where((v) => v.isNotEmpty)
                                            .join('  ')
                                      : subtitle,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: AppTypography.caption.copyWith(
                                    fontSize: 13,
                                    color: p.muted,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(width: 8),
                          Icon(AppIcons.right, size: 16, color: p.subtle),
                        ],
                      ),
                    ),
                    if (auth.isSignedIn) ...[
                      Divider(height: 1, thickness: 1, color: p.heroRim),
                      Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 6,
                          vertical: 6,
                        ),
                        child: Row(
                          children: [
                            Expanded(
                              child: _ProfileStatCell(
                                label: '本学期课程',
                                value: courseCount == null
                                    ? '—'
                                    : '$courseCount 门',
                                onTap: () => AppPageRoutes.push(
                                  context,
                                  const CoursesPage(),
                                ),
                              ),
                            ),
                            Container(width: 1, height: 24, color: p.divider),
                            Expanded(
                              child: _ProfileStatCell(
                                label: '待办作业',
                                value: homeworkCount == null
                                    ? '—'
                                    : '$homeworkCount 项',
                                highlight: (homeworkCount ?? 0) > 0,
                                onTap: () => AppPageRoutes.push(
                                  context,
                                  const HomeworkHubPage(),
                                ),
                              ),
                            ),
                            Container(width: 1, height: 24, color: p.divider),
                            Expanded(
                              child: _ProfileStatCell(
                                label: '校园卡',
                                value: card == null
                                    ? '—'
                                    : '¥${card.balanceYuan.toStringAsFixed(2)}',
                                shrinkDecimal: card != null,
                                onTap: () => AppPageRoutes.push(
                                  context,
                                  const LifeServicesPage(),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
            group([
              row(
                AppIcons.serviceCalendar,
                AppServiceTone.primary,
                '本学期课表',
                () => openSignedInPage(const CoursesPage()),
              ),
              row(
                AppIcons.serviceGpa,
                AppServiceTone.indigo,
                '成绩与 GPA',
                () => openSignedInPage(const GpaPage()),
              ),
              row(
                AppIcons.serviceProgress,
                AppServiceTone.teal,
                '培养进度',
                () => openSignedInPage(const AcademicProgressPage()),
                trailing: progressCredit == null
                    ? null
                    : Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            '${formatAcademicCredit(progressCredit.completedCredits)}/${formatAcademicCredit(progressCredit.requiredCredits)} 学分',
                            style: AppTypography.body.copyWith(
                              color: p.muted,
                              fontFeatures: const [
                                FontFeature.tabularFigures(),
                              ],
                            ),
                          ),
                          const SizedBox(width: 8),
                          Icon(AppIcons.right, size: 18, color: p.muted),
                        ],
                      ),
              ),
              row(
                CupertinoIcons.checkmark_seal_fill,
                AppServiceTone.emerald,
                '签到记录',
                () => openSignedInPage(const HistoryPage()),
              ),
            ]),
            group([
              appearance,
              row(
                CupertinoIcons.square_grid_2x2_fill,
                AppServiceTone.indigo,
                '今日快捷入口',
                () => showTodayShortcutsEditor(context),
              ),
              row(
                AppIcons.serviceMap,
                AppServiceTone.emerald,
                '地点管理',
                () => AppPageRoutes.push(context, const SavedLocationsPage()),
              ),
              if (capabilities.assistIdentities)
                row(
                  CupertinoIcons.person_2_fill,
                  AppServiceTone.teal,
                  '协助同学',
                  () => AppPageRoutes.push(context, const SettingsAssistPage()),
                  trailing: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        assist.ready ? '已导入 ${assist.identities.length} 人' : '…',
                        style: AppTypography.body.copyWith(color: p.muted),
                      ),
                      const SizedBox(width: 8),
                      Icon(AppIcons.right, size: 18, color: p.muted),
                    ],
                  ),
                ),
              if (!capabilities.assistIdentities &&
                  assist.identities.isNotEmpty)
                _legacyAssistCleanup(assist),
            ]),
            if ({
              TargetPlatform.windows,
              TargetPlatform.macOS,
              TargetPlatform.linux,
            }.contains(platform))
              const Padding(
                padding: EdgeInsets.symmetric(horizontal: 16),
                child: StartupSettings(),
              ),
            group([
              if (android && capabilities.backgroundMonitor)
                row(
                  AppIcons.serviceNotices,
                  AppServiceTone.primary,
                  '后台提醒',
                  () => AppPageRoutes.push(
                    context,
                    const NotificationSettingsPage(),
                  ),
                ),
              row(
                CupertinoIcons.tray_full_fill,
                AppServiceTone.teal,
                '数据与诊断',
                () => AppPageRoutes.push(context, const SettingsDataPage()),
              ),
              const AboutSettingsRow(),
            ]),
            Padding(
              padding: const EdgeInsets.only(top: 24, bottom: 8),
              child: Center(
                child: Text(
                  '鹭汐  XMU Hub',
                  style: AppTypography.caption.copyWith(
                    fontSize: 12,
                    color: p.subtle,
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
    if (isSubpage) {
      return SubpageScaffold(title: '设置', body: body);
    }
    return PageScaffold(title: '我的', showHeader: false, child: body);
  }

  void _showAccount(BuildContext context) {
    AppPageRoutes.push(context, const _AccountManagementPage());
  }

  Widget _legacyAssistCleanup(AssistUiState assist) => SettingsRow(
    leading: const AppSettingsGlyph(AppSettingsGlyphKind.user),
    title: '清理旧协助凭据',
    subtitle: '公开版不提供协助身份，移除本机已保存的 ${assist.identities.length} 人',
    trailing: Icon(
      AppIcons.right,
      color: AppPalette.of(context).muted,
      size: 18,
    ),
    onTap: assist.busy
        ? null
        : () async {
            for (final identity in assist.identities) {
              await ref
                  .read(assistControllerProvider.notifier)
                  .removeIdentity(identity.userId);
            }
          },
  );
}

class _AccountManagementPage extends ConsumerWidget {
  const _AccountManagementPage();
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final auth = ref.watch(authControllerProvider);
    final p = AppPalette.of(context);
    final touch = AppMobileUi.useTouchChrome(context);
    final name = auth.profile?.name ?? '未登录';
    final profile = auth.isSignedIn
        ? ref.watch(academicStudentProfileProvider(auth.profile!.id))
        : null;
    final details = profile?.valueOrNull;
    final schedule = auth.isSignedIn
        ? ref
              .watch(academicCachedScheduleProvider(auth.profile!.id))
              .valueOrNull
        : null;
    final college = details?.college.isNotEmpty == true
        ? details!.college
        : schedule?.studentCollege ?? '';
    Widget academicRow(String title, String? value) => SettingsRow(
      title: title,
      trailing: Expanded(
        child: Text(
          value?.isNotEmpty == true
              ? value!
              : profile?.isLoading == true
              ? '正在读取…'
              : '教务暂未提供',
          textAlign: TextAlign.end,
          style: AppTypography.body.copyWith(
            color: value?.isNotEmpty == true ? p.ink : p.muted,
          ),
        ),
      ),
    );
    return SubpageScaffold(
      title: '账号管理',
      actions: [
        if (auth.isSignedIn)
          AppActionMenu<String>(
            tooltip: '更多账号操作',
            actions: [
              AppMenuAction(
                'refresh',
                profile?.isLoading == true ? '正在更新学籍资料…' : '更新学籍资料',
                icon: AppIcons.refresh,
              ),
            ],
            onSelected: (action) {
              if (action == 'refresh') {
                ref
                    .read(
                      academicStudentProfileProvider(auth.profile!.id).notifier,
                    )
                    .refresh();
              }
            },
          ),
      ],
      body: AppPageViewport(
        builder: (context, insets) => ListView(
          padding: insets + EdgeInsets.all(AppSpace.pageXOf(context)),
          children: [
            Panel(
              lifted: true,
              outlined: true,
              child: Row(
                children: [
                  AppIdentityAvatar(name: name, size: 52),
                  const SizedBox(width: 16),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          name,
                          style: AppTypography.cardTitle.copyWith(color: p.ink),
                        ),
                        const SizedBox(height: 6),
                        if (auth.isSignedIn)
                          const AppStatusBadge(
                            '主账号',
                            tone: AppStatusTone.accent,
                            pill: true,
                          ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 20),
            SettingsSection(
              padTop: false,
              hasLeading: false,
              children: [
                SettingsRow(
                  title: '当前身份',
                  trailing: Expanded(
                    child: Align(
                      alignment: Alignment.centerRight,
                      child: Text(name, textAlign: TextAlign.end),
                    ),
                  ),
                ),
                if (auth.isSignedIn)
                  const SettingsRow(title: '账号级别', trailing: Text('主账号')),
                if (auth.profile?.studentNo?.isNotEmpty == true)
                  SettingsRow(
                    title: '学号',
                    trailing: Expanded(
                      child: Align(
                        alignment: Alignment.centerRight,
                        child: SelectableText(
                          auth.profile!.studentNo!,
                          textAlign: TextAlign.end,
                        ),
                      ),
                    ),
                  ),
              ],
            ),
            if (auth.isSignedIn) ...[
              const SizedBox(height: 20),
              SettingsSection(
                padTop: false,
                hasLeading: false,
                children: [
                  academicRow('学院', college),
                  academicRow('院系', details?.department),
                  academicRow('专业', details?.major),
                  academicRow(
                    '年级',
                    details?.year == null ? null : '${details!.year}级',
                  ),
                  academicRow('培养层次', details?.educationLevel),
                  academicRow('学生类别', details?.studentCategory),
                ],
              ),
              if (profile?.hasError == true ||
                  ref
                          .read(
                            academicStudentProfileProvider(
                              auth.profile!.id,
                            ).notifier,
                          )
                          .warning !=
                      null)
                Padding(
                  padding: const EdgeInsets.only(top: 12),
                  child: Text(
                    ref
                            .read(
                              academicStudentProfileProvider(
                                auth.profile!.id,
                              ).notifier,
                            )
                            .warning ??
                        '暂时无法读取完整学籍资料，可稍后更新或重新登录',
                    style: AppTypography.caption.copyWith(color: p.danger),
                  ),
                ),
            ],
            const SizedBox(height: 24),
            if (auth.isSignedIn)
              Align(
                alignment: Alignment.centerLeft,
                child: SizedBox(
                  width: AppDensity.isTouch(context) ? double.infinity : null,
                  child: OutlinedButton(
                    style:
                        OutlinedButton.styleFrom(
                          foregroundColor: p.danger,
                          minimumSize: Size(
                            0,
                            touch
                                ? AppMobileUi.target
                                : AppDensity.controlHeightRegular,
                          ),
                          padding: EdgeInsets.symmetric(
                            horizontal: 16,
                            vertical: touch ? 12 : 10,
                          ),
                          textStyle: AppTypography.control.copyWith(
                            fontSize: touch ? 15 : 13,
                            fontWeight: FontWeight.w600,
                          ),
                        ).copyWith(
                          side: WidgetStateProperty.resolveWith(
                            (s) => BorderSide(
                              color: s.contains(WidgetState.focused)
                                  ? p.focus
                                  : p.dangerRim,
                            ),
                          ),
                        ),
                    onPressed: () {
                      Navigator.pop(context);
                      ref.read(authControllerProvider.notifier).signOut();
                    },
                    child: const Text('退出登录'),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _ProfileStatCell extends StatelessWidget {
  const _ProfileStatCell({
    required this.label,
    required this.value,
    required this.onTap,
    this.highlight = false,
    this.shrinkDecimal = false,
  });

  final String label;
  final String value;
  final VoidCallback onTap;
  final bool highlight;
  final bool shrinkDecimal;

  @override
  Widget build(BuildContext context) {
    final p = AppPalette.of(context);
    return AppTactileSurface(
      haptic: AppHapticTier.light,
      child: AppHoverSurface(
        outlined: false,
        backgroundColor: Colors.transparent,
        borderRadius: BorderRadius.circular(12),
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 10),
        onTap: onTap,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            AppAnimatedMetric(
              value: value,
              shrinkDecimal: shrinkDecimal,
              textAlign: TextAlign.center,
              style: AppTypography.listTitle.copyWith(
                fontWeight: FontWeight.w700,
                color: highlight ? p.primary : p.ink,
              ),
            ),
            const SizedBox(height: 2),
            Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: AppTypography.caption.copyWith(color: p.muted),
            ),
          ],
        ),
      ),
    );
  }
}
