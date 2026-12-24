import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// Tiered tactile haptic intensity (applied on touch platforms only).
enum AppHapticTier { none, selection, light, medium }

/// Tactile press-down wrapper inspired by Things 3 / native iOS controls.
///
/// Uses [Transform.scale] centered on the widget so surrounding layout geometry
/// never shifts on press or hover. Respects `MediaQuery.disableAnimationsOf`.
class AppTactileSurface extends StatefulWidget {
  const AppTactileSurface({
    super.key,
    required this.child,
    this.pressedScale = 0.975,
    this.haptic = AppHapticTier.light,
    this.enabled = true,
  });

  final Widget child;
  final double pressedScale;
  final AppHapticTier haptic;
  final bool enabled;

  @override
  State<AppTactileSurface> createState() => _AppTactileSurfaceState();
}

class _AppTactileSurfaceState extends State<AppTactileSurface> {
  bool _pressed = false;
  Offset? _downPosition;

  @override
  void didUpdateWidget(covariant AppTactileSurface oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!widget.enabled && _pressed) {
      _pressed = false;
      _downPosition = null;
    }
  }

  void _triggerHaptic() {
    if (!widget.enabled || widget.haptic == AppHapticTier.none) return;
    final platform = defaultTargetPlatform;
    if (platform != TargetPlatform.android && platform != TargetPlatform.iOS) {
      return;
    }
    switch (widget.haptic) {
      case AppHapticTier.none:
        return;
      case AppHapticTier.selection:
        unawaited(HapticFeedback.selectionClick());
      case AppHapticTier.light:
        unawaited(HapticFeedback.lightImpact());
      case AppHapticTier.medium:
        unawaited(HapticFeedback.mediumImpact());
    }
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.enabled) return widget.child;
    final reduce = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    return Listener(
      behavior: HitTestBehavior.translucent,
      onPointerDown: (event) {
        _downPosition = event.position;
        if (!_pressed) {
          setState(() => _pressed = true);
        }
      },
      onPointerMove: (event) {
        final down = _downPosition;
        if (_pressed &&
            down != null &&
            (event.position - down).distance > kTouchSlop) {
          _downPosition = null;
          setState(() => _pressed = false);
        }
      },
      onPointerUp: (_) {
        _downPosition = null;
        if (_pressed) {
          _triggerHaptic();
          setState(() => _pressed = false);
        }
      },
      onPointerCancel: (_) {
        _downPosition = null;
        if (_pressed) {
          setState(() => _pressed = false);
        }
      },
      child: AnimatedScale(
        scale: (_pressed && !reduce) ? widget.pressedScale : 1.0,
        duration: reduce
            ? Duration.zero
            : (_pressed
                  ? const Duration(milliseconds: 90)
                  : const Duration(milliseconds: 220)),
        curve: _pressed ? Curves.easeOutCubic : const Cubic(0.22, 1.15, 0.36, 1.0),
        child: widget.child,
      ),
    );
  }
}
