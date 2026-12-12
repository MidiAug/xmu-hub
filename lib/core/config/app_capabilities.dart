import 'package:flutter_riverpod/flutter_riverpod.dart';

const bool kPublicCampusEdition = bool.fromEnvironment(
  'XMU_PUBLIC_EDITION',
  defaultValue: true,
);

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
