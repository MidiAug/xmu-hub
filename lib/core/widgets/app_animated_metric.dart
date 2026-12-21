import 'package:flutter/material.dart';
import 'package:xmu_hub/core/theme/app_tokens.dart';

/// Rolling tabular odometer numeral (Flighty / Apple Wallet style).
///
/// Each digit column slides vertically into place when [value] changes while
/// preserving constant horizontal width via [FontFeature.tabularFigures].
/// Automatically degrades to an instant text swap when animations are disabled.
class AppAnimatedMetric extends StatelessWidget {
  const AppAnimatedMetric({
    super.key,
    required this.value,
    required this.style,
    this.duration = const Duration(milliseconds: 360),
    this.curve = const Cubic(0.22, 1.0, 0.36, 1.0),
    this.shrinkDecimal = false,
    this.decimalStyle,
    this.textAlign = TextAlign.start,
  });

  final String value;
  final TextStyle style;
  final Duration duration;
  final Curve curve;

  /// When true, renders any fractional part (e.g. `.40` in `¥128.40`) using
  /// [decimalStyle] (or a 0.72x scale muted variant of [style]) for editorial
  /// currency / metric craft.
  final bool shrinkDecimal;
  final TextStyle? decimalStyle;
  final TextAlign textAlign;

  @override
  Widget build(BuildContext context) {
    final tabularStyle = style.copyWith(
      fontFeatures: const [FontFeature.tabularFigures()],
    );
    final reduce = MediaQuery.maybeDisableAnimationsOf(context) ?? false;

    String head = value;
    String? tail;
    if (shrinkDecimal) {
      final dot = value.indexOf('.');
      if (dot > 0 && dot < value.length - 1) {
        head = value.substring(0, dot);
        tail = value.substring(dot);
      }
    }

    final resolvedTailStyle =
        (decimalStyle ??
                tabularStyle.copyWith(
                  fontSize: (tabularStyle.fontSize ?? 16) * 0.72,
                  fontWeight: FontWeight.w600,
                  color: tabularStyle.color?.withValues(alpha: 0.72),
                ))
            .copyWith(fontFeatures: const [FontFeature.tabularFigures()]);

    if (reduce) {
      if (tail == null) {
        return Text(
          value,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          textAlign: textAlign,
          style: tabularStyle,
        );
      }
      return Text.rich(
        TextSpan(
          children: [
            TextSpan(text: head, style: tabularStyle),
            TextSpan(text: tail, style: resolvedTailStyle),
          ],
        ),
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        textAlign: textAlign,
      );
    }

    final mainAxis = switch (textAlign) {
      TextAlign.center => MainAxisAlignment.center,
      TextAlign.right || TextAlign.end => MainAxisAlignment.end,
      _ => MainAxisAlignment.start,
    };

    return RepaintBoundary(
      child: Row(
        mainAxisSize: MainAxisSize.min,
        mainAxisAlignment: mainAxis,
        crossAxisAlignment: CrossAxisAlignment.baseline,
        textBaseline: TextBaseline.alphabetic,
        children: [
          for (var i = 0; i < head.length; i++)
            _OdometerGlyph(
              key: ValueKey('h-${head.length - i}'),
              char: head[i],
              style: tabularStyle,
              duration: duration,
              curve: curve,
            ),
          if (tail != null)
            for (var i = 0; i < tail.length; i++)
              _OdometerGlyph(
                key: ValueKey('t-$i'),
                char: tail[i],
                style: resolvedTailStyle,
                duration: duration,
                curve: curve,
              ),
        ],
      ),
    );
  }
}

class _OdometerGlyph extends StatelessWidget {
  const _OdometerGlyph({
    super.key,
    required this.char,
    required this.style,
    required this.duration,
    required this.curve,
  });

  final String char;
  final TextStyle style;
  final Duration duration;
  final Curve curve;

  @override
  Widget build(BuildContext context) {
    final isDigit = char.codeUnitAt(0) >= 48 && char.codeUnitAt(0) <= 57;
    if (!isDigit) {
      return Text(char, style: style, maxLines: 1, softWrap: false);
    }
    return ClipRect(
      child: AnimatedSwitcher(
        duration: duration,
        switchInCurve: curve,
        switchOutCurve: Curves.easeInCubic,
        layoutBuilder: (currentChild, previousChildren) => Stack(
          alignment: Alignment.center,
          children: [...previousChildren, ?currentChild],
        ),
        transitionBuilder: (child, animation) {
          final isIncoming = child.key == ValueKey(char);
          final slide = Tween<Offset>(
            begin: Offset(0, isIncoming ? 0.65 : -0.65),
            end: Offset.zero,
          ).animate(animation);
          return SlideTransition(
            position: slide,
            child: FadeTransition(opacity: animation, child: child),
          );
        },
        child: Text(
          char,
          key: ValueKey(char),
          style: style,
          maxLines: 1,
          softWrap: false,
        ),
      ),
    );
  }
}

