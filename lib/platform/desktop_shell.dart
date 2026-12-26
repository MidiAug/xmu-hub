import 'dart:io';
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:local_notifier/local_notifier.dart';
import 'package:tray_manager/tray_manager.dart';
import 'package:window_manager/window_manager.dart';
import 'package:xmu_hub/core/logging/app_log.dart';
import 'package:xmu_hub/platform/close_prefs.dart';
import 'package:xmu_hub/platform/desktop_tray_status.dart';
import 'package:xmu_hub/platform/platform_hooks.dart';
import 'package:xmu_hub/platform/desktop_notifications.dart';
import 'package:xmu_hub/platform/windows_desktop_notifications.dart';
import 'package:xmu_hub/platform/desktop_notification_content.dart';
import 'package:xmu_hub/core/capabilities/platform_ports.dart';

/// Desktop window close / tray / discovery notification (Phase 3 shell slice).
class DesktopShell with WindowListener, TrayListener {
  DesktopShell._() {
    notifications = DesktopNotifications(
      setup: _setupNotifications,
      isForeground: () async =>
          await windowManager.isVisible() &&
          !await windowManager.isMinimized() &&
          await windowManager.isFocused(),
      send: _sendNotification,
      sendQuiet: (content) => _sendNotification(content, false, silent: true),
      showInApp: (body) => callbacks?.showInApp(body) ?? false,
    );
  }

  static final DesktopShell instance = DesktopShell._();

  static const discoveryNotificationId =
      WindowsDesktopNotifications.discoveryPayload;
  static const testNotificationId = WindowsDesktopNotifications.testPayload;
  late final DesktopNotifications notifications;
  final trayAvailable = ValueNotifier(false);
  LocalNotification? _discoveryNotification;
  LocalNotification? _testNotification;
  FlutterLocalNotificationsWindows? _windowsNotifications;
  Future<void>? _initializing;
  bool _quitting = false;

  DesktopShellCallbacks? callbacks;
  PlatformTrayStatus Function()? readMonitorState;
  String? _trayIcon;
  String? _trayTooltip;
  ClosePrefs Function()? readPrefs;
  var _ready = false;
  var _handlingClose = false;

  Future<void> init() async {
    if (!PlatformHooks.isDesktop || _ready) return;
    return _initializing ??= _init().whenComplete(() => _initializing = null);
  }

  Future<void> _init() async {
    await windowManager.setPreventClose(true);
    windowManager.addListener(this);

    await notifications.initialize();

    try {
      await _setupTray();
      trayManager.addListener(this);
      trayAvailable.value = true;
    } catch (e, st) {
      AppLog.logAppError(error: e, stackTrace: st, source: 'desktop_tray');
    }

    PlatformHooks.onRollcallsDiscovered = notifyRollcallsDiscovered;
    PlatformHooks.onAutomaticAnswerResult = (item, ok) async {
      if (!await notifications.notifyResult(item, ok)) {
        throw StateError('桌面签到结果通知发送失败');
      }
    };
    _ready = true;
    AppLog.event(
      'shell.desktop_ready',
      fields: {
        'notificationsReady': notifications.ready,
        'trayReady': trayAvailable.value,
      },
    );
  }

  Future<void> _setupTray() async {
    await updateTrayStatus(force: true);
    await updateTrayMenu();
  }

  Future<void> _setupNotifications() async {
    if (!Platform.isWindows) {
      await localNotifier.setup(
        appName: PlatformHooks.identity.appName,
        shortcutPolicy: ShortcutPolicy.requireCreate,
      );
      return;
    }
    // local_notifier's Windows implementation reports success even if WinToast
    // rejects a toast. This backend propagates native initialization/show errors.
    // The native plugin owns late-final handles. Never reinitialize an old
    // instance after failure/disposal; a fresh instance keeps retries usable.
    _windowsNotifications?.dispose();
    _windowsNotifications = null;
    final plugin = FlutterLocalNotificationsWindows();
    final initialized = await WindowsDesktopNotifications(plugin: plugin)
        .initialize(
          (response) =>
              runGuarded(handleNotificationActivation(response.payload)),
        );
    if (!initialized) throw StateError('Windows 通知初始化失败');
    _windowsNotifications = plugin;
    final launch = await plugin.getNotificationAppLaunchDetails();
    if (launch?.didNotificationLaunchApp == true) {
      runGuarded(
        handleNotificationActivation(launch?.notificationResponse?.payload),
      );
    }
  }

