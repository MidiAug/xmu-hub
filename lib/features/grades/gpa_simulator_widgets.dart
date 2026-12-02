part of 'gpa_simulator_page.dart';

// Form values and controllers remain owned by the page's State.
extension _GpaSimulatorWidgets on _GpaSimulatorPageState {
  Future<SimulatedCourseOverride?> _showScoreEditDialog({
    required String title,
    required String subtitle,
    required bool graduate,
    double? initialScore,
    String? initialLetter,
    double? initialPoints,
  }) {
    var mode = graduate
        ? SimulatedScoreInputMode.points
        : initialLetter != null
        ? SimulatedScoreInputMode.grade
        : initialPoints != null && initialScore == null
        ? SimulatedScoreInputMode.points
        : SimulatedScoreInputMode.score;
    var letter = initialLetter ?? 'A-';
    final scoreCtrl = TextEditingController(
      text: initialScore == null ? '' : _formatScoreValue(initialScore),
    );
    final pointsCtrl = TextEditingController(
      text: initialPoints == null ? '' : initialPoints.toStringAsFixed(2),
    );
    String? error;

    return showDialog<SimulatedCourseOverride>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setModalState) {
          final p = AppPalette.of(context);
          final previewPoints = switch (mode) {
            SimulatedScoreInputMode.score =>
              double.tryParse(scoreCtrl.text.trim()) != null
                  ? xmuUndergraduatePointsForScore(
                      double.parse(scoreCtrl.text.trim()),
                    )
                  : null,
            SimulatedScoreInputMode.grade => xmuUndergraduatePointsForLetter(
              letter,
            ),
            SimulatedScoreInputMode.points => double.tryParse(
              pointsCtrl.text.trim(),
            ),
          };
          return AppDialogFrame(
            maxWidth: 420,
            child: Padding(
              padding: const EdgeInsets.all(20),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            AppTruncatedText(
                              title,
                              style: Theme.of(context).textTheme.titleMedium,
                            ),
                            const SizedBox(height: 4),
                            Text(
                              subtitle,
                              style: TextStyle(fontSize: 12, color: p.muted),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 8),
                      const AppSheetCloseButton(),
                    ],
                  ),
                  const SizedBox(height: 16),
                  if (!graduate) ...[
                    AppSegmentedControl<SimulatedScoreInputMode>(
                      expanded: true,
                      compact: true,
                      value: mode,
                      segments: const [
                        AppSegment(
                          value: SimulatedScoreInputMode.score,
                          label: '百分制',
                        ),
                        AppSegment(
                          value: SimulatedScoreInputMode.grade,
                          label: '等级',
                        ),
                        AppSegment(
                          value: SimulatedScoreInputMode.points,
                          label: '绩点',
                        ),
                      ],
                      onChanged: (next) => setModalState(() {
                        mode = next;
                        error = null;
                      }),
                    ),
                    const SizedBox(height: 12),
                  ],
                  if (mode == SimulatedScoreInputMode.score)
                    TextField(
                      key: const ValueKey('sim-dialog-score'),
                      controller: scoreCtrl,
                      keyboardType: const TextInputType.numberWithOptions(
                        decimal: true,
                      ),
                      decoration: const InputDecoration(
                        labelText: '预计百分制成绩',
                        hintText: '0 到 100',
                      ),
                      onChanged: (_) => setModalState(() => error = null),
                    )
                  else if (mode == SimulatedScoreInputMode.grade)
                    AppShellSelect<String>(
                      key: const ValueKey('sim-dialog-grade'),
                      plain: true,
                      compact: false,
                      semanticLabel: '选择预计等级',
                      value: letter,
                      items: xmuLetterGrades,
                      labelOf: (item) =>
                          '$item  绩点 ${xmuUndergraduatePointsForLetter(item)?.toStringAsFixed(1) ?? '—'}',
                      onChanged: (next) => setModalState(() {
                        letter = next;
                        error = null;
                      }),
                    )
                  else
                    TextField(
                      key: const ValueKey('sim-dialog-points'),
                      controller: pointsCtrl,
                      keyboardType: const TextInputType.numberWithOptions(
                        decimal: true,
                      ),
                      decoration: const InputDecoration(
                        labelText: '预计绩点',
                        hintText: '如 3.7',
                      ),
                      onChanged: (_) => setModalState(() => error = null),
                    ),
                  if (previewPoints != null) ...[
                    const SizedBox(height: 8),
                    Text(
                      '预计计入绩点 ${previewPoints.toStringAsFixed(2)}',
                      style: TextStyle(fontSize: 12, color: p.muted),
                    ),
                  ],
                  if (error != null) ...[
                    const SizedBox(height: 8),
                    Text(
                      error!,
                      style: TextStyle(fontSize: 12, color: p.danger),
                    ),
                  ],
                  const SizedBox(height: 16),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.end,
                    children: [
                      AppButton(
                        label: '取消',
                        kind: AppButtonKind.quiet,
                        compact: true,
                        onPressed: () => Navigator.of(context).pop(),
                      ),
                      const SizedBox(width: 8),
                      AppButton(
                        key: const ValueKey('sim-dialog-confirm'),
                        label: '应用模拟',
                        compact: true,
                        onPressed: () {
                          switch (mode) {
                            case SimulatedScoreInputMode.score:
                              final parsed = double.tryParse(
                                scoreCtrl.text.trim(),
                              );
                              if (parsed == null ||
                                  !parsed.isFinite ||
                                  parsed < 0 ||
                                  parsed > 100) {
                                setModalState(
                                  () => error = '请输入 0 到 100 之间的分数',
                                );
                                return;
                              }
                              Navigator.of(context).pop(
                                SimulatedCourseOverride(numericScore: parsed),
                              );
                            case SimulatedScoreInputMode.grade:
                              Navigator.of(context).pop(
                                SimulatedCourseOverride(letterGrade: letter),
                              );
                            case SimulatedScoreInputMode.points:
                              final parsed = double.tryParse(
                                pointsCtrl.text.trim(),
                              );
                              if (parsed == null ||
                                  !parsed.isFinite ||
                                  parsed < 0 ||
                                  parsed > 5) {
                                setModalState(() => error = '请输入 0 到 5 之间的绩点');
                                return;
                              }
                              Navigator.of(context).pop(
                                SimulatedCourseOverride(explicitPoints: parsed),
                              );
                          }
                        },
                      ),
                    ],
                  ),
                ],
              ),
            ),
          );
        },
      ),
    ).whenComplete(() {
      scoreCtrl.dispose();
      pointsCtrl.dispose();
    });
  }

  Widget _buildAddCourseForm(
    BuildContext context, {
    required bool graduate,
    required StateSetter setState,
  }) {
    final p = AppPalette.of(context);
    final effectiveMode = graduate
        ? SimulatedScoreInputMode.points
        : _inputMode;
    final previewPoints = switch (effectiveMode) {
      SimulatedScoreInputMode.score =>
        double.tryParse(_scoreController.text.trim()) != null
            ? xmuUndergraduatePointsForScore(
                double.parse(_scoreController.text.trim()),
              )
            : null,
      SimulatedScoreInputMode.grade => xmuUndergraduatePointsForLetter(
        _selectedLetter,
      ),
      SimulatedScoreInputMode.points => double.tryParse(
        _pointsController.text.trim(),
      ),
    };

    return Panel(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            '添加预计课程',
            style: TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.w600,
              color: p.ink,
            ),
          ),
          const SizedBox(height: 12),
          if (!graduate) ...[
            AppSegmentedControl<SimulatedScoreInputMode>(
              key: const ValueKey('sim-input-mode'),
              expanded: true,
              compact: true,
              value: _inputMode,
              segments: const [
                AppSegment(value: SimulatedScoreInputMode.score, label: '百分制'),
                AppSegment(value: SimulatedScoreInputMode.grade, label: '等级'),
                AppSegment(value: SimulatedScoreInputMode.points, label: '绩点'),
              ],
              onChanged: (mode) => setState(() {
                _inputMode = mode;
                _formError = null;
              }),
            ),
            const SizedBox(height: 12),
          ],
          TextField(
            key: const ValueKey('sim-add-title'),
            controller: _titleController,
            textInputAction: TextInputAction.next,
            decoration: const InputDecoration(
              labelText: '课程名称（选填）',
              hintText: '例如 操作系统',
            ),
          ),
          const SizedBox(height: 12),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SizedBox(
                width: 108,
                child: TextField(
                  key: const ValueKey('sim-add-credits'),
                  controller: _creditsController,
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                  textInputAction: TextInputAction.next,
                  decoration: const InputDecoration(
                    labelText: '学分',
                    hintText: '2.0',
                  ),
                  onChanged: (_) => setState(() => _formError = null),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: switch (effectiveMode) {
                  SimulatedScoreInputMode.score => TextField(
                    key: const ValueKey('sim-add-score'),
                    controller: _scoreController,
                    keyboardType: const TextInputType.numberWithOptions(
                      decimal: true,
                    ),
                    textInputAction: TextInputAction.done,
                    decoration: const InputDecoration(
                      labelText: '预计分数',
                      hintText: '0 到 100',
                    ),
                    onChanged: (_) => setState(() => _formError = null),
                    onSubmitted: (_) => _addCourse(graduate: graduate),
                  ),
                  SimulatedScoreInputMode.grade => AppShellSelect<String>(
                    key: const ValueKey('sim-add-grade'),
                    plain: true,
                    compact: false,
                    semanticLabel: '选择预计等级',
                    value: _selectedLetter,
                    items: xmuLetterGrades,
                    labelOf: (item) =>
                        '$item  绩点 ${xmuUndergraduatePointsForLetter(item)?.toStringAsFixed(1) ?? '—'}',
                    onChanged: (next) => setState(() {
                      _selectedLetter = next;
                      _formError = null;
                    }),
                  ),
                  SimulatedScoreInputMode.points => TextField(
                    key: const ValueKey('sim-add-points'),
                    controller: _pointsController,
                    keyboardType: const TextInputType.numberWithOptions(
                      decimal: true,
                    ),
                    textInputAction: TextInputAction.done,
                    decoration: const InputDecoration(
                      labelText: '预计绩点',
                      hintText: '如 3.7',
                    ),
                    onChanged: (_) => setState(() => _formError = null),
                    onSubmitted: (_) => _addCourse(graduate: graduate),
                  ),
                },
              ),
            ],
          ),
          if (previewPoints != null) ...[
            const SizedBox(height: 8),
            Text(
              '对应绩点 ${previewPoints.toStringAsFixed(2)}',
              style: TextStyle(fontSize: 12, color: p.muted),
            ),
          ],
          if (_formError != null) ...[
            const SizedBox(height: 8),
            Text(_formError!, style: TextStyle(fontSize: 12, color: p.danger)),
          ],
          const SizedBox(height: 14),
          Align(
            alignment: Alignment.centerRight,
            child: AppButton(
              key: const ValueKey('sim-add-submit'),
              label: '加入模拟',
              icon: AppIcons.add,
              compact: true,
              onPressed: () => _addCourse(graduate: graduate),
            ),
          ),
        ],
      ),
    );
  }
}

