enum RollcallType { number, radar, qrcode, unknown }

RollcallType resolveRollcallType(Map<String, dynamic> data) {
  bool enabled(String key) =>
      data[key] == true || data[key] == 1 || data[key] == 'true';
  if (enabled('is_radar')) return RollcallType.radar;
  if (enabled('is_number')) return RollcallType.number;
  if (enabled('is_qrcode') || enabled('is_qr') || enabled('is_qr_code')) {
    return RollcallType.qrcode;
  }
  for (final key in ['type', 'source', 'rollcall_type']) {
    final value = '${data[key] ?? ''}'.trim().toLowerCase().replaceAll(
      '-',
      '_',
    );
    if (const {
      'qr',
      'qrcode',
      'qr_code',
      'qr_rollcall',
      'qrcode_rollcall',
      'qr_code_rollcall',
    }.contains(value)) {
      return RollcallType.qrcode;
    }
    if (const {'radar', 'radar_rollcall'}.contains(value)) {
      return RollcallType.radar;
    }
    if (const {'number', 'number_rollcall'}.contains(value)) {
      return RollcallType.number;
    }
  }
  return RollcallType.unknown;
}
