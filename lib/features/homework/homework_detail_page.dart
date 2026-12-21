import 'package:xmu_hub/app/app_service_symbol.dart';
import 'package:xmu_hub/app/app_settings_glyph.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:xmu_hub/app/app_toast.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:xmu_hub/app/app_page_routes.dart';
import 'package:xmu_hub/app/chrome.dart';
import 'package:xmu_hub/core/network/request_failure.dart';
import 'package:xmu_hub/core/theme/app_tokens.dart';
import 'package:xmu_hub/features/homework/homework_course_page.dart';
import 'package:xmu_hub/features/homework/homework_models.dart';
import 'package:xmu_hub/features/homework/homework_providers.dart';
import 'package:xmu_hub/features/homework/homework_status_badges.dart';
import 'package:xmu_hub/features/rollcall/rollcall_account.dart';

/// 作业详情（只读）。
class HomeworkDetailPage extends ConsumerWidget {
  const HomeworkDetailPage({
    super.key,
    required this.seed,
    this.inInspector = false,
    this.onOpenCourse,
  });

  final HomeworkItem seed;
  final bool inInspector;
  final void Function(int courseId, String courseName)? onOpenCourse;

  static Future<void> show(
    BuildContext context, {
    required HomeworkItem seed,
  }) {
    final hostContext = context;
    return showAppInspector<void>(
      context: context,
      title: '作业详情',
      mobileExpandBody: false,
      builder: (_) => HomeworkDetailPage(
        seed: seed,
        inInspector: true,
        onOpenCourse: (courseId, courseName) {
          Navigator.of(hostContext, rootNavigator: true).maybePop();
          if (!hostContext.mounted) return;
          AppPageRoutes.push(
            hostContext,
            HomeworkCoursePage(
              courseId: courseId,
              courseName: courseName,
              detailBuilder: (item) => HomeworkDetailPage(seed: item),
            ),
          );
        },
      ),
    );
  }

  void _openCourse(BuildContext context, int courseId, String courseName) {
    AppPageRoutes.push(
      context,
      HomeworkCoursePage(
        courseId: courseId,
        courseName: courseName,
        detailBuilder: (item) => HomeworkDetailPage(seed: item),
      ),
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    ref.listen(selectedRollcallAccountProvider, (before, after) {
      if (before == after) return;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (context.mounted) Navigator.of(context).maybePop();
      });
    });
    final p = AppPalette.of(context);
    final pageX = AppSpace.pageXOf(context);
    final key = HomeworkDetailKey(
      activityId: seed.id,
      courseId: seed.courseId,
      seed: seed,
    );
    final async = ref.watch(homeworkDetailProvider(key));
    final courseId = async.valueOrNull?.courseId ?? seed.courseId;
    VoidCallback? openCourseAction(HomeworkItem item) {
      final resolvedId = item.courseId ?? courseId;
      if (resolvedId == null || resolvedId <= 0) return null;
      final resolvedName = item.courseName.isNotEmpty
          ? item.courseName
          : seed.courseName;
      return () {
        if (onOpenCourse != null) {
          onOpenCourse!(resolvedId, resolvedName);
        } else {
          _openCourse(context, resolvedId, resolvedName);
        }
      };
    }

    Widget buildBody(EdgeInsets contentInsets) {
      final bottomInset = MediaQuery.paddingOf(context).bottom;
      final pad = inInspector
          ? EdgeInsets.fromLTRB(20, AppSpace.md, 20, AppSpace.xl + bottomInset)
          : contentInsets +
              EdgeInsets.fromLTRB(pageX, AppSpace.md, pageX, AppSpace.xl);
      final errorPad = inInspector
          ? EdgeInsets.fromLTRB(20, 20, 20, 20 + bottomInset)
          : contentInsets + EdgeInsets.all(pageX);
      Widget scrollContent(EdgeInsets padding, List<Widget> children) {
        if (inInspector) {
          return SingleChildScrollView(
            padding: padding,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: children,
            ),
          );
        }
        return ListView(padding: padding, children: children);
      }

