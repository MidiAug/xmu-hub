import 'package:flutter/material.dart';
import 'package:xmu_hub/core/theme/app_tokens.dart';

/// Subtle domain tint for service symbols; keeps low saturation in light mode
/// and luminous depth in dark mode without loud neon blocks.
enum AppServiceTone { primary, emerald, amber, indigo, teal }

/// A single symbol family at a common optical size, separate from its hit area.
class AppServiceSymbol extends StatelessWidget {
  const AppServiceSymbol({
    super.key,
    this.icon,
    this.child,
    this.size = 40,
    this.iconSize,
    this.tone = AppServiceTone.primary,
  }) : assert(icon != null || child != null);

  final IconData? icon;
  final Widget? child;
  final double size;
  final double? iconSize;
  final AppServiceTone tone;

  ({List<Color> fill, Color shadow}) _resolveTone(AppPalette p) {
    final dark = p.isDark;
    return switch (tone) {
      AppServiceTone.primary => (
        fill: dark
            ? const [Color(0xFF4C96F7), Color(0xFF2563EB)]
            : const [Color(0xFF54A3FF), Color(0xFF2563EB)],
        shadow: const Color(0xFF2563EB),
      ),
      AppServiceTone.emerald => (
        fill: dark
            ? const [Color(0xFF2EC88F), Color(0xFF059669)]
            : const [Color(0xFF34D399), Color(0xFF059669)],
        shadow: const Color(0xFF059669),
      ),
      AppServiceTone.amber => (
        fill: dark
            ? const [Color(0xFFF5A623), Color(0xFFD97706)]
            : const [Color(0xFFFFB43B), Color(0xFFEA7B0C)],
        shadow: const Color(0xFFEA7B0C),
      ),
      AppServiceTone.indigo => (
        fill: dark
            ? const [Color(0xFF7C83F7), Color(0xFF4F46E5)]
            : const [Color(0xFF818CF8), Color(0xFF4F46E5)],
        shadow: const Color(0xFF4F46E5),
      ),
      AppServiceTone.teal => (
        fill: dark
            ? const [Color(0xFF27C2B4), Color(0xFF0891B2)]
            : const [Color(0xFF2DD4BF), Color(0xFF0891B2)],
        shadow: const Color(0xFF0891B2),
      ),
    };
  }

  @override
  Widget build(BuildContext context) {
    final p = AppPalette.of(context);
    final highContrast = MediaQuery.highContrastOf(context);
    final resolved = _resolveTone(p);
    final fg = highContrast ? p.primary : Colors.white;
    final effectiveIconSize = iconSize ?? (size * 0.56).clamp(15.0, 24.0);
    final radius = (size * 0.30).clamp(9.0, 14.0);
    return ExcludeSemantics(
      child: Container(
        width: size,
        height: size,
        decoration: BoxDecoration(
          color: highContrast ? p.surface : null,
          gradient: highContrast
              ? null
              : LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: resolved.fill,
                ),
          border: highContrast
              ? Border.all(color: p.primary)
              : Border.all(
                  color: Colors.white.withValues(alpha: p.isDark ? 0.14 : 0.28),
                  width: 0.75,
                ),
          borderRadius: BorderRadius.circular(radius),
          boxShadow: highContrast
              ? null
              : [
                  BoxShadow(
                    color: resolved.shadow.withValues(
                      alpha: p.isDark ? 0.28 : 0.20,
                    ),
                    blurRadius: size <= 32 ? 6 : 8,
                    spreadRadius: -2,
                    offset: const Offset(0, 3),
                  ),
                ],
        ),
        child: child != null
            ? IconTheme.merge(
                data: IconThemeData(color: fg, size: effectiveIconSize),
                child: Center(child: child!),
              )
            : Icon(icon, size: effectiveIconSize, color: fg),
      ),
    );
  }
}
