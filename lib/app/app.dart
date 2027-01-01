import 'package:xmu_hub/core/capabilities/platform_ports.dart';
import 'package:xmu_hub/platform/desktop_tray_status.dart';
import 'package:xmu_hub/app/close_ask_dialog.dart';
import 'package:xmu_hub/app/shell_navigation.dart';
import 'package:xmu_hub/features/settings/close_prefs_controller.dart';
import 'package:xmu_hub/features/location/location_providers.dart';
import 'package:xmu_hub/app/desktop_back_navigation.dart';
import 'dart:async';
import 'dart:io' show Platform;
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:xmu_hub/app/adaptive_shell.dart';
import 'package:xmu_hub/app/app_brand.dart';
import 'package:xmu_hub/app/app_toast.dart';
import 'package:xmu_hub/app/chrome.dart';
import 'package:xmu_hub/app/providers.dart';
import 'package:xmu_hub/app/session_lifecycle.dart';
import 'package:xmu_hub/app/theme_reveal.dart';
import 'package:xmu_hub/core/logging/route_log_observer.dart';
import 'package:xmu_hub/core/theme/app_theme.dart';
import 'package:xmu_hub/core/theme/app_tokens.dart';
import 'package:xmu_hub/features/auth/auth_controller.dart';
import 'package:xmu_hub/features/auth/auth_models.dart';
import 'package:xmu_hub/features/focus/focus_controller.dart';
import 'package:xmu_hub/features/focus/focus_page.dart';
import 'package:xmu_hub/features/auth/login_page.dart';
import 'package:xmu_hub/features/assist/assist_controller.dart';
import 'package:xmu_hub/features/monitor/monitor_controller.dart';
import 'package:xmu_hub/features/monitor/monitor_notice.dart';
import 'package:xmu_hub/features/rollcall/rollcall_account.dart';
import 'package:xmu_hub/features/settings/settings_page.dart';
import 'package:xmu_hub/features/announcements/announcement_foreground_prompt.dart';
import 'package:xmu_hub/features/update/app_update_controller.dart';
import 'package:xmu_hub/features/update/app_update_foreground_prompt.dart';
import 'package:xmu_hub/platform/android_monitor_shell.dart';
import 'package:xmu_hub/platform/desktop_shell.dart';
import 'package:xmu_hub/platform/platform_hooks.dart';

const PlatformAppIdentity platformAppIdentity = (
  appName: kAppDisplayName,
  appId: kAppApplicationId,
);

void _openRollcall() => ShellNavigation.instance.openRollcall(popToRoot: true);

final _rootNavigatorKey = GlobalKey<NavigatorState>();

class XmuHubApp extends ConsumerStatefulWidget {
  const XmuHubApp({super.key});

  @override
  ConsumerState<XmuHubApp> createState() => _XmuHubAppState();
}

