import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:xmu_rollcall/app/app_dialogs.dart';
import 'package:xmu_rollcall/app/chrome.dart';
import 'package:xmu_rollcall/core/theme/app_tokens.dart';
import 'package:xmu_rollcall/features/auth/auth_controller.dart';
import 'package:xmu_rollcall/features/rollcall/rollcall_account.dart';
import 'gpa_simulator.dart';
import 'grade_models.dart';
import 'grade_providers.dart';

part 'gpa_simulator_widgets.dart';

class GpaSimulatorPage extends ConsumerStatefulWidget {
  const GpaSimulatorPage({
    super.key,
    this.initialExcludeGeneral = false,
    this.initialExcludedIds = const {},
    this.embedded = false,
  });

  final bool initialExcludeGeneral;
  final Set<String> initialExcludedIds;
  final bool embedded;

  @override
  ConsumerState<GpaSimulatorPage> createState() => _GpaSimulatorPageState();
}

class _GpaSimulatorPageState extends ConsumerState<GpaSimulatorPage> {
  final _titleController = TextEditingController();
  final _creditsController = TextEditingController(text: '2');
  final _scoreController = TextEditingController();
  final _pointsController = TextEditingController();

  int? _uid;
  int _nextCourseSeq = 1;
  bool _excludeGeneral = false;
  late Set<String> _excludedIds;
  GpaSimulationState _simulation = const GpaSimulationState();
  SimulatedScoreInputMode _inputMode = SimulatedScoreInputMode.score;
  String _selectedLetter = 'A-';
  String? _formError;

  @override
  void initState() {
    super.initState();
    _excludeGeneral = widget.initialExcludeGeneral;
    _excludedIds = Set<String>.from(widget.initialExcludedIds);
  }

  @override
  void dispose() {
    _titleController.dispose();
    _creditsController.dispose();
    _scoreController.dispose();
    _pointsController.dispose();
    super.dispose();
  }

  void _resetSimulation() {
    setState(() {
      _simulation = _simulation.reset();
      _formError = null;
    });
  }

  void _addCourse({required bool graduate}) {
    final credits = double.tryParse(_creditsController.text.trim());
    if (credits == null || !credits.isFinite || credits <= 0 || credits > 30) {
      setState(() => _formError = '请输入大于 0 的有效学分');
      return;
    }

    final effectiveMode = graduate
        ? SimulatedScoreInputMode.points
        : _inputMode;
    double? numericScore;
    String? letterGrade;
    double? explicitPoints;

    switch (effectiveMode) {
      case SimulatedScoreInputMode.score:
        final parsed = double.tryParse(_scoreController.text.trim());
        if (parsed == null || !parsed.isFinite || parsed < 0 || parsed > 100) {
          setState(() => _formError = '请输入 0 到 100 之间的预计分数');
          return;
        }
        numericScore = parsed;
      case SimulatedScoreInputMode.grade:
        letterGrade = _selectedLetter;
      case SimulatedScoreInputMode.points:
        final parsed = double.tryParse(_pointsController.text.trim());
        if (parsed == null || !parsed.isFinite || parsed < 0 || parsed > 5) {
          setState(() => _formError = '请输入 0 到 5 之间的预计绩点');
          return;
        }
        explicitPoints = parsed;
    }

    final rawTitle = _titleController.text.trim();
    final seq = _nextCourseSeq++;
    final course = SimulatedCourse(
      id: 'sim-$seq',
      title: rawTitle.isEmpty ? '预计课程 $seq' : rawTitle,
      credits: credits,
      numericScore: numericScore,
      letterGrade: letterGrade,
      explicitPoints: explicitPoints,
    );

    setState(() {
      _simulation = _simulation.withAddedCourse(course);
      _formError = null;
      _titleController.clear();
      _scoreController.clear();
      _pointsController.clear();
    });
  }

