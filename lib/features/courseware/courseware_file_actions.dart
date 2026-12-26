part of 'courseware_page.dart';

// File actions use the page's existing state and rebuild callback.
extension _CoursewareFileActions on _CoursewarePageState {
  Future<void> _openUploadInWeb(CourseUploadFile upload) async {
    await openCampusWebsite(
      context,
      title: upload.name.isEmpty ? '课件预览' : upload.name,
      url: upload.blobUrl,
    );
  }

  Future<void> _copyUploadLink(CourseUploadFile upload) async {
    await Clipboard.setData(ClipboardData(text: upload.blobUrl.toString()));
    if (!mounted) return;
    AppToast.show(context, '已复制文件链接');
  }

  Future<void> _saveUpload(
    CourseUploadFile upload,
    StateSetter setState,
  ) async {
    if (!upload.allowDownload || upload.deleted) {
      AppToast.show(context, '该文件仅支持在线查看');
      return;
    }
    if (_downloadProgress.containsKey(upload.id)) return;

    final fileName = _safeFileName(upload.name, fallbackId: upload.id);
    final ext = upload.extension;
    final repo = ref.read(coursewareRepositoryProvider);

    try {
      String? savePath;
      var shareAfter = false;

      if (ref.read(deviceCapabilitiesProvider).isDesktop) {
        final location = await file_selector.getSaveLocation(
          suggestedName: fileName,
          acceptedTypeGroups: [
            if (ext.isNotEmpty)
              file_selector.XTypeGroup(
                label: upload.typeBadgeLabel,
                extensions: [ext],
              ),
          ],
        );
        if (location == null) {
          if (mounted) AppToast.show(context, '已取消保存');
          return;
        }
        savePath = location.path;
      } else {
        final dir = await getTemporaryDirectory();
        savePath = '${dir.path}/$fileName';
        shareAfter = true;
      }

      if (!mounted) return;
      setState(() => _downloadProgress[upload.id] = 0);

      await repo.downloadUpload(
        upload,
        savePath: savePath,
        onProgress: (received, total) {
          if (!mounted) return;
          setState(() {
            _downloadProgress[upload.id] = total > 0
                ? (received / total).clamp(0.0, 1.0)
                : null;
          });
        },
      );

      if (!mounted) return;
      if (shareAfter) {
        await SharePlus.instance.share(
          ShareParams(files: [XFile(savePath)], title: fileName),
        );
        if (mounted) AppToast.show(context, '已下载并交给系统打开');
      } else {
        AppToast.show(context, '已保存 $fileName');
      }
    } catch (_) {
      if (mounted) {
        AppToast.show(context, '下载失败，请稍后重试或改用网页打开', error: true);
      }
    } finally {
      if (mounted) {
        setState(() => _downloadProgress.remove(upload.id));
      }
    }
  }
}

String _safeFileName(String raw, {required int fallbackId}) {
  final cleaned = raw
      .trim()
      .replaceAll(RegExp(r'[<>:"/\\|?*\x00-\x1F]'), '_')
      .replaceAll(RegExp(r'\s+'), ' ');
  if (cleaned.isEmpty) return 'courseware_$fallbackId';
  return cleaned;
}
