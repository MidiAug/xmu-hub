import 'package:xmu_hub/app/app_service_symbol.dart';
import 'package:xmu_hub/app/app_settings_glyph.dart';
import 'dart:async';
import 'dart:math' as math;
import 'package:xmu_hub/features/schedule/academic_schedule.dart';
import 'campus_search_index.dart';
import 'package:flutter/material.dart';
import 'package:flutter/physics.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:xmu_hub/app/app_page_routes.dart';
import 'package:xmu_hub/features/browser/campus_website.dart';
import 'package:xmu_hub/app/chrome.dart';
import 'package:xmu_hub/core/config/app_capabilities.dart';
import 'package:xmu_hub/core/theme/app_tokens.dart';
import 'package:xmu_hub/features/auth/auth_controller.dart';
import 'package:xmu_hub/features/campus/campus_summary_providers.dart';
import 'package:xmu_hub/features/homework/homework_detail_page.dart';
import 'package:xmu_hub/features/rollcall/rollcall_account.dart';
import 'package:xmu_hub/features/settings/courses_page.dart';

/// A real local index and official guide directory. No external AI requests.
class CampusSearchPage extends ConsumerStatefulWidget {
  const CampusSearchPage({
    super.key,
    this.modal = false,
    this.hostContext,
  });

  final bool modal;
  final BuildContext? hostContext;

  @override
  ConsumerState<CampusSearchPage> createState() => _CampusSearchPageState();
}

class _CampusSearchPageState extends ConsumerState<CampusSearchPage> {
  final _query = TextEditingController();
  final _focusNode = FocusNode();
  Timer? _debounce;
  bool _searching = false;

  @override
  void dispose() {
    _debounce?.cancel();
    _query.dispose();
    _focusNode.dispose();
    super.dispose();
  }

  void _onQueryChanged(String value) {
    _debounce?.cancel();
    if (value.trim().isEmpty) {
      setState(() => _searching = false);
      return;
    }
    setState(() => _searching = true);
    _debounce = Timer(const Duration(milliseconds: 160), () {
      if (mounted) setState(() => _searching = false);
    });
  }

  Future<void> _open(CampusSearchEntry entry, {bool help = false}) async {
    FocusScope.of(context).unfocus();
    final target = widget.modal ? (widget.hostContext ?? context) : context;
    if (widget.modal) {
      Navigator.of(context).pop();
    }
    if (!target.mounted) return;
    if (entry.url != null) {
      await openCampusWebsite(
        target,
        title: entry.title,
        url: Uri.parse(entry.url!),
      );
    } else if (entry.page != null) {
      unawaited(
        AppPageRoutes.push(
          target,
          help ? _FeatureHelpPage(entry: entry) : entry.page!(target),
        ),
      );
    }
  }

  void _openPersonal(Widget page, int? owner, int? scope) {
    if (ref.read(authControllerProvider).profile?.id != owner ||
        ref.read(selectedRollcallAccountProvider) != scope) {
      return;
    }
    FocusScope.of(context).unfocus();
    final target = widget.modal ? (widget.hostContext ?? context) : context;
    if (widget.modal) {
      Navigator.of(context).pop();
    }
    if (!target.mounted) return;
    AppPageRoutes.push(target, page);
  }

