import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:xmu_hub/app/app_settings_glyph.dart';
import 'package:xmu_hub/app/chrome.dart';
import 'package:xmu_hub/app/pull_to_refresh.dart';
import 'package:xmu_hub/core/theme/app_tokens.dart';
import 'package:xmu_hub/features/browser/campus_website.dart';
import 'student_affairs_providers.dart';

enum _StudentAffairsTab { applications, todos, services }

enum _StudentAffairsAction { messageBox, portal }

String _formatTime(String? source) {
  if (source == null || source.trim().isEmpty) return '';
  final raw = source.trim();
  final normalized = raw.replaceFirstMapped(
    RegExp(r'^(\d{4})[-/](\d{1,2})[-/](\d{1,2})(?=[ T])'),
    (m) => '${m[1]}-${m[2]!.padLeft(2, '0')}-${m[3]!.padLeft(2, '0')}',
  );
  final parsed = DateTime.tryParse(normalized);
  if (parsed == null) return raw;
  final mm = parsed.month.toString().padLeft(2, '0');
  final dd = parsed.day.toString().padLeft(2, '0');
  final hh = parsed.hour.toString().padLeft(2, '0');
  final min = parsed.minute.toString().padLeft(2, '0');
  return '${parsed.year}-$mm-$dd $hh:$min';
}

AppStatusTone _processTone(XmuxgProcessInstance item) {
  if (item.isRunning) return AppStatusTone.accent;
  if (item.isRejected) return AppStatusTone.danger;
  if (item.isApproved) return AppStatusTone.success;
  return AppStatusTone.neutral;
}

AppSettingsGlyphKind _menuGlyph(XmuxgMenuItem item) {
  final code = item.code.toUpperCase();
  if (code.contains('MESSAGE')) return AppSettingsGlyphKind.bell;
  if (code.contains('SIGN')) return AppSettingsGlyphKind.shieldCheck;
  if (code.contains('MENTAL')) return AppSettingsGlyphKind.user;
  if (code.contains('WORK') || code.contains('STUDY')) {
    return AppSettingsGlyphKind.fileText;
  }
  return AppSettingsGlyphKind.globe;
}

class StudentAffairsPage extends ConsumerStatefulWidget {
  const StudentAffairsPage({super.key, this.embedded = false});

  final bool embedded;

  @override
  ConsumerState<StudentAffairsPage> createState() => _StudentAffairsPageState();
}