      return async.when(
        skipLoadingOnReload: async.hasValue,
        skipLoadingOnRefresh: async.hasValue,
        loading: () => scrollContent(pad, [
          _DetailBody(
            item: seed,
            loadingDetail: true,
            inInspector: inInspector,
            onOpenCourse: openCourseAction(seed),
          ),
        ]),
        error: (e, _) => scrollContent(errorPad, [
          Panel(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  '拉取失败',
                  style: AppTypography.body.copyWith(
                    fontWeight: FontWeight.w600,
                    color: p.ink,
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  requestFailureMessage(e),
                  style: AppTypography.body.copyWith(color: p.muted),
                ),
                const SizedBox(height: 12),
                AppButton(
                  label: '重试',
                  onPressed: () =>
                      ref.invalidate(homeworkDetailProvider(key)),
                ),
                const SizedBox(height: 16),
                Text(
                  '以下为列表缓存摘要',
                  style: AppTypography.caption.copyWith(color: p.muted),
                ),
              ],
            ),
          ),
          const SizedBox(height: AppSpace.md),
          _DetailBody(
            item: seed,
            inInspector: inInspector,
            onOpenCourse: openCourseAction(seed),
          ),
        ]),
        data: (item) => scrollContent(pad, [
          _DetailBody(
            item: item,
            inInspector: inInspector,
            onOpenCourse: openCourseAction(item),
          ),
          if (courseId == null || courseId <= 0) ...[
            const SizedBox(height: AppSpace.md),
            Text(
              '未提供课程信息，暂时无法查看该课全部作业。',
              style: AppTypography.caption.copyWith(color: p.muted),
            ),
          ],
        ]),
      );
    }

    if (inInspector) {
      return buildBody(EdgeInsets.zero);
    }

    return SubpageScaffold(
      title: '作业详情',
      body: AppPageViewport(
        builder: (context, contentInsets) => buildBody(contentInsets),
      ),
    );
  }
}

class _DetailBody extends StatelessWidget {
  const _DetailBody({
    required this.item,
    this.loadingDetail = false,
    this.inInspector = false,
    this.onOpenCourse,
  });

  final HomeworkItem item;
  final bool loadingDetail;
  final bool inInspector;
  final VoidCallback? onOpenCourse;

