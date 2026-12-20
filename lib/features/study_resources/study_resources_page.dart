import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:xmu_hub/app/app_page_routes.dart';
import 'package:xmu_hub/app/app_settings_glyph.dart';
import 'package:xmu_hub/app/app_toast.dart';
import 'package:xmu_hub/app/chrome.dart';
import 'package:xmu_hub/app/pull_to_refresh.dart';
import 'package:xmu_hub/core/theme/app_tokens.dart';
import 'package:xmu_hub/features/academic/academic_student_profile_provider.dart';
import 'package:xmu_hub/features/auth/auth_controller.dart';
import 'package:xmu_hub/features/browser/campus_website.dart';
import 'package:xmu_hub/features/campus/campus_search_match.dart';
import 'package:xmu_hub/features/github_auth/github_auth_controller.dart';
import 'package:xmu_hub/features/github_auth/github_star_bubble.dart';

import 'study_repo_browser_page.dart';
import 'study_resource_card.dart';
import 'study_resource_catalog.dart';
import 'study_resource_models.dart';
import 'study_resource_providers.dart';

/// Open-source study resources hub with R25 card grid, college-aware ordering,
/// mirror acceleration switch, and built-in GitHub tree browsing.
class StudyResourcesPage extends ConsumerStatefulWidget {
  const StudyResourcesPage({
    super.key,
    this.initialQuery = '',
    this.embedded = false,
  });

  final String initialQuery;
  final bool embedded;

  @override
  ConsumerState<StudyResourcesPage> createState() => _StudyResourcesPageState();
}

