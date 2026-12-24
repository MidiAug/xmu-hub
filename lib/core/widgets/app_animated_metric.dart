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
    final fitAlignment = switch (textAlign) {
      TextAlign.center => Alignment.center,
      TextAlign.right || TextAlign.end => AlignmentDirectional.centerEnd,
      _ => AlignmentDirectional.centerStart,
    };

    return RepaintBoundary(
      child: FittedBox(
        fit: BoxFit.scaleDown,
        alignment: fitAlignment,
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

/// Hair-thin data-driven progress track with optional luminous live edge dot
/// (Flighty / telemetry precision aesthetic). Zero idle ticker overhead.
class AppMicroGauge extends StatelessWidget {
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
  Widget build(BuildContext context) {
    final p = AppPalette.of(context);
    final reduce = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    final clamped = progress.clamp(0.0, 1.0);
    final fill = fillColor ?? p.primary;
    final track = trackColor ?? p.track.withValues(alpha: p.isDark ? 0.9 : 1.0);

    return RepaintBoundary(
      child: TweenAnimationBuilder<double>(
        tween: Tween<double>(end: clamped),
        duration: reduce ? Duration.zero : const Duration(milliseconds: 420),
        curve: Curves.easeOutCubic,
        builder: (context, animatedProgress, _) => SizedBox(
          height: livePulse ? height + 6 : height,
          width: double.infinity,
          child: CustomPaint(
            painter: _MicroGaugePainter(
              progress: animatedProgress,
              barHeight: height,
              fillColor: fill,
              trackColor: track,
              showDot: livePulse && animatedProgress > 0.01,
            ),
          ),
        ),
      ),
    );
  }
}

class _MicroGaugePainter extends CustomPainter {
  const _MicroGaugePainter({
    required this.progress,
    required this.barHeight,
    required this.fillColor,
    required this.trackColor,
    required this.showDot,
  });

  final double progress;
  final double barHeight;
  final Color fillColor;
  final Color trackColor;
  final bool showDot;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.width <= 0) return;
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
      final dotX = size.width <= barHeight * 2
          ? size.width / 2
          : fillWidth.clamp(barHeight, size.width - barHeight);
      canvas.drawCircle(
        Offset(dotX, cy),
        barHeight * 1.45,
        Paint()..color = fillColor.withValues(alpha: 0.22),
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
      old.barHeight != barHeight ||
      old.fillColor != fillColor ||
      old.trackColor != trackColor ||
      old.showDot != showDot;
}
