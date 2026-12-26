import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:xmu_hub/core/theme/app_tokens.dart';

import 'app_icon_button.dart';
import 'chrome_base.dart';
import 'desktop/desktop_page.dart';

/// Unified header for bottom sheets and adaptive modals:
/// left-aligned title (17px w600) + optional subtitle, optional circular
/// leading back button for sub-views, and right-aligned [AppSheetCloseButton]
/// whose 32px circular fill aligns flush with 20px-inset content below.
class AppSheetHeader extends StatelessWidget {
  const AppSheetHeader({
    super.key,
    required this.title,
    this.subtitle,
    this.leading,
    this.actions = const [],
    this.showClose = true,
    this.closeTooltip = '关闭',
    this.onClose,
    this.selectableTitle = false,
    this.maxTitleLines = 1,
    this.padding,
  });

  final String title;
  final String? subtitle;
  final Widget? leading;
  final List<Widget> actions;
  final bool showClose;
  final String closeTooltip;
  final VoidCallback? onClose;
  final bool selectableTitle;
  final int maxTitleLines;
  final EdgeInsetsGeometry? padding;

  @override
  Widget build(BuildContext context) {
    final p = AppPalette.of(context);
    final touch = AppMobileUi.useTouchChrome(context);
    final titleStyle = AppTypography.sheetTitle.copyWith(color: p.ink);
    final resolvedPadding =
        padding ??
        EdgeInsets.fromLTRB(
          leading != null ? (touch ? 14 : 16) : 20,
          touch ? 14 : 16,
          showClose ? (touch ? 14 : 16) : 20,
          10,
        );
    final titleWidget = selectableTitle
        ? SelectableText(title, style: titleStyle)
        : Text(
            title,
            maxLines: maxTitleLines,
            overflow: TextOverflow.ellipsis,
            style: titleStyle,
          );
    return Padding(
      padding: resolvedPadding,
      child: Row(
        crossAxisAlignment: maxTitleLines > 1 || selectableTitle
            ? CrossAxisAlignment.start
            : CrossAxisAlignment.center,
        children: [
          if (leading != null) ...[leading!, const SizedBox(width: 6)],
          Expanded(
            child: Padding(
              padding: EdgeInsets.only(
                top: (maxTitleLines > 1 || selectableTitle)
                    ? (touch ? 6 : 3)
                    : 0,
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  titleWidget,
                  if (subtitle != null && subtitle!.isNotEmpty) ...[
                    const SizedBox(height: 2),
                    Text(
                      subtitle!,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppTypography.control.copyWith(
                        fontWeight: FontWeight.w400,
                        color: p.muted,
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
          if (actions.isNotEmpty) ...[const SizedBox(width: 8), ...actions],
          if (showClose) ...[
            const SizedBox(width: 4),
            AppSheetCloseButton(tooltip: closeTooltip, onPressed: onClose),
          ],
        ],
      ),
    );
  }
}

/// Strong, consistently aligned dismissal action with a full touch target.
class AppSheetCloseButton extends StatelessWidget {
  const AppSheetCloseButton({
    super.key,
    this.tooltip = '关闭',
    this.alignWithTitle = false,
    this.onPressed,
    this.enabled = true,
  });
  final String tooltip;
  final bool alignWithTitle;
  final VoidCallback? onPressed;
  final bool enabled;
  @override
  Widget build(BuildContext context) {
    final touch = AppMobileUi.useTouchChrome(context);
    return AppIconButton(
      tooltip: tooltip,
      padding: EdgeInsets.zero,
      extent: touch ? 44 : 34,
      onPressed: enabled
          ? onPressed ?? () => Navigator.of(context).pop()
          : null,
      icon: const AppSheetCircleGlyph(icon: AppIcons.closeStrong),
    );
  }
}

/// Header refresh control — spins while [onRefresh] runs; list stays put.
class AppRefreshButton extends StatefulWidget {
  const AppRefreshButton({
    super.key,
    required this.onRefresh,
    this.color,
    this.iconSize,
    this.tooltip = '刷新',
    this.visualDensity,
    this.extent,
    this.busy = false,
  });

  final Future<void> Function() onRefresh;
  final Color? color;
  final double? iconSize;
  final String tooltip;
  final VisualDensity? visualDensity;
  final double? extent;

  /// Shared request state, including requests started by another control.
  final bool busy;

  @override
  State<AppRefreshButton> createState() => _AppRefreshButtonState();
}

class _AppRefreshButtonState extends State<AppRefreshButton>
    with SingleTickerProviderStateMixin {
  late final AnimationController _spin;
  var _busy = false;

  @override
  void initState() {
    super.initState();
    _spin = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 800),
    );
    if (widget.busy) _spin.repeat();
  }

  @override
  void didUpdateWidget(AppRefreshButton oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.busy == widget.busy) return;
    if (_busy || widget.busy) {
      _spin.repeat();
    } else {
      _spin
        ..stop()
        ..value = 0;
    }
  }

  @override
  void dispose() {
    _spin.dispose();
    super.dispose();
  }

  Future<void> _handle() async {
    if (_busy || widget.busy) return;
    setState(() => _busy = true);
    _spin.repeat();
    try {
      await widget.onRefresh();
    } finally {
      if (mounted) {
        setState(() => _busy = false);
        if (!widget.busy) {
          _spin
            ..stop()
            ..value = 0;
        }
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = AppPalette.of(context);
    return AppIconButton(
      tooltip: widget.tooltip,
      extent: widget.extent ?? (AppMobileUi.useTouchChrome(context) ? 44 : 34),
      visualDensity: widget.visualDensity,
      onPressed: _busy || widget.busy ? null : _handle,
      icon: RotationTransition(
        turns: _spin,
        child: SizedBox.square(
          dimension: widget.iconSize ?? 18,
          child: Center(
            child: Icon(
              AppIcons.refresh,
              color: widget.color ?? p.muted,
              size: widget.iconSize ?? 18,
            ),
          ),
        ),
      ),
    );
  }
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
    if (!touch) {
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
      value: overlayForSurface(p.pageBackground(context)),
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

SystemUiOverlayStyle overlayForSurface(Color surface) =>
    (ThemeData.estimateBrightnessForColor(surface) == Brightness.dark
            ? SystemUiOverlayStyle.light
            : SystemUiOverlayStyle.dark)
        .copyWith(
          statusBarColor: Colors.transparent,
          systemStatusBarContrastEnforced: false,
          systemNavigationBarColor: Colors.transparent,
          systemNavigationBarContrastEnforced: false,
          systemNavigationBarIconBrightness:
              ThemeData.estimateBrightnessForColor(surface) == Brightness.dark
              ? Brightness.light
              : Brightness.dark,
        );