class _AddedCourseRow extends StatelessWidget {
  const _AddedCourseRow({
    super.key,
    required this.course,
    required this.graduate,
    required this.onEdit,
    required this.onDelete,
  });

  final SimulatedCourse course;
  final bool graduate;
  final VoidCallback onEdit;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final p = AppPalette.of(context);
    final points = course.resolvedPoints(graduate: graduate);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 10, 12),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                AppTruncatedText(
                  course.title,
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w500,
                    color: p.ink,
                  ),
                ),
                const SizedBox(height: 6),
                Wrap(
                  spacing: 10,
                  runSpacing: 4,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text(
                      '${_formatCredits(course.credits)} 学分',
                      style: TextStyle(fontSize: 12, color: p.muted),
                    ),
                    Text(
                      '预计 ${course.displayScore(graduate: graduate)}',
                      style: TextStyle(fontSize: 12, color: p.primary),
                    ),
                    if (points != null)
                      Text(
                        '绩点 ${points.toStringAsFixed(2)}',
                        style: TextStyle(fontSize: 12, color: p.muted),
                      ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          AppButton(
            key: ValueKey('sim-added-edit-${course.id}'),
            label: '改分',
            kind: AppButtonKind.secondary,
            inline: true,
            onPressed: onEdit,
          ),
          const SizedBox(width: 4),
          AppIconButton(
            key: ValueKey('sim-added-delete-${course.id}'),
            tooltip: '删除预计课程',
            icon: const Icon(AppIcons.remove, size: 16),
            onPressed: onDelete,
          ),
        ],
      ),
    );
  }
}