  @override
  Widget build(BuildContext context) {
    final p = AppPalette.of(context);
    final android = Theme.of(context).platform == TargetPlatform.android;
    final scope = ref.watch(selectedRollcallAccountProvider);
    final owner = ref.watch(authControllerProvider).profile?.id;
    ref.listen(selectedRollcallAccountProvider, (before, after) {
      if (before != after) {
        _query.clear();
        setState(() {});
      }
    });
    ref.listen(authControllerProvider.select((a) => a.profile?.id), (
      before,
      after,
    ) {
      if (before != after) {
        _query.clear();
        setState(() {});
      }
    });
    final cached = ref.watch(campusCachedDataProvider);
    final data = cached.isLoading ? null : cached.valueOrNull;
    final q = _query.text.trim();
    final wantsHelp = q.contains(RegExp('怎么|如何|说明|帮助'));
    final features = campusSearchFeatures(
      scope,
      capabilities: ref.watch(appCapabilitiesProvider),
    );
    final guides = campusSearchGuides;
    final matchedFeatures = features
        .where(
          (e) => campusSearchMatches(
            q,
            '${e.title} ${e.description} ${e.keywords}',
          ),
        )
        .toList();
    final matchedGuides = guides
        .where((e) => campusSearchMatches(q, '${e.title} ${e.keywords}'))
        .toList();
    final homework = q.isEmpty
        ? []
        : (data?.homework ?? [])
              .where(
                (e) => campusSearchMatches(q, '${e.title} ${e.courseName}'),
              )
              .toList();
    final courses = q.isEmpty
        ? <String>[]
        : {
            for (final row in data?.schedule?.rows ?? <AcademicCourseRow>[])
              if (campusSearchMatches(q, '${row.courseName} ${row.room}'))
                row.courseName,
          }.where((s) => s.trim().isNotEmpty).toList();
    Widget section(String label, List<Widget> rows) => rows.isEmpty
        ? const SizedBox.shrink()
        : Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: EdgeInsets.fromLTRB(4, android ? 12 : 20, 4, 8),
                child: Text(
                  label,
                  style: AppTypography.control.copyWith(
                    fontWeight: FontWeight.w600,
                    color: p.muted,
                  ),
                ),
              ),
              SettingsSection(padTop: false, children: rows),
            ],
          );
    Widget entry(CampusSearchEntry e) => SettingsRow(
      truncateTitle: true,
      leading: e.page != null
          ? AppServiceSymbol(
              icon: switch (e.title) {
                'GPA 计算器' => AppIcons.serviceGpa,
                '考试安排' => AppIcons.serviceExams,
                '学年校历' || '本学期课表' => AppIcons.serviceCalendar,
                '校园地图' => AppIcons.serviceMap,
                _ => e.icon,
              },
              size: 34,
            )
          : AppSettingsGlyph(AppSettingsGlyphKind.globe, color: p.muted),
      title: q.isEmpty && e.title == '本学期课表' ? '课表' : e.title,
      minHeight: 56,
      subtitle: q.isEmpty ? null : e.description,
      subtitleMaxLines: 2,
      trailing: const Icon(AppIcons.right, size: 18),
      onTap: () => _open(e, help: wantsHelp && e.help.isNotEmpty),
    );
    final searchField = AppSearchField(
      key: const ValueKey('campus-search-field'),
      controller: _query,
      autofocus: true,
      hintText: '搜索功能、课程与校园办事',
      onChanged: _onQueryChanged,
    );
    final touch = AppMobileUi.useTouchChrome(context);
    final showSkeleton = q.isNotEmpty && (_searching || cached.isLoading);
    final quickEntries = [
      for (final title in [
        '本学期课表',
        '学年校历',
        '考试安排',
        'GPA 计算器',
        '培养完成情况',
        '厦大指南',
      ])
        features.firstWhere((e) => e.title == title),
    ];

    if (touch) {
      final safeBottom = MediaQuery.viewPaddingOf(context).bottom;
      final restingBottomPad = safeBottom + 12;
      final highContrast = MediaQuery.highContrastOf(context);
      return Scaffold(
        resizeToAvoidBottomInset: false,
        backgroundColor: p.pageBackground(context),
        body: GestureDetector(
          behavior: HitTestBehavior.translucent,
          onTap: () => FocusScope.of(context).unfocus(),
          child: Stack(
            fit: StackFit.expand,
            children: [
              RepaintBoundary(
                child: SafeArea(
                  bottom: false,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Padding(
                        padding: const EdgeInsets.fromLTRB(20, 14, 20, 8),
                        child: Text(
                          '搜索',
                          style: AppTypography.pageTitle.copyWith(
                            fontSize: 22,
                            fontWeight: FontWeight.w500,
                            color: p.inkBody,
                          ),
                        ),
                      ),
                      Expanded(
                        child: showSkeleton
                            ? const Padding(
                                padding: EdgeInsets.fromLTRB(20, 16, 20, 0),
                                child: _SearchSkeleton(),
                              )
                            : q.isEmpty
                            ? ListView(
                                padding: EdgeInsets.fromLTRB(
                                  20,
                                  24,
                                  20,
                                  restingBottomPad + 84,
                                ),
                                keyboardDismissBehavior:
                                    ScrollViewKeyboardDismissBehavior.onDrag,
                                children: [
                                  _QuickSearchGrid(
                                    entries: quickEntries,
                                    onTap: (e) => _open(e),
                                  ),
                                ],
                              )
                            : ListView(
                                padding: EdgeInsets.fromLTRB(
                                  16,
                                  4,
                                  16,
                                  restingBottomPad + 84,
                                ),
                                keyboardDismissBehavior:
                                    ScrollViewKeyboardDismissBehavior.onDrag,
                                children: [
                                  section(
                                    wantsHelp ? '使用帮助' : '功能',
                                    matchedFeatures.map(entry).toList(),
                                  ),
                                  section('当前账号的作业', [
                                    for (final item in homework.take(20))
                                      SettingsRow(
                                        truncateTitle: true,
                                        leading: AppSettingsGlyph(
                                          AppSettingsGlyphKind.fileText,
                                          color: p.inkBody,
                                        ),
                                        title: item.title,
                                        subtitle: item.courseName,
                                        subtitleMaxLines: 1,
                                        trailing: const Icon(
                                          AppIcons.right,
                                          size: 15,
                                        ),
                                        onTap: () => _openPersonal(
                                          HomeworkDetailPage(seed: item),
                                          owner,
                                          scope,
                                        ),
                                      ),
                                  ]),
                                  section('当前账号的课程', [
                                    for (final name in courses.take(20))
                                      SettingsRow(
                                        truncateTitle: true,
                                        leading: AppSettingsGlyph(
                                          AppSettingsGlyphKind.calendar,
                                          color: p.inkBody,
                                        ),
                                        title: name,
                                        subtitle: '在课表中查看',
                                        trailing: const Icon(
                                          AppIcons.right,
                                          size: 15,
                                        ),
                                        onTap: () => _openPersonal(
                                          CoursesPage(assistUserId: scope),
                                          owner,
                                          scope,
                                        ),
                                      ),
                                  ]),
                                  section(
                                    '校园知识与办事',
                                    matchedGuides.map(entry).toList(),
                                  ),
                                  if (matchedFeatures.isEmpty &&
                                      matchedGuides.isEmpty &&
                                      homework.isEmpty &&
                                      courses.isEmpty)
                                    Padding(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 16,
                                        vertical: 40,
                                      ),
                                      child: Center(
                                        child: Text(
                                          '没有找到结果，试试功能名称或关键词',
                                          style: AppTypography.body.copyWith(
                                            color: p.muted,
                                          ),
                                        ),
                                      ),
                                    ),
                                ],
                              ),
                      ),
                    ],
                  ),
                ),
              ),
              _SpringImeBottomBar(
                focusNode: _focusNode,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: highContrast ? p.mobileCanvas : null,
                    gradient: highContrast
                        ? null
                        : LinearGradient(
                            begin: Alignment.topCenter,
                            end: Alignment.bottomCenter,
                            stops: const [0.0, 0.28, 0.68, 1.0],
                            colors: [
                              p.mobileCanvas.withValues(alpha: 0.0),
                              p.mobileCanvas.withValues(
                                alpha: p.isDark ? 0.56 : 0.52,
                              ),
                              p.mobileCanvas.withValues(
                                alpha: p.isDark ? 0.90 : 0.88,
                              ),
                              p.mobileCanvas.withValues(
                                alpha: p.isDark ? 0.97 : 0.96,
                              ),
                            ],
                          ),
                  ),
                  child: Padding(
                    padding: EdgeInsets.fromLTRB(16, 18, 16, restingBottomPad),
                    child: Row(
                      children: [
                        Expanded(
                          child: _FloatingPillSearchInput(
                            key: const ValueKey('campus-search-field'),
                            controller: _query,
                            focusNode: _focusNode,
                            onChanged: _onQueryChanged,
                            onClear: () {
                              _query.clear();
                              _onQueryChanged('');
                            },
                          ),
                        ),
                        const SizedBox(width: 10),
                        _FloatingCircleCloseButton(
                          onPressed: () => Navigator.of(context).maybePop(),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      );
    }

    final resultsList = ListView(
      padding: android
          ? EdgeInsets.only(
              bottom: MediaQuery.viewPaddingOf(context).bottom,
            )
          : const EdgeInsets.only(bottom: 16),
      keyboardDismissBehavior: android
          ? ScrollViewKeyboardDismissBehavior.onDrag
          : ScrollViewKeyboardDismissBehavior.manual,
      children: [
        section(
          q.isEmpty
              ? '常用功能'
              : wantsHelp
              ? '使用帮助'
              : '功能',
          (q.isEmpty
                  ? [
                      for (final title in [
                        '本学期课表',
                        '学年校历',
                        '考试安排',
                        'GPA 计算器',
                        '培养完成情况',
                        '厦大指南',
                      ])
                        matchedFeatures.firstWhere(
                          (e) => e.title == title,
                        ),
                    ]
                  : matchedFeatures)
              .map(entry)
              .toList(),
        ),
        section('当前账号的作业', [
          for (final item in homework.take(20))
            SettingsRow(
              truncateTitle: true,
              leading: AppSettingsGlyph(
                AppSettingsGlyphKind.fileText,
                color: p.muted,
              ),
              title: item.title,
              subtitle: item.courseName,
              subtitleMaxLines: 1,
              trailing: const Icon(AppIcons.right, size: 18),
              onTap: () => _openPersonal(
                HomeworkDetailPage(seed: item),
                owner,
                scope,
              ),
            ),
        ]),
        section('当前账号的课程', [
          for (final name in courses.take(20))
            SettingsRow(
              truncateTitle: true,
              leading: AppSettingsGlyph(
                AppSettingsGlyphKind.calendar,
                color: p.muted,
              ),
              title: name,
              subtitle: '在课表中查看',
              trailing: const Icon(AppIcons.right, size: 18),
              onTap: () => _openPersonal(
                CoursesPage(assistUserId: scope),
                owner,
                scope,
              ),
            ),
        ]),
        if (q.isNotEmpty)
          section('校园知识与办事', matchedGuides.map(entry).toList()),
        if (q.isNotEmpty &&
            matchedFeatures.isEmpty &&
            matchedGuides.isEmpty &&
            homework.isEmpty &&
            courses.isEmpty)
          const Padding(
            padding: EdgeInsets.all(32),
            child: Text('没有找到结果，试试功能名称或关键词'),
          ),
        if (q.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 20),
            child: Text(
              '个人内容按当前账号显示',
              style: AppTypography.caption.copyWith(
                height: 1.5,
                color: p.muted,
              ),
            ),
          ),
      ],
    );
    if (widget.modal) {
      final touch = AppMobileUi.useTouchChrome(context);
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 12, 10),
            child: Row(
              children: [
                Expanded(child: searchField),
                if (!touch) ...[
                  const SizedBox(width: 8),
                  AppIconButton(
                    tooltip: '关闭 (ESC)',
                    onPressed: () => Navigator.of(context).maybePop(),
                    icon: const Icon(Icons.close),
                  ),
                ],
              ],
            ),
          ),
          Divider(height: 1, thickness: 1, color: p.divider),
          Expanded(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: resultsList,
            ),
          ),
        ],
      );
    }
    return SubpageScaffold(
      title: '搜索',
      body: Padding(
        padding: EdgeInsets.fromLTRB(
          16,
          12,
          16,
          MediaQuery.viewInsetsOf(context).bottom,
        ),
        child: Column(
          children: [
            searchField,
            Expanded(child: resultsList),
          ],
        ),
      ),
    );
  }
}

