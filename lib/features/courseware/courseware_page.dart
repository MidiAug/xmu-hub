import 'dart:async';

import 'package:file_selector/file_selector.dart' as file_selector;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';
import 'package:xmu_hub/app/app_page_routes.dart';
import 'package:xmu_hub/app/app_toast.dart';
import 'package:xmu_hub/app/chrome.dart';
import 'package:xmu_hub/app/pull_to_refresh.dart';
import 'package:xmu_hub/core/cache/course_catalog_store.dart';
import 'package:xmu_hub/core/theme/app_tokens.dart';
import 'package:xmu_hub/features/auth/auth_controller.dart';
import 'package:xmu_hub/features/browser/campus_website.dart';
import 'package:xmu_hub/features/rollcall/rollcall_account.dart';
import 'package:xmu_hub/platform/platform_hooks.dart';

import 'courseware_models.dart';
import 'courseware_providers.dart';

part 'courseware_detail_widgets.dart';
part 'courseware_file_actions.dart';

const _splitPaneBreakpoint = 860.0;

/// Native TronClass courseware materials & course bulletins center.
class CoursewarePage extends ConsumerStatefulWidget {
  const CoursewarePage({
    super.key,
    this.initialCourseId,
    this.initialTab = CoursewareTab.materials,
    this.embedded = false,
    this.showTabControl = true,
  });

  final int? initialCourseId;
  final CoursewareTab initialTab;
  final bool embedded;
  final bool showTabControl;

  @override
  ConsumerState<CoursewarePage> createState() => _CoursewarePageState();
}

class _CoursewarePageState extends ConsumerState<CoursewarePage> {
  late CoursewareTab _tab;
  late final TextEditingController _searchController;
  int? _selectedBulletinId;
  final Map<int, double?> _downloadProgress = {};

