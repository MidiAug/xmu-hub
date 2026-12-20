import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/physics.dart';
import 'package:xmu_hub/app/chrome.dart';
import 'package:xmu_hub/core/theme/app_tokens.dart';

/// Incoming subpage horizontal micro-slide fraction (aligns with WithU /
/// Shared Axis X: ~32px on a 400px viewport).
const double kRoutePrimarySlideFraction = 0.08;

/// Outgoing underlying page horizontal micro-slide fraction (~-24px).
const double kRouteSecondarySlideFraction = 0.06;

const Duration kMobileSubpagePushDuration = Duration(milliseconds: 260);
const Duration kMobileSubpagePopDuration = Duration(milliseconds: 230);

/// Material 3 Emphasized Decelerate curve for crisp, smooth arrival.
const Curve _emphasizedDecelerate = Cubic(0.05, 0.7, 0.1, 1.0);

/// Critically damped spring curve normalized to hit 1.0 cleanly at the end of
/// [durationSeconds], used for vertical modal entrances (e.g. search).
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

final Curve _mobileModalSpring = _SpringCurve(
  stiffness: 320,
  damping: 35.8,
  durationSeconds: 0.36,
);

/// Subpages use a crisp fade-scale transition on desktop (no horizontal sweep)
/// and a staged micro-slide + fade transition (Shared Axis X / WithU style with
/// compositor-driven layers, [SnapshotWidget], and [AppGlassMotionScope]) on
/// mobile touch layouts. Vertical modals (e.g. search) keep their own
/// [_ModalSpringTransition].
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
              : kMobileSubpagePushDuration);
    final reverse = reduceMotion
        ? Duration.zero
        : (touch == false
              ? AppMotion.desktopPageReverse
              : kMobileSubpagePopDuration);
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
  /// staged micro-slide and clean fade-out on the underlying tab page.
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
  final _suspendBackdrop = ValueNotifier<bool>(false);
  final _snapshotController = SnapshotController(allowSnapshotting: false);

  late CurvedAnimation _desktopCurved;
  late CurvedAnimation _primarySlideCurve;
  late CurvedAnimation _primaryFadeCurve;
  late CurvedAnimation _secondarySlideCurve;
  late CurvedAnimation _secondaryFadeCurve;
  late Animation<Offset> _primaryOffset;
  late Animation<Offset> _secondaryOffset;
  late Animation<double> _secondaryOpacity;

  int _perfStartUs = 0;
  int _perfLastUs = 0;
  int _perfFrames = 0;
  int _perfMaxDeltaUs = 0;
  AnimationStatus? _perfDir;

  void _onPerfStatus(AnimationStatus status) {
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

  void _onMotionStatus(AnimationStatus _) => _syncMotionState();

  void _syncMotionState() {
    final primaryActive = !widget.isRoot && widget.animation.isAnimating;
    final secondaryActive = widget.secondaryAnimation.isAnimating;
    final active = primaryActive || secondaryActive;
    if (_suspendBackdrop.value != active) {
      _suspendBackdrop.value = active;
    }
    final shouldSnapshot =
        secondaryActive ||
        (!widget.isRoot && widget.animation.status == AnimationStatus.reverse);
    if (_snapshotController.allowSnapshotting != shouldSnapshot) {
      _snapshotController.allowSnapshotting = shouldSnapshot;
      if (!shouldSnapshot) {
        _snapshotController.clear();
      }
    }
  }

  void _bindAnimations() {
    _desktopCurved = CurvedAnimation(
      parent: widget.animation,
      curve: AppMotion.pageCurve,
      reverseCurve: Curves.easeInCubic,
    );
    // Push: outgoing page fades out cleanly in the first 35% while shifting
    // gently left; incoming page fades in across 30%->90% and settles from
    // +8% width without double-page ghosting.
    // Pop: FlippedCurve mirrors push symmetrically so the popping top page
    // fades out in the first 35% before the underlying page fades back in.
    _primarySlideCurve = CurvedAnimation(
      parent: widget.animation,
      curve: const Interval(0.20, 1.0, curve: _emphasizedDecelerate),
      reverseCurve: const FlippedCurve(
        Interval(0.0, 0.45, curve: Curves.easeOutCubic),
      ),
    );
    _primaryFadeCurve = CurvedAnimation(
      parent: widget.animation,
      curve: const Interval(0.30, 0.90, curve: Curves.easeOut),
      reverseCurve: const FlippedCurve(
        Interval(0.0, 0.35, curve: Curves.easeOut),
      ),
    );
    _secondarySlideCurve = CurvedAnimation(
      parent: widget.secondaryAnimation,
      curve: const Interval(0.0, 0.45, curve: Curves.easeOutCubic),
      reverseCurve: const FlippedCurve(
        Interval(0.20, 1.0, curve: _emphasizedDecelerate),
      ),
    );
    _secondaryFadeCurve = CurvedAnimation(
      parent: widget.secondaryAnimation,
      curve: const Interval(0.0, 0.35, curve: Curves.easeOut),
      reverseCurve: const FlippedCurve(
        Interval(0.30, 0.90, curve: Curves.easeOut),
      ),
    );
    _primaryOffset = Tween<Offset>(
      begin: const Offset(kRoutePrimarySlideFraction, 0.0),
      end: Offset.zero,
    ).animate(_primarySlideCurve);
    _secondaryOffset = Tween<Offset>(
      begin: Offset.zero,
      end: const Offset(-kRouteSecondarySlideFraction, 0.0),
    ).animate(_secondarySlideCurve);
    _secondaryOpacity = Tween<double>(
      begin: 1.0,
      end: 0.0,
    ).animate(_secondaryFadeCurve);

    if (!widget.isRoot) {
      widget.animation.addStatusListener(_onMotionStatus);
      if (!kReleaseMode) {
        widget.animation.addStatusListener(_onPerfStatus);
        widget.animation.addListener(_onTick);
      }
    }
    widget.secondaryAnimation.addStatusListener(_onMotionStatus);
    _syncMotionState();
  }

  void _disposeAnimations(_SubpageTransition target) {
    if (!target.isRoot) {
      target.animation.removeStatusListener(_onMotionStatus);
      if (!kReleaseMode) {
        target.animation.removeStatusListener(_onPerfStatus);
        target.animation.removeListener(_onTick);
      }
    }
    target.secondaryAnimation.removeStatusListener(_onMotionStatus);
    _desktopCurved.dispose();
    _primarySlideCurve.dispose();
    _primaryFadeCurve.dispose();
    _secondarySlideCurve.dispose();
    _secondaryFadeCurve.dispose();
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
        widget.secondaryAnimation != oldWidget.secondaryAnimation ||
        widget.isRoot != oldWidget.isRoot) {
      _disposeAnimations(oldWidget);
      _bindAnimations();
    }
  }

  @override
  void dispose() {
    _disposeAnimations(widget);
    _snapshotController.dispose();
    _suspendBackdrop.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (widget.reduceMotion || MediaQuery.disableAnimationsOf(context)) {
      return widget.child;
    }
    final isTouch = widget.touch ?? AppMobileUi.useTouchChrome(context);
    if (isTouch) {
      final isolatedPage = AppGlassMotionScope(
        suspendBackdrop: _suspendBackdrop,
        child: SnapshotWidget(
          controller: _snapshotController,
          mode: SnapshotMode.normal,
          child: RepaintBoundary(child: widget.child),
        ),
      );
      final withSecondary = SlideTransition(
        position: _secondaryOffset,
        child: FadeTransition(
          opacity: _secondaryOpacity,
          child: isolatedPage,
        ),
      );
      if (widget.isRoot) {
        return withSecondary;
      }
      return SlideTransition(
        position: _primaryOffset,
        child: FadeTransition(
          opacity: _primaryFadeCurve,
          child: withSecondary,
        ),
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
