import 'package:flutter/cupertino.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/physics.dart';
import 'package:xmu_rollcall/app/chrome.dart';
import 'package:xmu_rollcall/core/theme/app_tokens.dart';

/// Critically damped spring curve normalized to hit 1.0 cleanly at the end of
/// [durationSeconds], giving a brisk launch and long, organic deceleration tail
/// without overshoot.
class _SpringCurve extends Curve {
  _SpringCurve({
    required double stiffness,
    required double damping,
    required this.durationSeconds,
  }) : _sim = SpringSimulation(
         SpringDescription(mass: 1.0, stiffness: stiffness, damping: damping),
         0.0,
         1.0,
         0.0,
       ) {
    final end = _sim.x(durationSeconds);
    _scale = end > 0 ? 1.0 / end : 1.0;
  }

  final SpringSimulation _sim;
  final double durationSeconds;
  late final double _scale;

  @override
  double transformInternal(double t) =>
      (_sim.x(t * durationSeconds) * _scale).clamp(0.0, 1.0);
}

final Curve _mobilePushSpring = _SpringCurve(
  stiffness: 260,
  damping: 32.25,
  durationSeconds: 0.42,
);

final Curve _mobilePopSpring = _SpringCurve(
  stiffness: 260,
  damping: 32.25,
  durationSeconds: 0.38,
);

final Curve _mobileModalSpring = _SpringCurve(
  stiffness: 320,
  damping: 35.8,
  durationSeconds: 0.36,
);

/// Subpages use a crisp fade-scale transition on desktop (no horizontal sweep)
/// and a critically-damped spring slide-over transition (rounded leading corners,
/// zero-blur edge shadow, and underlying parallax + scrim) on mobile touch
/// layouts.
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
              : const Duration(milliseconds: 420));
    final reverse = reduceMotion
        ? Duration.zero
        : (touch == false
              ? AppMotion.desktopPageReverse
              : const Duration(milliseconds: 380));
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

  /// Root tab route so that pushing a subpage on mobile drives the same
  /// spring parallax shift and soft dim scrim on the underlying tab page.
  static Route<T> buildRoot<T extends Object?>(
    WidgetBuilder builder, {
    RouteSettings? settings,
  }) {
    return PageRouteBuilder<T>(
      settings: settings,
      transitionDuration: Duration.zero,
      reverseTransitionDuration: Duration.zero,
      pageBuilder: (context, animation, secondaryAnimation) => builder(context),
      transitionsBuilder: (context, animation, secondaryAnimation, child) =>
          _SubpageTransition(
            animation: animation,
            secondaryAnimation: secondaryAnimation,
            reduceMotion: false,
            isRoot: true,
            child: child,
          ),
    );
  }

  /// Nonlinear spring modal entrance for full-screen mobile overlays (e.g. search).
  static Route<T> buildModal<T extends Object?>(
    Widget page, {
    bool reduceMotion = false,
  }) {
    return PageRouteBuilder<T>(
      transitionDuration: reduceMotion
          ? Duration.zero
          : const Duration(milliseconds: 360),
      reverseTransitionDuration: reduceMotion
          ? Duration.zero
          : const Duration(milliseconds: 280),
      pageBuilder: (context, animation, secondaryAnimation) => page,
      transitionsBuilder: (context, animation, secondaryAnimation, child) =>
          _ModalSpringTransition(
            animation: animation,
            reduceMotion: reduceMotion,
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
    this.isRoot = false,
    required this.child,
  });

  final Animation<double> animation;
  final Animation<double> secondaryAnimation;
  final bool reduceMotion;
  final bool? touch;
  final bool isRoot;
  final Widget child;

  @override
  State<_SubpageTransition> createState() => _SubpageTransitionState();
}

class _SubpageTransitionState extends State<_SubpageTransition> {
  static const _roundedCorners = BorderRadius.all(Radius.circular(36));

  late CurvedAnimation _desktopCurved;
  late CurvedAnimation _mobileCurved;
  late CurvedAnimation _secondaryCurved;
  late Listenable _mergedTouch;
  int _perfStartUs = 0;
  int _perfLastUs = 0;
  int _perfFrames = 0;
  int _perfMaxDeltaUs = 0;
  AnimationStatus? _perfDir;

  void _onStatus(AnimationStatus status) {
    if (kReleaseMode || widget.isRoot) return;
    final now = DateTime.now().microsecondsSinceEpoch;
    if (status == AnimationStatus.forward ||
        status == AnimationStatus.reverse) {
      _perfDir = status;
      _perfStartUs = now;
      _perfLastUs = now;
      _perfFrames = 0;
      _perfMaxDeltaUs = 0;
    } else if (_perfDir != null) {
      final totalMs = ((now - _perfStartUs) / 1000).toStringAsFixed(1);
      final maxMs = (_perfMaxDeltaUs / 1000).toStringAsFixed(1);
      debugPrint(
        '[perf-route] ${_perfDir!.name} done: total=${totalMs}ms frames=$_perfFrames maxFrame=${maxMs}ms',
      );
      _perfDir = null;
    }
  }

  void _onTick() {
    if (kReleaseMode || _perfDir == null) return;
    final now = DateTime.now().microsecondsSinceEpoch;
    final delta = now - _perfLastUs;
    if (delta > _perfMaxDeltaUs) _perfMaxDeltaUs = delta;
    _perfLastUs = now;
    _perfFrames++;
  }