class _FeatureHelpPage extends StatelessWidget {
  const _FeatureHelpPage({required this.entry});
  final CampusSearchEntry entry;
  @override
  Widget build(BuildContext context) {
    final p = AppPalette.of(context);
    return SubpageScaffold(
      title: '${entry.title}使用说明',
      body: AppPageViewport(
        maxWidth: AppLayout.readingMaxWidth,
        builder: (context, insets) => ListView(
          padding:
              EdgeInsets.fromLTRB(
                AppSpace.pageXOf(context),
                AppSpace.md,
                AppSpace.pageXOf(context),
                AppSpace.xl,
              ) +
              insets,
          children: [
            Panel(
              outlined: true,
              padding: const EdgeInsets.all(AppSpace.lg),
              child: Text(
                entry.help,
                style: AppTypography.body.copyWith(
                  color: p.inkBody,
                  height: 1.7,
                ),
              ),
            ),
            const SizedBox(height: AppSpace.lg),
            AppButton(
              label: '打开功能',
              onPressed: () => AppPageRoutes.push(context, entry.page!(context)),
            ),
          ],
        ),
      ),
    );
  }
}

class _QuickSearchGrid extends StatelessWidget {
  const _QuickSearchGrid({required this.entries, required this.onTap});

  final List<CampusSearchEntry> entries;
  final ValueChanged<CampusSearchEntry> onTap;

