import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:xmu_hub/app/app_checkbox.dart';
import 'package:xmu_hub/app/app_dialogs.dart';
import 'package:xmu_hub/app/app_toast.dart';
import 'package:xmu_hub/app/chrome.dart';
import 'package:xmu_hub/app/destinations.dart';
import 'package:xmu_hub/app/shell_tab_scope.dart';
import 'package:xmu_hub/core/theme/app_tokens.dart';
import 'ta_assignment_controller.dart';
import 'ta_csv_review_dialog.dart';
import 'ta_models.dart';
import 'ta_providers.dart';
import 'ta_repository.dart';
import 'ta_score_field.dart';
import 'ta_score_history_dialog.dart';
import 'ta_widgets.dart';

class TaAssignmentPage extends ConsumerStatefulWidget {
  const TaAssignmentPage({
    super.key,
    required this.repository,
    required this.courseId,
    required this.assignment,
  });
  final TaGradingRepository repository;
  final int courseId;
  final TaAssignment assignment;
  @override
  ConsumerState<TaAssignmentPage> createState() => _TaAssignmentPageState();
}

class _TaAssignmentPageState extends ConsumerState<TaAssignmentPage>
    with WidgetsBindingObserver, ShellTabAware<TaAssignmentPage> {
  @override
  AppDestination get shellTab => AppDestination.study;
  @override
  void onShellTabHidden() {
    super.onShellTabHidden();
    _controller.stop();
  }

  late final TaAssignmentController _controller;
  late Future<void> _loading;
  final _searchController = TextEditingController();
  String _search = '';
  int _submissionFilter = 0;
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _controller = TaAssignmentController(
      repository: widget.repository,
      courseId: widget.courseId,
      assignment: widget.assignment,
      canPoll: () {
        final state = WidgetsBinding.instance.lifecycleState;
        return (state == null || state == AppLifecycleState.resumed) &&
            (ModalRoute.of(context)?.isCurrent ?? true);
      },
      onMessage: (text, {required error}) =>
          AppToast.show(context, text, error: error),
    )..addListener(_rebuild);
    _loading = _controller.load();
  }

  void _rebuild() => setState(() {});

  @override
  void dispose() {
    _controller.dispose();
    _searchController.dispose();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed) _controller.cancelPolling();
  }

  void _message(String text) {
    if (mounted) {
      AppToast.show(context, text);
    }
  }

  Future<void> _submit() async {
    if (_controller.batchRunning ||
        _controller.savingStudent != null ||
        !_controller.active) {
      return;
    }
    final yes = await showAppConfirmDialog(
      context,
      title: '确认提交成绩',
      message:
          '作业：${widget.assignment.title}\n将逐条处理 ${_controller.rows.where((r) => r.status == TaRowStatus.ready).length} 行成绩。'
          '\n${_controller.overwrite ? '允许覆盖已有成绩' : '已有成绩将跳过'}'
          '\n${_controller.allowUnsubmitted ? '允许为未提交学生评分' : '未提交学生将跳过'}',
      cancelLabel: '取消',
      confirmLabel: '确认提交',
    );
    if (yes != true || !mounted || !_controller.active) {
      return;
    }
    await _controller.submit();
  }

  Future<void> _openScoreHistory(TaStudent student) async {
    if (!_controller.active) return;
    await showDialog<void>(
      context: context,
      builder: (context) => Consumer(
        builder: (context, ref, _) {
          if (!identical(
                ref.watch(taRepositoryProvider).valueOrNull,
                widget.repository,
              ) ||
              !_controller.active) {
            return AppNoticeDialog(
              title: '当前页面已失效',
              message: '请返回后重新打开作业',
              onClose: () => Navigator.pop(context),
            );
          }
          return TaScoreHistoryDialog(
            repository: _controller.repository,
            activityId: widget.assignment.id,
            student: student,
          );
        },
      ),
    );
  }

  Future<void> _openCsvReview() async {
    if (!_controller.active) {
      return;
    }
    try {
      await showDialog<void>(
        context: context,
        barrierDismissible: false,
        builder: (dialogContext) => Consumer(
          builder: (context, dialogRef, _) {
            if (!identical(
                  dialogRef.watch(taRepositoryProvider).valueOrNull,
                  widget.repository,
                ) ||
                !_controller.active) {
              return AppNoticeDialog(
                title: '当前页面已失效',
                message: '请返回后重新选择账号与作业。',
                onClose: () => Navigator.pop(context),
              );
            }
            return TaCsvReviewDialog(
              changes: _controller,
              readRows: () => _controller.rows,
              readError: () => _controller.csvError,
              isImporting: () => _controller.importing,
              isBatchRunning: () => _controller.batchRunning,
              readOverwrite: () => _controller.overwrite,
              readAllowUnsubmitted: () => _controller.allowUnsubmitted,
              onOverwriteChanged: _controller.setOverwrite,
              onAllowUnsubmittedChanged: _controller.setAllowUnsubmitted,
              onImport: () =>
                  _controller.importCsv(ref.read(taCsvReaderProvider)),
              onSubmit: _submit,
              onStopBatch: _controller.stopBatch,
            );
          },
        ),
      );
    } finally {
      if (mounted) setState(() {});
    }
  }

  @override
  Widget build(BuildContext context) {
    if (!identical(
      ref.watch(taRepositoryProvider).valueOrNull,
      widget.repository,
    )) {
      return PageScaffold(
        onBack: () => Navigator.of(context).maybePop(),
        title: '修改作业',
        child: Center(child: Text('账号已变更，请返回重新选择课程')),
      );
    }
    if (!_controller.active) {
      return PageScaffold(
        onBack: () => Navigator.of(context).maybePop(),
        title: '修改作业',
        child: Center(child: Text('处理已停止，请返回重新打开作业')),
      );
    }
    final p = AppPalette.of(context);
    // Narrow chrome reserves space for navigation and actions. Keep the
    // assignment summary on the full content width so dates remain readable.
    final narrowHeader =
        MediaQuery.sizeOf(context).width < AppLayout.shellBreakpoint;
    return PopScope(
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) {
          _controller.stop();
        }
      },
      child: PageScaffold(
        onBack: () => Navigator.of(context).maybePop(),
        title: widget.assignment.title,
        subtitleWidget: narrowHeader
            ? null
            : TaAssignmentSummaryBar(assignment: _controller.summary),
        child: Material(
          color: p.canvas,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (narrowHeader)
                Padding(
                  padding: EdgeInsets.symmetric(
                    horizontal: AppSpace.pageXOf(context),
                    vertical: AppSpace.xs,
                  ),
                  child: TaAssignmentSummaryBar(
                    assignment: _controller.summary,
                  ),
                ),
              Expanded(
                child: FutureBuilder<void>(
                  future: _loading,
                  builder: (context, snapshot) {
                    if (snapshot.hasError && !_controller.rosterReady) {
                      return TaFailureView(
                        error: snapshot.error!,
                        retry: () => setState(() {
                          _loading = _controller.load();
                        }),
                      );
                    }
                    if (!_controller.rosterReady) {
                      return const Center(child: CircularProgressIndicator());
                    }
                    final visible = _controller.students
                        .where(
                          (s) =>
                              '${s.number} ${s.name}'.contains(_search) &&
                              (_submissionFilter == 0 ||
                                  (_submissionFilter == 1
                                      ? s.submitted
                                      : !s.submitted)),
                        )
                        .toList();
                    final blocked =
                        _controller.batchRunning ||
                        _controller.importing ||
                        _controller.zipBusy ||
                        _controller.savingStudent != null;
                    return Padding(
                      padding: const EdgeInsets.fromLTRB(24, 6, 24, 12),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          if (_controller.building ||
                              _controller.zipMessage != null)
                            Padding(
                              padding: const EdgeInsets.symmetric(vertical: 8),
                              child: Row(
                                children: [
                                  if (_controller.building)
                                    const Padding(
                                      padding: EdgeInsets.only(right: 8),
                                      child: SizedBox(
                                        width: 14,
                                        height: 14,
                                        child: CircularProgressIndicator(
                                          strokeWidth: 2,
                                        ),
                                      ),
                                    ),
                                  Expanded(
                                    child: Text(
                                      _controller.zipMessage ?? '正在打包',
                                      style: Theme.of(
                                        context,
                                      ).textTheme.bodySmall,
                                    ),
                                  ),
                                  TextButton(
                                    onPressed:
                                        _controller.zipBusy ||
                                            _controller.zipCoolingDown
                                        ? null
                                        : _controller.checkZip,
                                    child: const Text('检查状态'),
                                  ),
                                ],
                              ),
                            ),
                          Expanded(
                            child: Card(
                              key: const ValueKey('ta-roster-workspace'),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: [
                                  Padding(
                                    padding: const EdgeInsets.all(12),
                                    child: _studentToolbar(blocked),
                                  ),
                                  Divider(height: 1, color: p.border),
                                  Expanded(
                                    child: LayoutBuilder(
                                      builder: (context, bounds) {
                                        final table = Column(
                                          children: [
                                            _studentTableRow(
                                              null,
                                              visible,
                                              heading: true,
                                              blocked: blocked,
                                            ),
                                            Expanded(
                                              child: ListView.builder(
                                                key: const ValueKey(
                                                  'ta-assignment-scroll',
                                                ),
                                                // Rows are single-line. Known extents avoid
                                                // measuring preceding rows during scrolling.
                                                // Grow with accessibility text, not row data.
                                                itemExtent:
                                                    48 *
                                                    (MediaQuery.textScalerOf(
                                                              context,
                                                            ).scale(14) /
                                                            14)
                                                        .clamp(
                                                          1.0,
                                                          double.infinity,
                                                        ),
                                                itemCount: visible.length,
                                                itemBuilder: (_, i) =>
                                                    _studentTableRow(
                                                      visible[i],
                                                      visible,
                                                      blocked: blocked,
                                                    ),
                                              ),
                                            ),
                                          ],
                                        );
                                        if (bounds.maxWidth >= 760) {
                                          return table;
                                        }
                                        // Desktop ScrollView already provides a themed scrollbar
                                        // attached to its own horizontal position.
                                        return SingleChildScrollView(
                                          scrollDirection: Axis.horizontal,
                                          child: SizedBox(
                                            width: 760,
                                            height: bounds.maxHeight,
                                            child: table,
                                          ),
                                        );
                                      },
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                          const SizedBox(height: 8),
                          Text(
                            '显示 ${visible.length} 人',
                            style: Theme.of(
                              context,
                            ).textTheme.bodySmall?.copyWith(color: p.muted),
                          ),
                        ],
                      ),
                    );
                  },
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  void _changeSelection(VoidCallback change) {
    setState(() {
      change();
    });
  }

  Future<void> _downloadPackage() async {
    try {
      if (!await launchUrl(
        _controller.zip!.download!,
        mode: LaunchMode.externalApplication,
      )) {
        _message('无法打开下载链接');
      }
    } catch (_) {
      _message('无法打开下载链接');
    }
  }

  Widget _studentToolbar(bool blocked) {
    final p = AppPalette.of(context);
    final selected = _controller.selected.isNotEmpty;
    final targets = _controller.packTargets;
    final style =
        Theme.of(context).textTheme.labelLarge ?? AppTypography.control;
    final digits = List.filled(
      _controller.students.length.toString().length,
      '8',
    ).join();
    double labelWidth(String label) {
      final painter = TextPainter(
        text: TextSpan(text: label, style: style),
        textDirection: Directionality.of(context),
        textScaler: MediaQuery.textScalerOf(context),
      )..layout();
      final width = painter.width.ceilToDouble();
      painter.dispose();
      return width;
    }

    // Reserve the largest count in this roster so selecting, clearing and
    // changing the eligible subset do not move the table header.
    final packLabelWidth = labelWidth('打包全部已提交 $digits');
    final downloadLabelWidth = labelWidth('下载打包');
    final packWidth =
        (packLabelWidth > downloadLabelWidth
            ? packLabelWidth
            : downloadLabelWidth) +
        48;
    final importWidth = labelWidth('导入成绩') + 48;
    final selectionWidth = labelWidth('已选 $digits 人') + AppSpace.xs + 32;
    final extent = AppDensity.controlHeight(context);
    final hasDownload =
        _controller.zip?.download != null && !_controller.building;
    final pack = AppButton(
      key: const ValueKey('ta-pack'),
      compact: true,
      kind: selected ? AppButtonKind.primary : AppButtonKind.secondary,
      label: _controller.downloadMatchesScope
          ? '下载打包'
          : '${selected ? '打包所选已提交' : '打包全部已提交'} ${targets.length}',
      icon: _controller.downloadMatchesScope
          ? AppIcons.download
          : AppIcons.archive,
      onPressed: _controller.downloadMatchesScope
          ? _downloadPackage
          : blocked || _controller.building || targets.isEmpty
          ? null
          : _controller.pack,
    );
    final importAction = AppButton(
      compact: true,
      label: '导入成绩',
      kind: selected ? AppButtonKind.secondary : AppButtonKind.primary,
      icon: AppIcons.upload,
      onPressed:
          _controller.detail?.canGrade != true ||
              _controller.batchRunning ||
              _controller.savingStudent != null
          ? null
          : _openCsvReview,
    );
    final selection = SizedBox(
      width: selectionWidth,
      height: extent,
      child: selected
          ? Row(
              children: [
                Expanded(
                  child: Text(
                    '已选 ${_controller.selected.length} 人',
                    style: style.copyWith(color: p.ink),
                  ),
                ),
                const SizedBox(width: AppSpace.xs),
                AppIconButton(
                  tooltip: '取消选择',
                  extent: 32,
                  icon: const Icon(AppIcons.close, size: 15),
                  onPressed: blocked
                      ? null
                      : () => _changeSelection(
                          () => _controller.selected.clear(),
                        ),
                ),
              ],
            )
          : null,
    );
    final menu = SizedBox(
      width: extent,
      child: hasDownload
          ? AppActionMenu<String>(
              tooltip: '下载选项',
              enabled: !blocked && !_controller.building,
              actions: [
                if (_controller.downloadMatchesScope)
                  const AppMenuAction(
                    'repack',
                    '重新打包当前范围',
                    icon: AppIcons.archive,
                  ),
                if (!_controller.downloadMatchesScope)
                  const AppMenuAction(
                    'download',
                    '下载上次打包',
                    icon: AppIcons.download,
                  ),
                const AppMenuAction('copy', '复制下载链接', icon: AppIcons.copy),
              ],
              onSelected: (action) async {
                if (action == 'repack') {
                  if (!blocked && !_controller.building && targets.isNotEmpty) {
                    await _controller.pack();
                  }
                } else if (action == 'download') {
                  await _downloadPackage();
                } else {
                  await Clipboard.setData(
                    ClipboardData(text: _controller.zip!.download.toString()),
                  );
                  _message('下载链接已复制');
                }
              },
            )
          : null,
    );
    return LayoutBuilder(
      builder: (context, bounds) {
        final filterWidth = (112 * MediaQuery.textScalerOf(context).scale(1))
            .clamp(0.0, bounds.maxWidth);
        final operationsWidth =
            packWidth + importWidth + selectionWidth + AppSpace.xs * 2;
        final fixedControlsWidth = filterWidth + extent * 2 + AppSpace.xs * 3;
        // Let search use the remaining space before moving actions to a new row.
        final searchWidth =
            (bounds.maxWidth -
                    operationsWidth -
                    AppSpace.md -
                    fixedControlsWidth)
                .clamp(120.0, 230.0);
        final controlsWidth = searchWidth + fixedControlsWidth;
        return Wrap(
          key: const ValueKey('ta-roster-toolbar'),
          spacing: AppSpace.md,
          runSpacing: AppSpace.xs,
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            SizedBox(
              width: controlsWidth.clamp(0.0, bounds.maxWidth),
              child: Wrap(
                spacing: AppSpace.xs,
                runSpacing: AppSpace.xs,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  SizedBox(
                    width: searchWidth.clamp(0.0, bounds.maxWidth),
                    child: AppSearchField(
                      controller: _searchController,
                      compact: true,
                      hintText: '搜索姓名或学号',
                      onChanged: (v) => setState(() => _search = v),
                    ),
                  ),
                  AppShellSelect<int>(
                    key: const ValueKey('ta-submission-filter'),
                    semanticLabel: '筛选提交状态',
                    value: _submissionFilter,
                    items: const [0, 1, 2],
                    labelOf: (v) => ['全部学生', '已提交', '未提交'][v],
                    width: filterWidth,
                    menuWidth: 160,
                    compact: false,
                    onChanged: (v) => setState(() => _submissionFilter = v),
                  ),
                  AppRefreshButton(
                    extent: extent,
                    tooltip: '更新名单和成绩',
                    busy:
                        _controller.refreshingRoster ||
                        _controller.savingStudent != null,
                    onRefresh: () async {
                      if (_controller.batchRunning ||
                          _controller.refreshingRoster ||
                          _controller.savingStudent != null) {
                        return;
                      }
                      final pending = _controller.load(refreshSummary: true);
                      setState(() {
                        _loading = pending;
                      });
                      await pending;
                    },
                  ),
                  menu,
                ],
              ),
            ),
            SizedBox(
              width:
                  controlsWidth + operationsWidth + AppSpace.md >
                      bounds.maxWidth
                  ? bounds.maxWidth
                  : operationsWidth,
              child: Wrap(
                spacing: AppSpace.xs,
                runSpacing: AppSpace.xs,
                alignment: operationsWidth <= bounds.maxWidth
                    ? WrapAlignment.end
                    : WrapAlignment.start,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  if (operationsWidth <= bounds.maxWidth) selection,
                  SizedBox(
                    width: packWidth.clamp(0.0, bounds.maxWidth),
                    child: pack,
                  ),
                  SizedBox(
                    width: importWidth.clamp(0.0, bounds.maxWidth),
                    child: importAction,
                  ),
                  if (operationsWidth > bounds.maxWidth) selection,
                ],
              ),
            ),
          ],
        );
      },
    );
  }

  Widget _studentTableRow(
    TaStudent? student,
    List<TaStudent> visible, {
    bool heading = false,
    bool blocked = false,
  }) {
    final p = AppPalette.of(context);
    // Only the header needs roster-wide selection state. Student rows are
    // constructed while scrolling and must only read their own selection.
    final all =
        heading &&
        visible.isNotEmpty &&
        visible.every((s) => _controller.selected.contains(s.id));
    final some =
        heading &&
        (all || visible.any((s) => _controller.selected.contains(s.id)));
    final score =
        student?.score?.toString().replaceFirst(RegExp(r'\.0$'), '') ?? '';
    return Container(
      key: ValueKey('ta-row-${student?.id ?? 'header'}'),
      constraints: const BoxConstraints(minHeight: 48),
      decoration: BoxDecoration(
        color: heading
            ? p.content
            : _controller.selected.contains(student?.id)
            ? p.primary.withValues(alpha: .06)
            : null,
        border: Border(bottom: BorderSide(color: p.border)),
      ),
      child: Row(
        children: [
          SizedBox(
            width: 42,
            child: AppCheckbox(
              key: ValueKey('ta-select-${student?.id ?? 'all'}'),
              label: heading
                  ? (all ? '取消全选当前列表' : '全选当前列表')
                  : '选择 ${student!.name}',
              value: heading
                  ? all
                        ? true
                        : some
                        ? null
                        : false
                  : _controller.selected.contains(student!.id),
              onChanged: blocked
                  ? null
                  : (v) => _changeSelection(() {
                      if (heading) {
                        if (all) {
                          _controller.selected.removeAll(
                            visible.map((s) => s.id),
                          );
                        } else {
                          _controller.selected.addAll(visible.map((s) => s.id));
                        }
                      } else {
                        v == true
                            ? _controller.selected.add(student!.id)
                            : _controller.selected.remove(student!.id);
                      }
                    }),
            ),
          ),
          SizedBox(
            width: 148,
            child: AppTruncatedText(
              heading ? '姓名' : student!.name,
              style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                fontWeight: heading ? FontWeight.w500 : FontWeight.normal,
              ),
            ),
          ),
          Expanded(
            flex: 3,
            child: Text(
              heading ? '学号' : student!.number,
              style: AppTypography.tabular(
                (Theme.of(context).textTheme.bodySmall ?? AppTypography.caption)
                    .copyWith(color: p.muted),
              ),
            ),
          ),
          SizedBox(
            width: 96,
            child: heading
                ? Text('状态', style: TextStyle(color: p.muted, fontSize: 12))
                : Row(
                    children: [
                      Text(
                        student!.submitted ? '已交' : '未交',
                        style: TextStyle(
                          fontSize: 12,
                          color: student.submitted ? p.success : p.muted,
                        ),
                      ),
                      if (student.hasAttachments) ...[
                        const SizedBox(width: 6),
                        AppTooltipAnchor(
                          child: Tooltip(
                            message: '有附件',
                            child: Icon(
                              AppIcons.attachment,
                              size: 14,
                              color: p.muted,
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
          ),
          SizedBox(
            width: 96,
            child: Text(
              heading ? '附件大小' : taAttachmentSize(student!.attachmentBytes),
              style: AppTypography.tabular(
                TextStyle(color: p.muted, fontSize: 12),
              ),
            ),
          ),
          SizedBox(
            width: 108,
            child: heading
                ? Text('成绩', style: TextStyle(color: p.muted, fontSize: 12))
                : Padding(
                    padding: const EdgeInsets.only(right: 4, top: 5, bottom: 5),
                    child: TaScoreField(
                      key: ValueKey('ta-score-${student!.id}'),
                      name: student.name,
                      showDisabledField: !student.submitted,
                      value: _controller.scoreDrafts[student.id] ?? score,
                      hint: !student.submitted
                          ? '未提交'
                          : student.scoreChecked
                          ? '未评分'
                          : '—',
                      enabled:
                          !blocked &&
                          _controller.detail?.canGrade == true &&
                          student.submitted,
                      saving: _controller.savingStudent == student.id,
                      readOnlyReason: !student.submitted
                          ? '未提交'
                          : _controller.detail == null
                          ? '正在核对评分权限'
                          : !_controller.detail!.canGrade
                          ? '本作业只读'
                          : null,
                      onChanged: (v) => _controller.scoreDrafts[student.id] = v,
                      onSubmitted: (v) => _controller.saveInline(student, v),
                    ),
                  ),
          ),
          SizedBox(
            width: 40,
            child: heading
                ? Text('操作', style: TextStyle(color: p.muted, fontSize: 12))
                : Align(
                    alignment: Alignment.centerLeft,
                    child: AppIconButton(
                      key: ValueKey('ta-score-history-${student!.id}'),
                      tooltip: '查看评分记录',
                      extent: 32,
                      icon: const Icon(AppIcons.history, size: 18),
                      onPressed:
                          _controller.savingStudent != null ||
                              _controller.batchRunning
                          ? null
                          : () => _openScoreHistory(student),
                    ),
                  ),
          ),
        ],
      ),
    );
  }
}