  void _bindAnimations() {
    _desktopCurved = CurvedAnimation(
      parent: widget.animation,
      curve: AppMotion.pageCurve,
      reverseCurve: Curves.easeInCubic,
    );
    _mobileCurved = CurvedAnimation(
      parent: widget.animation,
      curve: _mobilePushSpring,
      reverseCurve: _mobilePopSpring.flipped,
    );
    _secondaryCurved = CurvedAnimation(
      parent: widget.secondaryAnimation,
      curve: _mobilePushSpring,
      reverseCurve: _mobilePopSpring.flipped,
    );
    _mergedTouch = Listenable.merge([_mobileCurved, _secondaryCurved]);
    if (!kReleaseMode && !widget.isRoot) {
      widget.animation.addStatusListener(_onStatus);
      widget.animation.addListener(_onTick);
    }
  }

  void _disposeAnimations() {
    if (!kReleaseMode && !widget.isRoot) {
      widget.animation.removeStatusListener(_onStatus);
      widget.animation.removeListener(_onTick);
    }
    _desktopCurved.dispose();
    _mobileCurved.dispose();
    _secondaryCurved.dispose();
  }

  @override
  void initState() {
    super.initState();
    _bindAnimations();
  }

  @override
  void didUpdateWidget(covariant _SubpageTransition oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.animation != oldWidget.animation ||
        widget.secondaryAnimation != oldWidget.secondaryAnimation) {
      _disposeAnimations();
      _bindAnimations();
    }
  }

  @override
  void dispose() {
    _disposeAnimations();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (widget.reduceMotion || MediaQuery.disableAnimationsOf(context)) {
      return widget.child;
    }
    final isTouch = widget.touch ?? AppMobileUi.useTouchChrome(context);
    if (isTouch) {
      // Keep the widget tree topology 100% constant across t == 0, 0 < t < 1,
      // and t == 1 so Flutter never unmounts/remounts the destination subtree
      // mid-transition.
      final cachedChild = RepaintBoundary(child: widget.child);
      return AnimatedBuilder(
        animation: _mergedTouch,
        child: cachedChild,
        builder: (context, child) {
          final t = widget.isRoot ? 1.0 : _mobileCurved.value;
          final s = _secondaryCurved.value;
          final inFlight = !widget.isRoot && t > 0.001 && t < 0.999;
          final dx = (1.0 - t) - (0.22 * s);
          return FractionalTranslation(
            translation: Offset(dx, 0),
            child: Stack(
              clipBehavior: Clip.none,
              fit: StackFit.passthrough,
              children: [
                ClipRRect(
                  borderRadius: _roundedCorners,
                  clipBehavior: inFlight ? Clip.antiAlias : Clip.none,
                  child: child!,
                ),
                // Zero-blur left-edge shadow strip (avoids full-screen BoxShadow
                // saveLayer cost at 120Hz while delivering crisp layered depth).
                Positioned(
                  left: -32,
                  top: 0,
                  bottom: 0,
                  width: 32,
                  child: IgnorePointer(
                    child: inFlight
                        ? DecoratedBox(
                            decoration: BoxDecoration(
                              gradient: LinearGradient(
                                begin: Alignment.centerRight,
                                end: Alignment.centerLeft,
                                stops: const [0.0, 0.32, 0.68, 1.0],
                                colors: [
                                  CupertinoColors.black.withValues(
                                    alpha: 0.26 * t,
                                  ),
                                  CupertinoColors.black.withValues(
                                    alpha: 0.12 * t,
                                  ),
                                  CupertinoColors.black.withValues(
                                    alpha: 0.03 * t,
                                  ),
                                  CupertinoColors.black.withValues(alpha: 0.0),
                                ],
                              ),
                            ),
                          )
                        : const SizedBox.shrink(),
                  ),
                ),
                // Underlying page dim scrim when a newer route slides over it.
                Positioned.fill(
                  child: IgnorePointer(
                    child: s > 0.001
                        ? ColoredBox(
                            color: CupertinoColors.black.withValues(
                              alpha: 0.24 * s,
                            ),
                          )
                        : const SizedBox.shrink(),
                  ),
                ),
              ],
            ),
          );
        },
      );
    }
    if (widget.isRoot) {
      return widget.child;
    }
    // Desktop: instant-feeling micro-scale + clean fade without horizontal sweep.
    return FadeTransition(
      opacity: _desktopCurved,
      child: ScaleTransition(
        scale: Tween<double>(begin: 0.988, end: 1.0).animate(_desktopCurved),
        child: widget.child,
      ),
    );
  }
}

class _ModalSpringTransition extends StatefulWidget {
  const _ModalSpringTransition({
    required this.animation,
    required this.reduceMotion,
    required this.child,
  });

  final Animation<double> animation;
  final bool reduceMotion;
  final Widget child;

  @override
  State<_ModalSpringTransition> createState() => _ModalSpringTransitionState();
}

class _ModalSpringTransitionState extends State<_ModalSpringTransition> {
  late CurvedAnimation _curved;

  void _bind() {
    _curved = CurvedAnimation(
      parent: widget.animation,
      curve: _mobileModalSpring,
      reverseCurve: _mobileModalSpring.flipped,
    );
  }

  @override
  void initState() {
    super.initState();
    _bind();
  }

  @override
  void didUpdateWidget(covariant _ModalSpringTransition oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.animation != oldWidget.animation) {
      _curved.dispose();
      _bind();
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
    final cachedChild = RepaintBoundary(child: widget.child);
    return AnimatedBuilder(
      animation: _curved,
      child: cachedChild,
      builder: (context, child) {
        final t = _curved.value;
        return Opacity(
          opacity: (t * 1.35).clamp(0.0, 1.0),
          child: FractionalTranslation(
            translation: Offset(0, 0.045 * (1.0 - t)),
            child: child!,
          ),
        );
      },
    );
  }
}