  AppSettingsGlyphKind _glyphFor(String title) => switch (title) {
    '本学期课表' => AppSettingsGlyphKind.calendar,
    '学年校历' => AppSettingsGlyphKind.clock,
    '考试安排' => AppSettingsGlyphKind.fileText,
    'GPA 计算器' => AppSettingsGlyphKind.chartBar,
    '培养完成情况' => AppSettingsGlyphKind.shieldCheck,
    _ => AppSettingsGlyphKind.globe,
  };

  @override
  Widget build(BuildContext context) {
    final p = AppPalette.of(context);
    return GridView.builder(
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      itemCount: entries.length,
      gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: 3,
        mainAxisSpacing: 20,
        crossAxisSpacing: 8,
        childAspectRatio: 1.25,
      ),
      itemBuilder: (context, index) {
        final item = entries[index];
        final label = item.title == '本学期课表' ? '课表' : item.title;
        return AppHoverSurface(
          outlined: false,
          backgroundColor: Colors.transparent,
          borderRadius: BorderRadius.circular(AppRadii.card),
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 8),
          onTap: () => onTap(item),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              AppSettingsGlyph(
                _glyphFor(item.title),
                size: 24,
                color: p.muted,
              ),
              const SizedBox(height: 10),
              Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: AppTypography.control.copyWith(
                  fontWeight: FontWeight.w400,
                  color: p.muted,
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

/// Isolates [MediaQuery.viewInsetsOf] so keyboard animations never trigger full
/// search-page rebuilds or list relayouts. Tracks rising IME frames 1:1 (zero
/// lag behind the opening keyboard) and trails falling IME frames with a
/// critically damped spring clamped >= the live keyboard height (preventing
/// any mid-dismiss flash behind the keyboard).
class _SpringImeBottomBar extends StatefulWidget {
  const _SpringImeBottomBar({required this.focusNode, required this.child});

  final FocusNode focusNode;
  final Widget child;

  @override
  State<_SpringImeBottomBar> createState() => _SpringImeBottomBarState();
}

class _SpringImeBottomBarState extends State<_SpringImeBottomBar>
    with SingleTickerProviderStateMixin {
  static const _fallSpring = SpringDescription(
    mass: 1.0,
    stiffness: 260.0,
    damping: 32.25,
  );

  late final Ticker _ticker;
  final ValueNotifier<double> _lift = ValueNotifier<double>(0.0);
  double _currentLift = 0.0;
  double _currentVelocity = 0.0;
  double _targetLift = 0.0;
  double _latestRawLift = 0.0;
  bool _initialized = false;
  Duration? _lastTick;

  @override
  void initState() {
    super.initState();
    _ticker = createTicker(_onTick);
  }

  void _snapTo(double value) {
    _lastTick = null;
    if (_ticker.isActive) _ticker.stop();
    _currentLift = value;
    _currentVelocity = 0.0;
    _targetLift = value;
    _lift.value = value;
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final rawInset = MediaQuery.viewInsetsOf(context).bottom;
    final safeBottom = MediaQuery.viewPaddingOf(context).bottom;
    final nextTarget = math.max(0.0, rawInset - safeBottom);
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    _latestRawLift = nextTarget;
    if (!_initialized || reduceMotion) {
      _initialized = true;
      _snapTo(nextTarget);
      return;
    }
    // Rising keyboard: track 1:1 with system 120Hz WindowInsetsAnimation so the
    // bar never lags behind the opening keyboard.
    if (nextTarget >= _currentLift) {
      _snapTo(nextTarget);
      return;
    }
    // Falling keyboard: update target in place WITHOUT resetting the ticker
    // clock, so per-frame 120Hz inset updates never freeze t at 0.
    _targetLift = nextTarget;
    if (!_ticker.isActive) {
      _lastTick = null;
      _ticker.start();
    }
  }

  void _onTick(Duration elapsed) {
    final prev = _lastTick;
    _lastTick = elapsed;
    final dt = prev == null
        ? 1.0 / 120.0
        : ((elapsed - prev).inMicroseconds / Duration.microsecondsPerSecond)
              .clamp(1.0 / 240.0, 0.033);
    final sim = SpringSimulation(
      _fallSpring,
      _currentLift,
      _targetLift,
      _currentVelocity,
    );
    final nextLift = sim.x(dt);
    final nextVel = sim.dx(dt);
    if (nextLift < _latestRawLift) {
      _currentLift = _latestRawLift;
      _currentVelocity = 0.0;
    } else {
      _currentLift = nextLift;
      _currentVelocity = nextVel;
    }
    if ((_currentLift - _targetLift).abs() < 0.25 &&
        _currentVelocity.abs() < 1.0) {
      _currentLift = _targetLift;
      _currentVelocity = 0.0;
      _lastTick = null;
      _ticker.stop();
    }
    _lift.value = _currentLift < 0 ? 0.0 : _currentLift;
  }

  @override
  void dispose() {
    _ticker.dispose();
    _lift.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final cachedBar = RepaintBoundary(child: widget.child);
    return Positioned(
      left: 0,
      right: 0,
      bottom: 0,
      child: ValueListenableBuilder<double>(
        valueListenable: _lift,
        child: cachedBar,
        builder: (context, lift, child) =>
            Transform.translate(offset: Offset(0, -lift), child: child!),
      ),
    );
  }
}

class _FloatingPillSearchInput extends StatelessWidget {
  const _FloatingPillSearchInput({
    super.key,
    required this.controller,
    required this.focusNode,
    required this.onChanged,
    required this.onClear,
  });

  final TextEditingController controller;
  final FocusNode focusNode;
  final ValueChanged<String> onChanged;
  final VoidCallback onClear;

  @override
  Widget build(BuildContext context) {
    final p = AppPalette.of(context);
    return AppGlassSurface(
      blur: 12,
      opacity: p.isDark ? .76 : .84,
      liquidGlass: true,
      borderRadius: BorderRadius.circular(AppRadii.pill),
      child: SizedBox(
        height: 48,
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            const SizedBox(width: 16),
            Icon(AppIcons.search, size: 19, color: p.muted),
            const SizedBox(width: 10),
            Expanded(
              child: TextField(
                controller: controller,
                focusNode: focusNode,
                autofocus: true,
                textAlignVertical: TextAlignVertical.center,
                textInputAction: TextInputAction.search,
                onChanged: onChanged,
                strutStyle: const StrutStyle(
                  fontSize: 15,
                  height: 1.25,
                  leadingDistribution: TextLeadingDistribution.even,
                  forceStrutHeight: true,
                ),
                style: AppTypography.listTitle.copyWith(
                  height: 1.25,
                  leadingDistribution: TextLeadingDistribution.even,
                  fontWeight: FontWeight.w400,
                  color: p.inkBody,
                ),
                decoration: InputDecoration(
                  isCollapsed: true,
                  // Explicitly clear global InputDecorationTheme minHeight: 40
                  // so collapsed input shrinks to line height and centers cleanly.
                  constraints: const BoxConstraints(),
                  border: InputBorder.none,
                  enabledBorder: InputBorder.none,
                  focusedBorder: InputBorder.none,
                  filled: false,
                  contentPadding: EdgeInsets.zero,
                  hintText: '搜索功能、课程与校园办事',
                  hintStyle: AppTypography.listTitle.copyWith(
                    height: 1.25,
                    leadingDistribution: TextLeadingDistribution.even,
                    fontWeight: FontWeight.w400,
                    color: p.subtle,
                  ),
                ),
              ),
            ),
            if (controller.text.isNotEmpty)
              AppIconButton(
                tooltip: '清空',
                extent: 36,
                onPressed: onClear,
                icon: Icon(Icons.cancel, size: 18, color: p.subtle),
              )
            else
              const SizedBox(width: 12),
          ],
        ),
      ),
    );
  }
}

class _FloatingCircleCloseButton extends StatelessWidget {
  const _FloatingCircleCloseButton({required this.onPressed});

  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final p = AppPalette.of(context);
    return AppGlassSurface(
      blur: 12,
      opacity: p.isDark ? .76 : .84,
      liquidGlass: true,
      borderRadius: BorderRadius.circular(AppRadii.pill),
      child: AppIconButton(
        tooltip: '关闭',
        extent: 48,
        onPressed: onPressed,
        icon: Icon(Icons.close, size: 20, color: p.inkBody),
      ),
    );
  }
}

class _SearchSkeleton extends StatefulWidget {
  const _SearchSkeleton();

