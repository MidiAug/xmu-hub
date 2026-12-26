part of 'chrome.dart';

/// Secondary touch actions share the same surface, outline and hit target.
abstract final class AppControlStyle {
  static ButtonStyle inlineOutlined(BuildContext context) {
    final touch = AppMobileUi.useTouchChrome(context);
    return OutlinedButton.styleFrom(
      minimumSize: Size(0, touch ? 36 : 32),
      padding: EdgeInsets.symmetric(horizontal: 12, vertical: touch ? 6 : 4),
      tapTargetSize: touch
          ? MaterialTapTargetSize.padded
          : MaterialTapTargetSize.shrinkWrap,
      textStyle: AppTypography.control.copyWith(fontSize: 13),
    );
  }

  static ButtonStyle touchIcon(BuildContext context) {
    final p = AppPalette.of(context);
    return IconButton.styleFrom(
      minimumSize: const Size(AppMobileUi.target, AppMobileUi.target),
      visualDensity: VisualDensity.standard,
      backgroundColor: p.controlSurface,
      foregroundColor: p.ink,
      side: BorderSide(color: p.mobileOutline),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
      padding: const EdgeInsets.all(10),
    );
  }
}

/// Circular tinted icon pill used inside sheet headers (close / back) so the
/// visible circle stays refined while preserving a full 44px touch target.
class AppSheetCircleGlyph extends StatelessWidget {
  const AppSheetCircleGlyph({
    super.key,
    required this.icon,
    this.size,
  });
  final IconData icon;
  final double? size;

  @override
  Widget build(BuildContext context) {
    final touch = AppMobileUi.useTouchChrome(context);
    if (!touch) {
      return Icon(icon, size: size ?? 18);
    }
    final p = AppPalette.of(context);
    return Container(
      width: 32,
      height: 32,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: p.isDark
            ? Colors.white.withValues(alpha: .10)
            : p.ink.withValues(alpha: .06),
      ),
      alignment: Alignment.center,
      child: Icon(
        icon,
        size: size ?? 18,
        color: p.ink,
      ),
    );
  }
}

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
          if (leading != null) ...[
            leading!,
            const SizedBox(width: 6),
          ],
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
          if (actions.isNotEmpty) ...[
            const SizedBox(width: 8),
            ...actions,
          ],
          if (showClose) ...[
            const SizedBox(width: 4),
            AppSheetCloseButton(
              tooltip: closeTooltip,
              onPressed: onClose,
            ),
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
      onPressed: enabled ? onPressed ?? () => Navigator.of(context).pop() : null,
      icon: const AppSheetCircleGlyph(icon: AppIcons.closeStrong),
    );
  }
}

/// Soft stadium control without Material ripple (poll / quick actions).
class AppQuietPill extends StatelessWidget {
  const AppQuietPill({
    super.key,
    required this.child,
    this.onTap,
    this.background,
    this.border = true,
    this.radius = 18,
    this.padding = const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
  });

  final Widget child;
  final VoidCallback? onTap;
  final Color? background;
  final bool border;
  final double radius;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) {
    final p = AppPalette.of(context);
    final enabled = onTap != null;
    final strong = background == p.primary;
    final hover = strong ? p.primaryHover : p.controlHover;
    return ConstrainedBox(
      constraints: BoxConstraints(
        minHeight: AppMobileUi.useTouchChrome(context) ? AppMobileUi.target : 0,
      ),
      child: AppHoverSurface(
        onTap: onTap,
        borderRadius: BorderRadius.circular(radius),
        outlined: border,
        backgroundColor: background ?? p.surfaceHigh,
        hoverColor: hover,
        pressedColor: strong ? p.primaryPressed : p.controlPressed,
        padding: padding,
        child: AnimatedOpacity(
          duration: AppMotion.instant,
          curve: AppMotion.instantCurve,
          opacity: enabled ? 1 : 0.72,
          child: child,
        ),
      ),
    );
  }
}

