import 'package:flutter/widgets.dart';
import 'package:xmu_hub/app/destinations.dart';
import 'package:xmu_hub/app/app_page_routes.dart';
import 'package:xmu_hub/features/campus/campus_tools_page.dart';
import 'package:xmu_hub/features/campus/life_hub_page.dart';
import 'package:xmu_hub/features/campus/study_hub_page.dart';
import 'package:xmu_hub/features/campus/today_home_page.dart';
import 'package:xmu_hub/features/settings/settings_page.dart';

class AppModule {
  const AppModule({required this.destination, required this.page});
  final AppDestination destination;
  final WidgetBuilder page;
  String get id => destination.id;
}

/// Single registry owns each module's page and its stable navigation identity.
final appModules = <AppModule>[
  AppModule(
    destination: AppDestination.today,
    page: (context) => TodayHomePage(
      onRollcall: () =>
          AppPageRoutes.push(context, classroomRollcallPage(context)),
    ),
  ),
  AppModule(
    destination: AppDestination.study,
    page: (_) => const StudyHubPage(),
  ),
  AppModule(
    destination: AppDestination.life,
    page: (_) => const LifeHubPage(),
  ),
  AppModule(
    destination: AppDestination.campus,
    page: (_) => const CampusToolsPage(),
  ),
  AppModule(
    destination: AppDestination.settings,
    page: (_) => const SettingsPage(),
  ),
];
