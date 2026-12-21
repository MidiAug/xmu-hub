import 'package:flutter/material.dart';
import 'package:xmu_hub/app/chrome.dart';
import 'package:xmu_hub/core/network/request_failure.dart';
import 'package:xmu_hub/core/theme/app_tokens.dart';
import 'ta_models.dart';

bool taIsMobile(BuildContext context) {
  final platform = Theme.of(context).platform;
  return platform == TargetPlatform.android || platform == TargetPlatform.iOS;
}

class TaTag extends StatelessWidget {
  const TaTag(this.text, {super.key, this.color});
  final String text;
  final Color? color;
  @override
  Widget build(BuildContext context) {
    final tone = color ?? AppPalette.of(context).muted;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
      decoration: BoxDecoration(
        color: tone.withValues(alpha: .09),
        borderRadius: BorderRadius.circular(7),
      ),
      child: Text(
        text,
        style: Theme.of(context).textTheme.labelSmall?.copyWith(color: tone),
      ),
    );
  }
}

class TaOverview extends StatelessWidget {
  const TaOverview({
    super.key,
    required this.title,
    required this.total,
    required this.submitted,
    required this.graded,
    this.timeSummary,
  });
  final String title;
  final int total, submitted, graded;
  final String? timeSummary;
  @override
  Widget build(BuildContext context) {
    final p = AppPalette.of(context);
    return AppGlassSurface(
      blur: 0,
      opacity: 1,
      padding: const EdgeInsets.all(20),
      borderRadius: BorderRadius.circular(AppRadii.card),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          AppTruncatedText(
            title,
            style: Theme.of(context).textTheme.titleLarge,
          ),
          if (timeSummary != null && timeSummary!.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text(
                timeSummary!,
                style: Theme.of(
                  context,
                ).textTheme.bodySmall?.copyWith(color: p.muted),
              ),
            ),
          const SizedBox(height: 22),
          Row(
            children: [
              for (final metric in [
                ('应交', total),
                ('已提交', submitted),
                ('已批改', graded),
              ])
                Expanded(
                  child: AppMetric(value: '${metric.$2}', label: metric.$1),
                ),
            ],
          ),
          const SizedBox(height: 18),
          Text(
            '提交进度',
            style: Theme.of(
              context,
            ).textTheme.labelSmall?.copyWith(color: p.muted),
          ),
          const SizedBox(height: 7),
          ClipRRect(
            borderRadius: BorderRadius.circular(4),
            child: LinearProgressIndicator(
              minHeight: 5,
              value: total == 0 ? 0 : (submitted / total).clamp(0, 1),
              backgroundColor: p.primary.withValues(alpha: .1),
              color: p.primary,
            ),
          ),
        ],
      ),
    );
  }
}

class TaAssignmentCountChips extends StatelessWidget {
  const TaAssignmentCountChips({
    super.key,
    required this.assignment,
    this.showGraded = true,
  });
  final TaAssignment assignment;
  final bool showGraded;

  @override
  Widget build(BuildContext context) {
    final p = AppPalette.of(context);
    final scale = MediaQuery.textScalerOf(context).scale(1);
    final baseStyle = Theme.of(context).textTheme.bodySmall ?? const TextStyle();
    final countStyle = baseStyle.copyWith(
      fontSize: 12,
      height: 1.2,
      fontWeight: FontWeight.w600,
      fontFeatures: const [FontFeature.tabularFigures()],
    );
    // Reserve the roster's digit count using the actual font, including when
    // only part of the roster has submitted or received a grade.
    final largestCount = [
      assignment.expected,
      assignment.submitted,
      assignment.graded,
    ].reduce((a, b) => a > b ? a : b);
    final digits = List.filled(largestCount.toString().length, '8').join();
    final painter = TextPainter(
      text: TextSpan(text: '已提交 $digits', style: countStyle),
      textDirection: Directionality.of(context),
      textScaler: MediaQuery.textScalerOf(context),
    )..layout();
    final countWidth = (painter.width + 18).ceilToDouble();
    painter.dispose();
    final metrics = [
      (
        '已提交',
        assignment.submitted,
        assignment.submitted > 0 ? p.controlSurface : p.pillMuted,
        assignment.submitted > 0 ? p.controlRim : p.surfaceRim,
        assignment.submitted > 0 ? p.inkBody : p.muted,
        assignment.submitted > 0 ? FontWeight.w600 : FontWeight.w500,
      ),
      if (showGraded)
        (
          '已批改',
          assignment.graded,
          assignment.submitted > 0 && assignment.graded >= assignment.submitted
              ? p.successSurface
              : assignment.graded > 0
              ? p.controlSurface
              : p.pillMuted,
          assignment.submitted > 0 && assignment.graded >= assignment.submitted
              ? p.successRim
              : assignment.graded > 0
              ? p.controlRim
              : p.surfaceRim,
          assignment.submitted > 0 && assignment.graded >= assignment.submitted
              ? p.success
              : assignment.graded > 0
              ? p.inkBody
              : p.muted,
          assignment.graded > 0 ||
                  (assignment.submitted > 0 &&
                      assignment.graded >= assignment.submitted)
              ? FontWeight.w600
              : FontWeight.w500,
        ),
    ];
    return Wrap(
      spacing: 8,
      runSpacing: 6,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        for (final metric in metrics)
          Container(
            constraints: BoxConstraints(
              minWidth: countWidth > 80 * scale ? countWidth : 80 * scale,
            ),
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
            decoration: BoxDecoration(
              color: metric.$3,
              borderRadius: BorderRadius.circular(7),
              border: Border.all(color: metric.$4),
            ),
            child: Center(
              widthFactor: 1,
              heightFactor: 1,
              child: Text(
                '${metric.$1} ${metric.$2}',
                maxLines: 1,
                softWrap: false,
                style: countStyle.copyWith(
                  color: metric.$5,
                  fontWeight: metric.$6,
                ),
              ),
            ),
          ),
      ],
    );
  }
}

