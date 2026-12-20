import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/material.dart';
import 'package:xmu_hub/core/theme/app_icons.dart';

/// Stable identities; UI order never depends on enum indices.
enum AppDestination { today, study, campus, settings, rollcall }

const mobileDestinations = [
  AppDestination.today,
  AppDestination.study,
  AppDestination.campus,
  AppDestination.settings,
];
const desktopDestinations = [
  AppDestination.today,
  AppDestination.study,
  AppDestination.campus,
  AppDestination.settings,
];

extension AppDestinationX on AppDestination {
  String get id => name;
  String get label => switch (this) {
    AppDestination.today => '今日',
    AppDestination.study => '学习',
    AppDestination.campus => '校园',
    AppDestination.settings => '我的',
    AppDestination.rollcall => '签到',
  };
  String get desktopLabel => switch (this) {
    AppDestination.settings => '设置',
    _ => label,
  };
  String get title => desktopLabel;
  IconData get icon => switch (this) {
    AppDestination.today => AppIcons.sun,
    AppDestination.study => CupertinoIcons.book,
    AppDestination.campus => AppIcons.tools,
    AppDestination.settings => AppIcons.settings,
    AppDestination.rollcall => AppIcons.rollcall,
  };
  IconData get selectedIcon => switch (this) {
    AppDestination.today => AppIcons.sun,
    AppDestination.study => CupertinoIcons.book_fill,
    AppDestination.campus => AppIcons.toolsSelected,
    AppDestination.settings => AppIcons.settingsSelected,
    AppDestination.rollcall => AppIcons.rollcallSelected,
  };
}