  @override
  State<_SearchSkeleton> createState() => _SearchSkeletonState();
}

class _SearchSkeletonState extends State<_SearchSkeleton>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1100),
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.disableAnimationsOf(context)) {
      _controller.stop();
    } else if (!_controller.isAnimating) {
      _controller.repeat();
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final p = AppPalette.of(context);
    final base = p.isDark
        ? Colors.white.withValues(alpha: 0.07)
        : Colors.black.withValues(alpha: 0.055);
    final highlight = p.isDark
        ? Colors.white.withValues(alpha: 0.14)
        : Colors.black.withValues(alpha: 0.02);

    Widget bar(double widthFactor) => AnimatedBuilder(
      animation: _controller,
      builder: (context, _) {
        final t = _controller.value * 2 - 0.5;
        return FractionallySizedBox(
          alignment: Alignment.centerLeft,
          widthFactor: widthFactor,
          child: Container(
            height: 16,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(AppRadii.sm),
              gradient: LinearGradient(
                begin: Alignment(t - 0.8, 0),
                end: Alignment(t + 0.8, 0),
                colors: [base, highlight, base],
              ),
            ),
          ),
        );
      },
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        bar(0.92),
        const SizedBox(height: 14),
        bar(0.68),
        const SizedBox(height: 22),
        bar(0.84),
        const SizedBox(height: 14),
        bar(0.52),
      ],
    );
  }
}
