import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:xmu_hub/app/app_hierarchy_choice_page.dart';
import 'package:xmu_hub/app/app_page_routes.dart';
import 'package:xmu_hub/app/chrome.dart';
import 'package:xmu_hub/core/theme/app_tokens.dart';
import 'campus_card_providers.dart';
import 'campus_card_page_session.dart';
import 'campus_card_forms.dart';
import 'campus_card_cashier.dart';
import 'electricity_provider.dart';

class CampusCardPowerPage extends ConsumerStatefulWidget {
  const CampusCardPowerPage({super.key});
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
  CardElectricRoomKind kind = CardElectricRoomKind.personal;
  Map<CardElectricRoomKind, CardElectricRoom> saved = {};
  @override
  void initState() {
    super.initState();
    unawaited(load());
  }

  @override
  void dispose() {
    directory?.close();
    roomNumber.dispose();
    super.dispose();
  }

  Future<void> load() => perform(() async {
    saved = await ref.read(electricityProvider.notifier).savedElectricRooms();
    if (!current) return;
    if (saved.isEmpty) {
      final detected = await ref
          .read(electricityProvider.notifier)
          .autoDetectPersonalRoom();
      if (!current) return;
      if (detected != null) {
        saved = {CardElectricRoomKind.personal: detected};
      }
    }
    if (saved.isNotEmpty) {
      selectSaved(saved.keys.first);
    } else {
      await loadChoices();
      final hint = ref.read(electricityProvider.notifier).lastDormHint;
      if (hint != null && hint.roomNumber != null && roomNumber.text.isEmpty) {
        roomNumber.text = hint.roomNumber!;
      }
    }
    loaded = true;
  }, keepErrorWhileRetrying: true);

  void selectSaved(CardElectricRoomKind target) {
    kind = target;
    resolved = saved[target]!;
    editingRoom = false;
    error = null;
  }

  Future<void> loadChoices() async {
    directory?.close();
    final client = ref.read(electricityClientFactoryProvider)();
    directory = client..identityGuard = () async => current;
    final choices = await client.areas();
    if (!current) return;
    areas = choices;
    area = building = null;
    buildings = [];
    roomNumber.clear();
    resolved = null;
    editingRoom = true;
  }

  Future<void> beginEditing() => perform(loadChoices);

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