class _XmuHubAppState extends ConsumerState<XmuHubApp>
    with WidgetsBindingObserver {
  bool _lockedPhoneOrientation = false;
  DateTime? _lastResumeAuthRetryAt;
  final _routeLogObserver = AppRouteLogObserver();

  bool get _focusing =>
      Platform.isAndroid && ref.read(focusProvider).session.locked;

  @override
  Future<bool> didPopRoute() async => _focusing;

  @override
  bool handleStartBackGesture(PredictiveBackEvent backEvent) => _focusing;

  @override
  void initState() {
    super.initState();
    PlatformHooks.identity = platformAppIdentity;
    WidgetsBinding.instance.addObserver(this);
    // Restore the small cached profile while the HTTP client and install ID
    // initialize; profile verification can continue after the shell appears.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) unawaited(ref.read(appUpdateControllerProvider).check());
      if (mounted &&
          ref.read(authControllerProvider).status == AuthStatus.unknown) {
        ref.read(authControllerProvider.notifier).bootstrap();
      }
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_lockedPhoneOrientation &&
        !kIsWeb &&
        (Platform.isAndroid || Platform.isIOS)) {
      final shortest = MediaQuery.sizeOf(context).shortestSide;
      if (shortest > 0 && shortest < AppLayout.shellBreakpoint) {
        _lockedPhoneOrientation = true;
        unawaited(
          SystemChrome.setPreferredOrientations(const [
            DeviceOrientation.portraitUp,
          ]),
        );
      }
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && mounted) {
      ref.invalidate(locationIssuesProvider);
      unawaited(ref.read(appUpdateControllerProvider).check());
      final auth = ref.read(authControllerProvider);
      if (auth.isSignedIn && auth.errorMessage != null) {
        final now = DateTime.now();
        final last = _lastResumeAuthRetryAt;
        if (last == null ||
            now.difference(last) >= const Duration(seconds: 60)) {
          _lastResumeAuthRetryAt = now;
          unawaited(ref.read(authControllerProvider.notifier).bootstrap());
        }
      }
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final themePref = ref.watch(themePreferenceProvider);
    final bootstrap = ref.watch(appBootstrapProvider);
    ref.watch(sessionLifecycleProvider);

    final themeMode = switch (themePref) {
      ThemePreference.system => ThemeMode.system,
      ThemePreference.dark => ThemeMode.dark,
      ThemePreference.light => ThemeMode.light,
    };

    Widget app = MaterialApp(
      navigatorKey: _rootNavigatorKey,
      navigatorObservers: [_routeLogObserver],
      builder: (context, child) => AppDensityScope(
        child: DesktopBackNavigation(
          navigatorKey: _rootNavigatorKey,
          child: ColoredBox(
            color: AppPalette.of(context).pageBackground(context),
            child: Platform.isAndroid ? FocusShield(child: child!) : child!,
          ),
        ),
      ),
      title: kAppDisplayName,
      debugShowCheckedModeBanner: false,
      locale: const Locale('zh', 'CN'),
      supportedLocales: const [Locale('zh', 'CN'), Locale('en', 'US')],
      localizationsDelegates: GlobalMaterialLocalizations.delegates,
      theme: AppTheme.light(),
      darkTheme: AppTheme.dark(),
      themeMode: themeMode,
      themeAnimationDuration: Duration.zero,
      home: bootstrap.when(
        loading: () =>
            const Scaffold(body: Center(child: CircularProgressIndicator())),
        error: (e, _) => Scaffold(body: Center(child: Text('启动失败：$e'))),
        data: (_) => const _BootstrapAuth(),
      ),
    );

    app = ThemeRevealScope(child: app);

    app = AppUpdateForegroundPrompt(
      navigatorKey: _rootNavigatorKey,
      child: app,
    );

    app = AnnouncementForegroundPrompt(
      navigatorKey: _rootNavigatorKey,
      child: app,
    );

    app = MonitorNoticeToastBinder(navigatorKey: _rootNavigatorKey, child: app);

    if (PlatformHooks.isDesktop) {
      app = _DesktopShellBinder(navigatorKey: _rootNavigatorKey, child: app);
    } else if (PlatformHooks.isAndroid) {
      app = _AndroidMonitorBinder(navigatorKey: _rootNavigatorKey, child: app);
    }

    // Windows AX bridge (flutter#182444) desyncs on tooltip/scroll/tab and
    // spams "N will not be in the tree…". Runner already swallows WM_GETOBJECT;
    // once the bridge is up (Cursor/devtools/hot-reload), stop emitting trees.
    // Narrator/UIA stay dark — accepted for this Quiet Utility (see runner).
    if (PlatformHooks.isWindows) {
      app = ExcludeSemantics(child: app);
    }

    return app;
  }
}

class MonitorNoticeToastBinder extends ConsumerWidget {
  const MonitorNoticeToastBinder({
    super.key,
    required this.navigatorKey,
    required this.child,
  });

  final GlobalKey<NavigatorState> navigatorKey;
  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    ref.listen<MonitorNoticeEvent?>(monitorNoticeProvider, (_, next) {
      if (next == null) return;
      final overlay = navigatorKey.currentState?.overlay;
      if (overlay == null || !overlay.mounted) return;
      AppToast.show(
        overlay.context,
        next.formatMessage(),
        error: next.isError,
        targetOverlay: overlay,
      );
    });
    return child;
  }
}

class _AndroidMonitorBinder extends ConsumerStatefulWidget {
  const _AndroidMonitorBinder({
    required this.navigatorKey,
    required this.child,
  });

  final GlobalKey<NavigatorState> navigatorKey;
  final Widget child;

