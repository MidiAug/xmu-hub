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
import 'package:xmu_hub/app/providers.dart';
import 'package:xmu_hub/app/session_lifecycle.dart';
import 'package:xmu_hub/core/logging/route_log_observer.dart';
import 'package:xmu_hub/core/theme/app_theme.dart';
import 'package:xmu_hub/core/theme/app_tokens.dart';
import 'package:xmu_hub/features/auth/auth_controller.dart';
import 'package:xmu_hub/features/auth/auth_models.dart';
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

final _rootNavigatorKey = GlobalKey<NavigatorState>();

class XmuHubApp extends ConsumerStatefulWidget {
  const XmuHubApp({super.key});

  @override
  ConsumerState<XmuHubApp> createState() => _XmuHubAppState();
}

class _XmuHubAppState extends ConsumerState<XmuHubApp>
    with WidgetsBindingObserver {
  bool _lockedPhoneOrientation = false;
  final _routeLogObserver = AppRouteLogObserver();

  @override
  void initState() {
    super.initState();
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
            child: child!,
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
      home: bootstrap.when(
        loading: () =>
            const Scaffold(body: Center(child: CircularProgressIndicator())),
        error: (e, _) => Scaffold(body: Center(child: Text('启动失败：$e'))),
        data: (_) => const _BootstrapAuth(),
      ),
    );

    app = AppUpdateForegroundPrompt(
      navigatorKey: _rootNavigatorKey,
      child: app,
    );

    app = AnnouncementForegroundPrompt(
      navigatorKey: _rootNavigatorKey,
      child: app,
    );

    app = MonitorNoticeToastBinder(
      navigatorKey: _rootNavigatorKey,
      child: app,
    );

    if (PlatformHooks.isDesktop) {
      app = DesktopShellBinder(navigatorKey: _rootNavigatorKey, child: app);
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
    if (auth.status == AuthStatus.restoreFailed) {
      return Scaffold(
        body: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(auth.errorMessage ?? '暂时无法恢复登录'),
              const SizedBox(height: 16),
              FilledButton(
                onPressed: () =>
                    ref.read(authControllerProvider.notifier).bootstrap(),
                child: const Text('重新连接'),
              ),
              TextButton(
                onPressed: () => showLoginDialog(context),
                child: const Text('重新登录'),
              ),
            ],
          ),
        ),
      );
    }
    if (auth.isSignedIn && auth.errorMessage != null) {
      return Column(
        children: [
          Material(
            child: SafeArea(
              bottom: false,
              child: ListTile(
                title: Text(auth.errorMessage!),
                trailing: TextButton(
                  onPressed: () =>
                      ref.read(authControllerProvider.notifier).bootstrap(),
                  child: const Text('重试'),
                ),
              ),
            ),
          ),
          const Expanded(child: AdaptiveShell()),
        ],
      );
    }
    return const AdaptiveShell();
  }
}
