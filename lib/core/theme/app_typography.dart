import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

abstract final class AppTypography {
  static String? get family => switch (defaultTargetPlatform) {
    TargetPlatform.windows => 'Microsoft YaHei UI',
    TargetPlatform.macOS || TargetPlatform.iOS => 'PingFang SC',
    TargetPlatform.android => null,
    _ => 'Noto Sans CJK SC',
  };
  static const fallback = [
    'Microsoft YaHei UI',
    'Microsoft YaHei',
    'PingFang SC',
    'Noto Sans CJK SC',
    'Segoe UI',
    'Roboto',
  ];
  static List<String>? get fallbackForPlatform =>
      family == null ? null : fallback;
  static TextStyle get metric => TextStyle(
    fontFamily: family,
    fontFamilyFallback: fallbackForPlatform,
    fontSize: 28,
    height: 1.15,
    fontWeight: FontWeight.w600,
    letterSpacing: 0,
    fontFeatures: const [FontFeature.tabularFigures()],
  );
  static TextStyle get pageTitle => TextStyle(
    fontFamily: family,
    fontFamilyFallback: fallbackForPlatform,
    fontSize: 26,
    height: 1.28,
    fontWeight: FontWeight.w600,
    letterSpacing: 0,
  );
  static TextStyle get cardTitle => TextStyle(
    fontFamily: family,
    fontFamilyFallback: fallbackForPlatform,
    fontSize: 20,
    height: 1.35,
    fontWeight: FontWeight.w600,
    letterSpacing: 0,
  );
  static TextStyle get sheetTitle => TextStyle(
    fontFamily: family,
    fontFamilyFallback: fallbackForPlatform,
    fontSize: 17,
    height: 1.35,
    fontWeight: defaultTargetPlatform == TargetPlatform.android
        ? FontWeight.w500
        : FontWeight.w600,
    letterSpacing: 0,
  );
  static TextStyle get sectionTitle => TextStyle(
    fontFamily: family,
    fontFamilyFallback: fallbackForPlatform,
    fontSize: 16,
    height: 1.4,
    fontWeight: defaultTargetPlatform == TargetPlatform.android
        ? FontWeight.w500
        : FontWeight.w600,
    letterSpacing: 0,
  );
  static TextStyle get listTitle => TextStyle(
    fontFamily: family,
    fontFamilyFallback: fallbackForPlatform,
    fontSize: 15,
    height: 1.4,
    fontWeight: FontWeight.w500,
    letterSpacing: 0,
  );
  static TextStyle get body => TextStyle(
    fontFamily: family,
    fontFamilyFallback: fallbackForPlatform,
    fontSize: 14,
    height: 1.5,
    fontWeight: FontWeight.w400,
    letterSpacing: 0,
  );
  static TextStyle get control =>
      body.copyWith(fontSize: 13, fontWeight: FontWeight.w500, height: 1.4);
  static TextStyle get caption => body.copyWith(fontSize: 12, height: 1.45);
  static TextStyle get micro =>
      body.copyWith(fontSize: 11, fontWeight: FontWeight.w500, height: 1.3);

  /// Applies tabular (monospaced) digits so live counters, scores, and clock
  /// readouts never jitter horizontally on update.
  static TextStyle tabular(TextStyle style) =>
      style.copyWith(fontFeatures: const [FontFeature.tabularFigures()]);
}