class _ExistingCourseRow extends StatelessWidget {
  const _ExistingCourseRow({
    super.key,
    required this.record,
    required this.courseOverride,
    required this.graduate,
    required this.onEdit,
    required this.onReset,
  });

  final GradeRecord record;
  final SimulatedCourseOverride? courseOverride;
  final bool graduate;
  final VoidCallback onEdit;
  final VoidCallback? onReset;

  @override
  Widget build(BuildContext context) {
    final p = AppPalette.of(context);
    final modified = courseOverride != null;
    final simulatedPoints = courseOverride?.resolvedPoints(graduate: graduate);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 12, 12),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Flexible(
                      child: AppTruncatedText(
                        record.title,
                        style: TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w500,
                          color: p.ink,
                        ),
                      ),
                    ),
                    if (modified) ...[
                      const SizedBox(width: 8),
                      const AppStatusBadge('已改分', tone: AppStatusTone.accent),
                    ],
                  ],
                ),
                const SizedBox(height: 6),
                Wrap(
                  spacing: 10,
                  runSpacing: 4,
                  children: [
                    Text(
                      '${_formatCredits(record.credits)} 学分',
                      style: TextStyle(fontSize: 12, color: p.muted),
                    ),
                    Text(
                      '原成绩 ${record.score}',
                      style: TextStyle(fontSize: 12, color: p.muted),
                    ),
                    Text(
                      '原绩点 ${record.points?.toStringAsFixed(2) ?? '—'}',
                      style: TextStyle(fontSize: 12, color: p.muted),
                    ),
                    if (modified)
                      Text(
                        '模拟 ${courseOverride!.displayScore(graduate: graduate)} (${simulatedPoints?.toStringAsFixed(2) ?? '—'})',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          color: p.primary,
                        ),
                      ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          if (onReset != null) ...[
            AppIconButton(
              key: ValueKey('sim-existing-reset-${record.id}'),
              tooltip: '恢复原成绩',
              icon: const Icon(AppIcons.refresh, size: 15),
              onPressed: onReset,
            ),
            const SizedBox(width: 4),
          ],
          AppButton(
            key: ValueKey('sim-existing-edit-${record.id}'),
            label: modified ? '修改' : '重修模拟',
            kind: AppButtonKind.secondary,
            inline: true,
            onPressed: onEdit,
          ),
        ],
      ),
    );
  }
}

String _formatCredits(double value) => value == value.roundToDouble()
    ? value.toInt().toString()
    : value.toStringAsFixed(1);

String _formatScoreValue(double value) => value == value.roundToDouble()
    ? value.toInt().toString()
    : value.toStringAsFixed(1);
