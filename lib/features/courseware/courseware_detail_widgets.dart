part of 'courseware_page.dart';

extension _CoursewareDetailView on _CoursewarePageState {
  Widget _buildWideBulletins({
    required CoursewareContentState contentState,
    required int courseId,
  }) {
    if (contentState.loading && contentState.snapshot == null) {
      return const Center(child: CircularProgressIndicator());
    }

    final snapshot = contentState.snapshot;
    if (snapshot == null) {
      return Panel(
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
      );
    }

    final query = _searchController.text.trim();
    final bulletins = snapshot.filterBulletins(query: query);
    if (bulletins.isEmpty) {
      return Panel(
        outlined: true,
        child: EmptyHint(
          icon: AppIcons.notification,
          title: query.isEmpty ? '当前课程暂无公告' : '没有匹配的课程公告',
          detail: query.isEmpty ? '教师发布课程通知后会显示在这里' : '可尝试更换关键词或清空搜索框',
        ),
      );
    }

    final selected = bulletins.firstWhere(
      (b) => b.id == _selectedBulletinId,
      orElse: () => bulletins.first,
    );
    final p = AppPalette.of(context);

    return Row(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Expanded(
          flex: 5,
          child: Panel(
            outlined: true,
            padding: EdgeInsets.zero,
            child: ListView.separated(
              itemCount: bulletins.length,
              separatorBuilder: (_, _) =>
                  Divider(height: 1, thickness: 1, color: p.divider),
              itemBuilder: (context, index) {
                final item = bulletins[index];
                return _BulletinListRow(
                  bulletin: item,
                  selected: selected.id == item.id,
                  onTap: () => _openBulletin(item, wide: true),
                );
              },
            ),
          ),
        ),
        const SizedBox(width: AppSpace.md),
        Expanded(
          flex: 6,
          child: Panel(
            key: const ValueKey('courseware-bulletin-reader-pane'),
            outlined: true,
            padding: EdgeInsets.zero,
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(AppSpace.lg),
              child: _BulletinReaderContent(
                bulletin: selected,
                onOpenUpload: _openUploadInWeb,
                onCopyUpload: _copyUploadLink,
                onDownloadUpload: _downloadUpload,
                downloadProgressOf: (id) => _downloadProgress[id],
                isDownloading: (id) => _downloadProgress.containsKey(id),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _MaterialGroupSection extends StatelessWidget {
  const _MaterialGroupSection({
    required this.group,
    required this.onOpenUpload,
    required this.onCopyUpload,
    required this.onDownloadUpload,
    required this.downloadProgressOf,
    required this.isDownloading,
  });

  final CourseMaterialGroup group;
  final Future<void> Function(CourseUploadFile) onOpenUpload;
  final Future<void> Function(CourseUploadFile) onCopyUpload;
  final Future<void> Function(CourseUploadFile) onDownloadUpload;
  final double? Function(int uploadId) downloadProgressOf;
  final bool Function(int uploadId) isDownloading;

  @override
  Widget build(BuildContext context) {
    final rows = <Widget>[];
    for (final activity in group.activities) {
      final uploads = activity.activeUploads;
      if (uploads.isEmpty) {
        rows.add(_MaterialActivityHeaderRow(activity: activity));
        continue;
      }
      for (final upload in uploads) {
        rows.add(
          _UploadFileRow(
            upload: upload,
            activityTitle: activity.title,
            onOpen: () => onOpenUpload(upload),
            onCopy: () => onCopyUpload(upload),
            onDownload: upload.allowDownload
                ? () => onDownloadUpload(upload)
                : null,
            downloading: isDownloading(upload.id),
            progress: downloadProgressOf(upload.id),
          ),
        );
      }
    }

    final p = AppPalette.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.only(
            left: 2,
            right: 2,
            bottom: AppSpace.sectionGap,
          ),
          child: Row(
            children: [
              Expanded(
                child: AppTruncatedText(
                  group.title,
                  style: Theme.of(context).textTheme.titleSmall?.copyWith(
                    color: p.muted,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              const SizedBox(width: AppSpace.sm),
              AppStatusBadge(
                '${group.uploadCount} 个文件',
                tone: AppStatusTone.neutral,
              ),
            ],
          ),
        ),
        SettingsSection(padTop: false, hasLeading: false, children: rows),
      ],
    );
  }
}

class _MaterialActivityHeaderRow extends StatelessWidget {
  const _MaterialActivityHeaderRow({required this.activity});

  final CourseMaterialActivity activity;

  @override
  Widget build(BuildContext context) {
    final desc = activity.plainDescription;
    return SettingsRow(
      title: activity.title.isEmpty ? '未命名资料' : activity.title,
      truncateTitle: true,
      subtitle: desc.isEmpty ? '暂无附件' : desc,
      subtitleMaxLines: 2,
      trailing: const AppStatusBadge('资料', tone: AppStatusTone.neutral),
    );
  }
}

class _UploadFileRow extends StatelessWidget {
  const _UploadFileRow({
    required this.upload,
    this.activityTitle,
    required this.onOpen,
    required this.onCopy,
    this.onDownload,
    this.downloading = false,
    this.progress,
  });

  final CourseUploadFile upload;
  final String? activityTitle;
  final VoidCallback onOpen;
  final VoidCallback onCopy;
  final VoidCallback? onDownload;
  final bool downloading;
  final double? progress;

  @override
  Widget build(BuildContext context) {
    final p = AppPalette.of(context);
    final theme = Theme.of(context);
    final dateText = _formatDate(upload.displayDate);
    final showActivity =
        activityTitle != null &&
        activityTitle!.isNotEmpty &&
        activityTitle != upload.name;

    return AppHoverSurface(
      outlined: false,
      quiet: true,
      borderRadius: BorderRadius.zero,
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpace.md,
        vertical: AppSpace.sm,
      ),
      onTap: onOpen,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                AppTruncatedText(
                  upload.name.isEmpty ? '未命名文件' : upload.name,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    fontWeight: FontWeight.w500,
                    color: p.ink,
                  ),
                ),
                const SizedBox(height: 6),
                Wrap(
                  spacing: AppSpace.sm,
                  runSpacing: 4,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    AppStatusBadge(
                      upload.typeBadgeLabel,
                      tone: _toneForType(upload.typeBadgeLabel),
                    ),
                    if (!upload.allowDownload)
                      const AppStatusBadge(
                        '仅在线查看',
                        tone: AppStatusTone.warning,
                      ),
                    Text(
                      upload.formattedSize,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: p.muted,
                      ),
                    ),
                    if (dateText != null)
                      Text(
                        dateText,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: p.muted,
                        ),
                      ),
                    if (showActivity)
                      ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 220),
                        child: AppTruncatedText(
                          activityTitle!,
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: p.muted,
                          ),
                        ),
                      ),
                  ],
                ),
                if (downloading) ...[
                  const SizedBox(height: 6),
                  LinearProgressIndicator(value: progress, minHeight: 3),
                ],
              ],
            ),
          ),
          const SizedBox(width: AppSpace.sm),
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (onDownload != null)
                AppIconButton(
                  tooltip: '下载文件',
                  icon: const Icon(AppIcons.download),
                  onPressed: downloading ? null : onDownload,
                ),
              AppIconButton(
                tooltip: '复制链接',
                icon: const Icon(AppIcons.copy),
                onPressed: onCopy,
              ),
              AppIconButton(
                tooltip: '在网页打开',
                icon: const Icon(AppIcons.externalLink),
                onPressed: onOpen,
              ),
            ],
          ),
        ],
      ),
    );
  }

  AppStatusTone _toneForType(String label) {
    switch (label) {
      case 'PDF':
        return AppStatusTone.danger;
      case 'PPT':
        return AppStatusTone.warning;
      case 'DOCX':
      case '代码':
        return AppStatusTone.accent;
      case '表格':
        return AppStatusTone.success;
      default:
        return AppStatusTone.neutral;
    }
  }
}

