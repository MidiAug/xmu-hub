import 'package:flutter/material.dart';
import 'package:xmu_hub/core/theme/app_tokens.dart';
import 'chrome_base.dart' show Panel;

class AppSkeleton extends StatelessWidget {
  const AppSkeleton({super.key, required this.child});
  final Widget child;
  @override
  Widget build(BuildContext context) {
    // A single pulse settles even when a request stays pending.
    return Semantics(
      label: '正在加载',
      excludeSemantics: true,
      child: MediaQuery.disableAnimationsOf(context)
          ? child
          : TweenAnimationBuilder<double>(
              tween: Tween(begin: 0, end: 1),
              duration: const Duration(milliseconds: 1600),
              child: child,
              builder: (context, t, content) => Opacity(
                opacity:
                    0.62 + 0.38 * Curves.easeInOut.transform((2 * t - 1).abs()),
                child: content,
              ),
            ),
    );
  }
}

class AppSkeletonBox extends StatelessWidget {
  const AppSkeletonBox({super.key, this.width, this.height = 14});
  final double? width;
  final double height;
  @override
  Widget build(BuildContext context) => Container(
    width: width,
    height: height,
    decoration: BoxDecoration(
      color: AppPalette.of(context).muted.withValues(alpha: 0.16),
      borderRadius: BorderRadius.circular(AppRadii.segmentThumb),
    ),
  );
}

class AppSkeletonCard extends StatelessWidget {
  const AppSkeletonCard({super.key});
  @override
  Widget build(BuildContext context) => const Panel(
    outlined: true,
    child: Row(
      children: [
        AppSkeletonBox(width: 40, height: 40),
        SizedBox(width: AppSpace.md),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              FractionallySizedBox(widthFactor: 0.48, child: AppSkeletonBox()),
              SizedBox(height: AppSpace.sm),
              FractionallySizedBox(
                widthFactor: 0.82,
                child: AppSkeletonBox(height: 11),
              ),
            ],
          ),
        ),
      ],
    ),
  );
}

class AppSkeletonList extends StatelessWidget {
  const AppSkeletonList({super.key, this.count = 3});
  final int count;
  @override
  Widget build(BuildContext context) => AppSkeleton(
    child: LayoutBuilder(
      builder: (context, bounds) {
        final cards = Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (var i = 0; i < count; i++) ...[
              if (i > 0) const SizedBox(height: AppSpace.sm),
              const AppSkeletonCard(),
            ],
          ],
        );
        return bounds.hasBoundedHeight
            ? SingleChildScrollView(
                primary: false,
                padding: EdgeInsets.all(AppSpace.pageXOf(context)),
                child: cards,
              )
            : cards;
      },
    ),
  );
}