/// Shared tile interaction with a stable focus outline and surface feedback.
class AppHoverSurface extends StatelessWidget {
  const AppHoverSurface({
    super.key,
    required this.child,
    this.padding,
    this.borderRadius,
    this.onTap,
    this.outlined = true,
    this.quiet = false,
    this.borderColor,
    this.focusable = true,
    this.backgroundColor,
    this.hoverColor,
    this.pressedColor,
  });

  final Widget child;
  final EdgeInsetsGeometry? padding;
  final BorderRadius? borderRadius;
  final VoidCallback? onTap;
  final bool outlined;

  /// Grouped rows keep their surface still; uncolored indicator icons respond.
  /// Embedded controls continue to own their input states.
  final bool quiet;
  final Color? borderColor;
  final bool focusable;
  final Color? backgroundColor;
  final Color? hoverColor, pressedColor;

  @override
  Widget build(BuildContext context) => _AppSurfaceInteraction(
    onTap: onTap,
    focusable: focusable,
    builder: (context, states) => _buildSurface(context, states),
  );

  Widget _buildSurface(BuildContext context, Set<WidgetState> states) {
    final pressed = states.contains(WidgetState.pressed);
    final hovered = states.contains(WidgetState.hovered);
    final focused = states.contains(WidgetState.focused);
    final p = AppPalette.of(context);
    final radius = borderRadius ?? BorderRadius.circular(AppRadii.card);
    final lift = onTap != null && (pressed || hovered || focused);
    final background = backgroundColor ?? p.surface;
    final strong = background == p.primary;
    final hover = hoverColor ?? (strong ? p.primaryHover : p.cardHover);
    final focus = background == p.primary
        ? Theme.of(context).colorScheme.onPrimary
        : p.focus;
    // Transparent black introduces a gray dip while RGB and alpha interpolate.
    // Match the hover hue at zero alpha to preserve the underlying glass.
    final idle = background.a == 0 ? AppPalette.clearOf(hover) : background;
    final animate =
        !MediaQuery.disableAnimationsOf(context) && TickerMode.valuesOf(context).enabled;
    final duration = animate ? AppMotion.fast : Duration.zero;
    final body = AnimatedContainer(
      key: ValueKey(p.isDark),
      duration: duration,
      curve: AppMotion.fastCurve,
      padding: padding,
      decoration: BoxDecoration(
        color: quiet
            ? idle
            : pressed
            ? pressedColor ?? (strong ? p.primaryPressed : p.content)
            : (lift ? hover : idle),
        borderRadius: radius,
        // Keep one border's space in every state so keyboard focus never jumps.
        border: Border.all(
          color: focused && !quiet
              ? focus
              : outlined
              ? (borderColor ?? p.border)
              : AppPalette.clearOf(p.focus),
        ),
      ),
      child: quiet
          ? TweenAnimationBuilder<Color?>(
              key: ValueKey(p.isDark),
              tween: ColorTween(
                end: pressed || focused
                    ? p.primary
                    : hovered && onTap != null
                    ? p.ink
                    : p.muted,
              ),
              duration: duration,
              child: child,
              builder: (context, color, child) => IconTheme.merge(
                data: IconThemeData(size: 18, color: color),
                child: child!,
              ),
            )
          : child,
    );

    return ClipRRect(
      borderRadius: radius,
      child: quiet ? _AppFocusOutline(focused: focused, child: body) : body,
    );
  }
}

/// Draw inside the row, clear of its parent group's clip and dividers.
class _AppFocusOutline extends StatelessWidget {
  const _AppFocusOutline({
    required this.focused,
    required this.child,
    this.inset = 4.5,
    this.radius = AppRadii.control,
  });
  final bool focused;
  final Widget child;
  final double inset, radius;

  @override
  Widget build(BuildContext context) => CustomPaint(
    foregroundPainter: focused
        ? _AppFocusOutlinePainter(AppPalette.of(context).focus, inset, radius)
        : null,
    child: child,
  );
}

