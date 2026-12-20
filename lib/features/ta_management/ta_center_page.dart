import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:xmu_hub/app/chrome.dart';
import 'package:xmu_hub/core/theme/app_tokens.dart';
import 'package:xmu_hub/features/browser/campus_website.dart';
import 'package:xmu_hub/features/ta_grading/ta_grading_page.dart';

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
  late bool _managementVisited;

  @override
  void initState() {
    super.initState();
    _tab = widget.initialTab;
    _managementVisited = _tab == TaCenterTab.management;
    // First watch restores the identity-scoped cache and performs a cold fetch.
    // Re-entry uses ensureFresh rather than forcing another remote request.
  }

  @override
  Widget build(BuildContext context) {
    final management = _tab == TaCenterTab.management;
    final useTouch = AppMobileUi.useTouchChrome(context);
    if (management) ref.watch(taManagementProvider);
    final notifier = management
        ? ref.read(taManagementProvider.notifier)
        : null;
    return SubpageScaffold(
      title: '助教中心',
      actions: [
        if (notifier != null) ...[
          if (!useTouch)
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
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          AppTabBar<TaCenterTab>.page(
            value: _tab,
            items: const [
              AppTabBarItem(value: TaCenterTab.grading, label: '作业批改'),
              AppTabBarItem(value: TaCenterTab.management, label: '助教管理'),
            ],
            onChanged: (next) {
              setState(() {
                _tab = next;
                if (next == TaCenterTab.management) {
                  _managementVisited = true;
                }
              });
              if (next == TaCenterTab.management) {
                ref.read(taManagementProvider.notifier).ensureFresh();
              }
            },
          ),
          Expanded(
            child: AppAnimatedIndexedStack(
              index: _tab.index,
              children: [
                const TaGradingPage(embedded: true),
                _managementVisited
                    ? const TaManagementView()
                    : const SizedBox.shrink(),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
