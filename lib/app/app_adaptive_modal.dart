import 'package:flutter/material.dart';
import 'package:xmu_hub/app/app_dialogs.dart';
import 'package:xmu_hub/app/app_glass_surface.dart';
import 'package:xmu_hub/app/chrome_actions.dart';
import 'package:xmu_hub/app/chrome_base.dart';
import 'package:xmu_hub/app/chrome_choices.dart';
import 'package:xmu_hub/core/theme/app_tokens.dart';

/// Shows an adaptive modal: centered frosted dialog on desktop,
/// rounded frosted sheet with drag handle on touch devices.
Future<T?> showAppAdaptiveModal<T>({
  required BuildContext context,
  required String title,
  String? subtitle,
  List<Widget> headerActions = const [],
  double desktopMaxWidth = 560,
  double mobileMaxHeightFraction = 0.9,
  bool expandBody = false,
  bool barrierDismissible = true,
  required WidgetBuilder builder,
}) {
  AppShellSelect.closeAll();
  final touch = AppMobileUi.useTouchChrome(context);
  final reduceMotion = MediaQuery.disableAnimationsOf(context);
  if (touch) {
    return _showAdaptiveSheet<T>(
      context: context,
      title: title,
      subtitle: subtitle,
      headerActions: headerActions,
      maxHeightFraction: mobileMaxHeightFraction,
      expandBody: expandBody,
      barrierDismissible: barrierDismissible,
      builder: builder,
    );
  }
  return showGeneralDialog<T>(
    context: context,
    barrierDismissible: barrierDismissible,
    barrierLabel: '关闭',
    barrierColor: Colors.black.withValues(alpha: 0.42),
    transitionDuration: reduceMotion ? Duration.zero : AppMotion.modalEnter,
    pageBuilder: (ctx, animation, secondaryAnimation) => SafeArea(
      child: Center(
        child: Padding(
          padding: const EdgeInsets.all(AppSpace.xl),
          child: ConstrainedBox(
            constraints: BoxConstraints(
              maxWidth: desktopMaxWidth,
              maxHeight: MediaQuery.sizeOf(ctx).height * 0.84,
            ),
            child: _FrostedModalFrame(
              title: title,
              subtitle: subtitle,
              headerActions: headerActions,
              expandBody: expandBody,
              borderRadius: BorderRadius.circular(AppRadii.dialog),
              blur: 20,
              child: Builder(builder: builder),
            ),
          ),
        ),
      ),
    ),
    transitionBuilder: (ctx, animation, secondaryAnimation, child) {
      if (reduceMotion) return child;
      final curved = CurvedAnimation(
        parent: animation,
        curve: AppMotion.springBounceCurve,
        reverseCurve: Curves.easeInCubic,
      );
      return FadeTransition(
        opacity: curved,
        child: ScaleTransition(
          scale: Tween<double>(begin: 0.95, end: 1.0).animate(curved),
          child: child,
        ),
      );
    },
  );
}

/// Shows a desktop right-edge Inspector drawer (keeping the left workspace
/// visible) or a tall mobile bottom sheet on touch layouts.
Future<T?> showAppInspector<T>({
  required BuildContext context,
  required String title,
  String? subtitle,
  List<Widget> headerActions = const [],
  double desktopWidth = 460,
  bool mobileExpandBody = true,
  bool barrierDismissible = true,
  required WidgetBuilder builder,
}) {
  AppShellSelect.closeAll();
  final touch = AppMobileUi.useTouchChrome(context);
  final reduceMotion = MediaQuery.disableAnimationsOf(context);
  if (touch) {
    return _showAdaptiveSheet<T>(
      context: context,
      title: title,
      subtitle: subtitle,
      headerActions: headerActions,
      maxHeightFraction: 0.92,
      expandBody: mobileExpandBody,
      barrierDismissible: barrierDismissible,
      builder: builder,
    );
  }
  return showGeneralDialog<T>(
    context: context,
    barrierDismissible: barrierDismissible,
    barrierLabel: '关闭',
    barrierColor: Colors.black.withValues(alpha: 0.28),
    transitionDuration: reduceMotion ? Duration.zero : AppMotion.drawerEnter,
    pageBuilder: (ctx, animation, secondaryAnimation) => SafeArea(
      child: Align(
        alignment: Alignment.centerRight,
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: SizedBox(
            width: desktopWidth,
            height: double.infinity,
            child: _FrostedModalFrame(
              title: title,
              subtitle: subtitle,
              headerActions: headerActions,
              expandBody: true,
              borderRadius: BorderRadius.circular(AppRadii.card),
              blur: 22,
              child: Builder(builder: builder),
            ),
          ),
        ),
      ),
    ),
    transitionBuilder: (ctx, animation, secondaryAnimation, child) {
      if (reduceMotion) return child;
      final curved = CurvedAnimation(
        parent: animation,
        curve: AppMotion.pageCurve,
        reverseCurve: Curves.easeInCubic,
      );
      return FadeTransition(
        opacity: curved,
        child: SlideTransition(
          position: Tween<Offset>(
            begin: const Offset(0.18, 0),
            end: Offset.zero,
          ).animate(curved),
          child: child,
        ),
      );
    },
  );
}