class _AppFocusOutlinePainter extends CustomPainter {
  const _AppFocusOutlinePainter(this.color, this.inset, this.radius);
  final Color color;
  final double inset, radius;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        (Offset.zero & size).deflate(inset),
        Radius.circular(radius),
      ),
      Paint()
        ..color = color
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1,
    );
  }

  @override
  bool shouldRepaint(_AppFocusOutlinePainter oldDelegate) =>
      oldDelegate.color != color ||
      oldDelegate.inset != inset ||
      oldDelegate.radius != radius;
}

/// Owns input only. Each surface decides how its states should be painted.
/// No Material ink can leak through a caller's custom surface.
class _AppSurfaceInteraction extends StatefulWidget {
  const _AppSurfaceInteraction({
    required this.onTap,
    required this.builder,
    this.focusNode,
    this.autofocus = false,
    this.pointerAutofocus = false,
    this.focusable = true,
  });
  final VoidCallback? onTap;
  final Widget Function(BuildContext, Set<WidgetState>) builder;
  final FocusNode? focusNode;
  final bool autofocus;
  final bool pointerAutofocus;
  final bool focusable;

  @override
  State<_AppSurfaceInteraction> createState() => _AppSurfaceInteractionState();
}

class _AppSurfaceInteractionState extends State<_AppSurfaceInteraction> {
  bool _hover = false, _pressed = false, _focus = false;
  late bool _pointerFocus = widget.autofocus && widget.pointerAutofocus;
  bool _watchingKeyboard = false;
  final _focusNode = FocusNode();

  @override
  void initState() {
    super.initState();
    if (widget.focusable && _pointerFocus) _watchKeyboard();
  }

  void _watchKeyboard() {
    if (_watchingKeyboard) return;
    _watchingKeyboard = true;
    HardwareKeyboard.instance.addHandler(_onKeyboardInput);
  }

  bool _onKeyboardInput(KeyEvent event) {
    if (!_isNavigationKey(event)) return false;
    _useKeyboardFocus();
    return false;
  }

  bool _isNavigationKey(KeyEvent event) =>
      event is KeyDownEvent &&
      !HardwareKeyboard.instance.isAltPressed &&
      !HardwareKeyboard.instance.isMetaPressed &&
      !HardwareKeyboard.instance.isControlPressed &&
      const [
        LogicalKeyboardKey.tab,
        LogicalKeyboardKey.escape,
        LogicalKeyboardKey.arrowUp,
        LogicalKeyboardKey.arrowDown,
        LogicalKeyboardKey.arrowLeft,
        LogicalKeyboardKey.arrowRight,
        LogicalKeyboardKey.home,
        LogicalKeyboardKey.end,
        LogicalKeyboardKey.pageUp,
        LogicalKeyboardKey.pageDown,
        LogicalKeyboardKey.enter,
        LogicalKeyboardKey.space,
      ].contains(event.logicalKey);

  void _useKeyboardFocus() {
    if (_watchingKeyboard) {
      HardwareKeyboard.instance.removeHandler(_onKeyboardInput);
      _watchingKeyboard = false;
    }
    if (_pointerFocus) setState(() => _pointerFocus = false);
  }

