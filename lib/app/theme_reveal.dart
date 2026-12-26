import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:xmu_hub/core/theme/theme_preference_controller.dart';

/// Captures a single GPU-resident snapshot of the current theme, lets the
/// underlying [MaterialApp] finish its single-frame theme swap underneath,
/// and then plays a silky 120fps expanding circular reveal from the tap point.
class ThemeRevealScope extends StatefulWidget {
  const ThemeRevealScope({super.key, required this.child});

  final Widget child;

  /// Switches [themePreferenceProvider] to [next], playing a circular reveal
  /// from [origin] (in global logical coordinates) whenever brightness
  /// actually changes and animations are enabled.
  static Future<void> switchTheme(
    BuildContext context,
    WidgetRef ref,
    ThemePreference next, {
    Offset? origin,
  }) async {
    final current = ref.read(themePreferenceProvider);
    if (current == next) return;

    final scope = context.findAncestorStateOfType<_ThemeRevealScopeState>();
    final reduceMotion = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    final platformBrightness =
        MediaQuery.maybePlatformBrightnessOf(context) ??
        WidgetsBinding.instance.platformDispatcher.platformBrightness;
    final currentBrightness = _resolveBrightness(current, platformBrightness);
    final nextBrightness = _resolveBrightness(next, platformBrightness);

    if (scope == null || reduceMotion || currentBrightness == nextBrightness) {
      await ref.read(themePreferenceProvider.notifier).set(next);
      return;
    }

    await scope._animateSwitch(
      origin: origin,
      nextBrightness: nextBrightness,
      applyTheme: () => ref.read(themePreferenceProvider.notifier).set(next),
    );
  }

  static Brightness _resolveBrightness(
    ThemePreference preference,
    Brightness platformBrightness,
  ) => switch (preference) {
    ThemePreference.light => Brightness.light,
    ThemePreference.dark => Brightness.dark,
    ThemePreference.system => platformBrightness,
  };

  @override
  State<ThemeRevealScope> createState() => _ThemeRevealScopeState();
}

