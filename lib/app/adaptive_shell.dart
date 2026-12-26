import 'package:xmu_hub/features/monitor/monitor_controller.dart';
import 'package:xmu_hub/features/campus/campus_alert_provider.dart';
import 'package:xmu_hub/features/campus/campus_summary_providers.dart';
import 'package:xmu_hub/features/location/place_providers.dart';
import 'package:xmu_hub/features/rollcall/rollcall_account_menu.dart';
import 'package:xmu_hub/features/rollcall/rollcall_account.dart';
import 'package:xmu_hub/features/assist/assist_controller.dart';
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:xmu_hub/app/app_brand.dart';
import 'package:xmu_hub/app/app_page_routes.dart';
import 'package:xmu_hub/features/campus/campus_search_page.dart';
import 'package:xmu_hub/features/homework/homework_badge.dart';
import 'package:xmu_hub/app/app_toast.dart';
import 'package:xmu_hub/app/shell_chrome.dart';
import 'package:xmu_hub/app/chrome.dart' hide AppTitleBar;
import 'package:xmu_hub/app/shell_destination_scope.dart';
import 'package:xmu_hub/app/app_modules.dart';
import 'package:xmu_hub/app/destinations.dart';
import 'package:xmu_hub/app/shell_tab_scope.dart';
import 'package:xmu_hub/app/shell_tab_exit_guard.dart';
import 'package:xmu_hub/app/shell_navigation.dart';
import 'package:xmu_hub/app/retained_tab_viewport.dart';
import 'package:xmu_hub/core/logging/route_log_observer.dart';
import 'package:xmu_hub/core/theme/app_tokens.dart';
import 'package:xmu_hub/features/auth/auth_controller.dart';
import 'package:xmu_hub/features/auth/login_page.dart';
import 'package:xmu_hub/features/update/app_update_controller.dart';
import 'package:xmu_hub/platform/platform_hooks.dart';

class AdaptiveShell extends StatefulWidget {
  const AdaptiveShell({super.key});

  @override
  State<AdaptiveShell> createState() => _AdaptiveShellState();
}

class _AdaptiveShellState extends State<AdaptiveShell> {
  AppDestination _current = AppDestination.today;
  final _visited = <AppDestination>{AppDestination.today};
  int _retapEpoch = 0;
  AppDestination? _retapDestination;

  final _tabExit = ShellTabExitController();
  bool _selecting = false;

  final _navKeys = {
    for (final module in appModules)
      module.destination: GlobalKey<NavigatorState>(),
  };
  final _routeObservers = {
    for (final module in appModules) module.destination: _TabRouteObserver(),
  };

  @override
  void initState() {
    super.initState();
    ShellNavigation.instance.bind(_openDestination);
  }

  @override
  void reassemble() {
    super.reassemble();
    // Handwritten providers have no source hash to invalidate on hot reload.
    // Re-read local snapshots so updated matching rules also refresh badges.
    ProviderScope.containerOf(
      context,
      listen: false,
    ).invalidate(campusCachedDataProvider);
  }

  @override
  void dispose() {
    ShellNavigation.instance.unbind(_openDestination);
    for (final observer in _routeObservers.values) {
      observer.hasSubpage.dispose();
    }
    super.dispose();
  }

  void _openDestination(AppDestination d, {bool popToRoot = false}) {
    unawaited(_selectDestination(d, resetCurrent: popToRoot));
  }

  void _onSelect(AppDestination d) {
    unawaited(_selectDestination(d, resetCurrent: true));
  }

  void _resetRoutes(AppDestination d) {
    _routeObservers[d]?.resetToRoot();
  }

  void _openDesktopSearch() {
    AppShellSelect.closeAll();
    FocusManager.instance.primaryFocus?.unfocus();
    final hostCtx = _navKeys[_current]?.currentContext ?? context;
    showAppCommandPalette<void>(
      context: context,
      builder: (_) => CampusSearchPage(modal: true, hostContext: hostCtx),
    );
  }

