import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:xmu_hub/features/agenda/agenda_providers.dart';
import 'package:xmu_hub/features/auth/auth_controller.dart';
import 'package:xmu_hub/features/campus_card/campus_card_providers.dart';
import 'package:xmu_hub/features/campus_card/electricity_provider.dart';

/// Threshold (in yuan) below which cached campus card balance triggers a
/// low-balance alert dot on the Campus tab.
const double kLowCampusCardBalanceYuan = 20.0;

/// Whether a single electricity reading is considered low.
bool isElectricReadingLow(ElectricReading reading) {
  final estDays = reading.estimatedDays;
  final lowByDays = estDays != null && estDays <= 3.0;
  return reading.balance < kAgendaLowElectricityBalance ||
      reading.kwh < kAgendaLowElectricityKwh ||
      lowByDays;
}

/// Pure helper evaluating whether cached electricity or campus card snapshots
/// warrant a low-balance alert badge.
bool hasLowBalanceAlert({
  Map<CardElectricRoomKind, ElectricReading> electricity = const {},
  CampusCardInfo? card,
}) {
  for (final reading in electricity.values) {
    if (isElectricReadingLow(reading)) {
      return true;
    }
  }
  if (card != null && card.balanceYuan < kLowCampusCardBalanceYuan) {
    return true;
  }
  return false;
}

/// Lightweight local-cache-only low-balance alert signal for the Campus tab.
///
/// Reads only local cached electricity and campus card snapshots and never
/// initiates network requests.
final campusLowBalanceAlertProvider = Provider<bool>((ref) {
  final isSignedIn = ref.watch(
    authControllerProvider.select((s) => s.isSignedIn),
  );
  if (!isSignedIn) return false;
  final electricity =
      ref.watch(cachedElectricityProvider).valueOrNull ?? const {};
  final card = ref.watch(campusCardCachedInfoProvider).valueOrNull;
  return hasLowBalanceAlert(electricity: electricity, card: card);
});
