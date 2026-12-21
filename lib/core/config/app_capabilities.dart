import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

const bool _hasExplicitPublicFlag = bool.hasEnvironment('XMU_PUBLIC_EDITION');

/// Public releases default to [AppCapabilities.publicCampus]; local Debug
/// builds enable [AppCapabilities.internalFull] unless `XMU_PUBLIC_EDITION`
/// is explicitly overridden via `--dart-define`.
const bool kPublicCampusEdition = _hasExplicitPublicFlag
    ? bool.fromEnvironment('XMU_PUBLIC_EDITION')
    : !kDebugMode;

class AppCapabilities {
  const AppCapabilities.publicCampus()
    : publicEdition = true,
      backgroundMonitor = false,
      autoSubmit = false,
      assistIdentities = false,
      plaintextLectureClient = false;

  const AppCapabilities.internalFull()
    : publicEdition = false,
      backgroundMonitor = true,
      autoSubmit = true,
      assistIdentities = true,
      plaintextLectureClient = true;

  factory AppCapabilities.fromEnvironment() => kPublicCampusEdition
      ? const AppCapabilities.publicCampus()
      : const AppCapabilities.internalFull();

  final bool publicEdition;
  final bool backgroundMonitor;
  final bool autoSubmit;
  final bool assistIdentities;
  final bool plaintextLectureClient;
}

final appCapabilitiesProvider = Provider<AppCapabilities>(
  (_) => AppCapabilities.fromEnvironment(),
);
