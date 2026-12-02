import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:xmu_rollcall/app/chrome.dart';
import 'package:xmu_rollcall/core/theme/app_tokens.dart';
import 'package:xmu_rollcall/features/browser/campus_website.dart';
import 'package:xmu_rollcall/features/ta_grading/ta_grading_page.dart';

import 'ta_management_providers.dart';
import 'ta_management_view.dart';

enum TaCenterTab { grading, management }

class TaCenterPage extends ConsumerStatefulWidget {
  const TaCenterPage({super.key, this.initialTab = TaCenterTab.grading});
  final TaCenterTab initialTab;

  @override
  ConsumerState<TaCenterPage> createState() => _TaCenterPageState();
}

class _TaCenterPageState extends ConsumerState<TaCenterPage> {
  late TaCenterTab _tab;

  @override
  void initState() {
    super.initState();
    _tab = widget.initialTab;
    // First watch restores the identity-scoped cache and performs a cold fetch.
    // Re-entry uses ensureFresh rather than forcing another remote request.
  }

  @override
  Widget build(BuildContext context) {
    final management = _tab == TaCenterTab.management;
    if (management) ref.watch(taManagementProvider);
    final notifier = management
        ? ref.read(taManagementProvider.notifier)
        : null;
    return SubpageScaffold(
      title: '助教中心',
      actions: [
        if (notifier != null) ...[
          AppRefreshButton(
            busy: notifier.updating,
            onRefresh: () => notifier.refresh(),
          ),
          AppIconButton(
            tooltip: '打开官方页面',
            icon: const Icon(AppIcons.externalLink),
            onPressed: () => openCampusWebsite(
              context,
              title: '研究生助教管理',
              url: taManagementWebUri,
            ),
          ),
        ],
      ],
      body: Column(
        children: [
          AppPageViewport(
            maxWidth: AppLayout.workspaceMaxWidth,
            builder: (context, insets) => Padding(
              padding: insets + EdgeInsets.all(AppSpace.pageXOf(context)),
              child: AppSegmentedControl<TaCenterTab>(
                value: _tab,
                expanded: true,
                trackOnTouch: true,
                segments: const [
                  AppSegment(value: TaCenterTab.grading, label: '作业批改'),
                  AppSegment(value: TaCenterTab.management, label: '助教管理'),
                ],
                onChanged: (next) {
                  setState(() => _tab = next);
                  if (next == TaCenterTab.management) {
                    ref.read(taManagementProvider.notifier).ensureFresh();
                  }
                },
              ),
            ),
          ),
          Expanded(
            child: management
                ? const TaManagementView()
                : const TaGradingPage(embedded: true),
          ),
        ],
      ),
    );
  }
}