  Future<void> _selectDestination(
    AppDestination d, {
    required bool resetCurrent,
  }) async {
    if (!mounted || _selecting || (d == _current && !resetCurrent)) return;
    _selecting = true;
    AppShellSelect.closeAll();
    FocusManager.instance.primaryFocus?.unfocus();
    try {
      final permission = _tabExit.canLeave(context, _current);
      final allowed = permission is Future<bool>
          ? await permission
          : permission;
      if (!allowed || !mounted) return;
      final wide = MediaQuery.sizeOf(context).width >= AppLayout.shellBreakpoint;
      // On desktop, preserve nested subpage stacks across tab switches; only
      // pop to root when re-tapping the active tab.
      if (!wide || d == _current) {
        _resetRoutes(_current);
      }
      if (!wide && d != _current) {
        _resetRoutes(d);
      }
      setState(() {
        _visited.add(d);
        _current = d;
        _retapEpoch++;
        _retapDestination = d;
      });
    } finally {
      _selecting = false;
    }
  }

  Widget _buildMobileNav(BuildContext context) {
    final current = ShellTabScope.of(context).current;
    return Consumer(
      builder: (context, ref, _) => AppMobileNav(
        current: current,
        onSelect: _onSelect,
        hasPendingPlace: ref.watch(
          unmatchedRoomsProvider.select((rooms) => rooms.isNotEmpty),
        ),
        hasCampusAlert: ref.watch(campusLowBalanceAlertProvider),
        homeworkCount: Theme.of(context).platform == TargetPlatform.android
            ? ref
                      .watch(homeworkBadgeCountProvider)
                      .whenOrNull(
                        skipLoadingOnReload: true,
                        data: (count) => count,
                      ) ??
                  0
            : 0,
        onSearch: Theme.of(context).platform == TargetPlatform.android
            ? () {
                AppShellSelect.closeAll();
                FocusManager.instance.primaryFocus?.unfocus();
                final hostCtx = _navKeys[_current]?.currentContext ?? context;
                Navigator.of(context, rootNavigator: true).push(
                  AppPageRoutes.buildModal<void>(
                    CampusSearchPage(modal: true, hostContext: hostCtx),
                    reduceMotion: MediaQuery.disableAnimationsOf(context),
                  ),
                );
              }
            : null,
        hasUpdate: ref.watch(
          appUpdateControllerProvider.select((c) => c.update != null),
        ),
      ),
    );
  }

  late final Map<AppDestination, AppRouteLogObserver> _routeLogObservers = {
    for (final d in AppDestination.values) d: AppRouteLogObserver(scope: d.name),
  };

  Widget _tabNavigator(AppDestination d, WidgetBuilder page) {
    return ShellTabDestination(
      destination: d,
      child: Navigator(
        key: _navKeys[d]!,
        observers: [_routeObservers[d]!, _routeLogObservers[d]!],
        onGenerateRoute: (settings) {
          return AppPageRoutes.buildRoot<void>(
            (context) {
              final wide =
                  MediaQuery.sizeOf(context).width >= AppLayout.shellBreakpoint;
              if (wide) return page(context);
              return Scaffold(
                extendBody: true,
                resizeToAvoidBottomInset: false,
                backgroundColor: AppPalette.of(context).pageBackground(context),
                body: page(context),
                bottomNavigationBar: _buildMobileNav(context),
              );
            },
            settings: settings,
          );
        },
      ),
    );
  }

  static const _appLifecycleChannel = MethodChannel(
    'io.github.midiaug.xmu_hub/app_lifecycle',
  );

  Future<void> _moveAndroidTaskToBack() async {
    try {
      await _appLifecycleChannel.invokeMethod<void>('moveTaskToBack');
    } on MissingPluginException {
      // Widget tests run without the Android lifecycle channel registered.
    }
  }

