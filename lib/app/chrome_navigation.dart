part of 'shell_chrome.dart';

/// Navigation is deliberately quiet; no second brand block above the destinations.
class AppSidebar extends StatelessWidget {
  const AppSidebar({
    super.key,
    required this.current,
    required this.onSelect,
    this.onSearch,
    this.userLabel,
    this.accountControl,
    this.hasUpdate = false,
    this.hasPendingPlace = false,
    this.hasCampusAlert = false,
  });
  final AppDestination current;
  final ValueChanged<AppDestination> onSelect;
  final VoidCallback? onSearch;
  final String? userLabel;
  final Widget? accountControl;
  final bool hasUpdate;
  final bool hasPendingPlace;
  final bool hasCampusAlert;
  @override
  Widget build(BuildContext context) {
    final p = AppPalette.of(context);
    return SizedBox(
      width: AppLayout.sidebarWidthOf(context),
      child: DecoratedBox(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: p.isDark
                ? const [Color(0xFF141D2F), Color(0xFF0E1523)]
                : const [Color(0xFFF3F7FD), Color(0xFFE8EEF8)],
          ),
          border: Border(
            right: BorderSide(
              color: p.isDark
                  ? Colors.white.withValues(alpha: 0.09)
                  : const Color(0xFFD5DFEE),
            ),
          ),
        ),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(10, AppSpace.xs, 10, 14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (onSearch != null) ...[
                _DesktopSearchButton(onTap: onSearch!),
                const SizedBox(height: 10),
              ],
              for (final d in desktopDestinations.where(
                (d) => d != AppDestination.settings,
              ))
                _DesktopNavItem(
                  destination: d,
                  hasPendingPlace:
                      hasPendingPlace && d == AppDestination.study,
                  hasCampusAlert:
                      hasCampusAlert && d == AppDestination.campus,
                  selected: d == current,
                  onTap: () => onSelect(d),
                ),
              const Spacer(),
              Divider(color: p.divider, height: 16),
              _DesktopNavItem(
                destination: AppDestination.settings,
                selected: current == AppDestination.settings,
                hasUpdate: hasUpdate,
                onTap: () => onSelect(AppDestination.settings),
              ),
              const SizedBox(height: 2),
              accountControl ??
                  Row(
                    children: [
                      Icon(
                        Icons.account_circle_outlined,
                        color: p.muted,
                        size: 24,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          userLabel ?? '未登录',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ],
                  ),
            ],
          ),
        ),
      ),
    );
  }
}

