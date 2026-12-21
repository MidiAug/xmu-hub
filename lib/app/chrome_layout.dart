part of 'chrome.dart';

class AppTruncatedText extends StatelessWidget {
  const AppTruncatedText(this.text, {super.key, this.style, this.textAlign});
  final String text;
  final TextStyle? style;
  final TextAlign? textAlign;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, bounds) {
      final painter = TextPainter(
        text: TextSpan(
          text: text,
          style: DefaultTextStyle.of(context).style.merge(style),
        ),
        maxLines: 1,
        textAlign: textAlign ?? TextAlign.start,
        textDirection: Directionality.of(context),
        textScaler: MediaQuery.textScalerOf(context),
      )..layout(maxWidth: bounds.maxWidth);
      final truncated = painter.didExceedMaxLines;
      painter.dispose();
      final child = Text(
        text,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        textAlign: textAlign ?? TextAlign.start,
        style: style,
      );
      return truncated ? Tooltip(message: text, child: child) : child;
    },
  );
}

/// Desktop: centered column capped at [maxWidth]. Touch: full-bleed pass-through.
///
/// Keeps list hubs readable on wide windows without a second layout tree.
class AppContentColumn extends StatelessWidget {
  const AppContentColumn({
    super.key,
    required this.child,
    this.maxWidth = AppLayout.contentMaxWidth,
    this.alignment = Alignment.topCenter,
  });

  final Widget child;
  final double maxWidth;
  final Alignment alignment;

  @override
  Widget build(BuildContext context) {
    if (AppDensity.isTouch(context)) return child;
    return Align(
      alignment: alignment,
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: maxWidth),
        child: SizedBox(
          width: double.infinity,
          height: double.infinity,
          child: child,
        ),
      ),
    );
  }
}

/// Keeps the page viewport full width while its scroll content stays readable.
/// Apply the builder's content insets to scroll padding (or sliver padding), so
/// Flutter's native scrollbar remains at the viewport edge and stays draggable.
class AppPageViewport extends StatelessWidget {
  const AppPageViewport({
    super.key,
    required this.builder,
    this.maxWidth = AppLayout.contentMaxWidth,
  });

  final double maxWidth;
  final Widget Function(BuildContext context, EdgeInsets contentInsets) builder;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, bounds) {
      final touch = AppDensity.isTouch(context);
      final gutter = touch
          ? 0.0
          : ((bounds.maxWidth - maxWidth) / 2).clamp(0.0, double.infinity);
      final bottom = touch ? MediaQuery.paddingOf(context).bottom : 0.0;
      return builder(context, EdgeInsets.fromLTRB(gutter, 0, gutter, bottom));
    },
  );
}

class PageScaffold extends StatelessWidget {
  const PageScaffold({
    super.key,
    required this.title,
    this.subtitle,
    this.subtitleWidget,
    this.trailing,
    this.headerLeading,
    this.onBack,
    required this.child,
    this.showHeader = true,
    this.compactHeader = false,
  });

  final String title;
  final String? subtitle;
  final Widget? subtitleWidget;
  final Widget? trailing;
  final Widget? headerLeading;
  final VoidCallback? onBack;
  final Widget child;
  final bool showHeader;
  final bool compactHeader;

