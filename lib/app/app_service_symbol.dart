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

  ({List<Color> fill, Color rim, Color fg}) _resolveTone(AppPalette p) {
    final dark = p.isDark;
    return switch (tone) {
      AppServiceTone.primary => (
        fill: dark
            ? const [Color(0xFF233249), Color(0xFF1C293D)]
            : const [Color(0xFFF0F6FF), Color(0xFFE3EEFF)],
        rim: dark ? const Color(0xFF334A6C) : const Color(0xFFD0E2FD),
        fg: dark ? const Color(0xFF6BA6FF) : const Color(0xFF2868D8),
      ),
      AppServiceTone.emerald => (
        fill: dark
            ? const [Color(0xFF1B342C), Color(0xFF162B24)]
            : const [Color(0xFFEDF9F3), Color(0xFFDEF3E8)],
        rim: dark ? const Color(0xFF2A5043) : const Color(0xFFC5E9D6),
        fg: dark ? const Color(0xFF56CE9A) : const Color(0xFF1A8F62),
      ),
      AppServiceTone.amber => (
        fill: dark
            ? const [Color(0xFF382C1C), Color(0xFF2E2416)]
            : const [Color(0xFFFFF7EA), Color(0xFFFCECD4)],
        rim: dark ? const Color(0xFF57442B) : const Color(0xFFF3DAB5),
        fg: dark ? const Color(0xFFF2B357) : const Color(0xFFC67617),
      ),
      AppServiceTone.indigo => (
        fill: dark
            ? const [Color(0xFF272842), Color(0xFF202138)]
            : const [Color(0xFFF2F2FF), Color(0xFFE6E7FD)],
        rim: dark ? const Color(0xFF3D3F66) : const Color(0xFFD3D5F9),
        fg: dark ? const Color(0xFF9498FA) : const Color(0xFF5250C8),
      ),
      AppServiceTone.teal => (
        fill: dark
            ? const [Color(0xFF19323A), Color(0xFF142930)]
            : const [Color(0xFFEDF8FA), Color(0xFFDCF0F5)],
        rim: dark ? const Color(0xFF294E5A) : const Color(0xFFC0E4EC),
        fg: dark ? const Color(0xFF5AC7DA) : const Color(0xFF147E94),
      ),
    };
  }

  @override
  Widget build(BuildContext context) {
    final p = AppPalette.of(context);
    final highContrast = MediaQuery.highContrastOf(context);
    final resolved = _resolveTone(p);
    final fg = highContrast ? p.primary : resolved.fg;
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
          border: Border.all(
            color: highContrast ? p.primary : resolved.rim,
            width: 0.9,
          ),
          borderRadius: BorderRadius.circular(radius),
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
