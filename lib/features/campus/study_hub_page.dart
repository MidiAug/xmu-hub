import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:xmu_hub/app/app_page_routes.dart';
import 'package:xmu_hub/app/app_service_symbol.dart';
import 'package:xmu_hub/app/app_service_tile.dart';
import 'package:xmu_hub/app/app_settings_glyph.dart';
import 'package:xmu_hub/app/chrome.dart';
import 'package:xmu_hub/app/destinations.dart';
import 'package:xmu_hub/app/shell_tab_scope.dart';
import 'package:xmu_hub/core/theme/app_tokens.dart';
import 'package:xmu_hub/features/academic/academic_progress_page.dart';
import 'package:xmu_hub/features/campus/campus_tools_page.dart';
import 'package:xmu_hub/features/campus/campus_service_registry.dart'
    show hasFocusTimer;
import 'package:xmu_hub/features/campus/hubs/campus_schedule_hub_page.dart';
import 'package:xmu_hub/features/courseware/courseware_models.dart';
import 'package:xmu_hub/features/courseware/courseware_page.dart';
import 'package:xmu_hub/features/exams/exam_page.dart';
import 'package:xmu_hub/features/focus/focus_page.dart';
import 'package:xmu_hub/features/grades/gpa_page.dart';
import 'package:xmu_hub/features/homework/homework_badge.dart';
import 'package:xmu_hub/features/homework/homework_hub_page.dart';
import 'package:xmu_hub/features/homework/homework_providers.dart';
import 'package:xmu_hub/features/lectures/lecture_page.dart';
import 'package:xmu_hub/features/location/place_providers.dart';
import 'package:xmu_hub/features/rollcall/rollcall_account.dart';
import 'package:xmu_hub/features/schedule/courses_page.dart';
import 'package:xmu_hub/features/study_resources/study_resources_page.dart';
import 'package:xmu_hub/features/ta_management/ta_center_page.dart';

class _StudyEntry {
  const _StudyEntry({
    required this.id,
    required this.title,
    required this.description,
    required this.icon,
    required this.glyph,
    required this.tone,
    required this.page,
    this.trailing,
  });

  final String id;
  final String title;
  final String description;
  final IconData icon;
  final AppSettingsGlyphKind glyph;
  final AppServiceTone tone;
  final WidgetBuilder page;
  final Widget? trailing;
}

/// 「学习」Tab 首页：整合课表、作业、日程、学业成绩与课程资料。
class StudyHubPage extends ConsumerStatefulWidget {
  const StudyHubPage({super.key});

  @override
  ConsumerState<StudyHubPage> createState() => _StudyHubPageState();
}