/// Shows a Spotlight/Raycast-style floating command palette on desktop or
/// a tall bottom sheet on touch devices.
Future<T?> showAppCommandPalette<T>({
  required BuildContext context,
  double desktopMaxWidth = 620,
  double desktopMaxHeight = 540,
  required WidgetBuilder builder,
}) {
  AppShellSelect.closeAll();
  final touch = AppMobileUi.useTouchChrome(context);
  final reduceMotion = MediaQuery.disableAnimationsOf(context);
  if (touch) {
    return showModalBottomSheet<T>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) {
        final p = AppPalette.of(ctx);
        final height = MediaQuery.sizeOf(ctx).height * 0.92;
        return Padding(
          padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(ctx).bottom),
          child: SizedBox(
            height: height,
            child: AppGlassSurface(
              blur: 22,
              opacity: 0.96,
              elevated: true,
              borderRadius: const BorderRadius.vertical(
                top: Radius.circular(AppRadii.dialog),
              ),
              child: Material(
                color: Colors.transparent,
                clipBehavior: Clip.antiAlias,
                shape: const RoundedRectangleBorder(
                  borderRadius: BorderRadius.vertical(
                    top: Radius.circular(AppRadii.dialog),
                  ),
                ),
                child: Column(
                  children: [
                    Padding(
                      padding: const EdgeInsets.only(top: 10, bottom: 4),
                      child: Container(
                        width: 36,
                        height: 4,
                        decoration: BoxDecoration(
                          color: p.subtle.withValues(alpha: 0.45),
                          borderRadius: BorderRadius.circular(2),
                        ),
                      ),
                    ),
                    Expanded(child: Builder(builder: builder)),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }
  return showGeneralDialog<T>(
    context: context,
    barrierDismissible: true,
    barrierLabel: '关闭搜索',
    barrierColor: Colors.black.withValues(alpha: 0.36),
    transitionDuration: reduceMotion ? Duration.zero : AppMotion.modalEnter,
    pageBuilder: (ctx, animation, secondaryAnimation) => SafeArea(
      child: Align(
        alignment: const Alignment(0, -0.35),
        child: Padding(
          padding: const EdgeInsets.symmetric(
            horizontal: AppSpace.xl,
            vertical: AppSpace.lg,
          ),
          child: ConstrainedBox(
            constraints: BoxConstraints(
              maxWidth: desktopMaxWidth,
              maxHeight: desktopMaxHeight,
            ),
            child: AppGlassSurface(
              blur: 24,
              opacity: 0.94,
              elevated: true,
              borderRadius: BorderRadius.circular(AppRadii.dialog),
              child: Material(
                color: Colors.transparent,
                clipBehavior: Clip.antiAlias,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(AppRadii.dialog),
                ),
                child: Builder(builder: builder),
              ),
            ),
          ),
        ),
      ),
    ),
    transitionBuilder: (ctx, animation, secondaryAnimation, child) {
      if (reduceMotion) return child;
      final curved = CurvedAnimation(
        parent: animation,
        curve: AppMotion.springBounceCurve,
        reverseCurve: Curves.easeInCubic,
      );
      return FadeTransition(
        opacity: curved,
        child: ScaleTransition(
          scale: Tween<double>(begin: 0.96, end: 1.0).animate(curved),
          child: child,
        ),
      );
    },
  );
}

Future<T?> _showAdaptiveSheet<T>({
  required BuildContext context,
  required String title,
  String? subtitle,
  required List<Widget> headerActions,
  required double maxHeightFraction,
  required bool expandBody,
  required bool barrierDismissible,
  required WidgetBuilder builder,
}) {
  return showModalBottomSheet<T>(
    context: context,
    isScrollControlled: true,
    isDismissible: barrierDismissible,
    enableDrag: barrierDismissible,
    useSafeArea: true,
    constraints: BoxConstraints(
      maxHeight: MediaQuery.sizeOf(context).height * maxHeightFraction,
    ),
    backgroundColor: Colors.transparent,
    builder: (ctx) {
      final p = AppPalette.of(ctx);
      return AppSheetFrame(
        padding: EdgeInsets.zero,
        child: Padding(
          padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(ctx).bottom),
          child: Column(
            mainAxisSize: expandBody ? MainAxisSize.max : MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              AppSheetHeader(
                title: title,
                subtitle: subtitle,
                actions: headerActions,
                onClose: () => Navigator.of(ctx).maybePop(),
              ),
              Divider(height: 1, thickness: 1, color: p.divider),
              if (expandBody)
                Expanded(child: Builder(builder: builder))
              else
                Flexible(fit: FlexFit.loose, child: Builder(builder: builder)),
            ],
          ),
        ),
      );
    },
  );
}

class _FrostedModalFrame extends StatelessWidget {
  const _FrostedModalFrame({
    required this.title,
    this.subtitle,
    this.headerActions = const [],
    required this.expandBody,
    required this.borderRadius,
    required this.blur,
    required this.child,
  });

  final String title;
  final String? subtitle;
  final List<Widget> headerActions;
  final bool expandBody;
  final BorderRadius borderRadius;
  final double blur;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final p = AppPalette.of(context);
    return AppGlassSurface(
      blur: blur,
      opacity: blur > 0 ? 0.94 : 1.0,
      elevated: true,
      borderRadius: borderRadius,
      child: Material(
        color: Colors.transparent,
        clipBehavior: Clip.antiAlias,
        shape: RoundedRectangleBorder(borderRadius: borderRadius),
        child: Column(
          mainAxisSize: expandBody ? MainAxisSize.max : MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            AppSheetHeader(
              title: title,
              subtitle: subtitle,
              actions: headerActions,
              onClose: () => Navigator.of(context).maybePop(),
            ),
            Divider(height: 1, thickness: 1, color: p.divider),
            if (expandBody)
              Expanded(child: child)
            else
              Flexible(child: child),
          ],
        ),
      ),
    );
  }
}
