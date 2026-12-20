import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:xmu_hub/app/chrome.dart';
import 'package:xmu_hub/core/theme/app_tokens.dart';

/// One tab option in [AppTabBar] (borderless underline tab strip).
class AppTabBarItem<T> {
  const AppTabBarItem({
    required this.value,
    required this.label,
    this.icon,
    this.badge,
    this.key,
  });

  final T value;
  final String label;
  final IconData? icon;
  final int? badge;
  final Key? key;
}

/// Backwards-compatible alias for hub section tab items.
typedef AppHubSectionTab<T> = AppTabBarItem<T>;

/// Borderless text-first underline tab bar (Fluent Pivot / Linear style).
///
/// Use [AppTabBar.page] for full-bleed sticky top strips aligned to
/// [AppPageViewport], or [AppTabBar.inline] for flush in-page / card-level
/// section switching.
class AppTabBar<T> extends StatefulWidget {
  const AppTabBar.page({
    super.key,
    required this.value,
    required this.items,
    required this.onChanged,
    this.trailing,
    this.maxWidth = AppLayout.workspaceMaxWidth,
  }) : _isPage = true;

  const AppTabBar.inline({
    super.key,
    required this.value,
    required this.items,
    required this.onChanged,
    this.trailing,
  }) : _isPage = false,
       maxWidth = null;

  final T value;
  final List<AppTabBarItem<T>> items;
  final ValueChanged<T> onChanged;
  final Widget? trailing;
  final double? maxWidth;
  final bool _isPage;

  @override
  State<AppTabBar<T>> createState() => _AppTabBarState<T>();
}

class _AppTabBarState<T> extends State<AppTabBar<T>> {
  final _nodes = <FocusNode>[];
  final _itemKeys = <GlobalKey>[];
  final _stackKey = GlobalKey();
  double? _indicatorLeft;
  double? _indicatorWidth;
  bool _measureScheduled = false;

  void _syncItems() {
    while (_nodes.length < widget.items.length) {
      _nodes.add(FocusNode());
    }
    while (_nodes.length > widget.items.length) {
      _nodes.removeLast().dispose();
    }
    while (_itemKeys.length < widget.items.length) {
      _itemKeys.add(GlobalKey());
    }
    while (_itemKeys.length > widget.items.length) {
      _itemKeys.removeLast();
    }
  }