  /// Test notifications restore the current page; discoveries open the list.
  Future<void> handleNotificationActivation(String? payload) =>
      payload == testNotificationId
      ? showMainWindow()
      : showRollcallFromNotification();

  Future<void> updateTrayStatus({bool force = false}) async {
    final status = desktopTrayStatus(readMonitorState?.call());
    final suffix = status.active ? '_active' : '';
    final extension = Platform.isWindows ? 'ico' : 'png';
    final icon = 'assets/tray/tray_icon$suffix.$extension';
    final iconChanged = force || icon != _trayIcon;
    if (iconChanged) {
      await trayManager.setIcon(icon);
      _trayIcon = icon;
    }
    // Setting a native icon can reset its tooltip.
    if (iconChanged || status.tooltip != _trayTooltip) {
      await trayManager.setToolTip(status.tooltip);
      _trayTooltip = status.tooltip;
    }
  }

  Future<void> updateTrayMenu() async {
    final state = readMonitorState?.call();
    final running = state?.running ?? false;
    await trayManager.setContextMenu(
      Menu(
        items: [
          MenuItem(key: 'show', label: '显示窗口'),
          MenuItem(key: 'rollcalls', label: '查看签到'),
          MenuItem(
            key: 'stop',
            label: running && state?.courseWatch == true ? '暂停值守' : '停止检测',
            disabled: !running,
          ),
          MenuItem.separator(),
          MenuItem(key: 'quit', label: '退出'),
        ],
      ),
    );
  }

  Future<void> showMainWindow() async {
    if (await windowManager.isMinimized()) await windowManager.restore();
    await windowManager.show();
    await windowManager.focus();
  }

  /// Restore window and land on the rollcall hub list.
  Future<void> showRollcallFromNotification() async {
    await showMainWindow();
    // Wait for any in-flight/scheduled frame so AdaptiveShell is mounted after show.
    final binding = WidgetsBinding.instance;
    if (binding.hasScheduledFrame ||
        binding.schedulerPhase != SchedulerPhase.idle) {
      await binding.endOfFrame;
    }
    callbacks?.openRollcall();
  }

  Future<void> hideToTray() async {
    if (!trayAvailable.value) {
      AppLog.event('shell.tray_unavailable', level: 'W');
      await windowManager.minimize();
      return;
    }
    AppLog.event('shell.hide_tray');
    await windowManager.hide();
  }

  Future<void> quitApp({bool stopPolling = false}) async {
    if (_quitting) return;
    _quitting = true;
    AppLog.event('shell.quit', fields: {'stopPolling': stopPolling});
    if (stopPolling) {
      try {
        callbacks?.stopMonitor();
      } catch (_) {}
    }
    try {
      await AppLog.flush();
    } catch (_) {}
    try {
      _windowsNotifications?.dispose();
      await _discoveryNotification?.destroy();
      await _testNotification?.destroy();
      await trayManager.destroy();
    } catch (_) {}
    // Windows: destroy() inside CloseRequested freezes for seconds/minutes
    // (leanflutter/window_manager#502). Clear preventClose then close().
    await windowManager.setPreventClose(false);
    await windowManager.close();
  }

  /// Called for new discoveries while monitoring continues.
  Future<void> notifyRollcallsDiscovered(
    List<PlatformRollcallAlert> items,
  ) async {
    if (!PlatformHooks.isDesktop || items.isEmpty) return;
    if (!await notifications.notify(items)) throw StateError('桌面通知发送失败');
    AppLog.event('shell.notify_found', fields: {'count': items.length});
  }

