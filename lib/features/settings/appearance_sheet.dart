import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:xmu_hub/app/app_dialogs.dart';
import 'package:xmu_hub/app/chrome.dart';
import 'package:xmu_hub/app/theme_reveal.dart';
import 'package:xmu_hub/core/theme/app_tokens.dart';
import 'package:xmu_hub/core/theme/theme_preference_controller.dart';

/// Opens a visual appearance selector sheet with Light / Dark / System
/// miniature UI previews and tap-origin circular theme transitions.
Future<void> showAppearanceSheet(BuildContext context) {
  return showModalBottomSheet<void>(
    context: context,
    useRootNavigator: true,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    builder: (_) => const _AppearanceSheet(),
  );
}

class _AppearanceSheet extends ConsumerWidget {
  const _AppearanceSheet();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final current = ref.watch(themePreferenceProvider);
    return AppSheetFrame(
      padding: EdgeInsets.zero,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const AppSheetHeader(title: '外观'),
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 6, 20, 22),
            child: Row(
              children: [
                Expanded(
                  child: _AppearancePreviewCard(
                    preference: ThemePreference.light,
                    label: '浅色',
                    selected: current == ThemePreference.light,
                    onSelect: (origin) => ThemeRevealScope.switchTheme(
                      context,
                      ref,
                      ThemePreference.light,
                      origin: origin,
                    ),
                  ),
                ),
                const SizedBox(width: AppSpace.sm),
                Expanded(
                  child: _AppearancePreviewCard(
                    preference: ThemePreference.dark,
                    label: '暗色',
                    selected: current == ThemePreference.dark,
                    onSelect: (origin) => ThemeRevealScope.switchTheme(
                      context,
                      ref,
                      ThemePreference.dark,
                      origin: origin,
                    ),
                  ),
                ),
                const SizedBox(width: AppSpace.sm),
                Expanded(
                  child: _AppearancePreviewCard(
                    preference: ThemePreference.system,
                    label: '跟随系统',
                    selected: current == ThemePreference.system,
                    onSelect: (origin) => ThemeRevealScope.switchTheme(
                      context,
                      ref,
                      ThemePreference.system,
                      origin: origin,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _AppearancePreviewCard extends StatefulWidget {
  const _AppearancePreviewCard({
    required this.preference,
    required this.label,
    required this.selected,
    required this.onSelect,
  });

  final ThemePreference preference;
  final String label;
  final bool selected;
  final ValueChanged<Offset?> onSelect;

  @override
  State<_AppearancePreviewCard> createState() => _AppearancePreviewCardState();
}

class _AppearancePreviewCardState extends State<_AppearancePreviewCard> {
  bool _focused = false;
  bool _pressed = false;

  Offset? _cardCenter() {
    final box = context.findRenderObject() as RenderBox?;
    if (box == null || !box.hasSize) return null;
    return box.localToGlobal(box.size.center(Offset.zero));
  }

  void _trigger([Offset? origin]) {
    widget.onSelect(origin ?? _cardCenter());
  }

  @override
  Widget build(BuildContext context) {
    final p = AppPalette.of(context);
    final reduce = MediaQuery.disableAnimationsOf(context);
    final duration = reduce ? Duration.zero : AppMotion.fast;
    final selected = widget.selected;
    final borderColor = _focused || selected ? p.primary : p.surfaceBorder;

    return Semantics(
      button: true,
      selected: selected,
      label: widget.label,
      child: FocusableActionDetector(
        mouseCursor: SystemMouseCursors.click,
        onShowFocusHighlight: (v) => setState(() => _focused = v),
        shortcuts: const <ShortcutActivator, Intent>{
          SingleActivator(LogicalKeyboardKey.enter): ActivateIntent(),
          SingleActivator(LogicalKeyboardKey.space): ActivateIntent(),
        },
        actions: <Type, Action<Intent>>{
          ActivateIntent: CallbackAction<ActivateIntent>(
            onInvoke: (_) {
              _trigger();
              return null;
            },
          ),
        },
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTapDown: (_) => setState(() => _pressed = true),
          onTapCancel: () => setState(() => _pressed = false),
          onTapUp: (details) {
            setState(() => _pressed = false);
            _trigger(details.globalPosition);
          },
          child: AnimatedScale(
            scale: _pressed ? 0.96 : 1.0,
            duration: duration,
            curve: Curves.easeOutCubic,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                AnimatedContainer(
                  duration: duration,
                  curve: Curves.easeOutCubic,
                  padding: const EdgeInsets.all(3),
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(18),
                    border: Border.all(
                      color: borderColor,
                      width: selected || _focused ? 2 : 1,
                    ),
                    color: selected
                        ? p.primary.withValues(alpha: 0.08)
                        : Colors.transparent,
                  ),
                  child: AspectRatio(
                    aspectRatio: 0.82,
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(14),
                      child: _MiniThemeArtwork(preference: widget.preference),
                    ),
                  ),
                ),
                const SizedBox(height: 10),
                Text(
                  widget.label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppTypography.control.copyWith(
                    color: selected ? p.ink : p.muted,
                    fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
                  ),
                ),
                const SizedBox(height: 6),
                AnimatedContainer(
                  duration: duration,
                  curve: Curves.easeOutCubic,
                  width: 20,
                  height: 20,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: selected ? p.primary : Colors.transparent,
                    border: Border.all(
                      color: selected ? p.primary : p.borderStrong,
                      width: selected ? 0 : 1.5,
                    ),
                  ),
                  child: selected
                      ? const Icon(
                          CupertinoIcons.checkmark_alt,
                          size: 13,
                          color: Colors.white,
                        )
                      : null,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _MiniThemeArtwork extends StatelessWidget {
  const _MiniThemeArtwork({required this.preference});

  final ThemePreference preference;

  @override
  Widget build(BuildContext context) {
    if (preference == ThemePreference.system) {
      return Stack(
        fit: StackFit.expand,
        children: [
          const _MiniMockScreen(palette: AppPalette.lightPalette),
          ClipRect(
            clipper: const _RightHalfClipper(),
            child: const _MiniMockScreen(palette: AppPalette.darkPalette),
          ),
          Center(
            child: Container(
              width: 1,
              color: AppPalette.of(context).surfaceBorder.withValues(
                alpha: 0.9,
              ),
            ),
          ),
        ],
      );
    }
    return _MiniMockScreen(
      palette: preference == ThemePreference.dark
          ? AppPalette.darkPalette
          : AppPalette.lightPalette,
    );
  }
}

class _RightHalfClipper extends CustomClipper<Rect> {
  const _RightHalfClipper();

  @override
  Rect getClip(Size size) =>
      Rect.fromLTWH(size.width / 2, 0, size.width / 2, size.height);

  @override
  bool shouldReclip(_RightHalfClipper oldClipper) => false;
}

class _MiniMockScreen extends StatelessWidget {
  const _MiniMockScreen({required this.palette});

  final AppPalette palette;

  @override
  Widget build(BuildContext context) {
    final p = palette;
    final barSoft = p.muted.withValues(alpha: 0.22);
    final barStrong = p.ink.withValues(alpha: 0.72);

    return ColoredBox(
      color: p.mobileCanvas,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(9, 10, 9, 9),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Container(
                  width: 24,
                  height: 5,
                  decoration: BoxDecoration(
                    color: barStrong,
                    borderRadius: BorderRadius.circular(3),
                  ),
                ),
                const Spacer(),
                Container(
                  width: 10,
                  height: 10,
                  decoration: BoxDecoration(
                    color: p.primary,
                    shape: BoxShape.circle,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            // Mini hero card
            Container(
              padding: const EdgeInsets.all(7),
              decoration: BoxDecoration(
                color: p.surface,
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: p.surfaceBorder, width: 0.8),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Container(
                    width: 22,
                    height: 5,
                    decoration: BoxDecoration(
                      color: p.primary.withValues(alpha: 0.85),
                      borderRadius: BorderRadius.circular(3),
                    ),
                  ),
                  const SizedBox(height: 6),
                  Container(
                    width: double.infinity,
                    height: 5,
                    decoration: BoxDecoration(
                      color: barStrong,
                      borderRadius: BorderRadius.circular(3),
                    ),
                  ),
                  const SizedBox(height: 4),
                  Container(
                    width: 38,
                    height: 4,
                    decoration: BoxDecoration(
                      color: barSoft,
                      borderRadius: BorderRadius.circular(3),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 6),
            // Mini grouped rows
            Expanded(
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 6),
                decoration: BoxDecoration(
                  color: p.surface,
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: p.surfaceBorder, width: 0.8),
                ),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                  children: [
                    _miniRow(p.primary.withValues(alpha: 0.2), barStrong, barSoft),
                    Divider(height: 1, thickness: 0.6, color: p.divider),
                    _miniRow(p.warning.withValues(alpha: 0.25), barStrong, barSoft),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _miniRow(Color dotColor, Color primaryBar, Color secondaryBar) {
    return Row(
      children: [
        Container(
          width: 9,
          height: 9,
          decoration: BoxDecoration(
            color: dotColor,
            borderRadius: BorderRadius.circular(3),
          ),
        ),
        const SizedBox(width: 5),
        Expanded(
          child: Container(
            height: 4,
            decoration: BoxDecoration(
              color: primaryBar.withValues(alpha: 0.55),
              borderRadius: BorderRadius.circular(2),
            ),
          ),
        ),
        const SizedBox(width: 8),
        Container(
          width: 10,
          height: 4,
          decoration: BoxDecoration(
            color: secondaryBar,
            borderRadius: BorderRadius.circular(2),
          ),
        ),
      ],
    );
  }
}