class _DesktopSearchButton extends StatelessWidget {
  const _DesktopSearchButton({required this.onTap});
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final p = AppPalette.of(context);
    final baseFill = p.isDark
        ? Colors.white.withValues(alpha: .06)
        : Colors.black.withValues(alpha: .04);
    final hoverFill = p.isDark
        ? Colors.white.withValues(alpha: .09)
        : Colors.black.withValues(alpha: .065);
    final pressFill = p.isDark
        ? Colors.white.withValues(alpha: .12)
        : Colors.black.withValues(alpha: .09);
    return Tooltip(
      message: '快速搜索工具、指南与课程 (Ctrl+K)',
      child: SizedBox(
        height: 34,
        child: TextButton(
          key: const ValueKey('desktop-sidebar-search'),
          onPressed: onTap,
          style: TextButton.styleFrom(
            alignment: Alignment.centerLeft,
            foregroundColor: p.muted,
            padding: const EdgeInsets.symmetric(horizontal: 12),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(AppRadii.nav),
            ),
          ).copyWith(
            animationDuration: Duration.zero,
            backgroundColor: WidgetStateProperty.resolveWith((states) {
              if (states.contains(WidgetState.pressed)) return pressFill;
              if (states.contains(WidgetState.hovered)) return hoverFill;
              return baseFill;
            }),
            overlayColor: const WidgetStatePropertyAll(Colors.transparent),
            side: WidgetStateProperty.resolveWith(
              (states) => BorderSide(
                color: states.contains(WidgetState.focused)
                    ? p.focus
                    : AppPalette.clearOf(p.focus),
              ),
            ),
          ),
          child: Row(
            children: [
              Icon(AppIcons.search, size: 15, color: p.muted),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  '搜索',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 13, color: p.muted),
                ),
              ),
              Text(
                'Ctrl+K',
                style: TextStyle(
                  fontSize: 10.5,
                  color: p.subtle,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _DesktopNavItem extends StatelessWidget {
  const _DesktopNavItem({
    required this.destination,
    required this.selected,
    required this.onTap,
    this.hasUpdate = false,
    this.hasPendingPlace = false,
    this.hasCampusAlert = false,
  });
  final AppDestination destination;
  final bool selected, hasUpdate, hasPendingPlace, hasCampusAlert;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final p = AppPalette.of(context);
    final highContrast = MediaQuery.highContrastOf(context);
    final selectedSurface = p.isDark ? p.selected : p.surface;
    final hint = hasPendingPlace
        ? '有上课地点未定位，请在地图上标记'
        : hasCampusAlert
        ? '电费或校园卡余额偏低'
        : hasUpdate
        ? '有新版本可更新'
        : '';
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Semantics(
        selected: selected,
        button: true,
        child: Tooltip(
          message: hint,
          child: SizedBox(
            height: 40,
            child: DecoratedBox(
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(AppRadii.nav),
                color: selected ? selectedSurface : null,
                border: selected && !highContrast
                    ? Border.all(color: p.surfaceBorder)
                    : null,
                boxShadow: selected && !highContrast
                    ? [
                        BoxShadow(
                          color: Colors.black.withValues(
                            alpha: p.isDark ? .22 : .055,
                          ),
                          blurRadius: 4,
                          offset: const Offset(0, 1.5),
                        ),
                        BoxShadow(
                          color: Colors.black.withValues(
                            alpha: p.isDark ? .12 : .03,
                          ),
                          blurRadius: 1,
                          offset: const Offset(0, 0.5),
                        ),
                      ]
                    : null,
              ),
              child: TextButton(
                onPressed: onTap,
                style:
                    TextButton.styleFrom(
                      alignment: Alignment.centerLeft,
                      foregroundColor: p.ink,
                      padding: const EdgeInsets.symmetric(horizontal: 14),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(AppRadii.nav),
                      ),
                    ).copyWith(
                      // A destination change is immediate; interpolating the
                      // persistent surface makes an accepted click look delayed.
                      animationDuration: Duration.zero,
                      // Persistent selection is the surface itself, not an overlay that
                      // transient button feedback can obscure.
                      backgroundColor: WidgetStateProperty.resolveWith((
                        states,
                      ) {
                        if (selected) {
                          return highContrast
                              ? selectedSurface
                              : AppPalette.clearOf(selectedSurface);
                        }
                        if (states.contains(WidgetState.pressed)) {
                          return p.navigationPressed;
                        }
                        if (states.contains(WidgetState.hovered)) {
                          return p.navigationHover;
                        }
                        return AppPalette.clearOf(p.sidebar);
                      }),
                      overlayColor: const WidgetStatePropertyAll(
                        Colors.transparent,
                      ),
                      side: WidgetStateProperty.resolveWith(
                        (states) => BorderSide(
                          color: states.contains(WidgetState.focused)
                              ? p.focus
                              : AppPalette.clearOf(p.focus),
                        ),
                      ),
                    ),
                child: Row(
                  children: [
                    _NavigationIcon(
                      icon: selected
                          ? destination.selectedIcon
                          : destination.icon,
                      size: 22,
                      color: selected ? p.navigationAccent : p.muted,
                      hasUpdate: false,
                      hint: hint,
                      dotSize: 4,
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Text(
                        destination.desktopLabel,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 14,
                          fontWeight: selected
                              ? FontWeight.w600
                              : FontWeight.w400,
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    SizedBox(
                      width: 7,
                      height: 7,
                      child: hasUpdate || hasPendingPlace || hasCampusAlert
                          ? Container(
                              key: ValueKey('desktop-notice-${destination.id}'),
                              decoration: BoxDecoration(
                                color: hasCampusAlert ? p.warning : p.primary,
                                shape: BoxShape.circle,
                              ),
                            )
                          : null,
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class AppMobileNav extends StatelessWidget {
  const AppMobileNav({
    super.key,
    required this.current,
    required this.onSelect,
    this.hasUpdate = false,
    this.hasPendingPlace = false,
    this.hasCampusAlert = false,
    this.homeworkCount = 0,
    this.onSearch,
  });

  final AppDestination current;
  final ValueChanged<AppDestination> onSelect;
  final bool hasUpdate;
  final bool hasPendingPlace;
  final bool hasCampusAlert;
  final int homeworkCount;
  final VoidCallback? onSearch;

  @override
  Widget build(BuildContext context) {
    final p = AppPalette.of(context);
    final highContrast = MediaQuery.highContrastOf(context);
    final bottom = AppDensity.mobileNavBottomInset(context);
    Widget glass(Widget child, BorderRadius radius) => AppGlassSurface(
      blur: 12,
      opacity: p.isDark ? .76 : .82,
      liquidGlass: true,
      borderRadius: radius,
      child: child,
    );
    return DecoratedBox(
      decoration: BoxDecoration(
        color: highContrast ? p.mobileCanvas : null,
        gradient: highContrast
            ? null
            : LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                stops: const [0.0, 0.28, 0.68, 1.0],
                colors: [
                  p.mobileCanvas.withValues(alpha: 0.0),
                  p.mobileCanvas.withValues(alpha: p.isDark ? 0.56 : 0.52),
                  p.mobileCanvas.withValues(alpha: p.isDark ? 0.90 : 0.88),
                  p.mobileCanvas.withValues(alpha: p.isDark ? 0.97 : 0.96),
                ],
              ),
      ),
      child: Padding(
        padding: EdgeInsets.fromLTRB(14, 18, 14, bottom + 8),
        child: SizedBox(
          height: 64,
          child: Row(
            children: [
              Expanded(
                child: glass(
                  LayoutBuilder(
                    builder: (context, bounds) {
                      final slot = bounds.maxWidth / mobileDestinations.length;
                      final inset = slot < 64 ? 3.0 : 5.0;
                      final highlightHeight = bounds.maxHeight - inset * 2;
                      final index = mobileDestinations.indexOf(current);
                      return Stack(
                        fit: StackFit.expand,
                        children: [
                          if (index >= 0)
                            AnimatedPositionedDirectional(
                              duration: MediaQuery.disableAnimationsOf(context)
                                  ? Duration.zero
                                  : AppMotion.spring,
                              curve: AppMotion.springCurve,
                              start: slot * index + inset,
                              top: inset,
                              width: slot - inset * 2,
                              height: highlightHeight,
                              child: IgnorePointer(
                                child: DecoratedBox(
                                  key: const ValueKey('mobile-nav-highlight'),
                                  decoration: BoxDecoration(
                                    color: highContrast
                                        ? p.accentSoft
                                        : p.isDark
                                        ? Colors.white.withValues(alpha: .15)
                                        : const Color(0xFFE6EAF2),
                                    borderRadius: BorderRadius.circular(
                                      highlightHeight / 2,
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          Row(
                            children: [
                              for (final d in mobileDestinations)
                                Expanded(
                                  child: _MobileItem(
                                    destination: d,
                                    selected: d == current,
                                    onTap: () => onSelect(d),
                                    hasUpdate:
                                        hasUpdate &&
                                        d == AppDestination.settings,
                                    hasPendingPlace:
                                        hasPendingPlace &&
                                        d == AppDestination.study,
                                    hasCampusAlert:
                                        hasCampusAlert &&
                                        d == AppDestination.campus,
                                    count: d == AppDestination.study
                                        ? homeworkCount
                                        : 0,
                                    floating: true,
                                  ),
                                ),
                            ],
                          ),
                        ],
                      );
                    },
                  ),
                  BorderRadius.circular(32),
                ),
              ),
              const SizedBox(width: 10),
              glass(
                SizedBox(
                  width: 60,
                  height: 60,
                  child: AppIconButton(
                    key: const ValueKey('global-search-button'),
                    tooltip: '搜索',
                    extent: 60,
                    onPressed: onSearch,
                    icon: Icon(AppIcons.search, size: 25, color: p.ink),
                  ),
                ),
                BorderRadius.circular(30),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _MobileItem extends StatefulWidget {
  const _MobileItem({
    required this.destination,
    required this.selected,
    required this.onTap,
    required this.hasUpdate,
    required this.hasPendingPlace,
    this.hasCampusAlert = false,
    this.count = 0,
    this.floating = false,
  });

  final AppDestination destination;
  final bool selected;
  final VoidCallback onTap;
  final bool hasUpdate;
  final bool hasPendingPlace;
  final bool hasCampusAlert;
  final int count;
  final bool floating;

  @override
  State<_MobileItem> createState() => _MobileItemState();
}

class _MobileItemState extends State<_MobileItem> {
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    final p = AppPalette.of(context);
    final selected = widget.selected;
    final inactiveColor = p.isDark
        ? const Color(0xFF9EA7B8)
        : const Color(0xFF3E4552);
    final color = selected ? p.primary : inactiveColor;
    final icon = _NavigationIcon(
      icon: widget.destination == AppDestination.settings
          ? AppIcons.personSelected
          : widget.destination.selectedIcon,
      size: 25,
      color: color,
      hasUpdate:
          widget.hasUpdate || widget.hasPendingPlace || widget.hasCampusAlert,
      badgeColor: widget.hasCampusAlert ? p.warning : p.primary,
      hint: widget.hasPendingPlace
          ? '有上课地点未定位，请在地图上标记'
          : widget.hasCampusAlert
          ? '电费或校园卡余额偏低'
          : '有新版本可更新',
      dotSize: 8,
    );
    return Semantics(
      selected: selected,
      button: true,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTapDown: (_) => setState(() => _pressed = true),
        onTapUp: (_) => setState(() => _pressed = false),
        onTapCancel: () => setState(() => _pressed = false),
        onTap: widget.onTap,
        child: AnimatedScale(
          duration: MediaQuery.disableAnimationsOf(context)
              ? Duration.zero
              : AppMotion.instant,
          curve: AppMotion.snappyCurve,
          scale: _pressed ? .93 : 1,
          child: AnimatedOpacity(
            duration: MediaQuery.disableAnimationsOf(context)
                ? Duration.zero
                : AppMotion.instant,
            curve: AppMotion.instantCurve,
            opacity: _pressed ? .8 : 1,
            child: Padding(
              padding: widget.floating
                  ? const EdgeInsets.symmetric(horizontal: 3, vertical: 5)
                  : EdgeInsets.zero,
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                if (widget.count > 0)
                  Badge(
                    key: const ValueKey('mobile-nav-count'),
                    offset: const Offset(9, -5),
                    isLabelVisible: widget.count > 0,
                    label: Text(widget.count > 99 ? '99+' : '${widget.count}'),
                    backgroundColor: p.danger,
                    textColor: p.isDark ? p.canvas : Colors.white,
                    child: icon,
                  )
                else
                  icon,
                const SizedBox(height: 2),
                Text(
                  widget.destination.label,
                  style: TextStyle(
                    fontSize: 11,
                    color: color,
                    fontWeight: selected ? FontWeight.w500 : FontWeight.w400,
                  ),
                ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// A compact settings hint that preserves the icon's layout and hit target.
class _NavigationIcon extends StatelessWidget {
  const _NavigationIcon({
    required this.icon,
    required this.size,
    required this.color,
    required this.hasUpdate,
    required this.dotSize,
    this.badgeColor,
    this.hint = '有新版本可更新',
  });

  final String hint;
  final double dotSize;
  final IconData icon;
  final double size;
  final Color color;
  final bool hasUpdate;
  final Color? badgeColor;

  @override
  Widget build(BuildContext context) {
    final child = Icon(icon, size: size, color: color);
    if (!hasUpdate) return child;
    return Tooltip(
      message: hint,
      child: Badge(
        backgroundColor: badgeColor ?? AppPalette.of(context).danger,
        smallSize: dotSize,
        offset: const Offset(6, -3),
        child: child,
      ),
    );
  }
}