class _BulletinListRow extends StatelessWidget {
  const _BulletinListRow({
    required this.bulletin,
    required this.selected,
    required this.onTap,
  });

  final CourseBulletin bulletin;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final p = AppPalette.of(context);
    final theme = Theme.of(context);
    final dateText = _formatDate(bulletin.displayDate);
    final summary = bulletin.summary;
    final attachCount = bulletin.activeUploads.length;

    return AppHoverSurface(
      outlined: false,
      borderRadius: BorderRadius.zero,
      backgroundColor: selected ? p.accentSoft : Colors.transparent,
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpace.md,
        vertical: AppSpace.sm,
      ),
      onTap: onTap,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          AppTruncatedText(
            bulletin.title.isEmpty ? '无标题公告' : bulletin.title,
            style: theme.textTheme.titleSmall?.copyWith(
              fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
              color: selected ? p.primary : p.ink,
            ),
          ),
          if (summary.isNotEmpty) ...[
            const SizedBox(height: 4),
            Text(
              summary,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.bodySmall?.copyWith(color: p.muted),
            ),
          ],
          const SizedBox(height: 6),
          Wrap(
            spacing: AppSpace.sm,
            runSpacing: 4,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              if (bulletin.authorName.isNotEmpty)
                Text(
                  bulletin.authorName,
                  style: theme.textTheme.bodySmall?.copyWith(color: p.muted),
                ),
              if (dateText != null)
                Text(
                  dateText,
                  style: theme.textTheme.bodySmall?.copyWith(color: p.muted),
                ),
              if (attachCount > 0)
                AppStatusBadge('$attachCount 个附件', tone: AppStatusTone.accent),
            ],
          ),
        ],
      ),
    );
  }
}

class _BulletinReaderContent extends StatelessWidget {
  const _BulletinReaderContent({
    required this.bulletin,
    required this.onOpenUpload,
    required this.onCopyUpload,
    required this.onDownloadUpload,
    required this.downloadProgressOf,
    required this.isDownloading,
  });