class _StudyResourcesPageState extends ConsumerState<StudyResourcesPage>
    with WidgetsBindingObserver {
  void _ensureFresh() {
    if (mounted) {
      unawaited(ref.read(studyRepoMetaProvider.notifier).ensureFresh());
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _ensureFresh();
  }

  late final TextEditingController _query;
  StudyResourceCategory _category = StudyResourceCategory.all;

  @override
  void initState() {
    super.initState();
    _query = TextEditingController(text: widget.initialQuery);
    WidgetsBinding.instance.addObserver(this);
    WidgetsBinding.instance.addPostFrameCallback((_) => _ensureFresh());
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _query.dispose();
    super.dispose();
  }

  Future<void> _openAccelerated(StudyResourceItem item) async {
    final prefs = ref.read(studyResourcePrefsProvider);
    await openCampusWebsite(
      context,
      title: item.title,
      url: prefs.resolveWebUrl(item.githubUrl),
    );
  }

  void _openTree(StudyResourceItem item, StudyRepoMeta? meta) {
    AppPageRoutes.push(
      context,
      StudyRepoBrowserPage(
        item: item,
        initialBranch: meta?.defaultBranch ?? item.defaultBranch,
      ),
    );
  }

  Future<void> _showMirrorRouteSheet() async {
    await showAppAdaptiveModal<void>(
      context: context,
      title: 'GitHub 访问线路',
      subtitle: '选择打开公开资料仓库与下载文件时使用的线路',
      desktopMaxWidth: 440,
      mobileMaxHeightFraction: 0.65,
      builder: (modalContext) {
        final current = ref.read(studyResourcePrefsProvider).mirrorMode;
        final p = AppPalette.of(modalContext);
        return SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 20),
          child: SafeArea(
            top: false,
            child: SettingsSection(
              padTop: false,
              children: [
                for (final mode in StudyMirrorMode.values)
                  SettingsRow(
                    title: mode.label,
                    subtitle: mode.description,
                    trailing: current == mode
                        ? Icon(AppIcons.check, size: 17, color: p.primary)
                        : null,
                    onTap: () {
                      Navigator.of(modalContext).pop();
                      if (mode == StudyMirrorMode.custom) {
                        unawaited(_configureCustomMirror());
                      } else {
                        unawaited(
                          ref
                              .read(studyResourcePrefsProvider.notifier)
                              .setMirrorMode(mode),
                        );
                      }
                    },
                  ),
              ],
            ),
          ),
        );
      },
    );
  }

  Future<void> _configureCustomMirror() async {
    final current = ref.read(studyResourcePrefsProvider).customMirrorPrefix;
    final controller = TextEditingController(text: current);
    String? errorText;
    await showDialog<void>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (dialogContext, setDialogState) {
          final p = AppPalette.of(dialogContext);
          return Dialog(
            backgroundColor: Colors.transparent,
            elevation: 0,
            insetPadding: const EdgeInsets.all(AppSpace.lg),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 420),
              child: Panel(
                padding: const EdgeInsets.all(AppSpace.lg),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            '自定义加速镜像前缀',
                            style: Theme.of(dialogContext).textTheme.titleMedium
                                ?.copyWith(
                                  fontSize: 17,
                                  fontWeight: FontWeight.w600,
                                  color: p.ink,
                                ),
                          ),
                        ),
                        AppSheetCloseButton(
                          onPressed: () => Navigator.of(dialogContext).pop(),
                        ),
                      ],
                    ),
                    const SizedBox(height: AppSpace.sm),
                    Text(
                      '输入支持拼接完整 GitHub 地址的 HTTPS 前缀，仅用于打开公开资料仓库，不传递任何账号凭据。',
                      style: Theme.of(dialogContext).textTheme.bodySmall
                          ?.copyWith(fontSize: 13, color: p.muted),
                    ),
                    const SizedBox(height: AppSpace.md),
                    TextField(
                      controller: controller,
                      decoration: InputDecoration(
                        labelText: 'HTTPS 镜像前缀',
                        hintText: 'https://gh-proxy.com/',
                        errorText: errorText,
                      ),
                    ),
                    const SizedBox(height: AppSpace.lg),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.end,
                      children: [
                        AppButton(
                          label: '取消',
                          kind: AppButtonKind.secondary,
                          onPressed: () => Navigator.of(dialogContext).pop(),
                        ),
                        const SizedBox(width: AppSpace.sm),
                        AppButton(
                          label: '保存',
                          kind: AppButtonKind.primary,
                          onPressed: () async {
                            final raw = controller.text.trim();
                            final uri = Uri.tryParse(raw);
                            if (raw.isEmpty ||
                                uri == null ||
                                !uri.hasScheme ||
                                uri.scheme.toLowerCase() != 'https') {
                              setDialogState(() {
                                errorText = '请输入有效的 https:// 前缀';
                              });
                              return;
                            }
                            final notifier = ref.read(
                              studyResourcePrefsProvider.notifier,
                            );
                            await notifier.setCustomMirrorPrefix(raw);
                            await notifier.setMirrorMode(
                              StudyMirrorMode.custom,
                            );
                            if (dialogContext.mounted) {
                              Navigator.of(dialogContext).pop();
                            }
                            if (mounted) {
                              AppToast.show(context, '已启用自定义镜像前缀');
                            }
                          },
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );
    controller.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final p = AppPalette.of(context);
    final prefs = ref.watch(studyResourcePrefsProvider);
    final metaState = ref.watch(studyRepoMetaProvider);
    final githubAuth = ref.watch(githubAuthControllerProvider);
    final uid = ref.watch(authControllerProvider.select((s) => s.profile?.id));
    final profile = uid == null
        ? null
        : ref.watch(academicStudentProfileProvider(uid)).valueOrNull;
    final college = profile?.college ?? '';
    final major = profile?.major ?? '';
    final query = _query.text.trim();

    final filtered = studyResourceCatalog.where((item) {
      if (_category == StudyResourceCategory.favorites &&
          !prefs.isFavorite(item.id)) {
        return false;
      }
      if (_category != StudyResourceCategory.all &&
          _category != StudyResourceCategory.favorites &&
          item.category != _category) {
        return false;
      }
      if (query.isNotEmpty && !campusSearchMatches(query, item.searchText)) {
        return false;
      }
      return true;
    }).toList();

    // Stable priority: favorites first, then college/major match, then catalog order.
    filtered.sort((a, b) {
      final favA = prefs.isFavorite(a.id) ? 0 : 1;
      final favB = prefs.isFavorite(b.id) ? 0 : 1;
      if (favA != favB) return favA.compareTo(favB);
      final matchA = a.matchesStudentProfile(college: college, major: major)
          ? 0
          : 1;
      final matchB = b.matchesStudentProfile(college: college, major: major)
          ? 0
          : 1;
      if (matchA != matchB) return matchA.compareTo(matchB);
      return 0;
    });

    final useTouch = AppMobileUi.useTouchChrome(context);
    Future<void> refreshCatalog() async {
      await ref
          .read(studyRepoMetaProvider.notifier)
          .refreshCatalog(manual: true);
    }

    final actions = <Widget>[
      AppActionMenu<String>(
        tooltip: '更多操作',
        actions: [
          AppMenuAction(
            'mirror',
            'GitHub 访问线路',
            icon: AppIcons.downloadRoute,
            subtitle: '当前：${prefs.mirrorMode.label}',
          ),
          AppMenuAction(
            'github',
            githubAuth.isBound ? '@${githubAuth.login}' : '绑定 GitHub',
            icon: AppIcons.person,
            subtitle: githubAuth.isBound
                ? '管理 GitHub 账号绑定'
                : '提升接口速率并支持一键 Star',
          ),
          if (!useTouch)
            AppMenuAction(
              'refresh',
              metaState.refreshing ? '正在刷新活跃信息…' : '刷新仓库活跃信息',
              icon: AppIcons.refresh,
            ),
        ],
        onSelected: (action) {
          switch (action) {
            case 'mirror':
              unawaited(_showMirrorRouteSheet());
            case 'github':
              unawaited(showGithubBindDialog(context, ref));
            case 'refresh':
              if (!metaState.refreshing) {
                unawaited(refreshCatalog());
              }
          }
        },
      ),
    ];

    final body = Stack(
      children: [
        AppPageViewport(
          maxWidth: AppLayout.workspaceMaxWidth,
          builder: (context, insets) {
            final list = ListView(
              physics: useTouch ? const AlwaysScrollableScrollPhysics() : null,
              padding:
                  insets +
                  EdgeInsets.fromLTRB(
                    AppSpace.pageXOf(context),
                    widget.embedded ? AppSpace.md : AppSpace.pageXOf(context),
                    AppSpace.pageXOf(context),
                    AppSpace.pageXOf(context) + 72,
                  ),
              children: [
            if (widget.embedded)
              Row(
                children: [
                  Expanded(
                    child: AppSearchField(
                      key: const ValueKey('study-resources-search-field'),
                      controller: _query,
                      hintText: '搜索仓库、课程、专业或关键词，例如软工、往年卷、LaTeX',
                      onChanged: (_) => setState(() {}),
                    ),
                  ),
                  const SizedBox(width: AppSpace.xs),
                  ...actions,
                ],
              )
            else
              AppSearchField(
                key: const ValueKey('study-resources-search-field'),
                controller: _query,
                hintText: '搜索仓库、课程、专业或关键词，例如软工、往年卷、LaTeX',
                onChanged: (_) => setState(() {}),
              ),
            const SizedBox(height: AppSpace.md),
            AppFilterBar<StudyResourceCategory>(
              value: _category,
              scrollable: true,
              items: [
                for (final cat in StudyResourceCategory.values)
                  AppFilterItem(value: cat, label: cat.label),
              ],
              onChanged: (next) => setState(() => _category = next),
            ),
            const SizedBox(height: AppSpace.lg),
            AppSectionHeading(
              child: Text(
                query.isNotEmpty
                    ? '找到 ${filtered.length} 个开源资料库'
                    : '${_category.label}（${filtered.length}）',
              ),
            ),
            if (filtered.isEmpty)
              EmptyHint(
                icon: _category == StudyResourceCategory.favorites
                    ? AppIcons.star
                    : AppIcons.search,
                title: _category == StudyResourceCategory.favorites
                    ? '还没有收藏资料库'
                    : '没有找到匹配的资料库',
                detail: _category == StudyResourceCategory.favorites
                    ? '点击任意资料卡片右上角的星标即可置顶收藏。'
                    : '试试切换分类，或搜索软工、计科、通识、论文模板等关键词。',
                action: AppButton(
                  label: '查看全部资料',
                  kind: AppButtonKind.secondary,
                  onPressed: () => setState(() {
                    _query.clear();
                    _category = StudyResourceCategory.all;
                  }),
                ),
              )
            else
              LayoutBuilder(
                builder: (context, bounds) {
                  final columns = bounds.maxWidth >= 680 ? 2 : 1;
                  final cardWidth =
                      (bounds.maxWidth - AppSpace.md * (columns - 1)) / columns;
                  return Wrap(
                    spacing: AppSpace.md,
                    runSpacing: AppSpace.md,
                    children: [
                      for (final item in filtered)
                        SizedBox(
                          width: cardWidth,
                          child: StudyResourceCard(
                            key: ValueKey('study-resource-card-${item.id}'),
                            item: item,
                            meta: metaState.items[item.id],
                            isFavorite: prefs.isFavorite(item.id),
                            matchesDepartment: item.matchesStudentProfile(
                              college: college,
                              major: major,
                            ),
                            onToggleFavorite: () => ref
                                .read(studyResourcePrefsProvider.notifier)
                                .toggleFavorite(item.id),
                            onBrowseTree: () =>
                                _openTree(item, metaState.items[item.id]),
                            onOpenAccelerated: () => _openAccelerated(item),
                          ),
                        ),
                    ],
                  );
                },
              ),
            SettingsSection(
              children: [
                SettingsRow(
                  leading: AppSettingsGlyph(
                    AppSettingsGlyphKind.globe,
                    color: p.muted,
                  ),
                  title: '在 GitHub 发现更多厦大开源资料',
                  subtitle: '社区维护资源，支持按专业与课程检索公开仓库',
                  trailing: Icon(AppIcons.right, size: 15, color: p.subtle),
                  onTap: () => openCampusWebsite(
                    context,
                    title: '发现厦大开源资料',
                    url: prefs.resolveWebUrl(
                      studyResourceContributeUrl.toString(),
                    ),
                  ),
                ),
              ],
            ),
          ],
        );
            return useTouch
                ? AppPullToRefresh(onRefresh: refreshCatalog, child: list)
                : list;
          },
        ),
          Positioned(
            right: AppSpace.md,
            bottom: AppSpace.md,
            left: AppSpace.md,
            child: Align(
              alignment: Alignment.bottomRight,
              child: SafeArea(
                top: false,
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 420),
                  child: const GithubStarBubble(),
                ),
              ),
            ),
          ),
        ],
      );
    if (widget.embedded) return body;
    return SubpageScaffold(
      title: '学习资料',
      actions: actions,
      body: body,
    );
  }
}
