import 'package:flutter/cupertino.dart';
import 'package:xmu_rollcall/app/chrome.dart';
import 'package:xmu_rollcall/core/theme/app_tokens.dart';

/// Subpages use a crisp fade-scale transition on desktop (no horizontal sweep)
/// and a native right-to-left slide-over transition (with reverse pop and
/// parallax) on mobile touch layouts.
abstract final class AppPageRoutes {
  static Future<T?> push<T extends Object?>(BuildContext context, Widget page) {
    AppShellSelect.closeAll();
    return Navigator.of(context).push<T>(
      build<T>(
        page,
        reduceMotion: MediaQuery.disableAnimationsOf(context),
        touch: AppMobileUi.useTouchChrome(context),
      ),
    );
  }

  static Route<T> build<T extends Object?>(
    Widget page, {
    bool reduceMotion = false,
    bool? touch,
  }) {
    final forward = reduceMotion
        ? Duration.zero
        : (touch == false
              ? AppMotion.desktopPage
              : const Duration(milliseconds: 320));
    final reverse = reduceMotion
        ? Duration.zero
        : (touch == false
              ? AppMotion.desktopPageReverse
              : const Duration(milliseconds: 260));
    return PageRouteBuilder<T>(
      transitionDuration: forward,
      reverseTransitionDuration: reverse,
      pageBuilder: (context, animation, secondaryAnimation) => page,
      transitionsBuilder: (context, animation, secondaryAnimation, child) =>
          _SubpageTransition(
            animation: animation,
            secondaryAnimation: secondaryAnimation,
            reduceMotion: reduceMotion,
            touch: touch,
            child: child,
          ),
    );
  }
}

class _SubpageTransition extends StatefulWidget {
  const _SubpageTransition({
    required this.animation,
    required this.secondaryAnimation,
    required this.reduceMotion,
    this.touch,
    required this.child,
  });
  final Animation<double> animation;
  final Animation<double> secondaryAnimation;
  final bool reduceMotion;
  final bool? touch;
  final Widget child;

  @override
  State<_SubpageTransition> createState() => _SubpageTransitionState();
}

class _SubpageTransitionState extends State<_SubpageTransition> {
  // Retain the curve's direction when a user reverses before arrival; switching
  // to a fresh reverse curve mid-flight would jump to another visual position.
  late CurvedAnimation _curved;

  void _bindAnimation() {
    _curved = CurvedAnimation(
      parent: widget.animation,
      curve: AppMotion.pageCurve,
      reverseCurve: Curves.easeInCubic,
    );
  }

  @override
  void initState() {
    super.initState();
    _bindAnimation();
  }

  @override
  void didUpdateWidget(covariant _SubpageTransition oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.animation != oldWidget.animation) {
      _curved.dispose();
      _bindAnimation();
    }
  }

  @override
  void dispose() {
    _curved.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (widget.reduceMotion || MediaQuery.disableAnimationsOf(context)) {
      return widget.child;
    }
    final isTouch = widget.touch ?? AppMobileUi.useTouchChrome(context);
    if (isTouch) {
      final secondaryCurved = CurvedAnimation(
        parent: widget.secondaryAnimation,
        curve: AppMotion.pageCurve,
        reverseCurve: Curves.easeOutCubic,
      );
      final cachedChild = RepaintBoundary(child: widget.child);
      return SlideTransition(
        position: Tween<Offset>(
          begin: Offset.zero,
          end: const Offset(-0.22, 0),
        ).animate(secondaryCurved),
        child: AnimatedBuilder(
          animation: Listenable.merge([_curved, secondaryCurved]),
          child: cachedChild,
          builder: (context, child) {
            final t = _curved.value;
            final s = secondaryCurved.value;
            final inFlight = t > 0.0 && t < 1.0;
            Widget current = child!;
            if (s > 0.0) {
              current = Stack(
                fit: StackFit.passthrough,
                children: [
                  current,
                  Positioned.fill(
                    child: IgnorePointer(
                      child: ColoredBox(
                        color: CupertinoColors.black.withValues(
                          alpha: 0.14 * s,
                        ),
                      ),
                    ),
                  ),
                ],
              );
            }
            if (inFlight) {
              final radius = BorderRadius.circular(24);
              current = DecoratedBox(
                decoration: BoxDecoration(
                  borderRadius: radius,
                  boxShadow: [
                    BoxShadow(
                      color: CupertinoColors.black.withValues(
                        alpha: 0.16 * t,
                      ),
                      blurRadius: 24,
                      offset: const Offset(-6, 0),
                    ),
                  ],
                ),
                child: ClipRRect(borderRadius: radius, child: current),
              );
            }
            return FractionalTranslation(
              translation: Offset(1.0 - t, 0),
              child: current,
            );
          },
        ),
      );
    }
    // Desktop: instant-feeling micro-scale + clean fade without horizontal sweep.
    return FadeTransition(
      opacity: _curved,
      child: ScaleTransition(
        scale: Tween<double>(begin: 0.988, end: 1.0).animate(_curved),
        child: widget.child,
      ),
    );
  }
}
