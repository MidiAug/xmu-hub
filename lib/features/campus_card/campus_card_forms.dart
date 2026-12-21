import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:xmu_hub/app/app_dialogs.dart';
import 'package:xmu_hub/app/app_settings_glyph.dart';
import 'package:xmu_hub/app/app_toast.dart';
import 'package:xmu_hub/app/chrome.dart';
import 'package:xmu_hub/core/theme/app_tokens.dart';
import 'campus_card_providers.dart';
import 'campus_card_page_session.dart';
import 'campus_card_cashier.dart';
import 'electricity_provider.dart';

class CampusCardPaymentPage extends ConsumerStatefulWidget {
  const CampusCardPaymentPage({
    super.key,
    this.room,
    this.roomKind,
    this.roomResolver,
  });
  final CardElectricRoom? room;
  final CardElectricRoomKind? roomKind;

  /// Optional background resolver to map an anonymous electricity room to the
  /// ecardpay payment room ID while the user enters the payment amount.
  final Future<CardElectricRoom?> Function()? roomResolver;
  @override
  ConsumerState<CampusCardPaymentPage> createState() =>
      _CampusCardPaymentPageState();
}

class _CampusCardPaymentPageState extends ConsumerState<CampusCardPaymentPage>
    with CampusCardPageSession<CampusCardPaymentPage>, WidgetsBindingObserver {
  final form = GlobalKey<FormState>();
  final amount = TextEditingController();
  CardPaymentOrder? order;
  CardElectricRoom? _resolvedPayRoom;
  Future<CardElectricRoom?>? _roomResolveFuture;
  bool uncertain = false;
  bool _verifying = false;
  bool _awaitingCashierReturn = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    if (widget.room != null && widget.roomResolver == null) {
      _resolvedPayRoom = widget.room;
    } else if (widget.roomResolver != null) {
      _startRoomPreload();
    }
  }

  void _startRoomPreload() {
    final resolver = widget.roomResolver;
    if (resolver == null) return;
    final future = resolver();
    _roomResolveFuture = future;
    unawaited(
      future.then(
        (resolved) {
          if (!mounted || !current) return;
          if (resolved != null) {
            setState(() => _resolvedPayRoom = resolved);
          }
        },
        onError: (_) {
          // Clear failed future so tapping Pay retries cleanly and shows error.
          if (identical(_roomResolveFuture, future)) {
            _roomResolveFuture = null;
          }
        },
      ),
    );
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    amount.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed &&
        _awaitingCashierReturn &&
        mounted &&
        current &&
        !busy) {
      _awaitingCashierReturn = false;
      unawaited(_verifyAfterPayment(auto: true));
    }
  }

  Future<void> _verifyAfterPayment({bool auto = false}) async {
    if (busy || !current) return;
    setState(() => _verifying = true);
    try {
      await perform(() async {
        final isElectricity = widget.room != null;
        if (isElectricity) {
          await Future.wait([
            ref
                .read(electricityProvider.notifier)
                .refresh(afterMutation: true)
                .catchError((Object _) {}),
            ref
                .read(campusCardInfoProvider.notifier)
                .refresh(afterMutation: true)
                .catchError((Object _) {}),
          ]);
        } else {
          await ref
              .read(campusCardInfoProvider.notifier)
              .refresh(afterMutation: true);
        }
        if (!mounted || !context.mounted || !current) return;
        if (auto) {
          AppToast.show(
            context,
            isElectricity ? '已刷新，电表同步略有延迟' : '已更新校园卡余额',
          );
        }
        Navigator.of(context).pop();
      });
    } finally {
      if (mounted && _verifying) setState(() => _verifying = false);
    }
  }

  Future<void> pay() async {
    if (!campusCardCanPayOn(Theme.of(context).platform)) return;
    int? cents;
    if (order == null) {
      if (!form.currentState!.validate()) return;
      cents = cardAmountCents(amount.text)!;
    }
    await perform(() async {
      try {
        if (order == null) {
          CardElectricRoom? payRoom = _resolvedPayRoom ?? widget.room;
          if (widget.room != null &&
              _resolvedPayRoom == null &&
              widget.roomResolver != null) {
            try {
              final inFlight = _roomResolveFuture ?? widget.roomResolver!();
              _roomResolveFuture = inFlight;
              payRoom = await inFlight;
              if (!mounted || !current) return;
              if (payRoom == null) {
                throw const CampusCardException('当前仅电费查询可用，缴费服务暂不可用');
              }
              _resolvedPayRoom = payRoom;
            } catch (_) {
              _roomResolveFuture = null;
              throw const CampusCardException('当前仅电费查询可用，缴费服务暂不可用');
            }
          }
          final created = await ref
              .read(campusCardInfoProvider.notifier)
              .run(
                (c) => payRoom == null
                    ? c.recharge(cents!)
                    : c.payElectricity(payRoom, cents!, verifyRoom: false),
              );
          if (!mounted || !current) return;
          order = created;
        }
        final opened = await ref.read(campusCardCashierLauncherProvider)(
          order!.cashier,
        );
        if (!mounted || !current) return;
        if (opened) {
          _awaitingCashierReturn = true;
          AppToast.show(context, '已打开支付宝收银台');
        } else {
          error = '未能打开收银台，可点击继续支付';
        }
      } on CampusCardWriteUncertain {
        uncertain = true;
        rethrow;
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    watchSession();
    final p = AppPalette.of(context);
    final room = widget.room;
    final canPay = campusCardCanPayOn(Theme.of(context).platform);
    final cardInfo = ref.watch(campusCardInfoProvider).valueOrNull;
    final targetTitle = room == null
        ? '校园卡充值'
        : (widget.roomKind?.label ?? '缴费宿舍');
    final targetSubtitle = room == null
        ? (cardInfo == null
              ? '通过支付宝向本人校园卡主账户充值'
              : '卡号 ${cardInfo.account}  当前余额 ¥${cardInfo.balanceYuan.toStringAsFixed(2)}')
        : ElectricityClient.formatDormDisplayAddress(room);

    return SubpageScaffold(
      title: room == null ? '校园卡充值' : '电费缴费',
      isBusy: () => busy,
      hasUnsavedChanges: () => amount.text.isNotEmpty && order == null,
      body: AppPageViewport(
        maxWidth: AppLayout.readingMaxWidth,
        builder: (context, insets) => ListView(
          padding: insets + EdgeInsets.all(AppSpace.pageXOf(context)),
          children: [
            Panel(
              outlined: true,
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
              child: Row(
                children: [
                  Container(
                    width: 40,
                    height: 40,
                    decoration: BoxDecoration(
                      color: p.accentSoft,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: p.accentRim),
                    ),
                    child: Center(
                      child: AppSettingsGlyph(
                        room == null
                            ? AppSettingsGlyphKind.wallet
                            : AppSettingsGlyphKind.power,
                        size: 20,
                        color: p.primary,
                      ),
                    ),
                  ),
                  const SizedBox(width: AppSpace.md),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          targetTitle,
                          style: AppTypography.body.copyWith(
                            fontWeight: FontWeight.w600,
                            color: p.ink,
                          ),
                        ),
                        const SizedBox(height: 3),
                        Text(
                          targetSubtitle,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: AppTypography.caption.copyWith(
                            color: p.muted,
                            fontFeatures: const [FontFeature.tabularFigures()],
                          ),
                        ),
                      ],
                    ),
                  ),
                  if (room != null && order == null && !uncertain) ...[
                    const SizedBox(width: AppSpace.sm),
                    AppButton(
                      label: '修改宿舍',
                      kind: AppButtonKind.secondary,
                      compact: true,
                      onPressed: busy ? null : () => Navigator.of(context).pop(),
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(height: AppSpace.md),
            Panel(
              outlined: true,
              padding: const EdgeInsets.all(AppSpace.lg),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      Text(
                        room == null ? '充值金额' : '缴费金额',
                        style: AppTypography.caption.copyWith(
                          color: p.muted,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const Spacer(),
                      Text(
                        '支付宝渠道',
                        style: AppTypography.caption.copyWith(color: p.subtle),
                      ),
                    ],
                  ),
                  const SizedBox(height: AppSpace.md),
                  Form(
                    key: form,
                    child: TextFormField(
                      controller: amount,
                      enabled: !busy && order == null && !uncertain,
                      autovalidateMode: AutovalidateMode.onUserInteraction,
                      keyboardType: const TextInputType.numberWithOptions(
                        decimal: true,
                      ),
                      style: TextStyle(
                        fontSize: 28,
                        height: 1.2,
                        fontWeight: FontWeight.w700,
                        color: p.ink,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                      decoration: InputDecoration(
                        labelText: '金额（元）',
                        prefixText: '¥ ',
                        prefixStyle: TextStyle(
                          fontSize: 22,
                          fontWeight: FontWeight.w600,
                          color: p.muted,
                        ),
                      ),
                      onChanged: (_) => setState(() {}),
                      validator: (v) => cardAmountCents(v ?? '') == null
                          ? '请输入0.01至9999元，最多两位小数'
                          : null,
                    ),
                  ),
                  if (order == null && !uncertain) ...[
                    const SizedBox(height: AppSpace.md),
                    Row(
                      children: [
                        for (final (idx, value) in [20, 50, 100, 200].indexed) ...[
                          if (idx > 0) const SizedBox(width: AppSpace.sm),
                          Expanded(
                            child: AppButton(
                              label: '$value元',
                              kind: amount.text.trim() == '$value'
                                  ? AppButtonKind.primary
                                  : AppButtonKind.secondary,
                              compact: true,
                              onPressed: busy
                                  ? null
                                  : () => setState(() => amount.text = '$value'),
                            ),
                          ),
                        ],
                      ],
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(height: AppSpace.md),
            if (error != null)
              Container(
                margin: const EdgeInsets.only(bottom: AppSpace.md),
                padding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 12,
                ),
                decoration: BoxDecoration(
                  color: p.dangerSoft,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: p.dangerRim),
                ),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Icon(
                      Icons.error_outline_rounded,
                      size: 18,
                      color: p.danger,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        error!,
                        style: AppTypography.caption.copyWith(
                          color: p.danger,
                          height: 1.4,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            SizedBox(
              width: double.infinity,
              child: AppButton(
                label: uncertain
                    ? '核对账户'
                    : order == null
                    ? '前往支付宝'
                    : '继续支付',
                busy: busy && !_verifying,
                onPressed: _verifying
                    ? null
                    : uncertain
                    ? () => perform(() async {
                        await ref
                            .read(campusCardInfoProvider.notifier)
                            .refresh(afterMutation: true);
                        if (mounted && context.mounted && current) {
                          Navigator.of(context).pop();
                        }
                      })
                    : canPay
                    ? pay
                    : null,
              ),
            ),
            if (!canPay)
              Padding(
                padding: const EdgeInsets.only(top: AppSpace.sm),
                child: Text(
                  room == null ? '请在手机端充值' : '请在手机端缴费',
                  textAlign: TextAlign.center,
                  style: AppTypography.caption.copyWith(color: p.muted),
                ),
              ),
            if (order != null)
              Padding(
                padding: const EdgeInsets.only(top: AppSpace.sm),
                child: SizedBox(
                  width: double.infinity,
                  child: AppButton(
                    label: _verifying ? '正在核对…' : '付款后核对余额',
                    kind: AppButtonKind.secondary,
                    busy: _verifying,
                    onPressed: busy ? null : () => _verifyAfterPayment(),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class CampusCardSecurityPage extends ConsumerStatefulWidget {
  const CampusCardSecurityPage({super.key, this.lost = false});
  final bool lost;
  @override
  ConsumerState<CampusCardSecurityPage> createState() =>
      _CampusCardSecurityPageState();
}

class _CampusCardSecurityPageState extends ConsumerState<CampusCardSecurityPage>
    with CampusCardPageSession<CampusCardSecurityPage> {
  final form = GlobalKey<FormState>();
  final password = TextEditingController(),
      confirmation = TextEditingController(),
      code = TextEditingController();
  Timer? timer;
  int remaining = 0;
  bool uncertain = false;
  @override
  void dispose() {
    timer?.cancel();
    password.dispose();
    confirmation.dispose();
    code.dispose();
    super.dispose();
  }

  Future<void> sendCode() => perform(() async {
    await ref
        .read(campusCardInfoProvider.notifier)
        .run((c) => c.sendPasswordCode());
    if (!mounted || !current) return;
    remaining = 120;
    timer = Timer.periodic(const Duration(seconds: 1), (t) {
      if (!current || remaining <= 1) {
        t.cancel();
        if (current) setState(() => remaining = 0);
      } else {
        setState(() => remaining--);
      }
    });
    AppToast.show(context, '验证码已发送');
  });
  Future<void> submit() async {
    if (!form.currentState!.validate()) return;
    CampusCardInfo? prepared;
    await perform(() async {
      final info = await ref.read(campusCardInfoProvider.notifier).account();
      if (widget.lost && info.lost) throw const CampusCardException('这张校园卡已挂失');
      prepared = info;
    });
    if (!mounted || !current || prepared == null) return;
    final info = prepared!;
    final confirmed = await showAppConfirmDialog(
      context,
      title: widget.lost ? '挂失这张校园卡？' : '修改查询密码？',
      confirmLabel: widget.lost ? '挂失校园卡' : '修改密码',
      destructive: widget.lost,
      message: widget.lost
          ? '卡号 ${info.account}\n挂失后这张校园卡将停止使用。'
          : '新密码用于校园卡查询和相关操作。',
    );
    if (!mounted || !current || !confirmed) return;
    await perform(() async {
      try {
        await ref
            .read(campusCardInfoProvider.notifier)
            .run(
              (c) => widget.lost
                  ? c.lose(password.text)
                  : c.changePassword(password.text, code.text.trim()),
            );
        if (!mounted || !current) return;
        password.clear();
        confirmation.clear();
        code.clear();
        await ref
            .read(campusCardInfoProvider.notifier)
            .refresh(afterMutation: true);
        if (mounted && current) {
          AppToast.show(context, widget.lost ? '已提交挂失' : '查询密码已修改');
          Navigator.of(context).pop();
        }
      } on CampusCardWriteUncertain {
        uncertain = true;
        password.clear();
        confirmation.clear();
        rethrow;
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    watchSession();
    final p = AppPalette.of(context);
    final snapshot = ref.watch(campusCardInfoProvider);
    final info = snapshot.isReloading ? null : snapshot.valueOrNull;
    return SubpageScaffold(
      title: widget.lost ? '卡片挂失' : '修改查询密码',
      isBusy: () => busy,
      body: AppPageViewport(
        maxWidth: AppLayout.readingMaxWidth,
        builder: (context, insets) => ListView(
          padding: insets + EdgeInsets.all(AppSpace.pageXOf(context)),
          children: [
            if (widget.lost && info?.lost == true)
              const EmptyHint(icon: AppIcons.guard, title: '这张校园卡已挂失')
            else
              Form(
                key: form,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (widget.lost && info != null) ...[
                      SettingsSection(
                        padTop: false,
                        hasLeading: false,
                        children: [
                          SettingsRow(title: '卡号', subtitle: info.account),
                        ],
                      ),
                      const SizedBox(height: AppSpace.lg),
                    ],
                    TextFormField(
                      controller: password,
                      enabled: !busy && !uncertain,
                      obscureText: true,
                      autovalidateMode: AutovalidateMode.onUserInteraction,
                      keyboardType: TextInputType.number,
                      decoration: InputDecoration(
                        labelText: widget.lost ? '校园卡查询密码' : '新查询密码',
                      ),
                      validator: cardPassword,
                    ),
                    if (!widget.lost) ...[
                      const SizedBox(height: AppSpace.md),
                      TextFormField(
                        controller: confirmation,
                        enabled: !busy && !uncertain,
                        obscureText: true,
                        autovalidateMode: AutovalidateMode.onUserInteraction,
                        keyboardType: TextInputType.number,
                        decoration: const InputDecoration(labelText: '确认新密码'),
                        validator: (v) {
                          final err = cardPassword(v);
                          if (err != null) return err;
                          return v == password.text ? null : '两次输入的密码不一致';
                        },
                      ),
                      const SizedBox(height: AppSpace.md),
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Expanded(
                            child: TextFormField(
                              controller: code,
                              enabled: !busy && !uncertain,
                              keyboardType: TextInputType.number,
                              autofillHints: const [AutofillHints.oneTimeCode],
                              decoration: const InputDecoration(
                                labelText: '短信验证码',
                              ),
                              validator: cardRequired,
                            ),
                          ),
                          const SizedBox(width: AppSpace.sm),
                          Padding(
                            padding: const EdgeInsets.only(top: 4),
                            child: AppButton(
                              label: remaining > 0 ? '$remaining秒后重发' : '发送验证码',
                              kind: AppButtonKind.secondary,
                              compact: true,
                              busy: busy,
                              onPressed: remaining > 0 || uncertain
                                  ? null
                                  : sendCode,
                            ),
                          ),
                        ],
                      ),
                    ],
                    const SizedBox(height: AppSpace.lg),
                    if (error != null)
                      Padding(
                        padding: const EdgeInsets.only(bottom: AppSpace.md),
                        child: Text(
                          error!,
                          style: AppTypography.caption.copyWith(
                            color: p.danger,
                          ),
                        ),
                      ),
                    Align(
                      alignment: Alignment.centerLeft,
                      child: AppButton(
                        label: uncertain
                            ? '核对账户'
                            : widget.lost
                            ? '挂失校园卡'
                            : '修改密码',
                        busy: busy,
                        onPressed: uncertain
                            ? () => perform(() async {
                                await ref
                                    .read(campusCardInfoProvider.notifier)
                                    .refresh(afterMutation: true);
                                if (mounted && context.mounted && current) {
                                  Navigator.of(context).pop();
                                }
                              })
                            : submit,
                      ),
                    ),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }
}
