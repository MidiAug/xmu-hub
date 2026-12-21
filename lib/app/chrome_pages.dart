part of 'chrome.dart';

class SubpageScaffold extends StatelessWidget {
  const SubpageScaffold({
    super.key,
    required this.title,
    required this.body,
    this.subtitle,
    this.subtitleKey,
    this.actions,
    this.onBack,
    this.parentLabel,
    this.headerCenter,
    this.desktopMaxWidth,
    this.hasUnsavedChanges,
    this.isBusy,
  });
  final String title;
  final Widget body;
  final String? subtitle;
  final Key? subtitleKey;
  final List<Widget>? actions;
  final VoidCallback? onBack;
  final String? parentLabel;
  final Widget? headerCenter;
  final double? desktopMaxWidth;
  final bool Function()? hasUnsavedChanges;
  final bool Function()? isBusy;
  @override
  Widget build(BuildContext context) {
    final p = AppPalette.of(context);
    final navigator = Navigator.of(context);
    final route = ModalRoute.of(context);
    void back() {
      if (!context.mounted ||
          (route != null && (!route.isCurrent || !route.isActive))) {
        return;
      }
      if (onBack != null) {
        onBack!();
      } else {
        navigator.maybePop();
      }
    }

    final resolvedParent =
        parentLabel ?? ShellTabScope.maybeOf(context)?.current.label;

    Widget child;
    if (PlatformHooks.isDesktop && !AppMobileUi.useTouchChrome(context)) {
      final root = navigator == Navigator.of(context, rootNavigator: true);
      child = Scaffold(
        resizeToAvoidBottomInset: false,
        backgroundColor: p.pageBackground(context),
        body: Column(
          children: [
            if (root) const AppTitleBar(title: kAppDisplayName),
            Expanded(
              child: DesktopPage(
                title: title,
                onBack: onBack != null || navigator.canPop() ? back : null,
                parentLabel: resolvedParent,
                headerCenter: headerCenter,
                maxWidth: desktopMaxWidth,
                actions: actions ?? const [],
                child: body,
              ),
            ),
          ],
        ),
      );
    } else {
      final headerBg = p.pageBackground(context);
      final canBack = onBack != null || navigator.canPop();
      final hasActions = actions != null && actions!.isNotEmpty;
      child = Scaffold(
        resizeToAvoidBottomInset: false,
        backgroundColor: headerBg,
        body: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            AnnotatedRegion<SystemUiOverlayStyle>(
              value: _overlayForSurface(headerBg),
              child: ColoredBox(
                color: headerBg,
                child: Padding(
                  padding: EdgeInsets.only(
                    top: MediaQuery.viewPaddingOf(context).top + 2,
                  ),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      ConstrainedBox(
                        constraints: const BoxConstraints(
                          minHeight: AppMobileUi.toolbarHeight,
                        ),
                        child: subtitle != null
                            ? Padding(
                                padding: const EdgeInsets.symmetric(
                                  vertical: 4,
                                ),
                                child: Row(
                                  children: [
                                    if (canBack)
                                      Padding(
                                        padding: const EdgeInsets.only(
                                          left: 10,
                                        ),
                                        child: _FloatingCircleBackButton(
                                          onPressed: back,
                                        ),
                                      ),
                                    SizedBox(width: canBack ? 6 : 16),
                                    Expanded(
                                      child: Column(
                                        mainAxisSize: MainAxisSize.min,
                                        mainAxisAlignment:
                                            MainAxisAlignment.center,
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          Text(
                                            title,
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: TextStyle(
                                              fontSize: 17,
                                              height: 1.15,
                                              fontWeight: FontWeight.w500,
                                              color: p.ink,
                                            ),
                                          ),
                                          const SizedBox(height: 1),
                                          Text(
                                            subtitle!,
                                            key: subtitleKey,
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: AppTypography.caption
                                                .copyWith(
                                                  fontSize: 12,
                                                  height: 1.15,
                                                  fontWeight: FontWeight.w500,
                                                  color: p.muted,
                                                ),
                                          ),
                                        ],
                                      ),
                                    ),
                                    if (hasActions)
                                      Padding(
                                        padding: const EdgeInsets.only(
                                          left: 8,
                                          right: 14,
                                        ),
                                        child: Row(
                                          mainAxisSize: MainAxisSize.min,
                                          children: actions!,
                                        ),
                                      ),
                                  ],
                                ),
                              )
                            : SizedBox(
                                height: AppMobileUi.toolbarHeight,
                                child: Stack(
                                alignment: Alignment.center,
                                children: [
                                  if (canBack)
                                    Align(
                                      alignment: Alignment.centerLeft,
                                      child: Padding(
                                        padding: const EdgeInsets.only(
                                          left: 10,
                                        ),
                                        child: _FloatingCircleBackButton(
                                          onPressed: back,
                                        ),
                                      ),
                                    ),
                                  Padding(
                                    padding: EdgeInsets.symmetric(
                                      horizontal: hasActions
                                          ? (actions!.length > 1 ? 104 : 64)
                                          : 60,
                                    ),
                                    child: Align(
                                      alignment: Alignment.center,
                                      child: Text(
                                        title,
                                        textAlign: TextAlign.center,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(
                                          fontSize: 17,
                                          fontWeight: FontWeight.w500,
                                          color: p.ink,
                                        ),
                                      ),
                                    ),
                                  ),
                                  if (hasActions)
                                    Align(
                                      alignment: Alignment.centerRight,
                                      child: Padding(
                                        padding: const EdgeInsets.only(
                                          right: 8,
                                        ),
                                        child: Row(
                                          mainAxisSize: MainAxisSize.min,
                                          children: actions!,
                                        ),
                                      ),
                                    ),
                                ],
                              ),
                            ),
                      ),
                      if (headerCenter != null)
                        Padding(
                          padding: const EdgeInsets.fromLTRB(16, 2, 16, 10),
                          child: headerCenter!,
                        ),
                    ],
                  ),
                ),
              ),
            ),
            Expanded(child: body),
          ],
        ),
      );
    }
    if (hasUnsavedChanges == null && isBusy == null) return child;
    return ShellTabExitGuard(
      hasUnsavedChanges: hasUnsavedChanges,
      isBusy: isBusy,
      child: child,
    );
  }
}

SystemUiOverlayStyle _overlayForSurface(Color surface) =>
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

class _FloatingCircleBackButton extends StatelessWidget {
  const _FloatingCircleBackButton({required this.onPressed});

  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final p = AppPalette.of(context);
    return SizedBox.square(
      dimension: 48,
      child: Center(
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: p.surface,
            shape: BoxShape.circle,
            border: p.isDark
                ? Border.all(color: Colors.white.withValues(alpha: 0.08))
                : null,
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: p.isDark ? 0.28 : 0.06),
                blurRadius: 10,
                offset: const Offset(0, 2),
              ),
            ],
          ),
          child: AppIconButton(
            tooltip: '返回',
            extent: 44,
            shape: const CircleBorder(),
            onPressed: onPressed,
            icon: Icon(AppIcons.back, size: 18, color: p.ink),
          ),
        ),
      ),
    );
  }
}