TextStyle _taTimeTextStyle(BuildContext context, {required Color color}) {
  final baseStyle = Theme.of(context).textTheme.bodySmall ?? const TextStyle();
  final isAndroid = Theme.of(context).platform == TargetPlatform.android;
  return baseStyle.copyWith(
    color: color,
    // Android OEM fonts (e.g. MiSans) may ignore OpenType tnum and render
    // proportional digits; monospace keeps ASCII digits strictly aligned while
    // falling back to the system CJK font for the 开放/截止 labels.
    fontFamily: isAndroid ? 'monospace' : baseStyle.fontFamily,
    fontFamilyFallback: isAndroid
        ? const ['Noto Sans CJK SC', 'sans-serif']
        : baseStyle.fontFamilyFallback,
    fontSize: 12,
    height: 1.35,
    fontWeight: FontWeight.w400,
    letterSpacing: 0,
    fontFeatures: const [FontFeature.tabularFigures()],
  );
}

class TaAssignmentTimeColumn extends StatelessWidget {
  const TaAssignmentTimeColumn({super.key, required this.assignment});
  final TaAssignment assignment;

  @override
  Widget build(BuildContext context) {
    final p = AppPalette.of(context);
    final times = assignment.timeMetrics;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.end,
      mainAxisSize: MainAxisSize.min,
      children: [
        for (var i = 0; i < times.length; i++) ...[
          if (i > 0) const SizedBox(height: 3),
          Text(
            '${times[i].$1} ${times[i].$2}',
            maxLines: 1,
            softWrap: false,
            style: _taTimeTextStyle(
              context,
              color: times[i].$1 == '开放' ? p.subtle : p.muted,
            ),
          ),
        ],
      ],
    );
  }
}

class TaAssignmentTimeRow extends StatelessWidget {
  const TaAssignmentTimeRow({super.key, required this.assignment});
  final TaAssignment assignment;

  @override
  Widget build(BuildContext context) {
    final p = AppPalette.of(context);
    final times = assignment.timeMetrics;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        for (var i = 0; i < times.length; i++) ...[
          if (i > 0) const SizedBox(height: 3),
          Text(
            '${times[i].$1} ${times[i].$2}',
            maxLines: 1,
            softWrap: false,
            overflow: TextOverflow.ellipsis,
            style: _taTimeTextStyle(
              context,
              color: times[i].$1 == '开放' ? p.subtle : p.muted,
            ),
          ),
        ],
      ],
    );
  }
}

class TaAssignmentSummaryBar extends StatelessWidget {
  const TaAssignmentSummaryBar({
    super.key,
    required this.assignment,
    this.showGraded = true,
    this.structured = false,
  });
  final TaAssignment assignment;
  final bool showGraded;
  final bool structured;