class _ThemeRevealScopeState extends State<ThemeRevealScope>
    with SingleTickerProviderStateMixin {
  final GlobalKey _boundaryKey = GlobalKey();
  late final AnimationController _controller;
  late final Animation<double> _radiusFactor;

  ui.Image? _snapshot;
  Offset _origin = Offset.zero;
  double _maxRadius = 0;
  Brightness _targetBrightness = Brightness.dark;
  bool _capturing = false;
  int _generation = 0;

  static const Duration _duration = Duration(milliseconds: 680);
  // Organic ease-in-out: gentle bloom out of the fingertip, smooth sweep,
  // silky deceleration into the far corners.
  static const Curve _curve = Cubic(0.4, 0.0, 0.2, 1.0);

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(vsync: this, duration: _duration)
      ..addStatusListener((status) {
        if (status == AnimationStatus.completed) {
          _clearSnapshot();
        }
      });
    _radiusFactor = CurvedAnimation(parent: _controller, curve: _curve);
  }

  @override
  void dispose() {
    _controller.dispose();
    _snapshot?.dispose();
    _snapshot = null;
    super.dispose();
  }

  void _clearSnapshot() {
    final old = _snapshot;
    if (old == null) return;
    if (mounted) {
      setState(() => _snapshot = null);
    } else {
      _snapshot = null;
    }
    old.dispose();
  }

  Future<ui.Image?> _captureBoundary(
    RenderRepaintBoundary boundary,
    double pixelRatio,
  ) async {
    try {
      // Keeps the snapshot GPU-resident on Impeller/Skia without async stall.
      return boundary.toImageSync(pixelRatio: pixelRatio);
    } catch (_) {
      try {
        return await boundary.toImage(pixelRatio: pixelRatio);
      } catch (_) {
        return null;
      }
    }
  }

  Future<void> _animateSwitch({
    required Offset? origin,
    required Brightness nextBrightness,
    required Future<void> Function() applyTheme,
  }) async {
    if (_capturing) {
      await applyTheme();
      return;
    }
    final boundary =
        _boundaryKey.currentContext?.findRenderObject()
            as RenderRepaintBoundary?;
    if (boundary == null || !boundary.hasSize) {
      await applyTheme();
      return;
    }

    _capturing = true;
    ui.Image? captured;
    try {
      final view = View.maybeOf(context);
      // Cap snapshot density at 2.0x to keep GPU texture memory & fill fast.
      final dpr = (view?.devicePixelRatio ?? 1.0).clamp(1.0, 2.0);
      captured = await _captureBoundary(boundary, dpr);
    } finally {
      _capturing = false;
    }

    if (!mounted || captured == null) {
      captured?.dispose();
      await applyTheme();
      return;
    }

    final size = boundary.size;
    final resolvedOrigin = origin != null
        ? boundary.globalToLocal(origin)
        : Offset(size.width / 2, size.height / 2);
    final dx = math.max(resolvedOrigin.dx, size.width - resolvedOrigin.dx);
    final dy = math.max(resolvedOrigin.dy, size.height - resolvedOrigin.dy);
    // Add 4px overshoot so the final rim clears the farthest screen corner.
    final maxRadius = math.sqrt(dx * dx + dy * dy) + 4;

    final gen = ++_generation;
    final previous = _snapshot;
    _controller.stop();
    _controller.value = 0;

    setState(() {
      _snapshot = captured;
      _origin = resolvedOrigin;
      _maxRadius = maxRadius;
      _targetBrightness = nextBrightness;
    });
    previous?.dispose();

    unawaited(HapticFeedback.lightImpact());
    // Swap the underlying theme immediately while the frozen snapshot masks
    // the screen at radius=0.
    unawaited(applyTheme());

    // Wait for the new theme frame to finish layout + paint underneath BEFORE
    // starting the animation clock, eliminating the frame-0 jump/stutter.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || gen != _generation) return;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || gen != _generation) return;
        _controller.forward(from: 0);
      });
    });
  }

  @override
  Widget build(BuildContext context) {
    final snapshot = _snapshot;
    return Directionality(
      textDirection: TextDirection.ltr,
      child: Stack(
        fit: StackFit.expand,
        children: [
          RepaintBoundary(key: _boundaryKey, child: widget.child),
          if (snapshot != null)
            Positioned.fill(
              child: IgnorePointer(
                child: AnimatedBuilder(
                  animation: _radiusFactor,
                  builder: (context, child) {
                    final progress = _radiusFactor.value;
                    final radius = _maxRadius * progress;
                    return Stack(
                      fit: StackFit.expand,
                      children: [
                        ClipPath(
                          clipper: _InvertedCircleClipper(
                            origin: _origin,
                            radius: radius,
                          ),
                          child: child,
                        ),
                        if (radius > 1 && progress < 0.995)
                          CustomPaint(
                            painter: _WaveRimPainter(
                              origin: _origin,
                              radius: radius,
                              progress: progress,
                              targetBrightness: _targetBrightness,
                            ),
                          ),
                      ],
                    );
                  },
                  child: RawImage(
                    image: snapshot,
                    fit: BoxFit.fill,
                    filterQuality: FilterQuality.medium,
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _InvertedCircleClipper extends CustomClipper<Path> {
  const _InvertedCircleClipper({required this.origin, required this.radius});

  final Offset origin;
  final double radius;

  @override
  Path getClip(Size size) {
    final path = Path()
      ..fillType = PathFillType.evenOdd
      ..addRect(Offset.zero & size);
    if (radius > 0) {
      path.addOval(Rect.fromCircle(center: origin, radius: radius));
    }
    return path;
  }

  @override
  bool shouldReclip(_InvertedCircleClipper oldClipper) =>
      oldClipper.origin != origin || oldClipper.radius != radius;
}

class _WaveRimPainter extends CustomPainter {
  const _WaveRimPainter({
    required this.origin,
    required this.radius,
    required this.progress,
    required this.targetBrightness,
  });

  final Offset origin;
  final double radius;
  final double progress;
  final Brightness targetBrightness;

  @override
  void paint(Canvas canvas, Size size) {
    final fade = (1.0 - progress).clamp(0.0, 1.0);
    final rimColor = targetBrightness == Brightness.dark
        ? const Color(0xFF7EB0FF).withValues(alpha: 0.32 * fade)
        : const Color(0xFFFFFFFF).withValues(alpha: 0.55 * fade);
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.0
      ..color = rimColor;
    canvas.drawCircle(origin, radius, paint);
  }

  @override
  bool shouldRepaint(_WaveRimPainter oldDelegate) =>
      oldDelegate.radius != radius ||
      oldDelegate.origin != origin ||
      oldDelegate.progress != progress;
}