class _StudentAffairsPageState extends ConsumerState<StudentAffairsPage>
    with WidgetsBindingObserver {
  void _ensureFresh() {
    if (!mounted) return;
    ref.read(studentAffairsProvider.notifier).ensureFresh();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _ensureFresh();
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    WidgetsBinding.instance.addPostFrameCallback((_) => _ensureFresh());
  }

  final _searchController = TextEditingController();
  _StudentAffairsTab _tab = _StudentAffairsTab.applications;
  String _query = '';

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _openPortal(String title, Uri url) =>
      openCampusWebsite(context, title: title, url: url);

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(studentAffairsProvider);
    final notifier = ref.read(studentAffairsProvider.notifier);
    final snapshot = state.valueOrNull;

    final messageMenu = snapshot?.findMenuByCode('MESSAGE_BOX');
    final messageUri =
        messageMenu?.resolveUri(StudentAffairsClient.origin) ??
        StudentAffairsClient.messageBoxUrl;

    final useTouch = AppMobileUi.useTouchChrome(context);
    final actionControls = [
      if (!useTouch)
        AppRefreshButton(
          busy: notifier.updating,
          onRefresh: () => notifier.refresh(),
        ),
      AppActionMenu<_StudentAffairsAction>(
        tooltip: '更多',
        actions: const [
          AppMenuAction(
            _StudentAffairsAction.messageBox,
            '消息盒子',
            icon: AppIcons.notification,
          ),
          AppMenuAction(
            _StudentAffairsAction.portal,
            '学工平台',
            icon: AppIcons.externalLink,
          ),
        ],
        onSelected: (action) => switch (action) {
          _StudentAffairsAction.messageBox => _openPortal('消息盒子', messageUri),
          _StudentAffairsAction.portal => _openPortal(
            '学工平台',
            StudentAffairsClient.origin,
          ),
        },
      ),
    ];

    final searchHint = switch (_tab) {
      _StudentAffairsTab.applications => '搜索申请名称、节点或状态',
      _StudentAffairsTab.todos => '搜索待办事项或环节',
      _StudentAffairsTab.services => '搜索学工服务名称',
    };

    final isUnauthenticated =
        !state.hasValue && state.hasError && isLoginRequiredError(state.error);
    final body = isUnauthenticated
        ? const EmptyHint(
            icon: AppIcons.login,
            title: '请先登录',
            detail: '登录后可查看学工申请进度与待办事项',
          )
        : AppPageViewport(
            maxWidth: AppLayout.workspaceMaxWidth,
            builder: (context, insets) => ListView(
              padding: insets + EdgeInsets.all(AppSpace.pageXOf(context)),
              children: [
                AppTabBar<_StudentAffairsTab>.inline(
                  value: _tab,
                  onChanged: (next) => setState(() => _tab = next),
                  items: const [
                    AppTabBarItem(
                      value: _StudentAffairsTab.applications,
                      label: '我的申请',
                    ),
                    AppTabBarItem(
                      value: _StudentAffairsTab.todos,
                      label: '待办事项',
                    ),
                    AppTabBarItem(
                      value: _StudentAffairsTab.services,
                      label: '快捷服务',
                    ),
                  ],
                ),
                const SizedBox(height: AppSpace.sm),
                AppSearchField(
                  controller: _searchController,
                  hintText: searchHint,
                  onChanged: (value) => setState(() => _query = value.trim()),
                ),
                const SizedBox(height: AppSpace.md),
              if (notifier.warning != null) ...[
                AppPartialWarningBanner(
                  message: notifier.warning!,
                  onRetry: () => notifier.refresh(),
                ),
                const SizedBox(height: AppSpace.md),
              ],
              state.when(
                skipLoadingOnReload: state.hasValue,
                loading: () => const AppSkeletonList(),
                error: (error, _) => Panel(
                  outlined: true,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        error is FormatException
                            ? error.message
                            : '暂时无法获取学工办事数据',
                        style: Theme.of(context).textTheme.bodyMedium,
                      ),
                      const SizedBox(height: AppSpace.md),
                      Wrap(
                        spacing: AppSpace.sm,
                        runSpacing: AppSpace.sm,
                        children: [
                          AppButton(
                            label: '重试',
                            compact: true,
                            onPressed: () => notifier.refresh(),
                          ),
                          AppButton(
                            label: '打开学工平台',
                            kind: AppButtonKind.secondary,
                            compact: true,
                            onPressed: () => _openPortal(
                              '学工平台',
                              StudentAffairsClient.origin,
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
                data: (data) => Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (data.partialWarnings.isNotEmpty) ...[
                      AppPartialWarningBanner(
                        message: data.partialWarnings.join('；'),
                      ),
                      const SizedBox(height: AppSpace.md),
                    ],
                    switch (_tab) {
                      _StudentAffairsTab.applications => _buildApplications(
                        context,
                        data,
                      ),
                      _StudentAffairsTab.todos => _buildTodos(context, data),
                      _StudentAffairsTab.services => _buildServices(
                        context,
                        data,
                      ),
                    },
                    if (_tab != _StudentAffairsTab.services)
                      _buildPagination(context, data, notifier),
                  ],
                ),
              ),
            ],
          ),
        );

    final refreshableBody = useTouch && !isUnauthenticated
        ? AppPullToRefresh(
            color: AppPalette.of(context).primary,
            onRefresh: () => notifier.refresh(),
            child: body,
          )
        : body;

    if (widget.embedded) return refreshableBody;

    return SubpageScaffold(
      title: '学工办事',
      actions: actionControls,
      body: refreshableBody,
    );
  }

  Widget _buildPagination(
    BuildContext context,
    StudentAffairsSnapshot data,
    StudentAffairsNotifier notifier,
  ) {
    final applications = _tab == _StudentAffairsTab.applications;
    final loaded = applications ? data.processes.length : data.todos.length;
    final total = applications ? data.processTotal : data.todoTotal;
    final busy = applications
        ? notifier.loadingMoreApplications
        : notifier.loadingMoreTodos;
    final error = applications
        ? notifier.applicationsError
        : notifier.todosError;
    if (loaded >= total) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(top: AppSpace.sm),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '已加载 $loaded / $total 条',
            style: Theme.of(context).textTheme.bodySmall,
          ),
          if (_query.isNotEmpty)
            Text('当前仅在已加载记录中筛选', style: Theme.of(context).textTheme.bodySmall),
          if (error != null) Text(error),
          const SizedBox(height: AppSpace.xs),
          AppButton(
            label: busy ? '正在加载' : '加载更多',
            kind: AppButtonKind.secondary,
            compact: true,
            onPressed:
                notifier.loadingMoreApplications ||
                    notifier.loadingMoreTodos ||
                    notifier.updating
                ? null
                : () => applications
                      ? notifier.loadMoreApplications()
                      : notifier.loadMoreTodos(),
          ),
        ],
      ),
    );
  }

  Widget _buildApplications(
    BuildContext context,
    StudentAffairsSnapshot data,
  ) {
    final q = _query.toLowerCase();
    final items = q.isEmpty
        ? data.processes
        : data.processes
              .where((item) {
                final haystack = [
                  item.displayTitle,
                  item.businessName,
                  item.currentNodeName ?? '',
                  item.statusLabel,
                  item.lastMessage ?? '',
                ].join(' ').toLowerCase();
                return haystack.contains(q);
              })
              .toList(growable: false);

    if (items.isEmpty) {
      return EmptyHint(
        icon: q.isEmpty ? AppIcons.document : AppIcons.search,
        title: q.isEmpty ? '暂无申请记录' : '未找到匹配的申请记录',
      );
    }

    return SettingsSection(
      header: q.isEmpty
          ? '我的申请（共 ${data.processTotal} 条）'
          : '匹配结果（${items.length} 条）',
      padTop: false,
      children: [
        for (final item in items) _buildProcessRow(context, item),
      ],
    );
  }

  Widget _buildProcessRow(BuildContext context, XmuxgProcessInstance item) {
    final timeText = _formatTime(item.updateTime ?? item.createTime);
    final nodeText = item.currentNodeName?.trim();
    final msgText = item.lastMessage?.trim();

    return _StudentAffairsItemRow(
      glyph: item.isRunning
          ? AppSettingsGlyphKind.clock
          : AppSettingsGlyphKind.fileText,
      title: item.displayTitle,
      detailLines: [
        if (nodeText != null && nodeText.isNotEmpty) '当前节点：$nodeText',
        if (msgText != null && msgText.isNotEmpty) msgText,
      ],
      timeText: timeText,
      badge: AppStatusBadge(
        item.statusLabel,
        tone: _processTone(item),
      ),
      onTap: () => _openPortal(item.displayTitle, StudentAffairsClient.origin),
    );
  }

  Widget _buildTodos(BuildContext context, StudentAffairsSnapshot data) {
    final q = _query.toLowerCase();
    final items = q.isEmpty
        ? data.todos
        : data.todos
              .where((item) {
                final haystack = [
                  item.displayTitle,
                  item.businessName,
                  item.taskName ?? '',
                  item.nodeName ?? '',
                  item.applicantName ?? '',
                ].join(' ').toLowerCase();
                return haystack.contains(q);
              })
              .toList(growable: false);

    if (items.isEmpty) {
      return EmptyHint(
        icon: q.isEmpty ? AppIcons.notification : AppIcons.search,
        title: q.isEmpty ? '当前没有待办事项' : '未找到匹配的待办事项',
        action: q.isEmpty
            ? AppButton(
                label: '打开学工平台',
                kind: AppButtonKind.secondary,
                compact: true,
                onPressed: () =>
                    _openPortal('学工平台', StudentAffairsClient.origin),
              )
            : null,
      );
    }

    return SettingsSection(
      header: q.isEmpty
          ? '待办事项（共 ${data.todoTotal} 条）'
          : '匹配结果（${items.length} 条）',
      padTop: false,
      children: [
        for (final item in items)
          _StudentAffairsItemRow(
            glyph: AppSettingsGlyphKind.bell,
            title: item.displayTitle,
            detailLines: [
              if ((item.nodeName ?? item.taskName)?.trim().isNotEmpty == true)
                (item.nodeName ?? item.taskName)!.trim(),
            ],
            timeText: _formatTime(item.createTime),
            badge: const AppStatusBadge(
              '待处理',
              tone: AppStatusTone.warning,
            ),
            onTap: () {
              final rawUrl = item.url?.trim();
              final uri = (rawUrl != null && rawUrl.isNotEmpty)
                  ? StudentAffairsClient.origin.resolve(rawUrl)
                  : StudentAffairsClient.origin;
              _openPortal(item.displayTitle, uri);
            },
          ),
      ],
    );
  }

  Widget _buildServices(BuildContext context, StudentAffairsSnapshot data) {
    final q = _query.toLowerCase();

    if (q.isNotEmpty) {
      final flat = <XmuxgMenuItem>[
        for (final menu in data.menus) ...menu.flattenOpenable(),
      ];
      final matched = flat
          .where(
            (item) =>
                item.name.toLowerCase().contains(q) ||
                item.code.toLowerCase().contains(q),
          )
          .toList(growable: false);
      if (matched.isEmpty) {
        return const EmptyHint(
          icon: AppIcons.search,
          title: '未找到匹配的学工服务',
        );
      }
      return SettingsSection(
        header: '匹配服务（${matched.length} 项）',
        padTop: false,
        children: [
          for (final item in matched) _buildMenuRow(item),
        ],
      );
    }

    final sections = <Widget>[];
    final standalone = <XmuxgMenuItem>[];
    final grouped = <({String header, List<XmuxgMenuItem> items})>[];

    for (final menu in data.menus) {
      final children = menu.flattenOpenable();
      if (menu.subMenus.isNotEmpty && children.isNotEmpty) {
        grouped.add((
          header: menu.name.isEmpty ? '学工服务' : menu.name,
          items: children,
        ));
      } else if (menu.isOpenable) {
        standalone.add(menu);
      }
    }

    if (standalone.isNotEmpty) {
      sections.add(
        SettingsSection(
          header: '常用服务',
          padTop: false,
          children: [
            for (final item in standalone) _buildMenuRow(item),
          ],
        ),
      );
    }

    for (final group in grouped) {
      sections.add(
        SettingsSection(
          header: group.header,
          padTop: sections.isNotEmpty,
          children: [
            for (final child in group.items) _buildMenuRow(child),
          ],
        ),
      );
    }

    if (sections.isEmpty) {
      return const EmptyHint(
        icon: AppIcons.document,
        title: '暂无可用快捷服务',
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: sections,
    );
  }

  Widget _buildMenuRow(XmuxgMenuItem item) {
    final uri = item.resolveUri(StudentAffairsClient.origin);
    return SettingsRow(
      leading: AppSettingsGlyph(_menuGlyph(item)),
      title: item.name.isEmpty ? item.code : item.name,
      truncateTitle: true,
      trailing: const Icon(AppIcons.externalLink, size: 16),
      onTap: uri == null ? null : () => _openPortal(item.name, uri),
    );
  }
}

