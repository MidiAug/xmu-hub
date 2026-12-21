import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:xmu_hub/app/app_page_routes.dart';
import 'package:xmu_hub/app/app_settings_glyph.dart';
import 'package:xmu_hub/app/chrome.dart';
import 'package:xmu_hub/app/pull_to_refresh.dart';
import 'package:xmu_hub/core/theme/app_tokens.dart';
import 'package:xmu_hub/features/browser/browser_session.dart';
import 'package:xmu_hub/features/campus_card/campus_card_detail_page.dart';
import 'package:xmu_hub/features/campus_card/campus_card_providers.dart';
import 'package:xmu_hub/features/campus_card/campus_card_records.dart';
import 'package:xmu_hub/features/campus_card/campus_card_forms.dart';
import 'package:xmu_hub/features/campus_card/campus_card_power_page.dart';
import 'package:xmu_hub/features/campus_card/campus_card_cashier.dart';
import 'package:xmu_hub/features/campus_card/electricity_provider.dart';

class LifeServicesPage extends ConsumerStatefulWidget {
  const LifeServicesPage({super.key, this.embedded = false});

  final bool embedded;

  @override
  ConsumerState<LifeServicesPage> createState() => _LifeServicesPageState();
}

class _LifeServicesPageState extends ConsumerState<LifeServicesPage>
    with WidgetsBindingObserver {
  void _ensureFresh() {
    if (!mounted) return;
    ref.read(campusCardInfoProvider.notifier).ensureFresh();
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

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final identity = ref.watch(browserIdentityProvider);
    final info = identity.userId == null
        ? null
        : ref.watch(campusCardInfoProvider);
    final notifier = identity.userId == null
        ? null
        : ref.read(campusCardInfoProvider.notifier);
    void open(Widget page) => AppPageRoutes.push<void>(context, page);
    final palette = AppPalette.of(context);
    final canPay = campusCardCanPayOn(Theme.of(context).platform);
    final desktop = !AppDensity.isTouch(context);

    Widget buildCardHero(CampusCardInfo card) => Container(
      padding: EdgeInsets.all(desktop ? AppSpace.lg : 18),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [palette.heroColors.first, palette.heroColors.last],
        ),
        borderRadius: BorderRadius.circular(AppMobileUi.panelRadius),
        border: Border.all(color: palette.heroRim),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 28,
                height: 28,
                decoration: BoxDecoration(
                  color: palette.accentSoft,
                  borderRadius: BorderRadius.circular(9),
                  border: Border.all(color: palette.accentRim),
                ),
                child: Center(
                  child: AppSettingsGlyph(
                    AppSettingsGlyphKind.wallet,
                    size: 15,
                    color: palette.primary,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Flexible(
                child: Wrap(
                  spacing: 8,
                  runSpacing: 4,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text(
                      '校园卡余额',
                      style: AppTypography.caption.copyWith(
                        color: palette.muted,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    if (card.unsettledCents != 0)
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 7,
                          vertical: 2,
                        ),
                        decoration: BoxDecoration(
                          color: palette.accentSoft,
                          borderRadius: BorderRadius.circular(999),
                          border: Border.all(color: palette.accentRim),
                        ),
                        child: Text(
                          '待领取 ¥${(card.unsettledCents / 100).toStringAsFixed(2)}',
                          style: AppTypography.caption.copyWith(
                            fontSize: 11,
                            height: 1.2,
                            color: palette.primary,
                            fontWeight: FontWeight.w600,
                            fontFeatures: const [FontFeature.tabularFigures()],
                          ),
                        ),
                      ),
                  ],
                ),
              ),
              if (card.lost || card.frozen) ...[
                const SizedBox(width: AppSpace.sm),
                if (card.lost)
                  const AppStatusBadge('已挂失', tone: AppStatusTone.danger),
                if (card.lost && card.frozen) const SizedBox(width: 6),
                if (card.frozen)
                  const AppStatusBadge('已冻结', tone: AppStatusTone.warning),
              ],
            ],
          ),
          const SizedBox(height: 16),
          Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Expanded(
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerLeft,
                  child: Text(
                    '¥${card.balanceYuan.toStringAsFixed(2)}',
                    style: TextStyle(
                      fontSize: 36,
                      height: 1.08,
                      fontWeight: FontWeight.w700,
                      letterSpacing: -0.9,
                      color: palette.ink,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                ),
              ),
              const SizedBox(width: AppSpace.md),
              AppButton(
                label: '充值',
                icon: AppIcons.add,
                compact: true,
                onPressed: canPay
                    ? () => open(const CampusCardPaymentPage())
                    : null,
              ),
            ],
          ),
          Divider(height: 24, thickness: 1, color: palette.divider),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Flexible(
                child: Text(
                  !canPay
                      ? '请在手机端充值'
                      : card.account.isEmpty
                      ? '本人校园卡'
                      : '卡号 ${card.account}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppTypography.caption.copyWith(
                    color: palette.muted,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ),
              if (notifier!.fetchedAt != null) ...[
                const SizedBox(width: AppSpace.sm),
                Flexible(
                  child: Text(
                    '上次核对 ${notifier.fetchedAt!.toLocal().toString().substring(5, 16)}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    textAlign: TextAlign.end,
                    style: AppTypography.caption.copyWith(
                      color: palette.subtle,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                ),
              ],
            ],
          ),
        ],
      ),
    );

    final cardSection = SettingsSection(
      header: '校园卡',
      padTop: !desktop,
      children: [
        SettingsRow(
          title: '使用记录',
          leading: const AppSettingsGlyph(AppSettingsGlyphKind.clock),
          trailing: const Icon(AppIcons.right, size: 14),
          onTap: () => open(
            const CampusCardRecordsPage(kind: CardRecordKind.transactions),
          ),
        ),
        SettingsRow(
          title: '我的账单',
          leading: const AppSettingsGlyph(AppSettingsGlyphKind.fileText),
          trailing: const Icon(AppIcons.right, size: 14),
          onTap: () => open(const CampusCardBillsPage()),
        ),
        SettingsRow(
          title: '免费米饭账单',
          leading: const AppSettingsGlyph(AppSettingsGlyphKind.fileText),
          trailing: const Icon(AppIcons.right, size: 14),
          onTap: () =>
              open(const CampusCardRecordsPage(kind: CardRecordKind.rice)),
        ),
        SettingsRow(
          title: '卡片详情',
          leading: const AppSettingsGlyph(AppSettingsGlyphKind.info),
          trailing: const Icon(AppIcons.right, size: 14),
          onTap: () => open(const CampusCardDetailPage()),
        ),
      ],
    );

    final dormSection = SettingsSection(
      header: '宿舍',
      padTop: !desktop,
      children: [
        SettingsRow(
          title: '电费缴费',
          leading: const AppSettingsGlyph(AppSettingsGlyphKind.power),
          trailing: const Icon(AppIcons.right, size: 14),
          onTap: () => open(const CampusCardPowerPage()),
        ),
      ],
    );

    final securitySection = SettingsSection(
      header: '账户管理',
      children: [
        SettingsRow(
          title: '修改查询密码',
          leading: const AppSettingsGlyph(AppSettingsGlyphKind.shieldCheck),
          trailing: const Icon(AppIcons.right, size: 14),
          onTap: () => open(const CampusCardSecurityPage()),
        ),
        SettingsRow(
          title: '卡片挂失',
          leading: const AppSettingsGlyph(AppSettingsGlyphKind.shieldCheck),
          trailing: const Icon(AppIcons.right, size: 14),
          onTap: () => open(const CampusCardSecurityPage(lost: true)),
        ),
      ],
    );

    final body = identity.userId == null
        ? const EmptyHint(icon: AppIcons.person, title: '请先登录')
        : AppPageViewport(
            maxWidth: desktop
                ? AppLayout.workspaceMaxWidth
                : AppLayout.readingMaxWidth,
            builder: (context, insets) => ListView(
              padding: insets + EdgeInsets.all(AppSpace.pageXOf(context)),
              children: [
                info!.when(
                  skipLoadingOnReload: info.hasValue,
                  loading: () => const AppSkeletonList(),
                  error: (e, _) => AppErrorState(
                    title: '暂时无法读取校园卡',
                    message: campusFailureMessage(e, campusNetworkHint: false),
                    onRetry: () => notifier!.refresh(),
                  ),
                  data: buildCardHero,
                ),
                if (notifier!.warning != null)
                  Padding(
                    padding: const EdgeInsets.only(top: AppSpace.sm),
                    child: AppPartialWarningBanner(
                      message:
                          '${notifier.warning}${info.valueOrNull == null ? '' : '，显示上次数据'}',
                    ),
                  ),
                if (desktop) ...[
                  const SizedBox(height: AppSpace.xl),
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(child: cardSection),
                      const SizedBox(width: AppSpace.lg),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [dormSection, securitySection],
                        ),
                      ),
                    ],
                  ),
                ] else ...[
                  cardSection,
                  dormSection,
                  securitySection,
                ],
              ],
            ),
          );

    Future<void> refreshAll() async {
      if (notifier == null) return;
      await notifier.refresh();
    }

    final useTouch = AppMobileUi.useTouchChrome(context);
    final refreshableBody = useTouch && notifier != null
        ? AppPullToRefresh(
            color: palette.primary,
            onRefresh: refreshAll,
            child: body,
          )
        : body;

    if (widget.embedded) return refreshableBody;

    return SubpageScaffold(
      title: '生活服务',
      actions: [
        if (notifier != null && !useTouch)
          AppRefreshButton(
            busy: notifier.updating,
            onRefresh: refreshAll,
          ),
      ],
      body: refreshableBody,
    );
  }
}