class _StudyHubPageState extends ConsumerState<StudyHubPage>
    with ShellTabAware<StudyHubPage> {
  final _scroll = ScrollController();

  @override
  AppDestination get shellTab => AppDestination.study;

  @override
  ScrollController get shellScrollController => _scroll;

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final p = AppPalette.of(context);
    final touch = AppMobileUi.useTouchChrome(context);
    final topPadding = touch ? AppSpace.md : 20.0;
    final scope = ref.watch(selectedRollcallAccountProvider);
    final missingPlaces = ref.watch(unmatchedRoomsProvider).length;
    final homeworkCount =
        ref
            .watch(homeworkBadgeCountProvider)
            .whenOrNull(skipLoadingOnReload: true, data: (count) => count) ??
        0;
    final hasTaCourses =
        ref.watch(currentTeachingCoursesProvider).valueOrNull?.isNotEmpty ??
        false;

    final timetableEntry = _StudyEntry(
      id: 'study-timetable',
      title: '完整课表',
      description: '本周与整学期课程时间及教室地点',
      icon: AppIcons.serviceCalendar,
      glyph: AppSettingsGlyphKind.calendar,
      tone: AppServiceTone.primary,
      page: (_) => CoursesPage(assistUserId: scope),
      trailing: missingPlaces > 0
          ? AppStatusBadge(
              '$missingPlaces 处待定位',
              tone: AppStatusTone.warning,
              pill: true,
            )
          : null,
    );

    final homeworkEntry = _StudyEntry(
      id: 'study-homework',
      title: '作业',
      description: '进行中作业、截止提醒与提交状态',
      icon: AppIcons.homeworkSelected,
      glyph: AppSettingsGlyphKind.fileText,
      tone: AppServiceTone.amber,
      page: (_) => const HomeworkHubPage(),
      trailing: homeworkCount > 0
          ? AppStatusBadge(
              '$homeworkCount 项未交',
              tone: AppStatusTone.accent,
              pill: true,
            )
          : null,
    );

    final dailyEntries = <_StudyEntry>[
      timetableEntry,
      homeworkEntry,
      _StudyEntry(
        id: 'study-schedule',
        title: '日程与时间',
        description: '课表、作业、考试时间轴与 ICS 导出',
        icon: AppIcons.serviceAgenda,
        glyph: AppSettingsGlyphKind.clock,
        tone: AppServiceTone.primary,
        page: (_) => const CampusScheduleHubPage(),
      ),
      _StudyEntry(
        id: 'study-rollcall',
        title: '课堂签到',
        description: '本人课堂数字、二维码与雷达签到',
        icon: AppIcons.rollcallSelected,
        glyph: AppSettingsGlyphKind.shieldCheck,
        tone: AppServiceTone.primary,
        page: classroomRollcallPage,
      ),
    ];

    final academicEntries = <_StudyEntry>[
      _StudyEntry(
        id: 'study-gpa',
        title: '成绩与 GPA',
        description: '本研成绩查询、绩点统计与模拟试算',
        icon: AppIcons.serviceGpa,
        glyph: AppSettingsGlyphKind.chartBar,
        tone: AppServiceTone.indigo,
        page: (_) => const GpaPage(),
      ),
      _StudyEntry(
        id: 'study-exams',
        title: '考试安排',
        description: '本学期考试时间、考场与座位信息',
        icon: AppIcons.serviceExams,
        glyph: AppSettingsGlyphKind.calendar,
        tone: AppServiceTone.primary,
        page: (_) => const ExamPage(),
      ),
      _StudyEntry(
        id: 'study-progress',
        title: '培养进度',
        description: '要求学分、已完成与尚缺学分明细',
        icon: AppIcons.serviceProgress,
        glyph: AppSettingsGlyphKind.chartBar,
        tone: AppServiceTone.indigo,
        page: (_) => const AcademicProgressPage(),
        trailing: const AcademicProgressCreditsTrailing(),
      ),
      _StudyEntry(
        id: 'study-lectures',
        title: '学术讲座',
        description: '已参加讲座记录与培养要求核对',
        icon: AppIcons.serviceLectures,
        glyph: AppSettingsGlyphKind.bell,
        tone: AppServiceTone.teal,
        page: (_) => const LecturesPage(),
      ),
    ];

    final materialEntries = <_StudyEntry>[
      _StudyEntry(
        id: 'study-courseware',
        title: '畅课课件',
        description: '按课程浏览章节讲义、附件与资料',
        icon: AppIcons.serviceCourseware,
        glyph: AppSettingsGlyphKind.folder,
        tone: AppServiceTone.teal,
        page: (_) => const CoursewarePage(initialTab: CoursewareTab.materials),
      ),
      _StudyEntry(
        id: 'study-resources',
        title: '学习资料',
        description: '开源课程笔记、往年真题与论文模板',
        icon: AppIcons.serviceStudyResources,
        glyph: AppSettingsGlyphKind.globe,
        tone: AppServiceTone.teal,
        page: (_) => const StudyResourcesPage(),
      ),
    ];

    final teachingEntries = <_StudyEntry>[
      _StudyEntry(
        id: 'study-ta-center',
        title: '助教中心',
        description: '作业批改、助教申请、考核与教学班检索',
        icon: AppIcons.serviceGrading,
        glyph: AppSettingsGlyphKind.fileText,
        tone: AppServiceTone.amber,
        page: (_) => const TaCenterPage(),
      ),
    ];

    final resourceEntries = <_StudyEntry>[
      dailyEntries[2],
      dailyEntries[3],
      ...materialEntries,
    ];

    return PageScaffold(
      title: '学习',
      showHeader: false,
      child: DecoratedBox(
        decoration: touch
            ? BoxDecoration(color: p.pageBackground(context))
            : p.desktopAmbientDecoration,
        child: AppPageViewport(
          maxWidth: AppLayout.workspaceMaxWidth,
          builder: (context, contentInsets) => SingleChildScrollView(
            controller: _scroll,
            padding:
                contentInsets +
                EdgeInsets.fromLTRB(
                  AppSpace.pageXOf(context),
                  topPadding,
                  AppSpace.pageXOf(context),
                  32,
                ),
            child: LayoutBuilder(
              builder: (context, bounds) {
                if (touch) {
                  SettingsRow buildMobileRow(_StudyEntry entry) {
                    final trailingWidget = entry.trailing == null
                        ? const Icon(AppIcons.right, size: 15)
                        : Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              entry.trailing!,
                              const SizedBox(width: 6),
                              const Icon(AppIcons.right, size: 15),
                            ],
                          );
                    return SettingsRow(
                      key: ValueKey(entry.id),
                      leading: AppServiceSymbol(
                        icon: entry.icon,
                        size: 30,
                        tone: entry.tone,
                      ),
                      title: entry.title,
                      trailing: trailingWidget,
                      onTap: () =>
                          AppPageRoutes.push(context, entry.page(context)),
                    );
                  }

                  Widget buildQuickCard({
                    required _StudyEntry entry,
                    required String headline,
                    required String caption,
                  }) {
                    final radius = BorderRadius.circular(
                      AppMobileUi.panelRadius,
                    );
                    return Expanded(
                      child: Semantics(
                        button: true,
                        child: Panel(
                          key: ValueKey(entry.id),
                          padding: EdgeInsets.zero,
                          child: AppHoverSurface(
                            outlined: false,
                            backgroundColor: Colors.transparent,
                            borderRadius: radius,
                            padding: const EdgeInsets.all(14),
                            onTap: () => AppPageRoutes.push(
                              context,
                              entry.page(context),
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Row(
                                  children: [
                                    AppServiceSymbol(
                                      icon: entry.icon,
                                      size: 34,
                                      tone: entry.tone,
                                    ),
                                    const Spacer(),
                                    if (entry.trailing != null)
                                      entry.trailing!
                                    else
                                      ExcludeSemantics(
                                        child: Icon(
                                          AppIcons.right,
                                          size: 14,
                                          color: p.subtle,
                                        ),
                                      ),
                                  ],
                                ),
                                const SizedBox(height: 12),
                                FittedBox(
                                  fit: BoxFit.scaleDown,
                                  alignment: Alignment.centerLeft,
                                  child: Text(
                                    headline,
                                    maxLines: 1,
                                    style: TextStyle(
                                      fontSize: 20,
                                      height: 1.15,
                                      fontWeight: FontWeight.w600,
                                      color: p.ink,
                                      fontFeatures: const [
                                        FontFeature.tabularFigures(),
                                      ],
                                    ),
                                  ),
                                ),
                                const SizedBox(height: 3),
                                Text(
                                  caption,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: Theme.of(context).textTheme.bodySmall
                                      ?.copyWith(
                                        fontSize: 13,
                                        fontWeight: FontWeight.w500,
                                        color: p.muted,
                                      ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    );
                  }

                  Widget buildWideQuickCard(_StudyEntry entry) {
                    final radius = BorderRadius.circular(
                      AppMobileUi.panelRadius,
                    );
                    return Semantics(
                      button: true,
                      child: Panel(
                        key: ValueKey(entry.id),
                        padding: EdgeInsets.zero,
                        child: AppHoverSurface(
                          outlined: false,
                          backgroundColor: Colors.transparent,
                          borderRadius: radius,
                          padding: const EdgeInsets.symmetric(
                            horizontal: 14,
                            vertical: 12,
                          ),
                          onTap: () => AppPageRoutes.push(
                            context,
                            entry.page(context),
                          ),
                          child: Row(
                            children: [
                              AppServiceSymbol(
                                icon: entry.icon,
                                size: 34,
                                tone: entry.tone,
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Text(
                                      entry.title,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        fontSize: 16,
                                        height: 1.2,
                                        fontWeight: FontWeight.w600,
                                        color: p.ink,
                                      ),
                                    ),
                                    const SizedBox(height: 2),
                                    Text(
                                      entry.description,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: Theme.of(context)
                                          .textTheme
                                          .bodySmall
                                          ?.copyWith(
                                            fontSize: 13,
                                            fontWeight: FontWeight.w500,
                                            color: p.muted,
                                          ),
                                    ),
                                  ],
                                ),
                              ),
                              const SizedBox(width: 8),
                              if (entry.trailing != null) ...[
                                entry.trailing!,
                                const SizedBox(width: 6),
                              ],
                              ExcludeSemantics(
                                child: Icon(
                                  AppIcons.right,
                                  size: 14,
                                  color: p.subtle,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    );
                  }

                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Row(
                        children: [
                          buildQuickCard(
                            entry: timetableEntry,
                            headline: '完整课表',
                            caption: '本周与整学期课程',
                          ),
                          const SizedBox(width: AppSpace.sm),
                          buildQuickCard(
                            entry: homeworkEntry,
                            headline: homeworkCount > 0
                                ? '$homeworkCount 项未交'
                                : '作业',
                            caption: homeworkCount > 0
                                ? '未交作业与截止提醒'
                                : '截止提醒与提交状态',
                          ),
                        ],
                      ),
                      if (hasFocusTimer) ...[
                        const SizedBox(height: AppSpace.sm),
                        buildWideQuickCard(
                          _StudyEntry(
                            id: 'study-focus',
                            title: '专注计时',
                            description: '番茄钟与今日专注记录',
                            icon: AppIcons.serviceFocus,
                            glyph: AppSettingsGlyphKind.clock,
                            tone: AppServiceTone.teal,
                            page: (_) => const FocusPage(),
                            trailing: const FocusBadge(),
                          ),
                        ),
                      ],
                      if (hasTaCourses) ...[
                        const SizedBox(height: AppSpace.sm),
                        for (final entry in teachingEntries)
                          buildWideQuickCard(entry),
                      ],
                      SettingsSection(
                        header: '学业档案',
                        hasLeading: true,
                        children: [
                          for (final entry in academicEntries)
                            buildMobileRow(entry),
                        ],
                      ),
                      SettingsSection(
                        header: '课程资源',
                        hasLeading: true,
                        children: [
                          for (final entry in resourceEntries)
                            buildMobileRow(entry),
                        ],
                      ),
                    ],
                  );
                }

                const gap = AppSpace.sm;

                Widget group(String title, List<_StudyEntry> entries) {
                  final singleBanner = entries.length == 1;
                  final groupColumns = singleBanner
                      ? 1
                      : bounds.maxWidth < 520
                      ? 1
                      : (entries.length == 2 || entries.length == 4)
                      ? 2
                      : bounds.maxWidth >= 760
                      ? 3
                      : 2;
                  final groupTileWidth =
                      (bounds.maxWidth - gap * (groupColumns - 1)) /
                      groupColumns;
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Padding(
                        padding: const EdgeInsets.only(bottom: AppSpace.xs),
                        child: Text(
                          title,
                          style: Theme.of(context).textTheme.titleSmall
                              ?.copyWith(
                                fontWeight: FontWeight.w600,
                                color: p.muted,
                              ),
                        ),
                      ),
                      Wrap(
                        spacing: gap,
                        runSpacing: gap,
                        children: [
                          for (final entry in entries)
                            SizedBox(
                              width: groupTileWidth,
                              child: AppServiceTile(
                                key: ValueKey(entry.id),
                                title: entry.title,
                                description: entry.description,
                                icon: entry.icon,
                                tone: entry.tone,
                                trailing: entry.trailing,
                                compact: singleBanner,
                                showDescription: entry.description.isNotEmpty,
                                onPressed: () => AppPageRoutes.push(
                                  context,
                                  entry.page(context),
                                ),
                              ),
                            ),
                        ],
                      ),
                    ],
                  );
                }

                final overviewStrip = AppGlassSurface(
                  hero: true,
                  borderRadius: BorderRadius.circular(AppRadii.hero),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 20,
                    vertical: 16,
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              '待交作业',
                              style: AppTypography.caption.copyWith(
                                color: p.muted,
                              ),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              homeworkCount > 0 ? '$homeworkCount 项未交' : '暂无待交',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: AppTypography.tabular(
                                AppTypography.cardTitle,
                              ).copyWith(color: p.ink),
                            ),
                          ],
                        ),
                      ),
                      Container(
                        width: 1,
                        height: 32,
                        margin: const EdgeInsets.symmetric(horizontal: 16),
                        color: p.heroRim,
                      ),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              '教室定位',
                              style: AppTypography.caption.copyWith(
                                color: p.muted,
                              ),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              missingPlaces > 0 ? '$missingPlaces 处待定位' : '已全部定位',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: AppTypography.tabular(
                                AppTypography.cardTitle,
                              ).copyWith(color: p.ink),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 12),
                      AppButton(
                        label: '完整课表',
                        icon: AppIcons.serviceCalendar,
                        kind: AppButtonKind.secondary,
                        compact: true,
                        onPressed: () => AppPageRoutes.push(
                          context,
                          timetableEntry.page(context),
                        ),
                      ),
                    ],
                  ),
                );

                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    overviewStrip,
                    const SizedBox(height: AppSpace.md),
                    group('日常学习', dailyEntries),
                    if (hasTaCourses) ...[
                      const SizedBox(height: AppSpace.md),
                      group('助教', teachingEntries),
                    ],
                    const SizedBox(height: AppSpace.md),
                    group('学业档案', academicEntries),
                    const SizedBox(height: AppSpace.md),
                    group('课程资源', materialEntries),
                  ],
                );
              },
            ),
          ),
        ),
      ),
    );
  }
}
