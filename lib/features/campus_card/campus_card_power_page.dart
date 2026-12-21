import 'dart:async';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:xmu_hub/app/app_hierarchy_choice_page.dart';
import 'package:xmu_hub/app/app_page_routes.dart';
import 'package:xmu_hub/app/app_toast.dart';
import 'package:xmu_hub/app/chrome.dart';
import 'package:xmu_hub/app/pull_to_refresh.dart';
import 'package:xmu_hub/core/cache/feature_session_cache.dart';
import 'package:xmu_hub/core/theme/app_tokens.dart';
import 'campus_card_providers.dart';
import 'campus_card_page_session.dart';
import 'campus_card_forms.dart';
import 'campus_card_cashier.dart';
import 'electricity_dashboard_widgets.dart';
import 'electricity_provider.dart';

class CampusCardPowerPage extends ConsumerStatefulWidget {
  const CampusCardPowerPage({super.key, this.initialKind});
  final CardElectricRoomKind? initialKind;
  @override
  ConsumerState<CampusCardPowerPage> createState() =>
      _CampusCardPowerPageState();
}

class _CampusCardPowerPageState extends ConsumerState<CampusCardPowerPage>
    with CampusCardPageSession<CampusCardPowerPage> {
  final form = GlobalKey<FormState>();
  final roomNumber = TextEditingController();
  ElectricityClient? directory;
  bool loaded = false;
  List<CardChoice> areas = [], buildings = [];
  CardChoice? area, building;
  CardElectricRoom? resolved;
  bool editingRoom = true;
  CardElectricRoomKind? editingTarget;
  CardElectricRoomKind kind = CardElectricRoomKind.personal;
  Map<CardElectricRoomKind, CardElectricRoom> saved = {};

  @override
  void initState() {
    super.initState();
    kind = widget.initialKind ?? CardElectricRoomKind.personal;
    unawaited(load());
  }

  @override
  void dispose() {
    directory?.close();
    roomNumber.dispose();
    super.dispose();
  }

  Future<void> load() => perform(() async {
    final notifier = ref.read(electricityProvider.notifier);
    saved = await notifier.savedElectricRooms();
    if (!current) return;
    if (saved.isEmpty) {
      final detected = await notifier.autoDetectPersonalRoom();
      if (!current) return;
      if (detected != null) {
        saved = {CardElectricRoomKind.personal: detected};
      }
    }
    if (saved.containsKey(CardElectricRoomKind.personal) &&
        !saved.containsKey(CardElectricRoomKind.shared)) {
      final shared = await ref
          .read(electricityProvider.notifier)
          .autoDetectSharedRoom(saved[CardElectricRoomKind.personal]!);
      if (!current) return;
      if (shared != null) {
        saved[CardElectricRoomKind.shared] = shared;
      }
    }
    if (saved.isNotEmpty) {
      final preferred = widget.initialKind;
      final target = preferred != null && saved.containsKey(preferred)
          ? preferred
          : (saved.containsKey(kind) ? kind : saved.keys.first);
      selectSaved(target);
      final cached = ref.read(electricityProvider).valueOrNull;
      final active = cached?[kind];
      final needsSchemaRefresh =
          active == null ||
          active.dailyUsage.isEmpty ||
          active.dailyUsage.every((e) => e.remainingYuan == null);
      if (needsSchemaRefresh) {
        unawaited(notifier.refresh());
      } else {
        unawaited(notifier.ensureFresh());
      }
    } else {
      await _loadChoicesWithProgress(notifier.lastAutoDetect);
    }
    loaded = true;
  }, keepErrorWhileRetrying: true);

  void selectSaved(CardElectricRoomKind target) {
    kind = target;
    resolved = saved[target]!;
    editingRoom = false;
    editingTarget = null;
    error = null;
  }

  Future<void> _loadChoicesWithProgress(
    DormAutoDetectProgress? progress,
  ) async {
    directory?.close();
    final client = ref.read(electricityClientFactoryProvider)();
    directory = client..identityGuard = () async => current;
    final choices = progress != null && progress.areas.isNotEmpty
        ? progress.areas
        : await client.areas();
    if (!current) return;
    areas = choices;
    area = progress?.matchedArea;
    buildings = progress?.buildings ?? [];
    building = progress?.matchedBuilding;
    roomNumber.text = progress?.prefilledRoomNumber ?? '';
    resolved = null;
    editingRoom = true;
  }

  Future<void> loadChoices() => _loadChoicesWithProgress(null);

  Future<void> beginEditing({CardElectricRoomKind? targetKind}) =>
      perform(() async {
        if (targetKind != null) kind = targetKind;
        editingTarget = kind;
        await loadChoices();
      });

  Future<CardChoice?> choose(
    String title,
    List<CardChoice> choices,
    CardChoice? selected, {
    bool hierarchy = false,
  }) => AppPageRoutes.push<CardChoice>(
    context,
    AppHierarchyChoicePage(
      title: title,
      items: choices,
      pathOf: (v) => hierarchy ? v.path : [v.name],
      selected: selected,
    ),
  );

  Future<void> selectArea() async {
    final selected = await choose('园区', areas, area, hierarchy: true);
    if (!current || selected == null) return;
    setState(() {
      area = selected;
      building = null;
      buildings = [];
      resolved = null;
    });
    await perform(() async {
      final values = await directory!.buildings(selected);
      if (values.isEmpty) throw const FormatException('该园区暂无楼栋，请重新选择园区');
      if (current) buildings = values;
    });
  }

  Future<void> selectBuilding() async {
    final selected = await choose('楼栋', buildings, building);
    if (!current || selected == null) return;
    setState(() {
      building = selected;
      resolved = null;
    });
  }

  Future<void> check() async {
    if (!form.currentState!.validate()) return;
    if (area == null || building == null) {
      setState(() => error = '请选择园区和楼栋');
      return;
    }
    await perform(() async {
      final number = roomNumber.text.trim().padLeft(4, '0');
      final room = CardElectricRoom(
        application: ElectricityClient.directory,
        area: area!,
        building: building!,
        id: number,
        name: number,
      );
      final reading = await directory!.read(room);
      if (!current) return;
      await ref
          .read(electricityProvider.notifier)
          .rememberElectricRoom(kind, reading);
      if (!current) return;
      saved[kind] = room;
      selectSaved(kind);
    });
  }

  static const _payCacheTtl = Duration(minutes: 30);

  Future<void> pay() async {
    final room = resolved!;
    final cache = ref.read(featureSessionCacheProvider);
    final roomCacheKey =
        'card:elec_pay_room:${room.area.id}:${room.building.id}:${room.id}';
    final diskKey =
        'campus_card_pay_room_v1_${identity.ownerId}_${identity.userId}_'
        '${room.area.id}_${room.building.id}_${room.id}';
    CardElectricRoom? cachedRoom = cache.isFresh(roomCacheKey, _payCacheTtl)
        ? cache.get<CardElectricRoom>(roomCacheKey)?.data
        : null;
    if (cachedRoom == null) {
      try {
        final prefs = await SharedPreferences.getInstance();
        final raw = prefs.getString(diskKey);
        if (raw != null) {
          final map = jsonDecode(raw) as Map<String, dynamic>;
          final savedAt = DateTime.tryParse('${map['savedAt'] ?? ''}');
          if (savedAt != null &&
              DateTime.now().difference(savedAt) < const Duration(days: 7)) {
            cachedRoom = CardElectricRoom.fromJson(
              map['room'] as Map<String, dynamic>,
            );
            cache.put(roomCacheKey, cachedRoom);
          }
        }
      } catch (_) {}
    }
    if (!mounted || !current) return;
    if (cachedRoom != null) {
      await AppPageRoutes.push<void>(
        context,
        CampusCardPaymentPage(room: cachedRoom, roomKind: kind),
      );
      return;
    }

    CardElectricRoom? checked;
    var payUnavailable = false;
    await perform(() async {
      try {
        checked = await ref.read(campusCardInfoProvider.notifier).run((
          c,
        ) async {
          const appsKey = 'card:elec_pay_apps';
          final apps = cache.isFresh(appsKey, _payCacheTtl)
              ? cache.get<List<CardChoice>>(appsKey)!.data
              : await c.electricApplications();
          if (!cache.isFresh(appsKey, _payCacheTtl)) {
            cache.put(appsKey, apps);
          }
          if (!current) return null;
          final app = room.application.id != ElectricityClient.directory.id
              ? apps.singleWhere((v) => v.id == room.application.id)
              : apps.length > 1
              ? await choose('电费服务', apps, null)
              : apps.single;
          if (!current || app == null) return null;

          final areasKey = 'card:elec_pay_areas:${app.id}';
          final areas = cache.isFresh(areasKey, _payCacheTtl)
              ? cache.get<List<CardChoice>>(areasKey)!.data
              : await c.electricAreas(app);
          if (!cache.isFresh(areasKey, _payCacheTtl)) {
            cache.put(areasKey, areas);
          }
          final target = ElectricityClient.matchArea(areas, room.area);

          final buildingsKey = 'card:elec_pay_buildings:${app.id}:${target.id}';
          final buildings = cache.isFresh(buildingsKey, _payCacheTtl)
              ? cache.get<List<CardChoice>>(buildingsKey)!.data
              : await c.electricBuildings(app, target);
          if (!cache.isFresh(buildingsKey, _payCacheTtl)) {
            cache.put(buildingsKey, buildings);
          }
          final block = ElectricityClient.matchBuilding(
            buildings,
            room.building,
          );
          final result = await c.electricRoom(app, target, block, room.id);
          if (result.id != room.id) throw const FormatException('房间不一致');
          cache.put(roomCacheKey, result);
          try {
            final prefs = await SharedPreferences.getInstance();
            await prefs.setString(
              diskKey,
              jsonEncode({
                'savedAt': DateTime.now().toIso8601String(),
                'room': result.toJson(),
              }),
            );
          } catch (_) {}
          return result;
        });
      } catch (_) {
        payUnavailable = true;
      }
    });
    if (mounted && current && payUnavailable) {
      AppToast.show(context, '当前仅电费查询可用，缴费服务暂不可用', error: true);
      return;
    }
    if (mounted && current && checked != null && error == null) {
      await AppPageRoutes.push<void>(
        context,
        CampusCardPaymentPage(room: checked, roomKind: kind),
      );
    }
  }

  Widget _buildDashboard(
    BuildContext context,
    Map<CardElectricRoomKind, ElectricReading>? electricity,
    bool canPay,
  ) {
    final p = AppPalette.of(context);
    final reading = electricity?[kind];
    final currentRoom = resolved!;
    final displayAddress = ElectricityClient.formatDormDisplayAddress(
      currentRoom,
    );
    final otherKind = kind == CardElectricRoomKind.personal
        ? CardElectricRoomKind.shared
        : CardElectricRoomKind.personal;
    final hasOtherSaved = saved.containsKey(otherKind);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Panel(
          outlined: true,
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      kind.label,
                      style: AppTypography.caption.copyWith(color: p.muted),
                    ),
                    const SizedBox(height: 3),
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Flexible(
                          child: Text(
                            displayAddress,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: AppTypography.body.copyWith(
                              fontWeight: FontWeight.w600,
                              color: p.ink,
                            ),
                          ),
                        ),
                        if (hasOtherSaved) ...[
                          const SizedBox(width: 2),
                          AppIconButton(
                            tooltip: '修改宿舍',
                            icon: const Icon(Icons.edit_outlined, size: 16),
                            onPressed: busy
                                ? null
                                : () => beginEditing(targetKind: kind),
                          ),
                        ],
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(width: AppSpace.sm),
              if (hasOtherSaved)
                AppButton(
                  label: otherKind == CardElectricRoomKind.shared ? '客厅' : '个人',
                  icon: AppIcons.swap,
                  compact: true,
                  kind: AppButtonKind.secondary,
                  onPressed: busy
                      ? null
                      : () => setState(() => selectSaved(otherKind)),
                )
              else
                AppButton(
                  label: '修改宿舍',
                  compact: true,
                  kind: AppButtonKind.secondary,
                  onPressed: busy ? null : () => beginEditing(targetKind: kind),
                ),
            ],
          ),
        ),
        const SizedBox(height: AppSpace.md),
        if (reading != null) ...[
          ElectricityBentoMetrics(
            reading: reading,
            onRecharge: canPay ? pay : null,
            rechargeBusy: busy,
          ),
          const SizedBox(height: AppSpace.md),
          ElectricityTrendCard(reading: reading),
          const SizedBox(height: AppSpace.md),
          ElectricityRechargeCard(
            recharges: reading.recharges,
            onViewAll: () => AppPageRoutes.push<void>(
              context,
              ElectricityRechargesPage(
                roomAddress: displayAddress,
                recharges: reading.recharges,
              ),
            ),
          ),
        ] else
          const AppSkeletonList(count: 2),
        if (!canPay) ...[
          const SizedBox(height: AppSpace.lg),
          Row(
            children: [
              AppButton(
                label: '充值',
                busy: busy,
                onPressed: null,
              ),
              const SizedBox(width: AppSpace.md),
              Text(
                '请在手机端缴费',
                style: AppTypography.caption.copyWith(color: p.muted),
              ),
            ],
          ),
        ],
      ],
    );
  }

  Widget _buildEditor(BuildContext context) {
    final p = AppPalette.of(context);
    final notifier = ref.read(electricityProvider.notifier);
    final progress = notifier.lastAutoDetect;
    final hint = progress?.hint ?? notifier.lastDormHint;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (hint != null) ...[
          Panel(
            outlined: true,
            padding: const EdgeInsets.all(AppSpace.md),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '学工住宿参考：${hint.campus} ${hint.area} ${hint.building}',
                  style: AppTypography.caption.copyWith(
                    color: p.inkBody,
                    fontWeight: FontWeight.w500,
                  ),
                ),
                if (progress?.fallbackReason != null) ...[
                  const SizedBox(height: 4),
                  Text(
                    progress!.fallbackReason!,
                    style: AppTypography.caption.copyWith(color: p.muted),
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(height: AppSpace.md),
        ],
        if (saved.length < 2) ...[
          AppSegmentedControl<CardElectricRoomKind>(
            segments: [
              for (final value in CardElectricRoomKind.values)
                AppSegment(value: value, label: value.label),
            ],
            value: kind,
            expanded: true,
            enabled: !busy,
            onChanged: (value) => setState(() {
              kind = value;
              resolved = null;
              roomNumber.clear();
            }),
          ),
          const SizedBox(height: AppSpace.lg),
        ] else ...[
          Text(
            '修改${kind.label}',
            style: AppTypography.body.copyWith(
              fontWeight: FontWeight.w600,
              color: p.ink,
            ),
          ),
          const SizedBox(height: AppSpace.md),
        ],
        SettingsSection(
          padTop: false,
          hasLeading: false,
          children: [
            SettingsRow(
              title: '园区',
              subtitle: area?.name ?? '选择校区与园区',
              trailing: const Icon(AppIcons.right, size: 14),
              enabled: !busy,
              onTap: selectArea,
            ),
            SettingsRow(
              title: '楼栋',
              subtitle: building?.name ?? '选择楼栋',
              trailing: const Icon(AppIcons.right, size: 14),
              enabled: buildings.isNotEmpty && !busy,
              onTap: selectBuilding,
            ),
          ],
        ),
        const SizedBox(height: AppSpace.lg),
        Panel(
          outlined: true,
          child: Form(
            key: form,
            child: TextFormField(
              controller: roomNumber,
              enabled: !busy,
              autovalidateMode: AutovalidateMode.onUserInteraction,
              keyboardType: TextInputType.number,
              decoration: const InputDecoration(
                labelText: '房间号',
                hintText: '例如0301',
              ),
              onChanged: (_) => setState(() => resolved = null),
              validator: (v) => RegExp(r'^\d{1,4}$').hasMatch(v?.trim() ?? '')
                  ? null
                  : '请输入房间号，最多四位数字',
            ),
          ),
        ),
        const SizedBox(height: AppSpace.lg),
        Row(
          children: [
            AppButton(label: '查询并保存', busy: busy, onPressed: check),
            if (saved.isNotEmpty) ...[
              const SizedBox(width: AppSpace.sm),
              AppButton(
                label: '返回看板',
                kind: AppButtonKind.secondary,
                onPressed: busy
                    ? null
                    : () => setState(
                        () => selectSaved(
                          saved.containsKey(kind) ? kind : saved.keys.first,
                        ),
                      ),
              ),
            ],
          ],
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    watchSession(watchCard: false);
    final readings = ref.watch(electricityProvider);
    final electricity = readings.valueOrNull;
    final canPay = campusCardCanPayOn(Theme.of(context).platform);
    final notifier = ref.read(electricityProvider.notifier);

    if (!loaded && error != null) {
      return SubpageScaffold(
        title: '宿舍电费',
        isBusy: () => busy,
        body: AppPageViewport(
          maxWidth: AppLayout.readingMaxWidth,
          builder: (context, insets) => CustomScrollView(
            slivers: [
              SliverPadding(
                padding: insets + EdgeInsets.all(AppSpace.pageXOf(context)),
                sliver: SliverFillRemaining(
                  hasScrollBody: false,
                  child: AppErrorState(
                    title: '暂时无法加载电费服务',
                    message: error!,
                    busy: busy,
                    onRetry: load,
                  ),
                ),
              ),
            ],
          ),
        ),
      );
    }

    final useTouch = AppMobileUi.useTouchChrome(context);
    final canPullRefresh = loaded && saved.isNotEmpty && !editingRoom;

    return SubpageScaffold(
      title: '宿舍电费',
      actions: [
        if (saved.isNotEmpty && !useTouch)
          AppRefreshButton(
            busy: notifier.updating,
            onRefresh: () => notifier.refresh(),
          ),
      ],
      isBusy: () => busy,
      body: AppPageViewport(
        maxWidth: AppLayout.readingMaxWidth,
        builder: (context, insets) {
          final list = ListView(
            physics: canPullRefresh
                ? const AlwaysScrollableScrollPhysics()
                : null,
            padding: insets + EdgeInsets.all(AppSpace.pageXOf(context)),
            children: [
              if (!loaded)
                const AppSkeletonList()
              else if (saved.isEmpty && areas.isEmpty)
                const EmptyHint(icon: AppIcons.info, title: '暂无可用的电费服务')
              else ...[
                if (saved.isNotEmpty &&
                    !editingRoom &&
                    (readings.hasError || notifier.warning != null))
                  Padding(
                    padding: const EdgeInsets.only(bottom: AppSpace.md),
                    child: Text(
                      notifier.warning ?? '电费暂未读到，请检查校园网络后更新',
                      style: AppTypography.caption.copyWith(
                        color: AppPalette.of(context).warning,
                      ),
                    ),
                  ),
                if (!editingRoom && resolved != null)
                  _buildDashboard(context, electricity, canPay)
                else
                  _buildEditor(context),
                if (error != null)
                  Padding(
                    padding: const EdgeInsets.only(top: AppSpace.md),
                    child: Text(
                      error!,
                      style: AppTypography.caption.copyWith(
                        color: AppPalette.of(context).danger,
                      ),
                    ),
                  ),
              ],
            ],
          );
          if (!canPullRefresh) return list;
          return AppPullToRefresh(
            color: AppPalette.of(context).primary,
            onRefresh: () => notifier.refresh(),
            child: list,
          );
        },
      ),
    );
  }
}