  Future<void> _sendNotification(
    DesktopNotificationContent content,
    bool test, {
    bool silent = false,
  }) async {
    if (Platform.isWindows) {
      final plugin = _windowsNotifications;
      if (plugin == null) throw StateError('Windows 通知尚未初始化');
      await WindowsDesktopNotifications(
        plugin: plugin,
      ).show(content, test: test, silent: silent);
      return;
    }
    final notification = test
        ? (_testNotification ??= LocalNotification(
            identifier: testNotificationId,
            title: PlatformHooks.identity.appName,
          ))
        : (_discoveryNotification ??= LocalNotification(
            identifier: discoveryNotificationId,
            title: PlatformHooks.identity.appName,
          ));
    notification.title = content.title;
    notification.body = content.body;
    // LocalNotification already owns a listener: register one click handler only.
    notification.onClick = () =>
        runGuarded(test ? showMainWindow() : showRollcallFromNotification());
    await notification.show();
  }

  void runGuarded(Future<void> operation) {
    unawaited(
      operation.catchError((Object error, StackTrace stack) {
        AppLog.logAppError(
          error: error,
          stackTrace: stack,
          source: 'desktop_shell',
        );
      }),
    );
  }

  @override
  void onWindowEvent(String eventName) {
    if (const {'focus', 'blur', 'minimize', 'restore'}.contains(eventName)) {
      AppLog.event('shell.window', level: 'D', fields: {'state': eventName});
    }
  }

  @override
  void onWindowClose() {
    // Keep sync; async work is scheduled so we never block the platform channel.
    if (_handlingClose) return;
    _handlingClose = true;
    runGuarded(
      _handleCloseRequested().whenComplete(() => _handlingClose = false),
    );
  }

  Future<void> _handleCloseRequested() async {
    // Second pass after quitApp cleared preventClose — allow native close.
    if (!await windowManager.isPreventClose()) return;

    final prefs = readPrefs?.call() ?? const ClosePrefs();
    final busy = readMonitorState?.call().running ?? false;
    AppLog.event(
      'shell.close_requested',
      fields: {'busy': busy, 'mode': prefs.mode.name},
    );

    if (busy) {
      if (prefs.closePrefSet && prefs.closeToTray) {
        await hideToTray();
        return;
      }
      final result = await _showAsk(busy: true, prefs: prefs);
      if (result == null) {
        AppLog.event('shell.close_dismissed', fields: {'busy': true});
        return;
      }
      if (result.toTray) {
        await hideToTray();
      } else {
        await quitApp(stopPolling: true);
      }
      return;
    }

    if (!prefs.closePrefSet) {
      final result = await _showAsk(busy: false, prefs: prefs);
      if (result == null) {
        AppLog.event('shell.close_dismissed', fields: {'busy': false});
        return;
      }
      final toTray = result.toTray;
      await callbacks?.applyAskChoice(
        toTray: toTray,
        remember: result.remember,
      );
      if (toTray) {
        await hideToTray();
      } else {
        await quitApp();
      }
      return;
    }

    if (prefs.closeToTray) {
      await hideToTray();
    } else {
      await quitApp();
    }
  }

  Future<CloseChoice?> _showAsk({
    required bool busy,
    required ClosePrefs prefs,
  }) async {
    final bound = callbacks;
    if (bound == null) return (toTray: true, remember: false);
    return bound.askClose(
      busy,
      readMonitorState?.call().courseWatch == true,
      prefs.rememberCheckboxDefault,
    );
  }

  @override
  void onTrayIconMouseDown() {
    runGuarded(showMainWindow());
  }

  @override
  void onTrayIconRightMouseDown() {
    runGuarded(trayManager.popUpContextMenu());
  }

  @override
  void onTrayMenuItemClick(MenuItem menuItem) {
    switch (menuItem.key) {
      case 'show':
        runGuarded(showMainWindow());
      case 'rollcalls':
        runGuarded(showRollcallFromNotification());
      case 'stop':
        callbacks?.stopMonitor();
      case 'quit':
        runGuarded(quitApp(stopPolling: true));
      default:
        break;
    }
  }
}
