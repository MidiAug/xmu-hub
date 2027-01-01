import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:xmu_hub/app/app_dialogs.dart';
import 'package:xmu_hub/app/app_switch.dart';
import 'package:xmu_hub/app/chrome.dart';
import 'package:xmu_hub/core/theme/app_tokens.dart';
import 'package:xmu_hub/platform/android_focus_pin.dart';

import 'focus_controller.dart';
import 'focus_session.dart';

class FocusBadge extends ConsumerWidget {
  const FocusBadge({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final timer = ref.watch(focusProvider);
    final s = timer.session;
    return AppStatusBadge(
      s.active
          ? '${s.paused ? "已暂停" : s.label} ${s.clock(timer.now)}'
          : '今日 ${s.minutesOn(timer.now)} 分钟',
      tone: s.active ? AppStatusTone.accent : AppStatusTone.neutral,
      pill: true,
    );
  }
}

class FocusPage extends ConsumerWidget {
  const FocusPage({super.key});

  Future<void> _goal(BuildContext context, FocusController timer) async {
    final value = await showAppPromptDialog(
      context,
      title: '本轮目标',
      hintText: '例如，完成两道高数题',
      initialValue: timer.session.task,
      validator: (value) => value.characters.length > 40 ? '最多输入 40 个字' : null,
    );
    if (context.mounted && value != null) timer.configure(goal: value);
  }

  Future<void> _toggle(BuildContext context, FocusController timer) async {
    final s = timer.session;
    if (s.strict && !s.active && !s.resting) {
      final ok = await showAppConfirmDialog(
        context,
        title: '严格专注 ${s.duration} 分钟？',
        message:
            '本轮不能暂停。请在安卓弹窗中确认固定屏幕，未固定时仅限制应用内操作。到时自动解除。\n\n提前结束需等待 15 秒并输入随机码。紧急时可按系统提示取消固定，本轮不计入统计。',
        confirmLabel: '开始并请求固定',
        cancelLabel: '返回',
      );
      if (!context.mounted || !ok || s.active) return;
    }
    await timer.toggle();
  }

  Future<void> _customize(BuildContext context, FocusController timer) async {
    final s = timer.session;
    final result = await showAppPromptDialog(
      context,
      title: '${s.label}时长',
      labelText: '分钟',
      initialValue: '${s.duration}',
      keyboardType: TextInputType.number,
      validator: (value) {
        final minutes = int.tryParse(value);
        return minutes == null || minutes < 1 || minutes > 120
            ? '请输入 1 到 120 之间的整数'
            : null;
      },
    );
    if (context.mounted && result != null) {
      timer.configure(minutes: int.parse(result));
    }
  }