  @override
  Widget build(BuildContext context) {
    final p = AppPalette.of(context);
    final description = homeworkDescriptionText(item.description);
    final hasReadingContent =
        description.isNotEmpty || item.attachments.isNotEmpty;
    return Column(
      key: ValueKey('homework-detail-content-${item.id}'),
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Column(
          key: ValueKey('homework-detail-summary-${item.id}'),
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              item.title.isEmpty ? '未命名作业' : item.title,
              style: AppTypography.cardTitle.copyWith(color: p.ink),
            ),
            const SizedBox(height: 6),
            if (onOpenCourse != null)
              Align(
                alignment: Alignment.centerLeft,
                child: Semantics(
                  button: true,
                  label: '课程作业',
                  child: MouseRegion(
                    cursor: SystemMouseCursors.click,
                    child: GestureDetector(
                      key: const ValueKey('homework-detail-course-link'),
                      behavior: HitTestBehavior.opaque,
                      onTap: onOpenCourse,
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Flexible(
                            child: AppTruncatedText(
                              item.courseName.isEmpty ? '课程未提供' : item.courseName,
                              style: AppTypography.control.copyWith(
                                fontWeight: FontWeight.w500,
                                color: p.primary,
                              ),
                            ),
                          ),
                          const SizedBox(width: 2),
                          Icon(AppIcons.right, size: 14, color: p.primary),
                        ],
                      ),
                    ),
                  ),
                ),
              )
            else
              AppTruncatedText(
                item.courseName.isEmpty ? '课程未提供' : item.courseName,
                style: AppTypography.control.copyWith(
                  fontWeight: FontWeight.w400,
                  color: p.muted,
                ),
              ),
            const SizedBox(height: AppSpace.md),
            SettingsSection(
              inset: inInspector,
              padTop: false,
              hasLeading: true,
              children: [
                SettingsRow(
                  leading: const AppSettingsGlyph(AppSettingsGlyphKind.clock),
                  title: '截止时间',
                  expandTitle: false,
                  trailing: Expanded(
                    child: Text(
                      item.dueAt == null
                          ? item.dueLabel
                          : '截止 ${item.dueLabel}',
                      textAlign: TextAlign.end,
                      style: AppTypography.tabular(
                        AppTypography.body.copyWith(
                          color: p.ink,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                    ),
                  ),
                ),
                SettingsRow(
                  leading: const AppSettingsGlyph(
                    AppSettingsGlyphKind.shieldCheck,
                  ),
                  title: '提交状态',
                  expandTitle: false,
                  trailing: Expanded(
                    child: Align(
                      alignment: Alignment.centerRight,
                      child: HomeworkStatusBadges(item: item),
                    ),
                  ),
                ),
                if (item.type.isNotEmpty && !item.isHomework)
                  SettingsRow(
                    leading: const AppSettingsGlyph(
                      AppSettingsGlyphKind.calendar,
                    ),
                    title: '活动类型',
                    expandTitle: false,
                    trailing: Expanded(
                      child: Text(
                        '课程活动',
                        textAlign: TextAlign.end,
                        style: AppTypography.body.copyWith(color: p.muted),
                      ),
                    ),
                  ),
              ],
            ),
          ],
        ),
        if (!hasReadingContent && !loadingDetail) ...[
          const SizedBox(height: AppSpace.md),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
            decoration: BoxDecoration(
              color: inInspector ? p.insetSurface : p.surface,
              borderRadius: BorderRadius.circular(AppRadii.card),
              border: Border.all(color: p.divider),
            ),
            child: Text(
              '暂无作业说明和附件',
              textAlign: TextAlign.center,
              style: AppTypography.control.copyWith(
                fontWeight: FontWeight.w400,
                color: p.muted,
              ),
            ),
          ),
        ] else if (loadingDetail && !hasReadingContent) ...[
          const SizedBox(height: AppSpace.md),
          Panel(
            key: ValueKey('homework-detail-skeleton-${item.id}'),
            inset: inInspector,
            outlined: !inInspector,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  width: 140,
                  height: 12,
                  decoration: BoxDecoration(
                    color: p.content,
                    borderRadius: BorderRadius.circular(AppRadii.xs),
                  ),
                ),
                const SizedBox(height: AppSpace.sm),
                Container(
                  width: double.infinity,
                  height: 12,
                  decoration: BoxDecoration(
                    color: p.content,
                    borderRadius: BorderRadius.circular(AppRadii.xs),
                  ),
                ),
                const SizedBox(height: AppSpace.xs),
                Container(
                  width: 220,
                  height: 12,
                  decoration: BoxDecoration(
                    color: p.content,
                    borderRadius: BorderRadius.circular(AppRadii.xs),
                  ),
                ),
              ],
            ),
          ),
        ] else ...[
          const SizedBox(height: AppSpace.lg),
        ],
        if (description.isNotEmpty) ...[
          const AppSectionHeading(inset: 0, child: Text('作业说明')),
          Panel(
            inset: inInspector,
            outlined: !inInspector,
            padding: const EdgeInsets.all(16),
            child: SelectableText(
              description,
              key: ValueKey('homework-description-${item.id}'),
              style: AppTypography.body.copyWith(color: p.ink, height: 1.65),
            ),
          ),
        ],
        if (item.attachments.isNotEmpty) ...[
          if (description.isNotEmpty) const SizedBox(height: AppSpace.lg),
          AppSectionHeading(
            inset: 0,
            child: Text('附件（${item.attachments.length}）'),
          ),
          SettingsSection(
            inset: inInspector,
            padTop: false,
            hasLeading: true,
            children: [
              for (final file in item.attachments)
                SettingsRow(
                  leading: const AppServiceSymbol(
                    icon: AppIcons.document,
                    size: 32,
                  ),
                  title: file.name,
                  subtitle: file.size != null
                      ? '${(file.size! / 1024).toStringAsFixed(1)} KB'
                      : (file.url == null ? '平台未提供下载链接' : null),
                  trailing: file.url != null
                      ? AppIconButton(
                          tooltip: '下载附件',
                          icon: Icon(
                            AppIcons.download,
                            size: 18,
                            color: p.primary,
                          ),
                          onPressed: () async {
                            try {
                              if (!await launchUrl(
                                    file.url!,
                                    mode: LaunchMode.externalApplication,
                                  ) &&
                                  context.mounted) {
                                AppToast.show(
                                  context,
                                  '无法打开附件下载链接',
                                  error: true,
                                );
                              }
                            } catch (_) {
                              if (context.mounted) {
                                AppToast.show(
                                  context,
                                  '无法打开附件下载链接',
                                  error: true,
                                );
                              }
                            }
                          },
                        )
                      : null,
                ),
            ],
          ),
        ],
      ],
    );
  }
}