  void _scheduleMeasure() {
    if (_measureScheduled) return;
    _measureScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _measureScheduled = false;
      if (!mounted) return;
      _measureIndicator();
    });
  }

  void _measureIndicator() {
    final selectedIndex = widget.items.indexWhere(
      (item) => item.value == widget.value,
    );
    if (selectedIndex < 0 || selectedIndex >= _itemKeys.length) {
      if (_indicatorLeft != null || _indicatorWidth != null) {
        setState(() {
          _indicatorLeft = null;
          _indicatorWidth = null;
        });
      }
      return;
    }
    final stackBox =
        _stackKey.currentContext?.findRenderObject() as RenderBox?;
    final itemBox =
        _itemKeys[selectedIndex].currentContext?.findRenderObject()
            as RenderBox?;
    if (stackBox == null ||
        itemBox == null ||
        !stackBox.hasSize ||
        !itemBox.hasSize) {
      return;
    }
    final offset = itemBox.localToGlobal(Offset.zero, ancestor: stackBox);
    final left = offset.dx;
    final width = itemBox.size.width;
    if (_indicatorLeft != left || _indicatorWidth != width) {
      setState(() {
        _indicatorLeft = left;
        _indicatorWidth = width;
      });
    }
  }

  @override
  void initState() {
    super.initState();
    _syncItems();
    _scheduleMeasure();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _scheduleMeasure();
  }

  @override
  void didUpdateWidget(covariant AppTabBar<T> oldWidget) {
    super.didUpdateWidget(oldWidget);
    _syncItems();
    _scheduleMeasure();
  }

  @override
  void dispose() {
    for (final node in _nodes) {
      node.dispose();
    }
    super.dispose();
  }

  KeyEventResult _handleKey(FocusNode node, KeyEvent event) {
    if (event is! KeyDownEvent || widget.items.isEmpty) {
      return KeyEventResult.ignored;
    }
    final key = event.logicalKey;
    final focused = _nodes.indexWhere((n) => n.hasFocus);
    if (focused < 0) return KeyEventResult.ignored;
    final rtl = Directionality.of(context) == TextDirection.rtl;
    final int next;
    if (key == LogicalKeyboardKey.arrowRight) {
      next = (focused + (rtl ? -1 : 1)) % _nodes.length;
    } else if (key == LogicalKeyboardKey.arrowLeft) {
      next = (focused + (rtl ? 1 : -1)) % _nodes.length;
    } else if (key == LogicalKeyboardKey.home) {
      next = 0;
    } else if (key == LogicalKeyboardKey.end) {
      next = _nodes.length - 1;
    } else {
      return KeyEventResult.ignored;
    }
    _nodes[next].requestFocus();
    final target = widget.items[next].value;
    if (target != widget.value) {
      widget.onChanged(target);
    }
    return KeyEventResult.handled;
  }

  @override
  Widget build(BuildContext context) {
    final p = AppPalette.of(context);
    final touch = AppMobileUi.useTouchChrome(context);
    final gap = touch ? AppSpace.md : AppSpace.lg;
    final disableAnimations = MediaQuery.disableAnimationsOf(context);
    final hasMeasured = _indicatorLeft != null && _indicatorWidth != null;

    final strip = Row(
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        Expanded(
          child: Focus(
            canRequestFocus: false,
            includeSemantics: false,
            onKeyEvent: _handleKey,
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: NotificationListener<SizeChangedLayoutNotification>(
                onNotification: (_) {
                  _scheduleMeasure();
                  return false;
                },
                child: SizeChangedLayoutNotifier(
                  child: Stack(
                    key: _stackKey,
                    children: [
                      Row(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: [
                          for (var i = 0; i < widget.items.length; i++) ...[
                            if (i > 0) SizedBox(width: gap),
                            KeyedSubtree(
                              key: _itemKeys[i],
                              child: _HubUnderlineTab(
                                key: widget.items[i].key,
                                focusNode: _nodes[i],
                                label: widget.items[i].label,
                                icon: widget.items[i].icon,
                                badge: widget.items[i].badge,
                                selected:
                                    widget.items[i].value == widget.value,
                                showFallbackIndicator: !hasMeasured,
                                touch: touch,
                                onTap: () {
                                  final target = widget.items[i].value;
                                  if (target != widget.value) {
                                    widget.onChanged(target);
                                  }
                                },
                              ),
                            ),
                          ],
                        ],
                      ),
                      if (hasMeasured)
                        AnimatedPositioned(
                          duration: disableAnimations
                              ? Duration.zero
                              : AppMotion.tabSwitch,
                          curve: AppMotion.springCurve,
                          left: _indicatorLeft!,
                          width: _indicatorWidth!,
                          bottom: 0,
                          height: 2,
                          child: IgnorePointer(
                            child: DecoratedBox(
                              decoration: BoxDecoration(
                                color: p.primary,
                                borderRadius: const BorderRadius.vertical(
                                  top: Radius.circular(1),
                                ),
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
        if (widget.trailing != null) ...[
          const SizedBox(width: AppSpace.md),
          Padding(
            padding: const EdgeInsets.only(bottom: 6),
            child: widget.trailing!,
          ),
        ],
      ],
    );

    if (!widget._isPage) {
      return DecoratedBox(
        decoration: BoxDecoration(
          border: Border(bottom: BorderSide(color: p.divider)),
        ),
        child: strip,
      );
    }

    final padX = AppSpace.pageXOf(context);
    return ColoredBox(
      color: p.pageBackground(context),
      child: DecoratedBox(
        decoration: BoxDecoration(
          border: Border(bottom: BorderSide(color: p.divider)),
        ),
        child: AppPageViewport(
          maxWidth: widget.maxWidth ?? AppLayout.workspaceMaxWidth,
          builder: (context, insets) => Padding(
            padding: EdgeInsets.only(
              left: insets.left + padX,
              right: insets.right + padX,
            ),
            child: strip,
          ),
        ),
      ),
    );
  }
}

/// Shared top section switcher for unified cross-platform capability hubs.
/// Uses a lightweight underline tab strip (Fluent Pivot / Linear style) so it
/// stays visually distinct from in-page pill [AppSegmentedControl] filters.
class AppHubSectionTabs<T> extends StatelessWidget {
  const AppHubSectionTabs({
    super.key,
    required this.value,
    required this.segments,
    required this.onChanged,
    this.trailing,
  });

  final T value;
  final List<AppSegment<T>> segments;
  final ValueChanged<T> onChanged;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) => AppTabBar<T>.page(
    value: value,
    items: [
      for (final s in segments)
        AppTabBarItem<T>(value: s.value, label: s.label, icon: s.icon),
    ],
    onChanged: onChanged,
    trailing: trailing,
  );
}

class _HubUnderlineTab extends StatefulWidget {
  const _HubUnderlineTab({
    super.key,
    required this.focusNode,
    required this.label,
    required this.selected,
    required this.showFallbackIndicator,
    required this.touch,
    required this.onTap,
    this.icon,
    this.badge,
  });

  final FocusNode focusNode;
  final String label;
  final IconData? icon;
  final int? badge;
  final bool selected;
  final bool showFallbackIndicator;
  final bool touch;
  final VoidCallback onTap;

  @override
  State<_HubUnderlineTab> createState() => _HubUnderlineTabState();
}

class _HubUnderlineTabState extends State<_HubUnderlineTab> {
  bool _hovered = false;
  bool _focused = false;

  @override
  Widget build(BuildContext context) {
    final p = AppPalette.of(context);
    final height = widget.touch ? 44.0 : 40.0;
    final textColor = widget.selected || _hovered ? p.ink : p.muted;
    final baseStyle = Theme.of(context).textTheme.labelLarge ?? const TextStyle();

    return Semantics(
      button: true,
      selected: widget.selected,
      inMutuallyExclusiveGroup: true,
      label: widget.label,
      child: Focus(
        focusNode: widget.focusNode,
        onFocusChange: (value) => setState(() => _focused = value),
        child: MouseRegion(
          cursor: SystemMouseCursors.click,
          onEnter: (_) => setState(() => _hovered = true),
          onExit: (_) => setState(() => _hovered = false),
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: widget.onTap,
            child: SizedBox(
              height: height,
              child: Stack(
                alignment: Alignment.bottomCenter,
                children: [
                  Center(
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 2,
                        vertical: 4,
                      ),
                      decoration: _focused
                          ? BoxDecoration(
                              borderRadius: BorderRadius.circular(6),
                              border: Border.all(color: p.primary, width: 1.5),
                            )
                          : null,
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          if (widget.icon != null) ...[
                            Icon(widget.icon, size: 15, color: textColor),
                            const SizedBox(width: 6),
                          ],
                          Text(
                            widget.label,
                            maxLines: 1,
                            style: baseStyle.copyWith(
                              color: textColor,
                              fontWeight: widget.selected
                                  ? FontWeight.w600
                                  : FontWeight.w500,
                            ),
                          ),
                          if (widget.badge != null && widget.badge! > 0) ...[
                            const SizedBox(width: 6),
                            Text(
                              '${widget.badge}',
                              style: baseStyle.copyWith(
                                fontSize: 12,
                                color: widget.selected ? p.primary : p.muted,
                                fontWeight: FontWeight.w600,
                                fontFeatures: const [
                                  FontFeature.tabularFigures(),
                                ],
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ),
                  if (widget.selected && widget.showFallbackIndicator)
                    Positioned(
                      left: 0,
                      right: 0,
                      bottom: 0,
                      child: Container(
                        height: 2,
                        decoration: BoxDecoration(
                          color: p.primary,
                          borderRadius: const BorderRadius.vertical(
                            top: Radius.circular(1),
                          ),
                        ),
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

/// Shared cross-platform summary strip displaying aligned KPI metrics.
class AppHubSummaryStrip extends StatelessWidget {
  const AppHubSummaryStrip({
    super.key,
    required this.metrics,
    this.trailing,
    this.padding = const EdgeInsets.all(AppSpace.md),
  });

  final List<AppMetric> metrics;
  final Widget? trailing;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) {
    return Panel(
      lifted: true,
      outlined: true,
      padding: padding,
      child: LayoutBuilder(
        builder: (context, bounds) {
          final narrow = bounds.maxWidth < 520;
          final metricWrap = Wrap(
            spacing: narrow ? AppSpace.lg : AppSpace.xl,
            runSpacing: AppSpace.md,
            children: metrics,
          );
          if (trailing == null) return metricWrap;
          if (narrow) {
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                metricWrap,
                const SizedBox(height: AppSpace.sm),
                Align(alignment: Alignment.centerLeft, child: trailing!),
              ],
            );
          }
          return Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Expanded(child: metricWrap),
              const SizedBox(width: AppSpace.md),
              trailing!,
            ],
          );
        },
      ),
    );
  }
}

/// Standard two-pane master-detail container for desktop (>= 860px)
/// that degrades cleanly to single-pane list on narrow windows / mobile.
class AppMasterDetailLayout extends StatelessWidget {
  const AppMasterDetailLayout({
    super.key,
    required this.master,
    required this.detail,
    this.masterWidth = 320.0,
    this.breakpoint = 860.0,
  });

  final Widget master;
  final Widget detail;
  final double masterWidth;
  final double breakpoint;

  @override
  Widget build(BuildContext context) {
    final p = AppPalette.of(context);
    return LayoutBuilder(
      builder: (context, bounds) {
        if (bounds.maxWidth < breakpoint) {
          return master;
        }
        return Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SizedBox(width: masterWidth, child: master),
            VerticalDivider(width: 1, thickness: 1, color: p.divider),
            Expanded(child: detail),
          ],
        );
      },
    );
  }
}

/// Unified inline partial-failure / degraded-platform warning banner.
class AppPartialWarningBanner extends StatelessWidget {
  const AppPartialWarningBanner({
    super.key,
    required this.message,
    this.onRetry,
    this.retryLabel = '重试',
  });

  final String message;
  final VoidCallback? onRetry;
  final String retryLabel;

  @override
  Widget build(BuildContext context) {
    final p = AppPalette.of(context);
    return Panel(
      inset: true,
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpace.md,
        vertical: AppSpace.sm,
      ),
      child: Row(
        children: [
          Icon(AppIcons.info, size: 16, color: p.warning),
          const SizedBox(width: AppSpace.sm),
          Expanded(
            child: Text(
              message,
              style: AppTypography.caption.copyWith(color: p.ink),
            ),
          ),
          if (onRetry != null) ...[
            const SizedBox(width: AppSpace.sm),
            AppTextLink(retryLabel, onPressed: onRetry!),
          ],
        ],
      ),
    );
  }
}

/// Preserves tab child state like [IndexedStack] while adding a subtle
/// fade + micro-slide transition on tab changes.
class AppAnimatedIndexedStack extends StatefulWidget {
  const AppAnimatedIndexedStack({
    super.key,
    required this.index,
    required this.children,
  });

  final int index;
  final List<Widget> children;

  @override
  State<AppAnimatedIndexedStack> createState() =>
      _AppAnimatedIndexedStackState();
}

class _AppAnimatedIndexedStackState extends State<AppAnimatedIndexedStack>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  late Animation<double> _fade;
  late Animation<Offset> _slide;
  int _direction = 1;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: AppMotion.tabSwitch,
      value: 1,
    );
    _rebuildAnimations();
  }

  void _rebuildAnimations() {
    final curved = CurvedAnimation(
      parent: _controller,
      curve: AppMotion.springCurve,
    );
    _fade = Tween<double>(begin: 0.72, end: 1.0).animate(curved);
    _slide = Tween<Offset>(
      begin: Offset(0, 0.012 * _direction),
      end: Offset.zero,
    ).animate(curved);
  }

  @override
  void didUpdateWidget(covariant AppAnimatedIndexedStack oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.index != oldWidget.index) {
      _direction = widget.index >= oldWidget.index ? 1 : -1;
      _rebuildAnimations();
      if (MediaQuery.disableAnimationsOf(context)) {
        _controller.value = 1;
      } else {
        _controller.forward(from: 0);
      }
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final stack = IndexedStack(index: widget.index, children: widget.children);
    if (MediaQuery.disableAnimationsOf(context)) return stack;
    return FadeTransition(
      opacity: _fade,
      child: SlideTransition(position: _slide, child: stack),
    );
  }
}
