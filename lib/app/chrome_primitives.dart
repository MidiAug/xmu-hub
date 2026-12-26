part of 'chrome_base.dart';

/// Consistent optical frame for symbolic list markers, distinct from the larger
/// illustrated service destinations. No shadow or backdrop filter per row.
class AppIconSurface extends StatelessWidget {
  const AppIconSurface({super.key, required this.child, this.size = 36});
  final Widget child;
  final double size;

  @override
  Widget build(BuildContext context) {
    final p = AppPalette.of(context);
    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: p.content,
        borderRadius: BorderRadius.circular(AppRadii.control),
        border: Border.all(color: p.border),
      ),
      child: IconTheme(
        data: IconThemeData(color: p.muted, size: 19),
        child: child,
      ),
    );
  }
}

class BrandMark extends StatelessWidget {
  const BrandMark({super.key, this.size = 26});

  final double size;

  @override
  Widget build(BuildContext context) {
    final p = AppPalette.of(context);
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: p.primary.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(AppRadii.control),
      ),
      alignment: Alignment.center,
      child: UserCheckIcon(size: size * 0.72, color: p.primary),
    );
  }
}

class AppTextLink extends StatelessWidget {
  const AppTextLink(
    this.label, {
    super.key,
    required this.onPressed,
    this.icon = AppIcons.right,
    this.padding = const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
    this.textStyle,
    this.foregroundColor,
    this.hoverColor,
  });
  final String label;
  final VoidCallback onPressed;
  final IconData? icon;
  final EdgeInsetsGeometry padding;
  final TextStyle? textStyle;
  final Color? foregroundColor;
  final Color? hoverColor;
  @override
  Widget build(BuildContext context) {
    final p = AppPalette.of(context);
    final customColor = foregroundColor ?? textStyle?.color;
    final idleColor = customColor ?? p.muted;
    final activeColor =
        hoverColor ??
        (customColor != null
            ? (Color.lerp(customColor, Colors.white, 0.25) ?? customColor)
            : p.primary);
    return TextButton(
      onPressed: onPressed,
      style:
          TextButton.styleFrom(
            minimumSize: Size(0, AppMobileUi.useTouchChrome(context) ? 44 : 32),
            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
            padding: padding,
          ).copyWith(
            backgroundColor: const WidgetStatePropertyAll(Colors.transparent),
            overlayColor: const WidgetStatePropertyAll(Colors.transparent),
            side: const WidgetStatePropertyAll(BorderSide.none),
            foregroundColor: WidgetStateProperty.resolveWith(
              (states) =>
                  states.contains(WidgetState.hovered) ||
                      states.contains(WidgetState.focused)
                  ? activeColor
                  : idleColor,
            ),
            textStyle: WidgetStatePropertyAll(
              (textStyle ?? AppTypography.caption).copyWith(
                decoration: TextDecoration.none,
              ),
            ),
          ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(label),
          if (icon != null) ...[const SizedBox(width: 4), Icon(icon, size: 14)],
        ],
      ),
    );
  }
}

/// The same identity keeps its letter and color across account surfaces.
class AppIdentityAvatar extends StatelessWidget {
  const AppIdentityAvatar({super.key, this.name, this.size = 40});
  final String? name;
  final double size;

  @override
  Widget build(BuildContext context) {
    final p = AppPalette.of(context);
    final initial = name?.trim().characters.firstOrNull;
    return ExcludeSemantics(
      child: Container(
        width: size,
        height: size,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: initial == null
              ? p.surfaceHigh
              : p.primary.withValues(alpha: p.isDark ? .18 : .11),
        ),
        child: initial == null
            ? Icon(AppIcons.person, color: p.muted, size: size * .55)
            : Text(
                initial,
                textScaler: TextScaler.noScaling,
                style: TextStyle(
                  fontSize: size * .43,
                  height: 1,
                  fontWeight: FontWeight.w600,
                  color: p.primary,
                ),
              ),
      ),
    );
  }
}