/// Directory summaries only restore native cached data; they do not start a
/// second account request just because the tools directory is visible.
class LifeServiceBalancesTrailing extends ConsumerWidget {
  const LifeServiceBalancesTrailing({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final snapshot = ref.watch(campusCardCachedInfoProvider);
    final card = snapshot.valueOrNull;
    final electricity = ref.watch(cachedElectricityProvider);
    final personal = electricity.valueOrNull?[CardElectricRoomKind.personal];
    final p = AppPalette.of(context);
    final labelStyle = AppTypography.caption.copyWith(
      fontSize: 11,
      height: 1.15,
      color: p.subtle,
    );
    final valueStyle = AppTypography.caption.copyWith(
      fontSize: 14,
      height: 1.1,
      fontFeatures: const [FontFeature.tabularFigures()],
    );
    Widget metric(String label, String? value, {bool primary = false}) => Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        Text(
          value ?? '—',
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: valueStyle.copyWith(
            color: value == null
                ? p.subtle
                : (primary ? p.ink : p.inkBody),
            fontWeight: value == null
                ? FontWeight.w400
                : (primary ? FontWeight.w600 : FontWeight.w500),
          ),
        ),
        const SizedBox(height: 2),
        Text(label, style: labelStyle),
      ],
    );
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        metric(
          '校园卡',
          card == null ? null : '¥${card.balanceYuan.toStringAsFixed(2)}',
          primary: true,
        ),
        Container(
          width: 1,
          height: 22,
          margin: const EdgeInsets.symmetric(horizontal: 10),
          color: p.border.withValues(alpha: .7),
        ),
        metric(
          '电费',
          personal == null ? null : '¥${personal.balance.toStringAsFixed(2)}',
        ),
      ],
    );
  }
}