  @override
  Widget build(BuildContext context) {
    final p = AppPalette.of(context);
    final theme = Theme.of(context).textTheme;
    final touch = AppMobileUi.useTouchChrome(context);
    if (PlatformHooks.isDesktop && !touch) {
      return DesktopPage(
        title: title,
        headerLeading: headerLeading,
        showHeader: showHeader,
        subtitle: subtitle,
        subtitleWidget: subtitleWidget,
        onBack: onBack,
        actions: trailing == null ? const [] : [trailing!],
        child: child,
      );
    }
    final compactBackHeader =
        onBack != null && subtitle == null && subtitleWidget == null;
    // Canvas extends under the status bar; inset content only (R-23).
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: _overlayForSurface(p.pageBackground(context)),
      child: Material(
        color: p.pageBackground(context),
        child: SafeArea(
          bottom: false,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (showHeader && compactHeader)
                Padding(
                  padding: EdgeInsets.fromLTRB(
                    AppSpace.pageXOf(context),
                    8,
                    AppSpace.pageXOf(context),
                    4,
                  ),
                  child: ConstrainedBox(
                    constraints: BoxConstraints(minHeight: touch ? 44 : 36),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.center,
                      children: [
                        Expanded(
                          child: subtitleWidget != null
                              ? DefaultTextStyle.merge(
                                  style: (theme.bodySmall ?? const TextStyle())
                                      .copyWith(
                                        color: p.muted,
                                        height: 1.3,
                                        leadingDistribution:
                                            TextLeadingDistribution.even,
                                      ),
                                  child: subtitleWidget!,
                                )
                              : subtitle != null && subtitle!.isNotEmpty
                              ? Text(
                                  subtitle!,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: (theme.bodySmall ?? const TextStyle())
                                      .copyWith(
                                        color: p.muted,
                                        fontWeight: FontWeight.w500,
                                        height: 1.3,
                                        leadingDistribution:
                                            TextLeadingDistribution.even,
                                      ),
                                )
                              : const SizedBox.shrink(),
                        ),
                        if (trailing != null) ...[
                          const SizedBox(width: AppSpace.xs),
                          IconTheme(
                            data: IconThemeData(color: p.muted, size: 20),
                            child: trailing!,
                          ),
                        ],
                      ],
                    ),
                  ),
                )
              else if (showHeader)
                ConstrainedBox(
                  constraints: const BoxConstraints(
                    minHeight: AppLayout.pageHeaderHeight,
                  ),
                  child: Padding(
                    padding: EdgeInsets.fromLTRB(
                      AppSpace.pageXOf(context),
                      16,
                      AppSpace.pageXOf(context),
                      12,
                    ),
                    child: Row(
                      // Top-align so title baseline is identical with/without trailing;
                      // single-line back headers center vertically against the back button.
                      crossAxisAlignment: compactBackHeader
                          ? CrossAxisAlignment.center
                          : CrossAxisAlignment.start,
                      children: [
                        if (onBack != null) ...[
                          AppIconButton(
                            tooltip: '返回',
                            onPressed: onBack,
                            icon: const Icon(AppIcons.back),
                          ),
                          const SizedBox(width: AppSpace.xs),
                        ],
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(
                                title,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: (theme.titleLarge ?? const TextStyle())
                                    .copyWith(
                                      color: p.ink,
                                      height: 1.2,
                                      leadingDistribution:
                                          TextLeadingDistribution.even,
                                    ),
                              ),
                              if (subtitleWidget != null) ...[
                                const SizedBox(height: 6),
                                DefaultTextStyle.merge(
                                  style: (theme.bodySmall ?? const TextStyle())
                                      .copyWith(
                                        color: p.muted,
                                        height: 1.3,
                                        leadingDistribution:
                                            TextLeadingDistribution.even,
                                      ),
                                  child: subtitleWidget!,
                                ),
                              ] else if (!compactBackHeader) ...[
                                const SizedBox(height: AppSpace.xxs),
                                Text(
                                  subtitle ?? ' ',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: (theme.bodySmall ?? const TextStyle())
                                      .copyWith(
                                        color: p.muted,
                                        height: 1.3,
                                        leadingDistribution:
                                            TextLeadingDistribution.even,
                                      ),
                                ),
                              ],
                            ],
                          ),
                        ),
                        // Fixed trailing slot → title column width identical on every Tab.
                        SizedBox(
                          width: AppLayout.pageHeaderTrailingWidth,
                          height: 36,
                          child: Align(
                            alignment: Alignment.centerRight,
                            child: trailing == null
                                ? const SizedBox.shrink()
                                : IconTheme(
                                    data: IconThemeData(
                                      color: p.muted,
                                      size: 20,
                                    ),
                                    child: trailing!,
                                  ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              Expanded(child: child),
            ],
          ),
        ),
      ),
    );
  }
}

/// Lightweight top-right settings icon button for mobile root tabs.
class AppSettingsActionButton extends StatelessWidget {
  const AppSettingsActionButton({
    super.key,
    required this.onPressed,
    this.hasUpdate = false,
  });