  @override
  ConsumerState<_AndroidMonitorBinder> createState() =>
      _AndroidMonitorBinderState();
}

class _AndroidMonitorBinderState extends ConsumerState<_AndroidMonitorBinder> {
  void _handleForegroundNotice(Map<String, dynamic> event) {
    final kindRaw = event['kind'] as String?;
    final kind = switch (kindRaw) {
      'discovered' => MonitorNoticeKind.discovered,
      'auto_answer_succeeded' => MonitorNoticeKind.autoAnswerSucceeded,
      'auto_answer_failed' => MonitorNoticeKind.autoAnswerFailed,
      _ => null,
    };
    final assistScope = event['assistUserId'] as int?;
    if (kind != null) {
      if (assistScope == ref.read(selectedRollcallAccountProvider)) return;
      ref.read(monitorNoticeProvider.notifier).state = MonitorNoticeEvent(
        id: nextMonitorNoticeId(),
        accountScope: assistScope,
        accountLabel: _accountLabel(assistScope),
        kind: kind,
        courseTitle: (event['courseTitle'] as String? ?? '').trim(),
        count: (event['count'] as num?)?.toInt() ?? 1,
      );
      return;
    }
    final ctx = widget.navigatorKey.currentContext;
    if (ctx == null || !ctx.mounted) return;
    AppToast.show(ctx, event['message'] as String? ?? '发现新的签到');
  }

  String _accountLabel(int? scope) {
    if (scope == null) {
      final name = ref.read(authControllerProvider).profile?.name.trim() ?? '';
      return name.isEmpty ? '主账号' : name;
    }
    for (final identity in ref.read(assistControllerProvider).identities) {
      if (identity.userId == scope) {
        final name = identity.displayName.trim();
        return name.isEmpty ? '协助账号' : name;
      }
    }
    return '协助账号';
  }

  @override
  Widget build(BuildContext context) {
    ref.watch(globalMonitorStateProvider.select((s) => s.running));
    return AndroidMonitorShellBinder(
      delegate: (
        openRollcall: _openRollcall,
        stopMonitor: () => unawaited(
          ref
              .read(monitorControllerProvider.notifier)
              .stopAllAsync(reason: 'android_stop'),
        ),
        onUserMessage: (message) {
          final ctx = widget.navigatorKey.currentContext;
          if (ctx == null || !ctx.mounted) return;
          AppToast.show(ctx, message);
        },
        onForegroundNotice: _handleForegroundNotice,
      ),
      child: widget.child,
    );
  }
}

class _BootstrapAuth extends ConsumerStatefulWidget {
  const _BootstrapAuth();

  @override
  ConsumerState<_BootstrapAuth> createState() => _BootstrapAuthState();
}

