import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:xmu_hub/app/app_toast.dart';
import 'package:xmu_hub/core/cache/scoped_swr_notifier.dart';
import 'package:xmu_hub/core/theme/app_tokens.dart';

/// Material swipe-to-refresh with cancel-by-reversing.
///
/// Matches Material / Android [SwipeRefreshLayout] / Compose `PullToRefresh`
/// semantics ([MD swipe-to-refresh](https://m1.material.io/patterns/swipe-to-refresh.html)):
///
/// - Indicator tracks the finger for the whole drag (including reverse).
/// - Refresh runs only on **release** while still past the threshold.
/// - Reversing past the threshold before release cancels.
///
/// Unlike Flutter's [RefreshIndicator], pull distance is driven by pointer
/// deltas (not overscroll alone), so empty / short lists on Android can still
/// cancel after arming.
class AppPullToRefresh extends StatefulWidget {
  const AppPullToRefresh({
    super.key,
    required this.onRefresh,
    required this.child,
    this.color,
    this.backgroundColor,
    this.displacement = 40,
    this.edgeOffset = 0,
    this.threshold = 72,
    this.notificationPredicate = defaultScrollNotificationPredicate,
    this.showFeedback = true,
    this.successMessage = '已更新',
  });

  final Future<void> Function() onRefresh;
  final Widget child;
  final Color? color;
  final Color? backgroundColor;

  /// Resting offset of the indicator while refreshing (below [edgeOffset]).
  final double displacement;

  /// Extra top inset (e.g. under a pinned header).
  final double edgeOffset;

  /// Finger travel (after drag rate) needed to arm; release above this refreshes.
  final double threshold;

  final ScrollNotificationPredicate notificationPredicate;

  /// When true, displays a brief global [AppToast] after refresh finishes
  /// (unless [onRefresh] already triggered a toast of its own).
  final bool showFeedback;

  /// Message shown on successful refresh when [showFeedback] is enabled.
  final String successMessage;

  @override
  State<AppPullToRefresh> createState() => AppPullToRefreshState();
}

@visibleForTesting
enum AppPullToRefreshStatus { idle, dragging, armed, refreshing }

