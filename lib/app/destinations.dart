import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/material.dart';
import 'package:xmu_hub/core/theme/app_icons.dart';

/// Stable identities; UI order never depends on enum indices.
enum AppDestination { today, study, life, campus, settings, rollcall }

const mobileDestinations = [
  AppDestination.today,
  AppDestination.study,
  AppDestination.life,
  AppDestination.campus,
];
const desktopDestinations = [
  AppDestination.today,
  AppDestination.study,
  AppDestination.life,
  AppDestination.campus,
  AppDestination.settings,
];

extension AppDestinationX on AppDestination {
  String get id => name;
  String get label => switch (this) {
    AppDestination.today => '今日',
    AppDestination.study => '学习',
    AppDestination.life => '生活',
    AppDestination.campus => '校园',
    AppDestination.settings => '设置',
    AppDestination.rollcall => '签到',
  };
  String get desktopLabel => label;
  String get title => label;
  IconData get icon => switch (this) {
    AppDestination.today => AppIcons.sun,
    AppDestination.study => CupertinoIcons.book,
    AppDestination.life => CupertinoIcons.house,
    AppDestination.campus => AppIcons.tools,
    AppDestination.settings => AppIcons.settings,
    AppDestination.rollcall => AppIcons.rollcall,
  };
  IconData get selectedIcon => switch (this) {
    AppDestination.today => AppIcons.sun,
    AppDestination.study => CupertinoIcons.book_fill,
    AppDestination.life => CupertinoIcons.house_fill,
    AppDestination.campus => AppIcons.toolsSelected,
    AppDestination.settings => AppIcons.settingsSelected,
    AppDestination.rollcall => AppIcons.rollcallSelected,
  };
}