  void _onSystemBack() {
    if (AppShellSelect.dismissOpenMenu()) {
      return;
    }
    final nav = _navKeys[_current]?.currentState;
    if (nav != null && nav.canPop()) {
      unawaited(nav.maybePop());
      return;
    }
    if (Theme.of(context).platform == TargetPlatform.android) {
      unawaited(_moveAndroidTaskToBack());
      return;
    }
    if (!PlatformHooks.isDesktop) {
      SystemNavigator.pop();
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = AppPalette.of(context);
    final wide = MediaQuery.sizeOf(context).width >= AppLayout.shellBreakpoint;
    final body = Stack(
      fit: StackFit.expand,
      children: [
        for (final module in appModules)
          RetainedTabViewport(
            key: ValueKey(module.destination),
            active: module.destination == _current,
            child: _visited.contains(module.destination)
                ? _tabNavigator(module.destination, module.page)
                : const SizedBox.shrink(),
          ),
      ],
    );
    final showTitleBar = PlatformHooks.isDesktop;

    final scaffold = wide
        ? Scaffold(
            resizeToAvoidBottomInset: false,
            backgroundColor: p.pageBackground(context),
            body: Column(
              children: [
                if (showTitleBar) const AppTitleBar(title: kAppDisplayName),
                Expanded(
                  child: Row(
                    children: [
                      Consumer(
                        builder: (context, ref, _) {
                          final authSummary = ref.watch(
                            authControllerProvider.select(
                              (s) => (
                                isSignedIn: s.isSignedIn,
                                name: s.profile?.name,
                              ),
                            ),
                          );
                          final hasUpdate = ref.watch(
                            appUpdateControllerProvider.select(
                              (c) => c.update != null,
                            ),
                          );
                          final roster = ref.watch(
                            assistControllerProvider.select(
                              (s) => s.identities,
                            ),
                          );
                          final selected = ref.watch(
                            selectedRollcallAccountProvider,
                          );
                          final watchingKey = authSummary.isSignedIn
                              ? ref.watch(
                                  accountMonitorStatesProvider.select((m) {
                                    final ids = [
                                      for (final e in m.entries)
                                        if (e.value.running) e.key ?? 0,
                                    ]..sort();
                                    return ids.join(',');
                                  }),
                                )
                              : '';
                          final watchingAccounts = watchingKey.isEmpty
                              ? const <int>{}
                              : {
                                  for (final s in watchingKey.split(','))
                                    int.parse(s),
                                };

                          return AppSidebar(
                            hasPendingPlace: ref.watch(
                              unmatchedRoomsProvider.select(
                                (r) => r.isNotEmpty,
                              ),
                            ),
                            hasCampusAlert: ref.watch(
                              campusLowBalanceAlertProvider,
                            ),
                            current: _current,
                            onSelect: _onSelect,
                            onSearch: _openDesktopSearch,
                            userLabel: authSummary.name,
                            accountControl: authSummary.isSignedIn
                                ? RollcallAccountMenu(
                                    sidebar: true,
                                    watchingAccounts: watchingAccounts,
                                    width:
                                        AppLayout.sidebarWidthOf(context) - 20,
                                    value:
                                        roster.any((a) => a.userId == selected)
                                        ? selected!
                                        : 0,
                                    identities: roster,
                                    ownerName: authSummary.name ?? '我',
                                    onChanged: (value) {
                                      // Detail routes are bound to the identity they opened with.
                                      for (final d in [
                                        AppDestination.today,
                                        AppDestination.study,
                                        AppDestination.campus,
                                      ]) {
                                        _navKeys[d]?.currentState?.popUntil(
                                          (r) => r.isFirst,
                                        );
                                      }
                                      ref
                                          .read(
                                            selectedRollcallAccountProvider
                                                .notifier,
                                          )
                                          .state = value == 0
                                          ? null
                                          : value;
                                    },
                                  )
                                : TextButton.icon(
                                    onPressed: () => showLoginDialog(context),
                                    icon: const Icon(AppIcons.person, size: 18),
                                    label: const Text('登录账号'),
                                  ),
                            hasUpdate: hasUpdate,
                          );
                        },
                      ),
                      Expanded(
                        child: ClipRRect(
                          borderRadius: const BorderRadius.only(
                            topLeft: Radius.circular(16),
                          ),
                          child: AppToastRegion(child: body),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          )
        : Scaffold(
            extendBody: true,
            resizeToAvoidBottomInset: false,
            backgroundColor: p.pageBackground(context),
            body: Column(
              children: [
                if (showTitleBar) const AppTitleBar(title: kAppDisplayName),
                Expanded(
                  child: SafeArea(
                    // Top inset owned by PageScaffold / SubpageScaffold (R-23).
                    top: false,
                    bottom: false,
                    child: body,
                  ),
                ),
              ],
            ),
          );

    final shell = ShellTabExitScope(
      controller: _tabExit,
      child: ShellTabScope(
        current: _current,
        hasGlobalIdentityControl: wide,
        retapEpoch: _retapEpoch,
        retapDestination: _retapDestination,
        child: PopScope(
          // Nested tab stacks are not visible to the root navigator; handle
          // back here with a live canPop check (build-time canPop would be stale).
          canPop: false,
          onPopInvokedWithResult: (didPop, _) {
            if (!didPop) _onSystemBack();
          },
          child: Listener(
            behavior: HitTestBehavior.translucent,
            onPointerDown: PlatformHooks.isDesktop
                ? (event) {
                    final focus = FocusManager.instance.primaryFocus;
                    final box = focus?.context?.findRenderObject();
                    if (box is RenderBox &&
                        box.attached &&
                        box.hasSize &&
                        !(box.localToGlobal(Offset.zero) & box.size).contains(
                          event.position,
                        )) {
                      focus?.unfocus();
                    }
                  }
                : null,
            child: AppPageScope(
              parentLabel: _current.label,
              guard: ShellTabExitGuard.new,
              child: scaffold,
            ),
          ),
        ),
      ),
    );
    if (!wide) return shell;
    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.keyK, control: true):
            _openDesktopSearch,
        const SingleActivator(LogicalKeyboardKey.keyK, meta: true):
            _openDesktopSearch,
      },
      child: shell,
    );
  }
}

/// Leaving a tab already passed its draft/busy guard. Remove nested routes
/// immediately, rather than starting exit animations that a hidden tab mutes.
class _TabRouteObserver extends NavigatorObserver {
  final _routes = <Route<dynamic>>[];
  final _exiting = <Route<dynamic>>{};
  final hasSubpage = ValueNotifier<bool>(false);
  void _notify() => hasSubpage.value =
      _routes.any((route) => !route.isFirst) || _exiting.isNotEmpty;
  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) {
    _routes.add(route);
    _notify();
  }

  @override
  void didPop(Route<dynamic> route, Route<dynamic>? previousRoute) {
    _routes.remove(route);
    if (!route.isFirst && route is TransitionRoute<dynamic>) {
      _exiting.add(route);
      route.completed.whenComplete(() {
        if (_exiting.remove(route)) {
          _notify();
        }
      });
    }
    _notify();
  }

  @override
  void didRemove(Route<dynamic> route, Route<dynamic>? previousRoute) {
    _routes.remove(route);
    _exiting.remove(route);
    _notify();
  }

  @override
  void didReplace({Route<dynamic>? newRoute, Route<dynamic>? oldRoute}) {
    final index = oldRoute == null ? -1 : _routes.indexOf(oldRoute);
    if (index >= 0) {
      if (newRoute == null) {
        _routes.removeAt(index);
      } else {
        _routes[index] = newRoute;
      }
    }
    _notify();
  }

  void resetToRoot() {
    for (final route
        in _routes.where((route) => !route.isFirst).toList().reversed) {
      navigator?.removeRoute(route);
    }
  }
}