  Future<void> _editExistingCourse(
    GradeRecord record, {
    required bool graduate,
  }) async {
    final current = _simulation.overrides[record.id];
    final edited = await _showScoreEditDialog(
      title: record.title,
      subtitle: '原成绩 ${record.score}  学分 ${_formatCredits(record.credits)}',
      graduate: graduate,
      initialScore: current?.numericScore ?? record.numericScore,
      initialLetter: current?.letterGrade,
      initialPoints: current?.explicitPoints ?? record.points,
    );
    if (edited == null || !mounted) return;
    setState(() {
      _simulation = _simulation.withOverride(record.id, edited);
    });
  }

  Future<void> _editAddedCourse(
    SimulatedCourse course, {
    required bool graduate,
  }) async {
    final edited = await _showScoreEditDialog(
      title: course.title,
      subtitle: '学分 ${_formatCredits(course.credits)}',
      graduate: graduate,
      initialScore: course.numericScore,
      initialLetter: course.letterGrade,
      initialPoints: course.explicitPoints,
    );
    if (edited == null || !mounted) return;
    setState(() {
      _simulation = _simulation.withUpdatedAddedCourse(
        SimulatedCourse(
          id: course.id,
          title: course.title,
          credits: course.credits,
          numericScore: edited.numericScore,
          letterGrade: edited.letterGrade,
          explicitPoints: edited.explicitPoints,
          generalEducation: course.generalEducation,
        ),
      );
    });
  }