class _StudentAffairsItemRow extends StatelessWidget {
  const _StudentAffairsItemRow({
    required this.glyph,
    required this.title,
    required this.detailLines,
    required this.timeText,
    required this.badge,
    required this.onTap,
  });

  final AppSettingsGlyphKind glyph;
  final String title;
  final List<String> detailLines;
  final String timeText;
  final Widget badge;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    final textTheme = Theme.of(context).textTheme;
    final hasMeta = detailLines.isNotEmpty || timeText.isNotEmpty;

    return Semantics(
      button: true,
      child: AppHoverSurface(
        outlined: false,
        quiet: true,
        backgroundColor: Colors.transparent,
        borderRadius: BorderRadius.zero,
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        onTap: onTap,
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            SizedBox.square(
              dimension: 24,
              child: Center(
                child: AppSettingsGlyph(
                  glyph,
                  size: 19,
                  color: palette.muted,
                ),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  AppTruncatedText(
                    title,
                    style: textTheme.titleMedium?.copyWith(
                      fontSize: 15,
                      fontWeight: FontWeight.w500,
                      height: 1.3,
                      color: palette.ink,
                    ),
                  ),
                  if (hasMeta) ...[
                    const SizedBox(height: 4),
                    for (var i = 0; i < detailLines.length; i++) ...[
                      if (i > 0) const SizedBox(height: 2),
                      AppTruncatedText(
                        detailLines[i],
                        style: textTheme.bodySmall?.copyWith(
                          fontSize: 13,
                          fontWeight: FontWeight.w400,
                          height: 1.35,
                          color: palette.muted,
                        ),
                      ),
                    ],
                    if (timeText.isNotEmpty) ...[
                      if (detailLines.isNotEmpty) const SizedBox(height: 2),
                      Text(
                        timeText,
                        maxLines: 1,
                        softWrap: false,
                        overflow: TextOverflow.ellipsis,
                        style: textTheme.labelSmall?.copyWith(
                          fontSize: 12,
                          fontWeight: FontWeight.w400,
                          height: 1.3,
                          color: palette.subtle,
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                    ],
                  ],
                ],
              ),
            ),
            const SizedBox(width: 12),
            badge,
          ],
        ),
      ),
    );
  }
}