  Future<void> pay() async {
    final room = resolved!;
    CardElectricRoom? checked;
    await perform(() async {
      try {
        checked = await ref.read(campusCardInfoProvider.notifier).run((
          c,
        ) async {
          final apps = await c.electricApplications();
          if (!current) return null;
          final app = room.application.id != ElectricityClient.directory.id
              ? apps.singleWhere((v) => v.id == room.application.id)
              : apps.length > 1
              ? await choose('电费服务', apps, null)
              : apps.single;
          if (!current || app == null) return null;
          final target = ElectricityClient.matchArea(
            await c.electricAreas(app),
            room.area,
          );
          final block = ElectricityClient.matchBuilding(
            await c.electricBuildings(app, target),
            room.building,
          );
          final result = await c.electricRoom(app, target, block, room.id);
          if (result.id != room.id) throw const FormatException('房间不一致');
          return result;
        });
      } catch (_) {
        if (current) error = '当前仅电费查询可用，缴费服务暂不可用';
      }
    });
    if (mounted && current && checked != null && error == null) {
      await AppPageRoutes.push<void>(
        context,
        CampusCardPaymentPage(room: checked, roomKind: kind),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    watchSession(watchCard: false);
    final readings = ref.watch(electricityProvider);
    final electricity = readings.valueOrNull;
    final canPay = campusCardCanPayOn(Theme.of(context).platform);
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
    return SubpageScaffold(
      title: '宿舍电费',
      actions: [
        // Balance refresh only operates on saved rooms, never the directory.
        if (saved.isNotEmpty)
          AppRefreshButton(
            busy: ref.read(electricityProvider.notifier).updating,
            onRefresh: () => ref.read(electricityProvider.notifier).refresh(),
          ),
      ],
      isBusy: () => busy,
      body: AppPageViewport(
        maxWidth: AppLayout.readingMaxWidth,
        builder: (context, insets) => ListView(
          padding: insets + EdgeInsets.all(AppSpace.pageXOf(context)),
          children: [
            if (!loaded)
              const AppSkeletonList()
            else if (saved.isEmpty && areas.isEmpty)
              const EmptyHint(icon: AppIcons.info, title: '暂无可用的电费服务')
            else ...[
              if (saved.isNotEmpty)
                SettingsSection(
                  header: '上次选择的宿舍',
                  padTop: false,
                  hasLeading: false,
                  children: [
                    for (final entry in saved.entries)
                      SettingsRow(
                        title: entry.key.label,
                        subtitle:
                            '${entry.value.address}${electricity?[entry.key] == null ? '' : '\n剩余 ¥${electricity![entry.key]!.balance.toStringAsFixed(2)}    ${electricity[entry.key]!.kwh.toStringAsFixed(2)} 度${electricity[entry.key]!.reportedAt == null ? '' : '\n数据截至 ${electricity[entry.key]!.reportedAt}'}'}',
                        trailing: const Icon(AppIcons.right, size: 14),
                        enabled: !busy,
                        onTap: () => setState(() => selectSaved(entry.key)),
                      ),
                  ],
                ),
              if (saved.isNotEmpty &&
                  (readings.hasError ||
                      ref.read(electricityProvider.notifier).warning != null))
                Padding(
                  padding: EdgeInsets.only(
                    top: saved.isNotEmpty ? AppSpace.md : 0,
                    bottom: AppSpace.md,
                  ),
                  child: Text(
                    ref.read(electricityProvider.notifier).warning ??
                        '电费暂未读到，请检查校园网络后更新',
                  ),
                ),
              if (!editingRoom && resolved != null)
                SettingsSection(
                  padTop:
                      saved.isNotEmpty &&
                      !(readings.hasError ||
                          ref.read(electricityProvider.notifier).warning !=
                              null),
                  hasLeading: false,
                  children: [
                    SettingsRow(
                      title: '当前宿舍',
                      subtitle: '${kind.label}\n${resolved!.address}',
                      trailing: AppButton(
                        label: '修改宿舍',
                        compact: true,
                        kind: AppButtonKind.secondary,
                        onPressed: busy ? null : beginEditing,
                      ),
                    ),
                  ],
                ),
              if (editingRoom) ...[
                if (ref.read(electricityProvider.notifier).lastDormHint
                    case final hint?) ...[
                  Panel(
                    outlined: true,
                    padding: const EdgeInsets.all(AppSpace.md),
                    child: Text(
                      '学工住宿参考：${hint.campus} ${hint.area} ${hint.building}（已预填房间号，请确认园区与楼栋）',
                      style: AppTypography.caption.copyWith(
                        color: AppPalette.of(context).muted,
                      ),
                    ),
                  ),
                  const SizedBox(height: AppSpace.md),
                ],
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
                Form(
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
                    validator: (v) =>
                        RegExp(r'^\d{1,4}$').hasMatch(v?.trim() ?? '')
                        ? null
                        : '请输入房间号，最多四位数字',
                  ),
                ),
                const SizedBox(height: AppSpace.lg),
              ],
              if (error != null)
                Padding(
                  padding: const EdgeInsets.only(bottom: AppSpace.md),
                  child: Text(error!),
                ),
              if (resolved != null) ...[
                const SizedBox(height: AppSpace.md),
                Align(
                  alignment: Alignment.centerLeft,
                  child: AppButton(
                    label: '去缴费',
                    busy: busy,
                    onPressed: canPay && !busy ? pay : null,
                  ),
                ),
              ] else
                Align(
                  alignment: Alignment.centerLeft,
                  child: AppButton(
                    label: '查询并保存',
                    busy: busy,
                    onPressed: check,
                  ),
                ),
              if (!canPay)
                Padding(
                  padding: const EdgeInsets.only(top: AppSpace.sm),
                  child: Text(
                    '请在手机端缴费',
                    style: AppTypography.caption.copyWith(
                      color: AppPalette.of(context).muted,
                    ),
                  ),
                ),
            ],
          ],
        ),
      ),
    );
  }
}