  @override
  void dispose() {
    if (_watchingKeyboard) {
      HardwareKeyboard.instance.removeHandler(_onKeyboardInput);
    }
    _focusNode.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final enabled = widget.onTap != null;
    // Passive settings rows must leave their embedded controls' focus and
    // semantics untouched rather than introduce an inactive action ancestor.
    if (!enabled) return widget.builder(context, const <WidgetState>{});
    final body = widget.builder(context, {
      if (enabled && _hover) WidgetState.hovered,
      if (enabled && _pressed) WidgetState.pressed,
      if (enabled && widget.focusable && _focus && !_pointerFocus)
        WidgetState.focused,
    });
    if (!widget.focusable) {
      return MouseRegion(
        onEnter: (_) => setState(() => _hover = true),
        onExit: (_) => setState(() => _hover = false),
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          excludeFromSemantics: true,
          onTap: widget.onTap,
          onTapDown: (_) => setState(() => _pressed = true),
          onTapUp: (_) => setState(() => _pressed = false),
          onTapCancel: () => setState(() => _pressed = false),
          child: body,
        ),
      );
    }
    return MouseRegion(
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: Focus(
        canRequestFocus: false,
        includeSemantics: false,
        onKeyEvent: (_, event) {
          if (_isNavigationKey(event) && _pointerFocus) {
            _useKeyboardFocus();
          }
          return KeyEventResult.ignored;
        },
        child: Listener(
          onPointerDown: (_) {
            // Desktop traditional highlight mode includes mouse input. Keep
            // actual focus for navigation, but draw its ring only for keys.
            setState(() => _pointerFocus = true);
            _watchKeyboard();
            (widget.focusNode ?? _focusNode).requestFocus();
          },
          child: FocusableActionDetector(
            enabled: enabled,
            focusNode: widget.focusNode ?? _focusNode,
            autofocus: widget.autofocus,
            mouseCursor: WidgetStateMouseCursor.adaptiveClickable,
            // Losing focus to a route or popup doesn't change input modality.
            // A one-shot key observer also catches Tab coming from another
            // control, before this node regains focus.
            onShowFocusHighlight: (value) => setState(() => _focus = value),
            shortcuts: const {
              SingleActivator(LogicalKeyboardKey.enter): ActivateIntent(),
              SingleActivator(LogicalKeyboardKey.space): ActivateIntent(),
            },
            actions: {
              ActivateIntent: CallbackAction<ActivateIntent>(
                onInvoke: (_) {
                  _useKeyboardFocus();
                  widget.onTap?.call();
                  return null;
                },
              ),
            },
            child: Semantics(
              button: enabled ? true : null,
              onTap: widget.onTap,
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                excludeFromSemantics: true,
                onTap: widget.onTap,
                onTapDown: enabled
                    ? (_) => setState(() => _pressed = true)
                    : null,
                onTapUp: enabled
                    ? (_) => setState(() => _pressed = false)
                    : null,
                onTapCancel: enabled
                    ? () => setState(() => _pressed = false)
                    : null,
                child: body,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// A persistent choice in a filter panel; unlike an action, selected state stays visible.
class AppFilterChoice extends StatelessWidget {
  const AppFilterChoice({
    super.key,
    required this.label,
    required this.selected,
    required this.onTap,
    this.compact = false,
  });
  final String label;
  final bool selected;
  final VoidCallback onTap;
  final bool compact;
  @override
  Widget build(BuildContext context) {
    final p = AppPalette.of(context);
    final fill = selected ? p.accentSoft : p.controlSurface;
    return Semantics(
      selected: selected,
      child: _AppSurfaceInteraction(
        onTap: onTap,
        builder: (context, states) {
          final highlighted =
              states.contains(WidgetState.hovered) ||
              states.contains(WidgetState.pressed) ||
              states.contains(WidgetState.focused);
          return AnimatedContainer(
            key: ValueKey(p.isDark),
            duration:
                !MediaQuery.disableAnimationsOf(context) &&
                    TickerMode.valuesOf(context).enabled
                ? AppMotion.fast
                : Duration.zero,
            curve: AppMotion.fastCurve,
            padding: EdgeInsets.symmetric(
              horizontal: 12,
              vertical: compact ? 6 : 12,
            ),
            decoration: BoxDecoration(
              color: highlighted
                  ? Color.alphaBlend(p.hoverOverlay, fill)
                  : fill,
              borderRadius: BorderRadius.circular(AppRadii.control),
              border: Border.all(
                color: states.contains(WidgetState.focused)
                    ? p.focus
                    : selected
                    ? p.accentRim
                    : p.controlRim,
              ),
            ),
            child: ConstrainedBox(
              constraints: BoxConstraints(minHeight: compact ? 18 : 20),
              child: Center(
                child: Text(
                  label,
                  style: AppTypography.body.copyWith(
                    fontSize: compact
                        ? 13
                        : AppDensity.isTouch(context)
                        ? 16
                        : 14,
                    color: selected && !highlighted ? p.primary : p.ink,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}

/// One selectable filter option in [AppFilterBar].
class AppFilterItem<T> {
  const AppFilterItem({
    required this.value,
    required this.label,
    this.count,
    this.key,
  });

  final T value;
  final String label;
  final int? count;
  final Key? key;
}

/// Lightweight intrinsic-width filter pill bar without an enclosing track.
///
/// Renders selectable status/category pills using the same state grammar as
/// [AppFilterChoice] (selected: [AppPalette.accentSoft] + [AppPalette.accentRim]
/// + [AppPalette.primary] w600; unselected: [AppPalette.controlSurface] +
/// [AppPalette.controlRim] with hover/press feedback).
class AppFilterBar<T> extends StatelessWidget {
  const AppFilterBar({
    super.key,
    required this.items,
    required this.value,
    required this.onChanged,
    this.scrollable = true,
  });

  final List<AppFilterItem<T>> items;
  final T value;
  final ValueChanged<T> onChanged;
  final bool scrollable;

  @override
  Widget build(BuildContext context) {
    final touch = AppMobileUi.useTouchChrome(context);
    final pills = [
      for (final item in items)
        _AppFilterPill(
          key: item.key,
          label: item.label,
          count: item.count,
          selected: item.value == value,
          touch: touch,
          onTap: () {
            if (item.value != value) onChanged(item.value);
          },
        ),
    ];

    if (!scrollable) {
      return Wrap(
        spacing: AppSpace.xs,
        runSpacing: AppSpace.xs,
        children: pills,
      );
    }

    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (var i = 0; i < pills.length; i++) ...[
            if (i > 0) const SizedBox(width: AppSpace.xs),
            pills[i],
          ],
        ],
      ),
    );
  }
}

class _AppFilterPill extends StatelessWidget {
  const _AppFilterPill({
    super.key,
    required this.label,
    required this.count,
    required this.selected,
    required this.touch,
    required this.onTap,
  });

  final String label;
  final int? count;
  final bool selected;
  final bool touch;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final p = AppPalette.of(context);
    final fill = selected ? p.accentSoft : p.controlSurface;
    final minHeight = touch ? 36.0 : 30.0;

    return Semantics(
      button: true,
      selected: selected,
      inMutuallyExclusiveGroup: true,
      child: _AppSurfaceInteraction(
        onTap: onTap,
        builder: (context, states) {
          final hovered = states.contains(WidgetState.hovered);
          final pressed = states.contains(WidgetState.pressed);
          final focused = states.contains(WidgetState.focused);
          final highlighted = hovered || pressed || focused;
          final labelColor = selected
              ? p.primary
              : (hovered || pressed)
              ? p.ink
              : p.muted;
          final countColor = selected ? p.primary : p.muted;

          return AnimatedContainer(
            key: ValueKey(p.isDark),
            duration:
                !MediaQuery.disableAnimationsOf(context) &&
                    TickerMode.valuesOf(context).enabled
                ? AppMotion.fast
                : Duration.zero,
            curve: AppMotion.fastCurve,
            constraints: BoxConstraints(minHeight: minHeight),
            padding: EdgeInsets.symmetric(
              horizontal: touch ? 12 : 10,
              vertical: touch ? 6 : 4,
            ),
            decoration: BoxDecoration(
              color: highlighted
                  ? Color.alphaBlend(p.hoverOverlay, fill)
                  : fill,
              borderRadius: BorderRadius.circular(AppRadii.pill),
              border: Border.all(
                color: focused
                    ? p.focus
                    : selected
                    ? p.accentRim
                    : p.controlRim,
              ),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  label,
                  maxLines: 1,
                  style: AppTypography.body.copyWith(
                    fontSize: 13,
                    color: labelColor,
                    fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
                  ),
                ),
                if (count != null) ...[
                  const SizedBox(width: 6),
                  Text(
                    '$count',
                    maxLines: 1,
                    style: AppTypography.body.copyWith(
                      fontSize: 12,
                      color: countColor,
                      fontWeight: FontWeight.w600,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                ],
              ],
            ),
          );
        },
      ),
    );
  }
}