class _BootstrapAuthState extends ConsumerState<_BootstrapAuth> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted ||
          ref.read(authControllerProvider).status != AuthStatus.unknown) {
        return;
      }
      ref.read(authControllerProvider.notifier).bootstrap();
    });
  }

  @override
  Widget build(BuildContext context) {
    final auth = ref.watch(authControllerProvider);
    // Only bootstrap uses AuthStatus.loading; sign-in must not tear down the shell.
    if (auth.status == AuthStatus.unknown ||
        auth.status == AuthStatus.loading) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }
    final signOutFailed = auth.status == AuthStatus.signOutFailed;
    if (signOutFailed || auth.status == AuthStatus.restoreFailed) {
      final p = AppPalette.of(context);
      return Scaffold(
        backgroundColor: p.pageBackground(context),
        body: SafeArea(
          child: Center(
            child: Padding(
              padding: EdgeInsets.all(AppSpace.pageXOf(context)),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 400),
                child: Panel(
                  outlined: true,
                  padding: const EdgeInsets.all(AppSpace.xl),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Container(
                        width: 48,
                        height: 48,
                        decoration: BoxDecoration(
                          color: p.warning.withValues(
                            alpha: p.isDark ? 0.16 : 0.10,
                          ),
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(
                            color: p.warning.withValues(
                              alpha: p.isDark ? 0.34 : 0.24,
                            ),
                          ),
                        ),
                        child: Icon(AppIcons.info, size: 22, color: p.warning),
                      ),
                      const SizedBox(height: AppSpace.md),
                      Text(
                        signOutFailed ? '暂时无法退出账号' : '暂时无法恢复登录',
                        textAlign: TextAlign.center,
                        style: AppTypography.cardTitle.copyWith(color: p.ink),
                      ),
                      const SizedBox(height: AppSpace.xs),
                      Text(
                        auth.errorMessage ??
                            (signOutFailed
                                ? '请重试退出以清除本机登录凭据'
                                : '请检查网络连接后重试，或重新登录账号'),
                        textAlign: TextAlign.center,
                        style: AppTypography.body.copyWith(
                          color: p.muted,
                          height: 1.45,
                        ),
                      ),
                      const SizedBox(height: AppSpace.lg),
                      SizedBox(
                        width: double.infinity,
                        child: AppButton(
                          label: signOutFailed ? '重试退出' : '重新连接',
                          onPressed: signOutFailed
                              ? () => ref
                                    .read(authControllerProvider.notifier)
                                    .signOut()
                              : () => ref
                                    .read(authControllerProvider.notifier)
                                    .bootstrap(),
                        ),
                      ),
                      if (!signOutFailed) ...[
                        const SizedBox(height: AppSpace.sm),
                        SizedBox(
                          width: double.infinity,
                          child: AppButton(
                            label: '重新登录',
                            kind: AppButtonKind.secondary,
                            onPressed: () => showLoginDialog(context),
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      );
    }
    if (auth.isSignedIn && auth.errorMessage != null) {
      return Column(
        children: [
          AuthSessionNoticeBanner(
            message: auth.errorMessage!,
            onRetry: () =>
                ref.read(authControllerProvider.notifier).bootstrap(),
            onRelogin: () => showLoginDialog(context),
            onDismiss: () =>
                ref.read(authControllerProvider.notifier).dismissError(),
          ),
          Expanded(
            child: MediaQuery.removePadding(
              context: context,
              removeTop: true,
              child: const AdaptiveShell(),
            ),
          ),
        ],
      );
    }
    return const AdaptiveShell();
  }
}

/// Top session-verification warning banner shown above [AdaptiveShell] when
/// a cached login is active but background session verification failed.
class AuthSessionNoticeBanner extends StatelessWidget {
  const AuthSessionNoticeBanner({
    super.key,
    required this.message,
    required this.onRetry,
    required this.onRelogin,
    required this.onDismiss,
  });

  final String message;
  final VoidCallback onRetry;
  final VoidCallback onRelogin;
  final VoidCallback onDismiss;

  @override
  Widget build(BuildContext context) {
    final p = AppPalette.of(context);
    final isExpired = message.contains('重新登录') || message.contains('失效');
    final accent = isExpired ? p.danger : p.warning;
    final cardBg = isExpired
        ? p.dangerSoft
        : Color.alphaBlend(
            p.warning.withValues(alpha: p.isDark ? 0.14 : 0.08),
            p.surface,
          );
    final cardBorder = isExpired
        ? p.dangerRim
        : p.warning.withValues(alpha: p.isDark ? 0.34 : 0.24);
    final px = AppSpace.pageXOf(context);

    return Material(
      color: p.pageBackground(context),
      child: SafeArea(
        bottom: false,
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(
              maxWidth: AppLayout.workspaceMaxWidth,
            ),
            child: Padding(
              padding: EdgeInsets.fromLTRB(px, AppSpace.sm, px, AppSpace.xs),
              child: Container(
                padding: const EdgeInsets.fromLTRB(12, 8, 6, 8),
                decoration: BoxDecoration(
                  color: cardBg,
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: cardBorder),
                ),
                child: Row(
                  children: [
                    Container(
                      width: 30,
                      height: 30,
                      decoration: BoxDecoration(
                        color: accent.withValues(alpha: p.isDark ? 0.18 : 0.12),
                        borderRadius: BorderRadius.circular(9),
                      ),
                      child: Icon(AppIcons.info, size: 16, color: accent),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        message,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: AppTypography.caption.copyWith(
                          color: p.ink,
                          fontWeight: FontWeight.w500,
                          height: 1.35,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    AppButton(
                      label: isExpired ? '重新登录' : '重试',
                      kind: AppButtonKind.secondary,
                      compact: true,
                      onPressed: isExpired ? onRelogin : onRetry,
                    ),
                    const SizedBox(width: 2),
                    AppIconButton(
                      tooltip: '收起提示',
                      icon: Icon(AppIcons.close, size: 15, color: p.muted),
                      onPressed: onDismiss,
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Binds [DesktopShell] callbacks to Riverpod and keeps [navigatorKey] fresh.
class _DesktopShellBinder extends ConsumerStatefulWidget {
  const _DesktopShellBinder({required this.navigatorKey, required this.child});

  final GlobalKey<NavigatorState> navigatorKey;
  final Widget child;

  @override
  ConsumerState<_DesktopShellBinder> createState() =>
      _DesktopShellBinderState();
}

class _DesktopShellBinderState extends ConsumerState<_DesktopShellBinder> {
  @override
  void initState() {
    super.initState();
    _wire();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      DesktopShell.instance.runGuarded(DesktopShell.instance.init());
    });
  }

  @override
  void didUpdateWidget(covariant _DesktopShellBinder oldWidget) {
    super.didUpdateWidget(oldWidget);
    _wire();
  }

  @override
  void reassemble() {
    super.reassemble();
    _wire();
    if (DesktopShell.instance.trayAvailable.value) {
      DesktopShell.instance.runGuarded(
        DesktopShell.instance.updateTrayStatus(force: true),
      );
      DesktopShell.instance.runGuarded(DesktopShell.instance.updateTrayMenu());
    }
  }

  late DesktopShellCallbacks _callbacks;

  void _wire() {
    final shell = DesktopShell.instance;
    shell.readMonitorState = () =>
        ref.read(globalMonitorStateProvider).trayStatus;
    shell.readPrefs = () => ref.read(closePrefsProvider);
    shell.callbacks = _callbacks = (
      openRollcall: _openRollcall,
      showInApp: (body) {
        final overlay = widget.navigatorKey.currentState?.overlay;
        if (overlay == null || !overlay.mounted) return false;
        AppToast.show(overlay.context, body, targetOverlay: overlay);
        return true;
      },
      askClose: (busy, watch, remember) async {
        final ctx = widget.navigatorKey.currentContext;
        if (ctx == null || !ctx.mounted) return (toTray: true, remember: false);
        final result = await showCloseAskDialog(
          ctx,
          busy: busy,
          taskLabel: watch ? '值守' : '检测',
          rememberDefaultChecked: remember,
        );
        if (result == null) return null;
        return (
          toTray: result.action == CloseAskAction.tray,
          remember: result.remember,
        );
      },
      stopMonitor: () => unawaited(
        ref
            .read(monitorControllerProvider.notifier)
            .stopAllAsync(reason: 'desktop_stop'),
      ),
      applyAskChoice: ({required toTray, required remember}) => ref
          .read(closePrefsProvider.notifier)
          .applyAskChoice(toTray: toTray, remember: remember),
    );
  }

  @override
  Widget build(BuildContext context) {
    // Keep prefs / monitor identity warm so close handler sees latest.
    ref.watch(closePrefsProvider);
    ref.watch(
      globalMonitorStateProvider.select(
        (s) => (s.running, s.config.courseWatch),
      ),
    );
    ref.listen(
      globalMonitorStateProvider.select(
        (s) => (s.running, s.config.courseWatch),
      ),
      (_, _) {
        if (DesktopShell.instance.trayAvailable.value) {
          DesktopShell.instance.runGuarded(
            DesktopShell.instance.updateTrayMenu(),
          );
        }
      },
    );
    ref.listen(
      globalMonitorStateProvider.select((s) => desktopTrayStatus(s.trayStatus)),
      (_, _) {
        if (DesktopShell.instance.trayAvailable.value) {
          DesktopShell.instance.runGuarded(
            DesktopShell.instance.updateTrayStatus(),
          );
        }
      },
    );
    return widget.child;
  }

  @override
  void dispose() {
    final shell = DesktopShell.instance;
    if (shell.callbacks == _callbacks) {
      shell.callbacks = null;
      shell.readMonitorState = null;
      shell.readPrefs = null;
    }
    super.dispose();
  }
}
