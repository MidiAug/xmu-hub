import 'package:xmu_hub/app/app_error_state.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:xmu_hub/features/browser/browser_session.dart';
import 'campus_card_providers.dart';

/// Owns the current-account lifetime of native card operations, not their skin.
mixin CampusCardPageSession<T extends ConsumerStatefulWidget>
    on ConsumerState<T> {
  late final BrowserIdentity identity;
  bool busy = false;
  String? error;
  @override
  void initState() {
    super.initState();
    identity = ref.read(browserIdentityProvider);
  }

  bool get current => mounted && ref.read(browserIdentityProvider) == identity;
  void watchSession({bool watchCard = true}) {
    if (watchCard) ref.watch(campusCardInfoProvider);
    ref.listen(browserIdentityProvider, (_, next) {
      if (next == identity) return;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        final route = ModalRoute.of(context);
        if (route != null && route.isActive) {
          Navigator.of(context).removeRoute(route);
        }
      });
    });
  }

  Future<void> perform(
    Future<void> Function() action, {
    bool keepErrorWhileRetrying = false,
  }) async {
    if (busy || !current) return;
    setState(() {
      busy = true;
      if (!keepErrorWhileRetrying) error = null;
    });
    try {
      await action();
      if (keepErrorWhileRetrying && current) error = null;
    } catch (e) {
      if (current) {
        setState(
          () => error = campusFailureMessage(
            e,
            source: widget.runtimeType,
            campusNetworkHint: false,
          ),
        );
      }
    } finally {
      if (current) setState(() => busy = false);
    }
  }
}