  Future<void> _reset(BuildContext context, FocusController timer) async {
    final ok = await showAppConfirmDialog(
      context,
      title: '结束本轮${timer.session.label}？',
      message: '计时将重置，本轮不会计入今日记录。',
      confirmLabel: '结束本轮',
      cancelLabel: '返回',
    );
    if (context.mounted && ok && timer.session.active) {
      await timer.toggle(reset: true);
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final timer = ref.watch(focusProvider);
    final s = timer.session;
    final now = timer.now;
    final p = AppPalette.of(context);
    final presets = s.resting ? [5, 10, 15] : [25, 45, 60];
    final hint = AppTypography.caption.copyWith(color: p.muted);
    if (s.locked) return const SizedBox.shrink();
    return SubpageScaffold(
      title: '专注计时',
      parentLabel: '学习',
      body: !timer.ready
          ? const Center(child: CircularProgressIndicator())
          : SafeArea(
              top: false,
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 480),
                  child: ListView(
                    padding: const EdgeInsets.all(AppSpace.lg),
                    children: [
                      AppSegmentedControl<bool>(
                        expanded: true,
                        trackOnTouch: true,
                        enabled: !s.active && !timer.busy,
                        value: s.resting,
                        segments: const [
                          AppSegment(value: false, label: '专注'),
                          AppSegment(value: true, label: '休息'),
                        ],
                        onChanged: (rest) => timer.configure(rest: rest),
                      ),
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 20),
                        child: _Dial(
                          session: s,
                          now: now,
                          finished: timer.finished,
                          size: 212,
                        ),
                      ),
                      _RoundProgress(session: s, now: now),
                      const SizedBox(height: AppSpace.md),
                      if (!s.active) ...[
                        Wrap(
                          alignment: WrapAlignment.center,
                          spacing: AppSpace.xs,
                          runSpacing: AppSpace.xs,
                          children: [
                            for (final minutes in presets)
                              AppButton(
                                compact: true,
                                label: '$minutes 分',
                                kind: s.duration == minutes
                                    ? AppButtonKind.primary
                                    : AppButtonKind.secondary,
                                onPressed: () =>
                                    timer.configure(minutes: minutes),
                              ),
                            AppButton(
                              compact: true,
                              label: '自定',
                              kind: presets.contains(s.duration)
                                  ? AppButtonKind.secondary
                                  : AppButtonKind.primary,
                              onPressed: () => _customize(context, timer),
                            ),
                          ],
                        ),
                        const SizedBox(height: AppSpace.md),
                        if (!s.resting) ...[
                          Panel(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                Row(
                                  children: [
                                    Expanded(
                                      child: Text(
                                        '严格模式',
                                        style: AppTypography.sectionTitle,
                                      ),
                                    ),
                                    Semantics(
                                      label: '严格模式',
                                      child: AppSwitch(
                                        key: const ValueKey('focus-strict'),
                                        value: s.strict,
                                        onChanged: timer.busy
                                            ? null
                                            : (v) => timer.configure(
                                                strictMode: v,
                                              ),
                                      ),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: AppSpace.xs),
                                Text(
                                  s.strict
                                      ? '请求固定屏幕，提前结束需等待并输入随机码。'
                                      : '允许暂停和切换应用。',
                                  style: hint,
                                ),
                                const SizedBox(height: AppSpace.sm),
                                Row(
                                  children: [
                                    Expanded(
                                      child: AppButton(
                                        label: s.task.isEmpty
                                            ? '设置本轮目标（可选）'
                                            : s.task,
                                        compact: true,
                                        kind: AppButtonKind.secondary,
                                        onPressed: timer.busy
                                            ? null
                                            : () => _goal(context, timer),
                                      ),
                                    ),
                                    if (s.task.isNotEmpty)
                                      AppButton(
                                        label: '清除',
                                        compact: true,
                                        kind: AppButtonKind.quiet,
                                        onPressed: () =>
                                            timer.configure(goal: ''),
                                      ),
                                  ],
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(height: AppSpace.md),
                        ],
                      ] else if (!s.resting && s.task.isNotEmpty) ...[
                        Text(s.task, textAlign: TextAlign.center),
                        const SizedBox(height: AppSpace.md),
                      ],
                      AppButton(
                        label: s.running
                            ? '暂停'
                            : s.paused
                            ? '继续'
                            : '开始${s.label}',
                        icon: s.running ? AppIcons.pause : AppIcons.play,
                        onPressed: timer.busy
                            ? null
                            : () => _toggle(context, timer),
                      ),
                      if (s.active)
                        AppButton(
                          label: '结束本轮',
                          kind: AppButtonKind.quiet,
                          onPressed: timer.busy
                              ? null
                              : () => _reset(context, timer),
                        ),
                      const SizedBox(height: AppSpace.lg),
                      Panel(
                        child: Column(
                          children: [
                            Row(
                              children: [
                                Expanded(
                                  child: Text(
                                    '今日专注',
                                    style: AppTypography.sectionTitle,
                                  ),
                                ),
                                Text(
                                  '${s.countOn(now)} 轮  /  ${s.minutesOn(now)} 分钟',
                                  style: AppTypography.tabular(
                                    AppTypography.listTitle,
                                  ).copyWith(color: p.primary),
                                ),
                              ],
                            ),
                            const SizedBox(height: AppSpace.xs),
                            Align(
                              alignment: Alignment.centerLeft,
                              child: Text('仅统计完整专注，记录保存在本机。', style: hint),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: AppSpace.md),
                      if (timer.releaseFailed)
                        Text('未能确认解除固定，请按安卓系统提示手动取消固定。', style: hint),
                      if (timer.storageError)
                        Text('本机保存失败，关闭应用可能丢失计时。', style: hint),
                      if (timer.scheduled == false)
                        Text(
                          s.running
                              ? '未能设置提醒，请检查系统通知权限。计时仍在继续。'
                              : '未能撤销提醒，可能仍会收到通知。',
                          style: hint,
                        )
                      else if (s.running &&
                          timer.scheduled == true &&
                          !timer.precise) ...[
                        Text(
                          '系统省电可能延迟结束提醒。',
                          style: hint,
                          textAlign: TextAlign.center,
                        ),
                        AppButton(
                          label: '允许精确闹钟',
                          kind: AppButtonKind.quiet,
                          onPressed: timer.busy ? null : timer.enablePrecise,
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            ),
    );
  }
}

class _RoundProgress extends StatelessWidget {
  const _RoundProgress({required this.session, required this.now});
  final FocusSession session;
  final DateTime now;

  @override
  Widget build(BuildContext context) {
    final p = AppPalette.of(context);
    final round = session.round(now);
    final label = session.resting
        ? (session.longBreak ? '长休息' : '短休息')
        : '第 $round / 4 轮';
    return Column(
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            for (var i = 1; i <= 4; i++)
              Container(
                width: 26,
                height: 5,
                margin: const EdgeInsets.symmetric(horizontal: 3),
                decoration: BoxDecoration(
                  color:
                      i < round ||
                          (i == round &&
                              session.resting &&
                              session.countOn(now) > 0)
                      ? p.success
                      : i == round && !session.resting
                      ? p.primary
                      : p.track,
                  borderRadius: BorderRadius.circular(4),
                ),
              ),
          ],
        ),
        const SizedBox(height: AppSpace.xs),
        Text(label, style: AppTypography.caption.copyWith(color: p.muted)),
      ],
    );
  }
}

/// Above the root navigator so a notification or a login route can't cover it.
class FocusShield extends ConsumerWidget {
  const FocusShield({super.key, required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final locked = ref.watch(focusProvider.select((c) => c.session.locked));
    return Stack(
      fit: StackFit.expand,
      children: [
        ExcludeFocus(
          excluding: locked,
          child: Offstage(offstage: locked, child: child),
        ),
        if (locked) const _LockedView(),
      ],
    );
  }
}

class _LockedView extends ConsumerWidget {
  const _LockedView();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final timer = ref.watch(focusProvider);
    final session = timer.session;
    final p = AppPalette.of(context);
    final pinned = timer.pinState == PinState.pinned;
    final pending = timer.pinState == PinState.pending;
    final hint = AppTypography.caption.copyWith(color: p.muted);
    return Scaffold(
      backgroundColor: p.pageBackground(context),
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(AppSpace.xl),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 360),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Center(
                    child: AppStatusBadge(
                      pinned
                          ? '屏幕已固定'
                          : pending
                          ? '等待系统确认'
                          : '仅应用内锁定',
                      tone: pinned
                          ? AppStatusTone.accent
                          : AppStatusTone.neutral,
                      pill: true,
                    ),
                  ),
                  const SizedBox(height: AppSpace.lg),
                  if (timer.unlocking)
                    _ExitChallenge(timer: timer)
                  else ...[
                    Text(
                      session.task.isEmpty ? '严格专注' : session.task,
                      textAlign: TextAlign.center,
                      style: Theme.of(context).textTheme.headlineSmall
                          ?.copyWith(fontWeight: FontWeight.w600),
                    ),
                    const SizedBox(height: AppSpace.xl),
                    _Dial(session: session, now: timer.now, finished: null),
                    const SizedBox(height: AppSpace.lg),
                    _RoundProgress(session: session, now: timer.now),
                    const SizedBox(height: AppSpace.xl),
                    if (!pinned && !pending) ...[
                      Text(
                        '当前仍可切换应用。请在系统设置中开启“固定应用”，然后重试。',
                        textAlign: TextAlign.center,
                        style: hint,
                      ),
                      const SizedBox(height: AppSpace.sm),
                      AppButton(
                        label: '重新请求固定',
                        onPressed: timer.busy ? null : timer.requestPin,
                        icon: AppIcons.lock,
                      ),
                    ],
                    if (timer.scheduled == false)
                      Text(
                        '无法发送结束提醒，计时仍在继续。',
                        style: hint,
                        textAlign: TextAlign.center,
                      ),
                    if (timer.storageError)
                      Text(
                        '本机保存失败，关闭应用可能丢失计时。',
                        style: hint,
                        textAlign: TextAlign.center,
                      ),
                    AppButton(
                      label: '提前结束',
                      kind: AppButtonKind.quiet,
                      onPressed: timer.beginUnlock,
                    ),
                  ],
                  const SizedBox(height: AppSpace.md),
                  Text(
                    '紧急时可按系统提示取消固定。手势导航通常从底部上滑并按住，三键导航长按返回和最近任务键。',
                    style: hint,
                    textAlign: TextAlign.center,
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _ExitChallenge extends StatefulWidget {
  const _ExitChallenge({required this.timer});
  final FocusController timer;

  @override
  State<_ExitChallenge> createState() => _ExitChallengeState();
}

class _ExitChallengeState extends State<_ExitChallenge> {
  String input = '';
  bool wrong = false;

  void enter(String digit) {
    setState(() {
      wrong = false;
      input += digit;
      if (input.length == 6 && input != widget.timer.challenge) {
        wrong = true;
        input = '';
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final timer = widget.timer;
    final code = timer.challenge;
    final p = AppPalette.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          '还剩 ${timer.session.clock(timer.now)}',
          textAlign: TextAlign.center,
          style: AppTypography.sectionTitle,
        ),
        const SizedBox(height: AppSpace.lg),
        if (code == null) ...[
          Text(
            '${timer.cooldown} 秒',
            textAlign: TextAlign.center,
            style: Theme.of(context).textTheme.displaySmall,
          ),
          const SizedBox(height: AppSpace.sm),
          const Text(
            '稍等片刻，再决定是否结束。\n提前结束不会计入今日专注。',
            textAlign: TextAlign.center,
          ),
        ] else if (input == code) ...[
          const Text('确认放弃本轮专注？本轮不会计入今日记录。', textAlign: TextAlign.center),
          const SizedBox(height: AppSpace.lg),
          AppButton(
            label: '确认结束并解锁',
            kind: AppButtonKind.secondary,
            onPressed: () => timer.confirmUnlock(input),
          ),
        ] else ...[
          const Text('依次输入下方随机码', textAlign: TextAlign.center),
          Text(
            code,
            key: const ValueKey('unlock-code'),
            textAlign: TextAlign.center,
            style: AppTypography.tabular(
              Theme.of(context).textTheme.headlineMedium!,
            ).copyWith(color: p.primary, letterSpacing: 6),
          ),
          const SizedBox(height: AppSpace.sm),
          Text(
            wrong ? '输入有误，请重试' : input.padRight(6, '_').split('').join('  '),
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: AppSpace.sm),
          for (final row in ['123', '456', '789', '清0删'])
            Row(
              children: [
                for (final key in row.split(''))
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsets.all(3),
                      child: AppButton(
                        label: key == '清'
                            ? '清空'
                            : key == '删'
                            ? '删除'
                            : key,
                        kind: AppButtonKind.secondary,
                        onPressed: () {
                          if (key == '清' || key == '删') {
                            setState(() {
                              wrong = false;
                              input = key == '清' || input.isEmpty
                                  ? ''
                                  : input.substring(0, input.length - 1);
                            });
                          } else {
                            enter(key);
                          }
                        },
                      ),
                    ),
                  ),
              ],
            ),
        ],
        const SizedBox(height: AppSpace.lg),
        AppButton(label: '继续专注', onPressed: timer.cancelUnlock),
      ],
    );
  }
}

class _Dial extends StatelessWidget {
  const _Dial({
    required this.session,
    required this.now,
    required this.finished,
    this.size = 248,
  });

  final FocusSession session;
  final DateTime now;
  final String? finished;
  final double size;

  @override
  Widget build(BuildContext context) {
    final s = session;
    final p = AppPalette.of(context);
    final color = s.resting ? p.success : p.primary;
    final end = s.deadline;
    final caption = end == null
        ? '每轮 ${s.duration} 分钟'
        : '预计 ${TimeOfDay.fromDateTime(end).format(context)} 结束';
    return Center(
      child: SizedBox.square(
        dimension: size,
        child: Stack(
          fit: StackFit.expand,
          children: [
            ExcludeSemantics(
              child: CircularProgressIndicator(
                value: s.remainingMs(now) / s.totalMs,
                strokeWidth: 9,
                strokeCap: StrokeCap.round,
                backgroundColor: p.track,
                color: color,
              ),
            ),
            Padding(
              padding: const EdgeInsets.all(32),
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Semantics(
                      liveRegion: true,
                      child: Text(
                        s.paused
                            ? '已暂停'
                            : s.running
                            ? '${s.label}中'
                            : finished ?? '准备${s.label}',
                        style: AppTypography.sectionTitle.copyWith(
                          color: color,
                        ),
                      ),
                    ),
                    const SizedBox(height: AppSpace.sm),
                    Text(
                      s.clock(now),
                      style: AppTypography.tabular(
                        Theme.of(context).textTheme.displayLarge!,
                      ).copyWith(color: p.ink, fontWeight: FontWeight.w600),
                    ),
                    const SizedBox(height: AppSpace.sm),
                    Text(
                      caption,
                      style: AppTypography.body.copyWith(color: p.muted),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