/// Hair-thin data-driven progress track with optional breathing live edge dot
/// (Flighty / telemetry precision aesthetic).
class AppMicroGauge extends StatefulWidget {
  const AppMicroGauge({
    super.key,
    required this.progress,
    this.height = 4,
    this.fillColor,
    this.trackColor,
    this.livePulse = false,
  });

  final double progress;
  final double height;
  final Color? fillColor;
  final Color? trackColor;
  final bool livePulse;

  @override
  State<AppMicroGauge> createState() => _AppMicroGaugeState();
}

class _AppMicroGaugeState extends State<AppMicroGauge>
    with SingleTickerProviderStateMixin {
  AnimationController? _pulse;

  @override
  void initState() {
    super.initState();
    _syncPulse();
  }

  @override
  void didUpdateWidget(covariant AppMicroGauge oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.livePulse != widget.livePulse) {
      _syncPulse();
    }
  }

  void _syncPulse() {
    if (widget.livePulse) {
      _pulse ??= AnimationController(
        vsync: this,
        duration: const Duration(milliseconds: 2200),
      )..repeat(reverse: true);
    } else {
      _pulse?.dispose();
      _pulse = null;
    }
  }

  @override
  void dispose() {
    _pulse?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final p = AppPalette.of(context);
    final reduce = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    final clamped = widget.progress.clamp(0.0, 1.0);
    final fill = widget.fillColor ?? p.primary;
    final track = trackColorOrDefault(p);

    return RepaintBoundary(
      child: TweenAnimationBuilder<double>(
        tween: Tween<double>(end: clamped),
        duration: reduce ? Duration.zero : const Duration(milliseconds: 420),
        curve: Curves.easeOutCubic,
        builder: (context, animatedProgress, _) {
          final pulse = (!reduce && widget.livePulse && _pulse != null)
              ? _pulse!
              : kAlwaysDismissedAnimation;
          return AnimatedBuilder(
            animation: pulse,
            builder: (context, _) => SizedBox(
              height: widget.livePulse ? widget.height + 6 : widget.height,
              width: double.infinity,
              child: CustomPaint(
                painter: _MicroGaugePainter(
                  progress: animatedProgress,
                  barHeight: widget.height,
                  fillColor: fill,
                  trackColor: track,
                  showDot: widget.livePulse && animatedProgress > 0.01,
                  pulseValue: pulse.value,
                ),
              ),
            ),
          );
        },
      ),
    );
  }

  Color trackColorOrDefault(AppPalette p) =>
      widget.trackColor ?? p.track.withValues(alpha: p.isDark ? 0.9 : 1.0);
}

class _MicroGaugePainter extends CustomPainter {
  const _MicroGaugePainter({
    required this.progress,
    required this.barHeight,
    required this.fillColor,
    required this.trackColor,
    required this.showDot,
    required this.pulseValue,
  });

  final double progress;
  final double barHeight;
  final Color fillColor;
  final Color trackColor;
  final bool showDot;
  final double pulseValue;

  @override
  void paint(Canvas canvas, Size size) {
    final cy = size.height / 2;
    final r = Radius.circular(barHeight / 2);
    final trackRect = RRect.fromRectAndRadius(
      Rect.fromLTWH(0, cy - barHeight / 2, size.width, barHeight),
      r,
    );
    canvas.drawRRect(trackRect, Paint()..color = trackColor);

    final fillWidth = (size.width * progress).clamp(0.0, size.width);
    if (fillWidth > 0) {
      final fillRect = RRect.fromRectAndRadius(
        Rect.fromLTWH(0, cy - barHeight / 2, fillWidth, barHeight),
        r,
      );
      canvas.drawRRect(fillRect, Paint()..color = fillColor);
    }

    if (showDot) {
      final dotX = fillWidth.clamp(barHeight, size.width - barHeight);
      final haloRadius = barHeight * (1.2 + 0.55 * pulseValue);
      canvas.drawCircle(
        Offset(dotX, cy),
        haloRadius,
        Paint()
          ..color = fillColor.withValues(alpha: 0.28 * (1 - 0.5 * pulseValue)),
      );
      canvas.drawCircle(
        Offset(dotX, cy),
        barHeight * 0.85,
        Paint()..color = fillColor,
      );
    }
  }

  @override
  bool shouldRepaint(_MicroGaugePainter old) =>
      old.progress != progress ||
      old.fillColor != fillColor ||
      old.trackColor != trackColor ||
      old.showDot != showDot ||
      old.pulseValue != pulseValue;
}
