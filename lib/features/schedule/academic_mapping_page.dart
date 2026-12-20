import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:xmu_hub/app/chrome.dart';
import 'package:xmu_hub/core/cache/course_catalog_store.dart';
import 'package:xmu_hub/core/theme/app_tokens.dart';
import 'package:xmu_hub/features/auth/auth_controller.dart';
import 'package:xmu_hub/features/schedule/academic_providers.dart';
import 'package:xmu_hub/features/schedule/academic_schedule.dart';

class AcademicMappingPage extends ConsumerStatefulWidget {
  const AcademicMappingPage({
    super.key,
    required this.userId,
    required this.courses,
  });
  final int userId;
  final List<CatalogCourse> courses;
  @override
  ConsumerState<AcademicMappingPage> createState() =>
      _AcademicMappingPageState();
}

class _AcademicMappingPageState extends ConsumerState<AcademicMappingPage> {
  AcademicSchedule? _schedule;
  Map<String, String> _bindings = {};
  String? _error;
  bool _busy = true;
  bool _dirty = false;
  final Set<String> _editing = {};
  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final schedule = await AcademicScheduleStore.read(widget.userId);
    final bindings = schedule == null
        ? <String, String>{}
        : await AcademicBindings.read(widget.userId, schedule.term);
    if (mounted) {
      setState(() {
        _schedule = schedule;
        _bindings = {
          for (final e in bindings.entries)
            if (widget.courses.any((c) => c.id == e.key && !c.isTeaching) &&
                schedule!.groups.containsKey(e.value))
              e.key: e.value,
        };
        _busy = false;
      });
    }
  }

  Future<void> _save() async {
    final schedule = _schedule;
    if (schedule == null) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      if (ref.read(authControllerProvider).profile?.id != widget.userId ||
          (await AcademicScheduleStore.read(widget.userId))?.term !=
              schedule.term) {
        throw StateError('账号或学期已变化，请重新打开');
      }
      await AcademicBindings.write(widget.userId, schedule.term, _bindings);
      ref.read(academicRevisionProvider.notifier).state++;
      if (mounted) {
        setState(() => _dirty = false);
        Navigator.of(context).pop();
      }
    } catch (_) {
      if (mounted) setState(() => _error = '未保存，请检查课程是否重复关联');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final groups = _schedule?.groups ?? {};
    final courses = widget.courses.where((c) => !c.isTeaching).toList();
    final pending = courses
        .where(
          (c) =>
              !c.academicMatched ||
              _bindings.containsKey(c.id) ||
              _editing.contains(c.id),
        )
        .toList();
    final matched = courses.where((c) => !pending.contains(c)).toList();
    final p = AppPalette.of(context);
    return SubpageScaffold(
      title: '关联课程',
      hasUnsavedChanges: () => _dirty,
      isBusy: () => _busy,
      actions: [
        AppButton(
          label: '保存',
          kind: AppButtonKind.quiet,
          compact: true,
          busy: _busy && _schedule != null,
          onPressed: _busy || _schedule == null || !_dirty ? null : _save,
        ),
      ],
      body: AppPageViewport(
        maxWidth: AppLayout.readingMaxWidth,
        builder: (context, contentInsets) {
          if (_busy && _schedule == null) {
            return Padding(
              padding: contentInsets,
              child: const AppSkeletonList(),
            );
          }
          if (_schedule == null) {
            return const EmptyHint(
              icon: AppIcons.calendar,
              title: '请先同步教务课表',
            );
          }
          return ListView(
            padding: contentInsets + const EdgeInsets.all(20),
            children: [
              AppSectionHeading(
                child: Text(
                  pending.isEmpty ? '课程已自动关联' : '请选择对应的教务课程',
                ),
              ),
              if (_error != null)
                Padding(
                  padding: const EdgeInsets.only(top: 12),
                  child: Text(_error!, style: TextStyle(color: p.danger)),
                ),
              if (pending.isNotEmpty) ...[
                const SizedBox(height: AppSpace.sm),
                Panel(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      for (var i = 0; i < pending.length; i++) ...[
                        if (i > 0) ...[
                          const SizedBox(height: 16),
                          Divider(height: 1, color: p.divider),
                          const SizedBox(height: 16),
                        ],
                        AppTruncatedText(pending[i].title),
                        const SizedBox(height: 8),
                        LayoutBuilder(
                          builder: (context, constraints) =>
                              AppShellSelect<String>(
                                key: ValueKey(
                                  'academic-binding-${pending[i].id}',
                                ),
                                semanticLabel: '关联教务课程',
                                width: constraints.maxWidth,
                                value: groups.containsKey(_bindings[pending[i].id])
                                    ? _bindings[pending[i].id]!
                                    : '',
                                items: ['', ...groups.keys],
                                wrapMenuLabels: true,
                                labelOf: (key) => key.isEmpty
                                    ? '自动关联'
                                    : '${groups[key]!.first.courseName}  ${groups[key]!.first.teachingClassName}  ${groups[key]!.first.instructor}',
                                onChanged: (value) => setState(() {
                                  _dirty = true;
                                  if (value.isEmpty) {
                                    _bindings.remove(pending[i].id);
                                  } else {
                                    _bindings[pending[i].id] = value;
                                  }
                                }),
                              ),
                        ),
                      ],
                    ],
                  ),
                ),
              ],
              if (matched.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 16),
                  child: AppDisclosure(
                    title: '已关联（${matched.length}）',
                    contentPadding: EdgeInsets.zero,
                    children: [
                      for (final c in matched)
                        SettingsRow(
                          title: c.title,
                          truncateTitle: true,
                          trailing: AppButton(
                            label: '修改',
                            kind: AppButtonKind.quiet,
                            compact: true,
                            onPressed: () => setState(() => _editing.add(c.id)),
                          ),
                        ),
                    ],
                  ),
                ),
            ],
          );
        },
      ),
    );
  }
}
