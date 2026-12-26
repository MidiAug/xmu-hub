import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

abstract final class AppTypography {
  static const fallback = [
    'Microsoft YaHei UI',
    'Microsoft YaHei',
    'PingFang SC',
    'Noto Sans CJK SC',
    'Segoe UI',
    'Roboto',
  ];

  static PlatformTypography forPlatform({TargetPlatform? platform}) =>
      PlatformTypography._(platform ?? defaultTargetPlatform);

  static String? get family => forPlatform().family;
  static List<String>? get fallbackForPlatform =>
      forPlatform().fallbackForPlatform;
  static TextStyle get metric => forPlatform().metric;
  static TextStyle get pageTitle => forPlatform().pageTitle;
  static TextStyle get cardTitle => forPlatform().cardTitle;
  static TextStyle get sheetTitle => forPlatform().sheetTitle;
  static TextStyle get sectionTitle => forPlatform().sectionTitle;
  static TextStyle get listTitle => forPlatform().listTitle;
  static TextStyle get body => forPlatform().body;
  static TextStyle get control => forPlatform().control;
  static TextStyle get caption => forPlatform().caption;
  static TextStyle get micro => forPlatform().micro;

  /// Applies tabular (monospaced) digits so live counters, scores, and clock
  /// readouts never jitter horizontally on update.
  static TextStyle tabular(TextStyle style) =>
      style.copyWith(fontFeatures: const [FontFeature.tabularFigures()]);
}

/// Typography resolved once for the requested theme platform.
final class PlatformTypography {
  const PlatformTypography._(this.platform);

  final TargetPlatform platform;

  String? get family => switch (platform) {
    TargetPlatform.windows => 'Microsoft YaHei UI',
    TargetPlatform.macOS || TargetPlatform.iOS => 'PingFang SC',
    TargetPlatform.android => null,
    _ => 'Noto Sans CJK SC',
  };
  List<String>? get fallbackForPlatform =>
      family == null ? null : AppTypography.fallback;
  TextStyle get metric => TextStyle(
    fontFamily: family,
    fontFamilyFallback: fallbackForPlatform,
    fontSize: 28,
    height: 1.15,
    fontWeight: FontWeight.w600,
    letterSpacing: 0,
    fontFeatures: const [FontFeature.tabularFigures()],
  );
  TextStyle get pageTitle => TextStyle(
    fontFamily: family,
    fontFamilyFallback: fallbackForPlatform,
    fontSize: 26,
    height: 1.28,
    fontWeight: FontWeight.w600,
    letterSpacing: 0,
  );
  TextStyle get cardTitle => TextStyle(
    fontFamily: family,
    fontFamilyFallback: fallbackForPlatform,
    fontSize: 20,
    height: 1.35,
    fontWeight: FontWeight.w600,
    letterSpacing: 0,
  );
  TextStyle get sheetTitle => TextStyle(
    fontFamily: family,
    fontFamilyFallback: fallbackForPlatform,
    fontSize: 17,
    height: 1.35,
    fontWeight: platform == TargetPlatform.android
        ? FontWeight.w500
        : FontWeight.w600,
    letterSpacing: 0,
  );
  TextStyle get sectionTitle => TextStyle(
    fontFamily: family,
    fontFamilyFallback: fallbackForPlatform,
    fontSize: 16,
    height: 1.4,
    fontWeight: platform == TargetPlatform.android
        ? FontWeight.w500
        : FontWeight.w600,
    letterSpacing: 0,
  );
  TextStyle get listTitle => TextStyle(
    fontFamily: family,
    fontFamilyFallback: fallbackForPlatform,
    fontSize: 15,
    height: 1.4,
    fontWeight: FontWeight.w500,
    letterSpacing: 0,
  );
  TextStyle get body => TextStyle(
    fontFamily: family,
    fontFamilyFallback: fallbackForPlatform,
    fontSize: 14,
    height: 1.5,
    fontWeight: FontWeight.w400,
    letterSpacing: 0,
  );
  TextStyle get control =>
      body.copyWith(fontSize: 13, fontWeight: FontWeight.w500, height: 1.4);
  TextStyle get caption => body.copyWith(fontSize: 12, height: 1.45);
  TextStyle get micro =>
      body.copyWith(fontSize: 11, fontWeight: FontWeight.w500, height: 1.3);
}