  @override
  void initState() {
    super.initState();
    _tab = widget.initialTab;
    _searchController = TextEditingController();
    if (widget.initialCourseId != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        ref.read(selectedCoursewareCourseIdProvider.notifier).state =
            widget.initialCourseId;
      });
    }
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  int? _resolveSelectedCourseId(List<_CourseOption> options) {
    if (options.isEmpty) return null;
    final stored = ref.watch(selectedCoursewareCourseIdProvider);
    if (stored != null && options.any((o) => o.id == stored)) {
      return stored;
    }
    if (widget.initialCourseId != null &&
        options.any((o) => o.id == widget.initialCourseId)) {
      return widget.initialCourseId;
    }
    return options.first.id;
  }

  Future<void> _handleRefresh(int? courseId) async {
    if (courseId == null) return;
    final outcome = await ref
        .read(coursewareContentProvider(courseId).notifier)
        .refresh(manual: true);
    if (!mounted) return;
    switch (outcome) {
      case CoursewareRefreshOutcome.updated:
        AppToast.show(context, '课件与公告已更新');
      case CoursewareRefreshOutcome.throttled:
        AppToast.show(context, '刚刚刷新过，请稍后再试');
      case CoursewareRefreshOutcome.failed:
        AppToast.show(context, '刷新失败，已保留本地缓存', error: true);
      case CoursewareRefreshOutcome.signedOut:
        AppToast.show(context, '请先登录账号');
    }
  }

  Future<void> _downloadUpload(CourseUploadFile upload) =>
      _saveUpload(upload, setState);

  void _openBulletin(CourseBulletin bulletin, {required bool wide}) {
    if (wide) {
      setState(() => _selectedBulletinId = bulletin.id);
      return;
    }
    AppPageRoutes.push(
      context,
      CourseBulletinDetailPage(
        bulletin: bulletin,
        onOpenUpload: _openUploadInWeb,
        onCopyUpload: _copyUploadLink,
        onDownloadUpload: _downloadUpload,
        downloadProgressOf: (id) => _downloadProgress[id],
        isDownloading: (id) => _downloadProgress.containsKey(id),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(selectedRollcallAccountProvider, (_, _) {
      if (!mounted) return;
      setState(() => _selectedBulletinId = null);
    });

    final auth = ref.watch(authControllerProvider);
    final coursesAsync = ref.watch(coursewareCoursesProvider);
    final courses = coursesAsync.valueOrNull ?? const <CatalogCourse>[];
    final options = [
      for (final c in courses)
        if ((int.tryParse(c.id) ?? 0) > 0)
          _CourseOption(id: int.parse(c.id), title: c.title),
    ];
    final selectedCourseId = _resolveSelectedCourseId(options);
    final contentState = selectedCourseId == null
        ? const CoursewareContentState()
        : ref.watch(coursewareContentProvider(selectedCourseId));

    final useTouch = AppMobileUi.useTouchChrome(context);
    final refreshAction =
        !useTouch && auth.isSignedIn && selectedCourseId != null
        ? AppRefreshButton(
            tooltip: '刷新课件与公告',
            busy: contentState.refreshing,
            onRefresh: () => _handleRefresh(selectedCourseId),
          )
        : null;
    final body = AppPageViewport(
        maxWidth: AppLayout.workspaceMaxWidth,
        builder: (context, insets) {
          final padX = AppSpace.pageXOf(context);
          final outerPadding = EdgeInsets.fromLTRB(
            insets.left + padX,
            AppSpace.md,
            insets.right + padX,
            insets.bottom + AppSpace.md,
          );

          if (!auth.isSignedIn) {
            return const EmptyHint(
              icon: AppIcons.login,
              title: '请先登录',
              detail: '登录后可按课程查看课件资料与课程公告',
            );
          }

          if (coursesAsync.isLoading && options.isEmpty) {
            return const AppSkeletonList();
          }

          if (options.isEmpty) {
            return Align(
              alignment: Alignment.topCenter,
              child: Padding(
                padding: outerPadding,
                child: const Panel(
                  outlined: true,
                  child: EmptyHint(
                    icon: AppIcons.folder,
                    title: '暂无可用课程',
                    detail: '完成课程目录同步后将自动显示本学期课程',
                  ),
                ),
              ),
            );
          }

          return LayoutBuilder(
            builder: (context, bounds) {
              final wide = bounds.maxWidth >= _splitPaneBreakpoint;
              final topBar = _buildTopBar(
                wide: wide,
                options: options,
                selectedCourseId: selectedCourseId!,
              );
              final partialBanner = _buildPartialErrorBanner(
                context,
                contentState.snapshot?.partialErrors ?? const [],
              );

              if (_tab == CoursewareTab.bulletins && wide) {
                return Padding(
                  padding: outerPadding,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      topBar,
                      ?partialBanner,
                      const SizedBox(height: AppSpace.md),
                      Expanded(
                        child: _buildWideBulletins(
                          contentState: contentState,
                          courseId: selectedCourseId,
                        ),
                      ),
                    ],
                  ),
                );
              }

              if (_tab == CoursewareTab.materials && wide) {
                return Padding(
                  padding: outerPadding,
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      SizedBox(
                        width: 224,
                        child: _CourseRail(
                          options: options,
                          selectedCourseId: selectedCourseId,
                          onSelect: (nextId) {
                            if (nextId == selectedCourseId) return;
                            ref
                                    .read(
                                      selectedCoursewareCourseIdProvider
                                          .notifier,
                                    )
                                    .state =
                                nextId;
                            setState(() => _selectedBulletinId = null);
                          },
                        ),
                      ),
                      const SizedBox(width: AppSpace.md),
                      Expanded(
                        child: CustomScrollView(
                          slivers: [
                            SliverToBoxAdapter(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: [
                                  _buildTopBar(
                                    wide: true,
                                    options: options,
                                    selectedCourseId: selectedCourseId,
                                    showCourseSelect: false,
                                  ),
                                  ?partialBanner,
                                  const SizedBox(height: AppSpace.md),
                                ],
                              ),
                            ),
                            _buildMaterialsSliver(
                              contentState: contentState,
                              courseId: selectedCourseId,
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                );
              }

              final narrowScroll = CustomScrollView(
                physics: useTouch ? const AlwaysScrollableScrollPhysics() : null,
                slivers: [
                  SliverPadding(
                    padding: EdgeInsets.fromLTRB(
                      outerPadding.left,
                      outerPadding.top,
                      outerPadding.right,
                      AppSpace.md,
                    ),
                    sliver: SliverToBoxAdapter(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [topBar, ?partialBanner],
                      ),
                    ),
                  ),
                  SliverPadding(
                    padding: EdgeInsets.fromLTRB(
                      outerPadding.left,
                      0,
                      outerPadding.right,
                      outerPadding.bottom,
                    ),
                    sliver: _tab == CoursewareTab.materials
                        ? _buildMaterialsSliver(
                            contentState: contentState,
                            courseId: selectedCourseId,
                          )
                        : _buildNarrowBulletinsSliver(
                            contentState: contentState,
                            courseId: selectedCourseId,
                          ),
                  ),
                ],
              );
              return useTouch
                  ? AppPullToRefresh(
                      onRefresh: () => _handleRefresh(selectedCourseId),
                      child: narrowScroll,
                    )
                  : narrowScroll;
            },
          );
        },
      );
    if (widget.embedded) {
      return body;
    }
    return SubpageScaffold(
      title: '课件与公告',
      actions: [?refreshAction],
      body: body,
    );
  }

  Widget _buildTopBar({
    required bool wide,
    required List<_CourseOption> options,
    required int selectedCourseId,
    bool showCourseSelect = true,
  }) {
    final optionById = {for (final o in options) o.id: o};
    final courseSelect = AppShellSelect<int>(
      key: const ValueKey('courseware-course-select'),
      value: selectedCourseId,
      items: [for (final o in options) o.id],
      labelOf: (id) => optionById[id]?.title ?? '课程 $id',
      menuLabelOf: (id) => optionById[id]?.title ?? '课程 $id',
      menuTitle: '选择课程',
      semanticLabel: '选择课程',
      compact: wide,
      width: wide ? 240 : double.infinity,
      menuWidth: wide ? 320 : null,
      onChanged: (nextId) {
        if (nextId == selectedCourseId) return;
        ref.read(selectedCoursewareCourseIdProvider.notifier).state = nextId;
        setState(() => _selectedBulletinId = null);
      },
    );

    final useTouch = AppMobileUi.useTouchChrome(context);
    final tabControl = AppTabBar<CoursewareTab>.inline(
      key: const ValueKey('courseware-tab-segment'),
      value: _tab,
      onChanged: (next) => setState(() => _tab = next),
      items: const [
        AppTabBarItem(
          value: CoursewareTab.materials,
          label: '课件资料',
          icon: AppIcons.folder,
        ),
        AppTabBarItem(
          value: CoursewareTab.bulletins,
          label: '课程公告',
          icon: AppIcons.notification,
        ),
      ],
    );

    final searchField = AppSearchField(
      key: const ValueKey('courseware-search-field'),
      hintText: _tab == CoursewareTab.materials
          ? '搜索章节、活动或课件文件名'
          : '搜索公告标题、发布人或正文',
      controller: _searchController,
      compact: true,
      onChanged: (_) => setState(() {}),
    );

    if (wide) {
      final controlsRow = Row(
        children: [
          if (showCourseSelect) ...[
            courseSelect,
            const SizedBox(width: AppSpace.sm),
          ],
          Expanded(child: searchField),
          if (widget.embedded && !useTouch) ...[
            const SizedBox(width: AppSpace.xs),
            AppRefreshButton(
              tooltip: '刷新课件与公告',
              busy: contentStateRefreshing(selectedCourseId),
              onRefresh: () => _handleRefresh(selectedCourseId),
            ),
          ],
        ],
      );
      if (!widget.showTabControl) return controlsRow;
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          tabControl,
          const SizedBox(height: AppSpace.sm),
          controlsRow,
        ],
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (widget.embedded && !useTouch)
          Row(
            children: [
              Expanded(child: courseSelect),
              const SizedBox(width: AppSpace.xs),
              AppRefreshButton(
                tooltip: '刷新课件与公告',
                busy: contentStateRefreshing(selectedCourseId),
                onRefresh: () => _handleRefresh(selectedCourseId),
              ),
            ],
          )
        else
          courseSelect,
        if (widget.showTabControl) ...[
          const SizedBox(height: AppSpace.sm),
          tabControl,
        ],
        const SizedBox(height: AppSpace.sm),
        searchField,
      ],
    );
  }

  bool contentStateRefreshing(int courseId) =>
      ref.read(coursewareContentProvider(courseId)).refreshing;

  Widget? _buildPartialErrorBanner(BuildContext context, List<String> errors) {
    if (errors.isEmpty) return null;
    final p = AppPalette.of(context);
    return Padding(
      padding: const EdgeInsets.only(top: AppSpace.sm),
      child: Panel(
        inset: true,
        padding: const EdgeInsets.symmetric(
          horizontal: AppSpace.sm,
          vertical: AppSpace.xs,
        ),
        child: Row(
          children: [
            Icon(AppIcons.info, size: 16, color: p.warning),
            const SizedBox(width: AppSpace.xs),
            Expanded(
              child: Text(
                '部分内容暂不可用：${errors.join('、')}',
                style: Theme.of(
                  context,
                ).textTheme.bodySmall?.copyWith(color: p.muted),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildMaterialsSliver({
    required CoursewareContentState contentState,
    required int courseId,
  }) {
    if (contentState.loading && contentState.snapshot == null) {
      return const SliverToBoxAdapter(child: AppSkeletonList());
    }

    final snapshot = contentState.snapshot;
    if (snapshot == null) {
      return SliverToBoxAdapter(
        child: Panel(
          outlined: true,
          child: EmptyHint(
            icon: AppIcons.error,
            title: '课件加载失败',
            detail: '请检查校园网连接或重新登录后重试',
            action: AppButton(
              label: '重试',
              onPressed: () => _handleRefresh(courseId),
            ),
          ),
        ),
      );
    }

    final query = _searchController.text.trim();
    final groups = snapshot.groupMaterials(query: query);
    if (groups.isEmpty) {
      return SliverToBoxAdapter(
        child: Panel(
          outlined: true,
          child: EmptyHint(
            icon: AppIcons.folder,
            title: query.isEmpty ? '当前课程暂无课件资料' : '没有匹配的课件资料',
            detail: query.isEmpty ? '教师上传课件后可在此查看或下载' : '可尝试更换关键词或清空搜索框',
          ),
        ),
      );
    }

    return SliverList.separated(
      itemCount: groups.length,
      separatorBuilder: (_, _) => const SizedBox(height: AppSpace.md),
      itemBuilder: (context, index) {
        final group = groups[index];
        return _MaterialGroupSection(
          group: group,
          onOpenUpload: _openUploadInWeb,
          onCopyUpload: _copyUploadLink,
          onDownloadUpload: _downloadUpload,
          downloadProgressOf: (id) => _downloadProgress[id],
          isDownloading: (id) => _downloadProgress.containsKey(id),
        );
      },
    );
  }

  Widget _buildNarrowBulletinsSliver({
    required CoursewareContentState contentState,
    required int courseId,
  }) {
    if (contentState.loading && contentState.snapshot == null) {
      return const SliverToBoxAdapter(child: AppSkeletonList());
    }

    final snapshot = contentState.snapshot;
    if (snapshot == null) {
      return SliverToBoxAdapter(
        child: Panel(
          outlined: true,
          child: EmptyHint(
            icon: AppIcons.error,
            title: '课程公告加载失败',
            detail: '请检查校园网连接或稍后重试',
            action: AppButton(
              label: '重试',
              onPressed: () => _handleRefresh(courseId),
            ),
          ),
        ),
      );
    }

    final query = _searchController.text.trim();
    final bulletins = snapshot.filterBulletins(query: query);
    if (bulletins.isEmpty) {
      return SliverToBoxAdapter(
        child: Panel(
          outlined: true,
          child: EmptyHint(
            icon: AppIcons.notification,
            title: query.isEmpty ? '当前课程暂无公告' : '没有匹配的课程公告',
            detail: query.isEmpty ? '教师发布课程通知后会显示在这里' : '可尝试更换关键词或清空搜索框',
          ),
        ),
      );
    }

    final p = AppPalette.of(context);
    return SliverToBoxAdapter(
      child: Panel(
        outlined: true,
        padding: EdgeInsets.zero,
        child: Column(
          children: [
            for (var i = 0; i < bulletins.length; i++) ...[
              if (i > 0) Divider(height: 1, thickness: 1, color: p.divider),
              _BulletinListRow(
                bulletin: bulletins[i],
                selected: false,
                onTap: () => _openBulletin(bulletins[i], wide: false),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _CourseOption {
  const _CourseOption({required this.id, required this.title});

  final int id;
  final String title;
}

class _CourseRail extends StatelessWidget {
  const _CourseRail({
    required this.options,
    required this.selectedCourseId,
    required this.onSelect,
  });

  final List<_CourseOption> options;
  final int selectedCourseId;
  final ValueChanged<int> onSelect;

  @override
  Widget build(BuildContext context) {
    final p = AppPalette.of(context);
    return Panel(
      outlined: true,
      padding: const EdgeInsets.fromLTRB(8, 12, 8, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(8, 0, 8, 8),
            child: Text(
              '本学期课程',
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w600,
                color: p.muted,
              ),
            ),
          ),
          Expanded(
            child: ListView.separated(
              itemCount: options.length,
              separatorBuilder: (_, _) => const SizedBox(height: 2),
              itemBuilder: (context, index) {
                final option = options[index];
                return _CourseRailRow(
                  title: option.title,
                  selected: option.id == selectedCourseId,
                  onTap: () => onSelect(option.id),
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

class _CourseRailRow extends StatelessWidget {
  const _CourseRailRow({
    required this.title,
    required this.selected,
    required this.onTap,
  });

  final String title;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final p = AppPalette.of(context);
    final hover = p.isDark
        ? Colors.white.withValues(alpha: .05)
        : Colors.black.withValues(alpha: .035);
    return Semantics(
      selected: selected,
      child: AppHoverSurface(
        onTap: onTap,
        outlined: false,
        borderRadius: BorderRadius.circular(AppRadii.control),
        backgroundColor: selected ? p.accentSoft : Colors.transparent,
        hoverColor: selected ? p.accentSoft : hover,
        pressedColor: selected ? p.accentSoft : p.controlPressed,
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
        child: AppTruncatedText(
          title,
          style: TextStyle(
            fontSize: 13,
            fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
            color: selected ? p.primary : p.ink,
          ),
        ),
      ),
    );
  }
}
