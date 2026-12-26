import 'dart:io' show Platform;

import 'package:flutter/foundation.dart' show defaultTargetPlatform, kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:xmu_hub/core/theme/app_tokens.dart';

import 'app_glass_surface.dart';
import 'app_service_symbol.dart';
import 'user_check_icon.dart';

part 'chrome_controls.dart';
part 'chrome_disclosure.dart';
part 'chrome_layout.dart';
part 'chrome_primitives.dart';
part 'chrome_segments.dart';
part 'chrome_settings.dart';

bool get isDesktopPlatform =>
    !kIsWeb && (Platform.isWindows || Platform.isLinux || Platform.isMacOS);

/// Shared geometry for touch pages, instead of per-page desktop miniatures.
abstract final class AppMobileUi {
  static const toolbarHeight = 56.0;
  static const target = 48.0;
  static const choiceRow = 56.0;
  static const inset = 16.0;
  static const panelRadius = 20.0;

  /// Input presentation is independent of whether a layout has one or two panes.
  static bool useTouchChrome(BuildContext context) =>
      !isDesktopPlatform || AppDensity.isTouch(context);
}