  final VoidCallback onPressed;
  final bool hasUpdate;

  @override
  Widget build(BuildContext context) {
    final p = AppPalette.of(context);
    final icon = Icon(AppIcons.settings, size: 20, color: p.muted);
    return AppIconButton(
      key: const ValueKey('mobile-header-settings'),
      tooltip: hasUpdate ? '设置（有新版本可更新）' : '设置',
      onPressed: onPressed,
      icon: hasUpdate
          ? Badge(
              key: const ValueKey('mobile-header-settings-dot'),
              backgroundColor: p.danger,
              smallSize: 7,
              offset: const Offset(2, -2),
              child: icon,
            )
          : icon,
    );
  }
}

/// Returns true when a provider error represents an unauthenticated state.
bool isLoginRequiredError(Object? error) {
  if (error == null) return false;
  if (error is FormatException) {
    return error.message.contains('请先登录') || error.message.contains('尚未登录');
  }
  final text = error.toString();
  return text.contains('请先登录') || text.contains('尚未登录');
}

class EmptyHint extends StatelessWidget {
  const EmptyHint({
    super.key,
    required this.icon,
    required this.title,
    this.detail,
    this.action,
  });

  final IconData icon;
  final String title;
  final String? detail;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    final p = AppPalette.of(context);
    final touch = AppMobileUi.useTouchChrome(context);
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 56,
              height: 56,
              decoration: BoxDecoration(
                color: p.surfaceHigh,
                shape: BoxShape.circle,
              ),
              child: Icon(icon, color: p.muted, size: 22),
            ),
            const SizedBox(height: AppSpace.md),
            Text(
              title,
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 16,
                fontWeight: touch ? FontWeight.w500 : FontWeight.w600,
                letterSpacing: -0.2,
                height: 1.25,
                color: touch ? p.inkBody : p.ink,
              ),
            ),
            if (detail != null) ...[
              const SizedBox(height: AppSpace.xs),
              Text(
                detail!,
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 13, height: 1.4, color: p.muted),
              ),
            ],
            if (action != null) ...[
              const SizedBox(height: AppSpace.md),
              action!,
            ],
          ],
        ),
      ),
    );
  }
}

class Panel extends StatelessWidget {
  const Panel({
    super.key,
    required this.child,
    this.padding,
    this.outlined = false,
    this.lifted = false,
    this.inset = false,
  });

  final Widget child;
  final EdgeInsetsGeometry? padding;

  /// Content groups use a quiet edge; floating surfaces own their elevation.
  final bool outlined;

  /// One static shadow around a content group, never around each data row.
  final bool lifted;
  final bool inset;

  @override
  Widget build(BuildContext context) {
    final p = AppPalette.of(context);
    final touch = AppMobileUi.useTouchChrome(context);
    final radius = BorderRadius.circular(
      touch ? AppMobileUi.panelRadius : AppRadii.card,
    );
    final highContrast = MediaQuery.highContrastOf(context);
    final borderSide = highContrast
        ? BorderSide(color: p.muted)
        : touch
        ? (p.isDark
              ? BorderSide(color: Colors.white.withValues(alpha: 0.06))
              : BorderSide.none)
        : outlined
        ? BorderSide(color: p.surfaceBorder)
        : BorderSide.none;
    final content = Material(
      color: inset ? p.insetSurface : p.surface,
      elevation: 0,
      shape: RoundedRectangleBorder(borderRadius: radius, side: borderSide),
      clipBehavior: Clip.antiAlias,
      child: Padding(
        padding: padding ?? const EdgeInsets.all(AppSpace.md),
        child: child,
      ),
    );
    if (touch && !inset) {
      return DecoratedBox(
        decoration: BoxDecoration(
          borderRadius: radius,
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: p.isDark ? 0.22 : 0.035),
              blurRadius: p.isDark ? 16 : 14,
              offset: const Offset(0, 3),
            ),
          ],
        ),
        child: content,
      );
    }
    return lifted && !inset
        ? AppGlassSurface(
            blur: 0,
            opacity: 1,
            borderRadius: radius,
            child: content,
          )
        : content;
  }
}