  @override
  Widget build(BuildContext context) {
    final p = AppPalette.of(context);
    if (structured) {
      final hasTimes = assignment.timeMetrics.isNotEmpty;
      final allGraded =
          assignment.submitted > 0 && assignment.graded >= assignment.submitted;
      final progress = assignment.expected > 0
          ? (assignment.submitted / assignment.expected).clamp(0.0, 1.0)
          : (assignment.submitted > 0 ? 1.0 : 0.0);
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              Text(
                '完成情况',
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w500,
                  color: p.muted,
                  height: 1.35,
                ),
              ),
              const Spacer(),
              if (assignment.expected > 0)
                Text(
                  '应交 ${assignment.expected} 人',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w500,
                    color: p.subtle,
                    height: 1.35,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
            ],
          ),
          const SizedBox(height: 8),
          TaAssignmentCountChips(
            assignment: assignment,
            showGraded: showGraded,
          ),
          const SizedBox(height: 10),
          ClipRRect(
            borderRadius: BorderRadius.circular(3),
            child: LinearProgressIndicator(
              minHeight: 5,
              value: progress,
              backgroundColor: p.primary.withValues(alpha: 0.10),
              color: allGraded ? p.success : p.primary,
            ),
          ),
          if (hasTimes) ...[
            const SizedBox(height: 12),
            Container(height: 1, color: p.divider),
            const SizedBox(height: 12),
            Text(
              '时间情况',
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w500,
                color: p.muted,
                height: 1.35,
              ),
            ),
            const SizedBox(height: 6),
            TaAssignmentTimeRow(assignment: assignment),
          ],
        ],
      );
    }
    if (assignment.timeMetrics.isEmpty) {
      return TaAssignmentCountChips(
        assignment: assignment,
        showGraded: showGraded,
      );
    }
    final scale = MediaQuery.textScalerOf(context).scale(1);
    return LayoutBuilder(
      builder: (context, bounds) {
        if (bounds.maxWidth >= 480 * scale) {
          return Row(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              TaAssignmentCountChips(
                assignment: assignment,
                showGraded: showGraded,
              ),
              const SizedBox(width: 12),
              Container(width: 1, height: 22, color: p.borderStrong),
              const SizedBox(width: 12),
              Flexible(child: TaAssignmentTimeRow(assignment: assignment)),
            ],
          );
        }
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            TaAssignmentCountChips(
              assignment: assignment,
              showGraded: showGraded,
            ),
            const SizedBox(height: 6),
            TaAssignmentTimeRow(assignment: assignment),
          ],
        );
      },
    );
  }
}

class TaStudentRow extends StatelessWidget {
  const TaStudentRow({
    super.key,
    required this.student,
    this.gradingKnown = false,
    this.showAvatar = false,
    this.isFirst = false,
    this.isLast = false,
  });
  final TaStudent student;
  final bool gradingKnown;
  final bool showAvatar;
  final bool isFirst;
  final bool isLast;
  @override
  Widget build(BuildContext context) {
    final p = AppPalette.of(context);
    final score = student.score?.toString().replaceFirst(RegExp(r'\.0$'), '');
    final grade = score != null
        ? '$score 分'
        : student.scoreChecked || gradingKnown
        ? '未评分'
        : '—';
    return Container(
      decoration: BoxDecoration(
        color: p.surface,
        borderRadius: BorderRadius.vertical(
          top: isFirst ? const Radius.circular(AppRadii.card) : Radius.zero,
          bottom: isLast ? const Radius.circular(AppRadii.card) : Radius.zero,
        ),
        border: Border(
          top: isFirst ? BorderSide(color: p.surfaceRim) : BorderSide.none,
          left: BorderSide(color: p.surfaceRim),
          right: BorderSide(color: p.surfaceRim),
          bottom: isLast ? BorderSide(color: p.surfaceRim) : BorderSide.none,
        ),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 14),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                if (showAvatar) ...[
                  AppIdentityAvatar(name: student.name, size: 36),
                  const SizedBox(width: 12),
                ],
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      AppTruncatedText(
                        student.name,
                        style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                      const SizedBox(height: 3),
                      Text(
                        student.number,
                        style: AppTypography.tabular(
                          (Theme.of(context).textTheme.bodySmall ??
                                  AppTypography.caption)
                              .copyWith(color: p.muted),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 12),
                if (score != null)
                  Text(
                    grade,
                    style: AppTypography.tabular(
                      TextStyle(
                        color: p.ink,
                        fontSize: 20,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  )
                else
                  AppStatusBadge(
                    student.submitted ? '已提交' : '未提交',
                    tone: student.submitted
                        ? AppStatusTone.success
                        : AppStatusTone.neutral,
                    pill: true,
                  ),
              ],
            ),
          ),
          if (!isLast)
            Divider(height: 1, thickness: 1, indent: 1, endIndent: 1, color: p.divider),
        ],
      ),
    );
  }
}

class TaFailureView extends StatelessWidget {
  const TaFailureView({super.key, required this.error, required this.retry});
  final Object error;
  final VoidCallback retry;
  @override
  Widget build(BuildContext context) {
    final message =
        error is StateError && (error as StateError).message == '请先登录'
        ? '请先登录后查看助教课程'
        : error is FormatException
        ? (error as FormatException).message
        : requestFailureMessage(error);
    return EmptyHint(
      icon: AppIcons.error,
      title: '加载失败',
      detail: message,
      action: AppButton(
        label: '重试',
        kind: AppButtonKind.secondary,
        onPressed: retry,
      ),
    );
  }
}
