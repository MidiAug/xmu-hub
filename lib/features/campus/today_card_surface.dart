import 'package:flutter/material.dart';
import 'package:xmu_hub/core/theme/app_tokens.dart';

/// Unified surface for Today dashboard cards: hairline border, soft ambient
/// shadow, optional porcelain tint, or high-contrast obsidian spotlight anchor.
class TodayCardSurface extends StatelessWidget {
  const TodayCardSurface({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(18),
    this.radius = 20,
    this.accentTint = false,
    this.spotlight = false,
  });

  final Widget child;
  final EdgeInsetsGeometry padding;
  final double radius;
  final bool accentTint;
  final bool spotlight;

  @override
  Widget build(BuildContext context) {
    final p = AppPalette.of(context);
    final highContrast = MediaQuery.highContrastOf(context);
    final borderRadius = BorderRadius.circular(radius);
    final useSpotlight = spotlight && !highContrast;

    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: borderRadius,
        color: highContrast || (!accentTint && !useSpotlight)
            ? p.surface
            : null,
        gradient: useSpotlight
            ? LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: p.isDark
                    ? const [
                        Color(0xFF1E325C),
                        Color(0xFF162440),
                        Color(0xFF111827),
                      ]
                    : const [
                        Color(0xFF131D33),
                        Color(0xFF1B2D52),
                        Color(0xFF14213D),
                      ],
              )
            : !highContrast && accentTint
            ? LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: p.isDark
                    ? const [Color(0xFF232A38), Color(0xFF1D2432)]
                    : const [Color(0xFFFFFFFF), Color(0xFFF6F9FF)],
              )
            : null,
        border: Border.all(
          color: highContrast
              ? p.borderStrong
              : useSpotlight
              ? Colors.white.withValues(alpha: 0.14)
              : accentTint
              ? p.heroRim
              : p.divider.withValues(alpha: 0.65),
        ),
        boxShadow: highContrast
            ? null
            : useSpotlight
            ? [
                BoxShadow(
                  color: const Color(
                    0xFF112244,
                  ).withValues(alpha: p.isDark ? 0.42 : 0.22),
                  blurRadius: 24,
                  offset: const Offset(0, 10),
                ),
              ]
            : [
                BoxShadow(
                  color: Colors.black.withValues(
                    alpha: p.isDark ? 0.22 : 0.035,
                  ),
                  blurRadius: 16,
                  offset: const Offset(0, 4),
                ),
              ],
      ),
      child: Padding(padding: padding, child: child),
    );
  }
}

class TodaySkeleton extends StatelessWidget {
  const TodaySkeleton({super.key, required this.lines});

  final int lines;

  @override
  Widget build(BuildContext context) {
    final p = AppPalette.of(context);
    final widths = [0.76, 0.56, 0.64];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (var i = 0; i < lines; i++) ...[
          if (i > 0) const SizedBox(height: 10),
          FractionallySizedBox(
            widthFactor: widths[i % widths.length],
            alignment: Alignment.centerLeft,
            child: Container(
              height: i == 0 ? 16 : 11,
              decoration: BoxDecoration(
                color: p.muted.withValues(alpha: p.isDark ? 0.18 : 0.12),
                borderRadius: BorderRadius.circular(AppRadii.xs),
              ),
            ),
          ),
        ],
      ],
    );
  }
}
