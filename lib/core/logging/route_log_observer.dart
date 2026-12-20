import 'package:flutter/widgets.dart';
import 'package:xmu_hub/core/logging/app_log.dart';

/// Records high-level navigation transitions into [AppLog] (`ui.route`) without
/// logging route arguments or sensitive user data.
class AppRouteLogObserver extends NavigatorObserver {
  AppRouteLogObserver({this.scope});

  final String? scope;

  static String _labelOf(Route<dynamic>? route) {
    if (route == null) return '';
    final named = route.settings.name?.trim();
    if (named != null && named.isNotEmpty) return named;
    return route.runtimeType.toString();
  }

  void _emit(
    String action, {
    Route<dynamic>? to,
    Route<dynamic>? from,
  }) {
    final toLabel = _labelOf(to);
    final fromLabel = _labelOf(from);
    AppLog.event(
      'ui.route',
      level: 'D',
      fields: {
        if (scope != null && scope!.isNotEmpty) 'scope': scope,
        'action': action,
        if (toLabel.isNotEmpty) 'to': toLabel,
        if (fromLabel.isNotEmpty) 'from': fromLabel,
      },
    );
  }

  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) {
    super.didPush(route, previousRoute);
    _emit('push', to: route, from: previousRoute);
  }

  @override
  void didPop(Route<dynamic> route, Route<dynamic>? previousRoute) {
    super.didPop(route, previousRoute);
    _emit('pop', to: previousRoute, from: route);
  }

  @override
  void didReplace({Route<dynamic>? newRoute, Route<dynamic>? oldRoute}) {
    super.didReplace(newRoute: newRoute, oldRoute: oldRoute);
    _emit('replace', to: newRoute, from: oldRoute);
  }

  @override
  void didRemove(Route<dynamic> route, Route<dynamic>? previousRoute) {
    super.didRemove(route, previousRoute);
    _emit('remove', to: previousRoute, from: route);
  }
}