class AppPullToRefreshState extends State<AppPullToRefresh>
    with SingleTickerProviderStateMixin {
  /// Android SwipeRefreshLayout drag rate.
  static const dragRate = 0.5;

  late final AnimationController _anim;
  double _pull = 0;
  bool _refreshing = false;
  int? _pointer;
  double _pointerStartY = 0;
  bool _dragging = false;
  bool _atTop = true;
  bool _armedHapticFired = false;
  double _touchSlop = 18;

  @visibleForTesting
  double get pullDistance => _pull;

  @visibleForTesting
  AppPullToRefreshStatus get status {
    if (_refreshing) return AppPullToRefreshStatus.refreshing;
    if (!_dragging && _pull <= 0) return AppPullToRefreshStatus.idle;
    if (_pull >= widget.threshold) return AppPullToRefreshStatus.armed;
    return AppPullToRefreshStatus.dragging;
  }

  @override
  void initState() {
    super.initState();
    _anim = AnimationController.unbounded(vsync: this)..addListener(() {
      setState(() => _pull = _anim.value);
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _touchSlop =
        MediaQuery.maybeGestureSettingsOf(context)?.touchSlop ?? kTouchSlop;
  }

  @override
  void dispose() {
    _anim.dispose();
    super.dispose();
  }

  bool _onScroll(ScrollNotification notification) {
    if (!widget.notificationPredicate(notification)) return false;
    _atTop = notification.metrics.extentBefore <= 0.0 &&
        (notification.metrics.axisDirection == AxisDirection.down ||
            notification.metrics.axisDirection == AxisDirection.up);
    return false;
  }

  bool _onOverscrollIndicator(OverscrollIndicatorNotification notification) {
    if ((_dragging || _refreshing) && notification.leading) {
      notification.disallowIndicator();
      return true;
    }
    return false;
  }

  void _onPointerDown(PointerDownEvent e) {
    if (_refreshing) return;
    _pointer = e.pointer;
    _pointerStartY = e.position.dy;
    _dragging = false;
    _armedHapticFired = false;
  }

  void _onPointerMove(PointerMoveEvent e) {
    if (_refreshing || e.pointer != _pointer) return;

    final raw = e.position.dy - _pointerStartY;

    if (!_dragging) {
      if (raw.abs() < _touchSlop) return;
      // Only claim a downward pull while the scrollable is at the leading edge.
      if (raw > 0 && _atTop) {
        _dragging = true;
        _anim.stop();
      } else {
        _pointer = null;
        return;
      }
    }

    final next = (raw * dragRate).clamp(0.0, widget.threshold * 2.0);
    if (next >= widget.threshold && !_armedHapticFired) {
      _armedHapticFired = true;
      unawaited(HapticFeedback.selectionClick());
    } else if (next < widget.threshold) {
      _armedHapticFired = false;
    }
    if (next == _pull) return;
    setState(() => _pull = next);
  }

  void _onPointerUp(PointerUpEvent e) {
    if (e.pointer != _pointer) return;
    _pointer = null;
    _armedHapticFired = false;
    if (!_dragging) return;
    _dragging = false;
    _settle();
  }

  void _onPointerCancel(PointerCancelEvent e) {
    if (e.pointer != _pointer) return;
    _pointer = null;
    _armedHapticFired = false;
    if (!_dragging) return;
    _dragging = false;
    _animateTo(0);
  }

  void _settle() {
    if (_pull >= widget.threshold) {
      _startRefresh();
    } else {
      _animateTo(0);
    }
  }

  Future<void> _startRefresh() async {
    if (_refreshing) return;
    setState(() => _refreshing = true);
    await _animateTo(widget.threshold);
    final toastGen = AppToast.generation;
    final swrGen = ScopedSwrNotifier.manualOutcomeGeneration;
    Object? caughtError;
    try {
      await widget.onRefresh();
    } catch (e) {
      caughtError = e;
    } finally {
      if (mounted) {
        setState(() => _refreshing = false);
        await _animateTo(0);
        if (mounted &&
            widget.showFeedback &&
            AppToast.generation == toastGen) {
          if (caughtError != null) {
            AppToast.show(
              context,
              _formatRefreshError(caughtError),
              error: true,
            );
          } else if (ScopedSwrNotifier.manualOutcomeGeneration != swrGen) {
            final outcome = ScopedSwrNotifier.lastManualOutcome;
            if (outcome?.message != null && outcome!.message!.isNotEmpty) {
              AppToast.show(context, outcome.message!, error: outcome.isError);
            } else {
              AppToast.show(context, widget.successMessage);
            }
          } else {
            AppToast.show(context, widget.successMessage);
          }
        }
      }
    }
  }

  static String _formatRefreshError(Object error) {
    if (error is TimeoutException) return '刷新超时，请稍后重试';
    if (error is SocketException) return '网络连接失败，请检查网络';
    var text = error.toString().trim();
    if (text.startsWith('Exception: ')) {
      text = text.substring('Exception: '.length).trim();
    }
    if (text.isEmpty || text.length > 60) return '刷新失败，请稍后重试';
    return text;
  }

  Future<void> _animateTo(double target) {
    _anim.value = _pull;
    return _anim.animateTo(
      target,
      duration: const Duration(milliseconds: 200),
      curve: Curves.easeOutCubic,
    );
  }

  @override
  Widget build(BuildContext context) {
    final p = AppPalette.of(context);
    final show = _pull > 0.5 || _refreshing;
    final progress = widget.threshold > 0
        ? (_pull / widget.threshold).clamp(0.0, 1.0)
        : 0.0;
    final revealOffset = widget.threshold > 0
        ? ((_pull / widget.threshold) * 44.0).clamp(0.0, 56.0)
        : 0.0;

    return NotificationListener<OverscrollIndicatorNotification>(
      onNotification: _onOverscrollIndicator,
      child: NotificationListener<ScrollNotification>(
        onNotification: _onScroll,
        child: Listener(
          behavior: HitTestBehavior.translucent,
          onPointerDown: _onPointerDown,
          onPointerMove: _onPointerMove,
          onPointerUp: _onPointerUp,
          onPointerCancel: _onPointerCancel,
          child: Stack(
            children: [
              Transform.translate(
                offset: Offset(0, revealOffset),
                child: widget.child,
              ),
              if (show && revealOffset > 0.5)
                Positioned(
                  top: widget.edgeOffset,
                  left: 0,
                  right: 0,
                  height: revealOffset,
                  child: ClipRect(
                    child: OverflowBox(
                      minHeight: 0,
                      maxHeight: 44,
                      alignment: Alignment.center,
                      child: _PullIndicator(
                        refreshing: _refreshing,
                        progress: progress,
                        color: p.muted,
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _PullIndicator extends StatelessWidget {
  const _PullIndicator({
    required this.refreshing,
    required this.progress,
    required this.color,
  });

  final bool refreshing;
  final double progress;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final opacity = refreshing ? 1.0 : ((progress - 0.1) / 0.65).clamp(0.0, 1.0);
    final label = refreshing
        ? '正在更新'
        : (progress >= 1.0 ? '松开更新' : '下拉刷新');
    return Opacity(
      opacity: opacity,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          SizedBox.square(
            dimension: 15,
            child: refreshing
                ? CircularProgressIndicator(
                    strokeWidth: 1.8,
                    color: color,
                  )
                : Transform.rotate(
                    angle: progress * math.pi * 1.5,
                    child: Icon(AppIcons.refresh, size: 15, color: color),
                  ),
          ),
          const SizedBox(width: 8),
          Text(
            label,
            style: AppTypography.caption.copyWith(color: color),
          ),
        ],
      ),
    );
  }
}