  final CourseBulletin bulletin;
  final Future<void> Function(CourseUploadFile) onOpenUpload;
  final Future<void> Function(CourseUploadFile) onCopyUpload;
  final Future<void> Function(CourseUploadFile) onDownloadUpload;
  final double? Function(int uploadId) downloadProgressOf;
  final bool Function(int uploadId) isDownloading;

  @override
  Widget build(BuildContext context) {
    final p = AppPalette.of(context);
    final theme = Theme.of(context);
    final dateText = _formatDateTime(bulletin.displayDate);
    final body = bulletin.plainTextContent;
    final uploads = bulletin.activeUploads;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SelectableText(
          bulletin.title.isEmpty ? '无标题公告' : bulletin.title,
          style: theme.textTheme.titleLarge?.copyWith(
            fontWeight: FontWeight.w600,
            color: p.ink,
          ),
        ),
        const SizedBox(height: AppSpace.sm),
        Wrap(
          spacing: AppSpace.md,
          runSpacing: AppSpace.xs,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            if (bulletin.authorName.isNotEmpty)
              AppStatusBadge(bulletin.authorName, tone: AppStatusTone.neutral),
            if (dateText != null)
              Text(
                dateText,
                style: theme.textTheme.bodySmall?.copyWith(color: p.muted),
              ),
          ],
        ),
        const SizedBox(height: AppSpace.md),
        Divider(height: 1, thickness: 1, color: p.divider),
        const SizedBox(height: AppSpace.md),
        SelectableText(
          body.isEmpty ? '该公告暂无正文内容。' : body,
          style: theme.textTheme.bodyMedium?.copyWith(
            height: 1.65,
            color: p.ink,
          ),
        ),
        if (uploads.isNotEmpty) ...[
          const SizedBox(height: AppSpace.lg),
          Row(
            children: [
              Expanded(
                child: Text(
                  '公告附件',
                  style: theme.textTheme.titleSmall?.copyWith(
                    color: p.muted,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              AppStatusBadge(
                '${uploads.length} 个文件',
                tone: AppStatusTone.neutral,
              ),
            ],
          ),
          const SizedBox(height: AppSpace.sectionGap),
          SettingsSection(
            padTop: false,
            hasLeading: false,
            children: [
              for (final upload in uploads)
                _UploadFileRow(
                  upload: upload,
                  onOpen: () => onOpenUpload(upload),
                  onCopy: () => onCopyUpload(upload),
                  onDownload: upload.allowDownload
                      ? () => onDownloadUpload(upload)
                      : null,
                  downloading: isDownloading(upload.id),
                  progress: downloadProgressOf(upload.id),
                ),
            ],
          ),
        ],
      ],
    );
  }
}

/// Mobile / narrow detail screen for a single course bulletin.
class CourseBulletinDetailPage extends StatelessWidget {
  const CourseBulletinDetailPage({
    super.key,
    required this.bulletin,
    required this.onOpenUpload,
    required this.onCopyUpload,
    required this.onDownloadUpload,
    required this.downloadProgressOf,
    required this.isDownloading,
  });

  final CourseBulletin bulletin;
  final Future<void> Function(CourseUploadFile) onOpenUpload;
  final Future<void> Function(CourseUploadFile) onCopyUpload;
  final Future<void> Function(CourseUploadFile) onDownloadUpload;
  final double? Function(int uploadId) downloadProgressOf;
  final bool Function(int uploadId) isDownloading;

  @override
  Widget build(BuildContext context) {
    return SubpageScaffold(
      title: '公告详情',
      body: AppPageViewport(
        maxWidth: AppLayout.contentMaxWidth,
        builder: (context, insets) {
          final padX = AppSpace.pageXOf(context);
          return SingleChildScrollView(
            padding: EdgeInsets.fromLTRB(
              insets.left + padX,
              AppSpace.md,
              insets.right + padX,
              insets.bottom + AppSpace.lg,
            ),
            child: Panel(
              outlined: true,
              padding: const EdgeInsets.all(AppSpace.lg),
              child: _BulletinReaderContent(
                bulletin: bulletin,
                onOpenUpload: onOpenUpload,
                onCopyUpload: onCopyUpload,
                onDownloadUpload: onDownloadUpload,
                downloadProgressOf: downloadProgressOf,
                isDownloading: isDownloading,
              ),
            ),
          );
        },
      ),
    );
  }
}

String? _formatDate(DateTime? dt) {
  if (dt == null) return null;
  final local = dt.toLocal();
  final y = local.year.toString().padLeft(4, '0');
  final m = local.month.toString().padLeft(2, '0');
  final d = local.day.toString().padLeft(2, '0');
  return '$y-$m-$d';
}

String? _formatDateTime(DateTime? dt) {
  if (dt == null) return null;
  final local = dt.toLocal();
  final date = _formatDate(local)!;
  final hh = local.hour.toString().padLeft(2, '0');
  final mm = local.minute.toString().padLeft(2, '0');
  return '$date $hh:$mm';
}