  @override
  Widget build(BuildContext context) {
    final auth = ref.watch(authControllerProvider);
    final uid = ref.watch(selectedRollcallAccountProvider) ?? auth.profile?.id;
    if (_uid != uid) {
      _uid = uid;
      _simulation = const GpaSimulationState();
      _formError = null;
      _excludedIds = Set<String>.from(widget.initialExcludedIds);
      _excludeGeneral = widget.initialExcludeGeneral;
    }
    final data = auth.isSignedIn ? ref.watch(gradeSnapshotProvider) : null;

    final body = !auth.isSignedIn
        ? const EmptyHint(
            icon: AppIcons.person,
            title: '请先登录',
            detail: '模拟试算基于当前选中账号的已读取成绩',
          )
        : data!.when(
            skipLoadingOnReload: data.hasValue,
            skipLoadingOnRefresh: data.hasValue,
            loading: () => const Center(child: CircularProgressIndicator()),
            error: (error, _) => EmptyHint(
              icon: AppIcons.document,
              title: '暂时无法读取成绩',
              detail: error is FormatException
                  ? error.message
                  : '请先返回成绩页刷新数据后再试算',
              action: AppButton(
                label: '重试',
                onPressed: () => ref.invalidate(gradeSnapshotProvider),
              ),
            ),
            data: (snapshot) {
              final graduate = snapshot.education == 'graduate';
              final result = computeSimulatedGpa(
                snapshot.records,
                _simulation,
                graduate: graduate,
                excludeGeneral: _excludeGeneral,
                excludedIds: _excludedIds,
              );
              final eligibleRecords = snapshot.records
                  .where(
                    (r) =>
                        r.eligible &&
                        !_excludedIds.contains(r.id) &&
                        !(_excludeGeneral && r.generalEducation),
                  )
                  .toList();

              final overviewCard = _buildOverviewCard(
                context,
                result,
                graduate: graduate,
              );
              final addFormCard = _buildAddCourseCard(
                context,
                graduate: graduate,
              );
              final rightContent = _buildCoursesColumn(
                context,
                eligibleRecords: eligibleRecords,
                graduate: graduate,
              );

              return AppPageViewport(
                maxWidth: AppLayout.workspaceMaxWidth,
                builder: (context, contentInsets) => LayoutBuilder(
                  builder: (context, bounds) {
                    final wide = bounds.maxWidth >= 840;
                    final padding = widget.embedded
                        ? const EdgeInsets.fromLTRB(20, 14, 20, 20)
                        : contentInsets +
                              EdgeInsets.fromLTRB(
                                AppSpace.pageXOf(context),
                                12,
                                AppSpace.pageXOf(context),
                                24,
                              );
                    final resetRow = widget.embedded && _simulation.hasChanges
                        ? Padding(
                            padding: const EdgeInsets.only(bottom: 12),
                            child: Align(
                              alignment: Alignment.centerRight,
                              child: AppButton(
                                key: const ValueKey('sim-reset-button'),
                                label: '重置模拟',
                                kind: AppButtonKind.quiet,
                                compact: true,
                                onPressed: _resetSimulation,
                              ),
                            ),
                          )
                        : null;
                    if (wide) {
                      return ListView(
                        padding: padding,
                        children: [
                          ?resetRow,
                          Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Expanded(
                                flex: 5,
                                child: Column(
                                  crossAxisAlignment:
                                      CrossAxisAlignment.stretch,
                                  children: [
                                    overviewCard,
                                    const SizedBox(height: 16),
                                      addFormCard,
                                    ],
                                  ),
                                ),
                                const SizedBox(width: 24),
                                Expanded(flex: 7, child: rightContent),
                              ],
                            ),
                          ],
                        );
                      }
                      return ListView(
                        padding: padding,
                        children: [
                          ?resetRow,
                          overviewCard,
                          const SizedBox(height: 16),
                          addFormCard,
                          const SizedBox(height: 20),
                          rightContent,
                        ],
                      );
                    },
                  ),
                );
              },
            );
    if (widget.embedded) return body;
    return SubpageScaffold(
      title: 'GPA 模拟试算',
      actions: [
        if (auth.isSignedIn && data?.hasValue == true)
          AppButton(
            key: const ValueKey('sim-reset-button'),
            label: '重置',
            kind: AppButtonKind.quiet,
            compact: true,
            onPressed: _simulation.hasChanges ? _resetSimulation : null,
          ),
      ],
      body: body,
    );
  }

  Widget _buildOverviewCard(
    BuildContext context,
    GpaSimulationResult result, {
    required bool graduate,
  }) {
    final p = AppPalette.of(context);
    final delta = result.delta;
    final hasUp = delta != null && delta > 0.0005;
    final hasDown = delta != null && delta < -0.0005;
    final deltaTone = hasUp
        ? AppStatusTone.success
        : hasDown
        ? AppStatusTone.danger
        : AppStatusTone.neutral;
    final deltaLabel = delta == null
        ? '待输入'
        : hasUp
        ? '+${delta.toStringAsFixed(2)}'
        : hasDown
        ? delta.toStringAsFixed(2)
        : '0.00';
    final simulatedColor = hasUp
        ? p.success
        : hasDown
        ? p.danger
        : result.simulatedGpa == null
        ? p.muted
        : p.ink;
    final touch = AppMobileUi.useTouchChrome(context);

    return AppGlassSurface(
      key: const ValueKey('sim-overview-card'),
      hero: true,
      blur: 0,
      opacity: 1,
      padding: EdgeInsets.all(touch ? 18 : 22),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  '真实与模拟对比',
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: p.ink,
                  ),
                ),
              ),
              AppStatusBadge(
                deltaLabel,
                key: const ValueKey('sim-delta-badge'),
                tone: deltaTone,
                pill: true,
              ),
            ],
          ),
          const SizedBox(height: 16),
          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '真实 GPA',
                      style: TextStyle(fontSize: 12, color: p.muted),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      result.actualGpa?.toStringAsFixed(2) ?? '—',
                      key: const ValueKey('sim-actual-gpa'),
                      style: TextStyle(
                        fontSize: touch ? 32 : 38,
                        height: 1.15,
                        fontWeight: FontWeight.w600,
                        color: result.actualGpa == null ? p.muted : p.ink,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '模拟 GPA',
                      style: TextStyle(fontSize: 12, color: p.muted),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      result.simulatedGpa?.toStringAsFixed(2) ?? '—',
                      key: const ValueKey('sim-simulated-gpa'),
                      style: TextStyle(
                        fontSize: touch ? 32 : 38,
                        height: 1.15,
                        fontWeight: FontWeight.w600,
                        color: simulatedColor,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          Divider(height: 1, color: p.heroRim),
          const SizedBox(height: 14),
          Row(
            children: [
              Expanded(
                child: AppMetric(
                  label: '真实学分',
                  valueSize: 22,
                  inset: true,
                  value: result.actualCredits.toStringAsFixed(1),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: AppMetric(
                  label: '模拟学分',
                  valueSize: 22,
                  inset: true,
                  value: result.simulatedCredits.toStringAsFixed(1),
                ),
              ),
            ],
          ),
          if (_simulation.hasChanges || graduate || _excludeGeneral) ...[
            const SizedBox(height: 12),
            Wrap(
              spacing: 12,
              runSpacing: 4,
              children: [
                if (_simulation.addedCourses.isNotEmpty)
                  Text(
                    '新增 ${_simulation.addedCourses.length} 门',
                    style: TextStyle(fontSize: 12, color: p.primary),
                  ),
                if (_simulation.overrides.isNotEmpty)
                  Text(
                    '改分 ${_simulation.overrides.length} 门',
                    style: TextStyle(fontSize: 12, color: p.primary),
                  ),
                if (graduate)
                  Text(
                    '研究生模式按直接绩点试算',
                    style: TextStyle(fontSize: 12, color: p.muted),
                  ),
                if (_excludeGeneral)
                  Text(
                    '已排除通识课程',
                    style: TextStyle(fontSize: 12, color: p.muted),
                  ),
              ],
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildAddCourseCard(BuildContext context, {required bool graduate}) =>
      _buildAddCourseForm(context, graduate: graduate, setState: setState);

  Widget _buildCoursesColumn(
    BuildContext context, {
    required List<GradeRecord> eligibleRecords,
    required bool graduate,
  }) {
    final p = AppPalette.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (_simulation.addedCourses.isNotEmpty) ...[
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 12,
            runSpacing: 4,
            children: [
              Text(
                '新增预计课程',
                style: TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w600,
                  color: p.ink,
                ),
              ),
              Text(
                '已添加 ${_simulation.addedCourses.length} 门',
                style: TextStyle(fontSize: 12, color: p.muted),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Panel(
            padding: EdgeInsets.zero,
            child: Column(
              children: [
                for (final (index, course)
                    in _simulation.addedCourses.indexed) ...[
                  if (index > 0)
                    Divider(
                      height: 1,
                      indent: 16,
                      endIndent: 16,
                      color: p.border,
                    ),
                  _AddedCourseRow(
                    key: ValueKey('sim-added-course-${course.id}'),
                    course: course,
                    graduate: graduate,
                    onEdit: () => _editAddedCourse(course, graduate: graduate),
                    onDelete: () => setState(
                      () => _simulation = _simulation.withoutAddedCourse(
                        course.id,
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(height: 20),
        ],
        Wrap(
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: 12,
          runSpacing: 4,
          children: [
            Text(
              '已有课程重修模拟',
              style: TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.w600,
                color: p.ink,
              ),
            ),
            Wrap(
              spacing: 12,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Text(
                  '可模拟 ${eligibleRecords.length} 门',
                  style: TextStyle(fontSize: 12, color: p.muted),
                ),
                if (_simulation.hasChanges)
                  AppTextLink('一键重置', onPressed: _resetSimulation),
              ],
            ),
          ],
        ),
        const SizedBox(height: 10),
        if (eligibleRecords.isEmpty)
          const Panel(
            padding: EdgeInsets.symmetric(horizontal: 20, vertical: 28),
            child: EmptyHint(
              icon: AppIcons.document,
              title: '暂无可模拟的已有课程',
              detail: '可先添加预计课程进行试算',
            ),
          )
        else
          Panel(
            padding: EdgeInsets.zero,
            child: Column(
              children: [
                for (final (index, record) in eligibleRecords.indexed) ...[
                  if (index > 0)
                    Divider(
                      height: 1,
                      indent: 16,
                      endIndent: 16,
                      color: p.border,
                    ),
                  _ExistingCourseRow(
                    key: ValueKey('sim-existing-course-${record.id}'),
                    record: record,
                    courseOverride: _simulation.overrides[record.id],
                    graduate: graduate,
                    onEdit: () =>
                        _editExistingCourse(record, graduate: graduate),
                    onReset: _simulation.overrides.containsKey(record.id)
                        ? () => setState(
                            () => _simulation = _simulation.withoutOverride(
                              record.id,
                            ),
                          )
                        : null,
                  ),
                ],
              ],
            ),
          ),
      ],
    );
  }
}
