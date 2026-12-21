import 'package:dio/dio.dart';
import 'package:cookie_jar/cookie_jar.dart';
import 'package:dio_cookie_manager/dio_cookie_manager.dart';
import 'package:html/dom.dart';
import 'package:html/parser.dart' as html_parser;
import 'package:xmu_hub/core/network/rate_limiter.dart';
import 'campus_card_models.dart';

String _cleanText(String text) => text.replaceAll('\u00A0', ' ').trim();

List<CardChoice> electricOptions(String html, String name) {
  final doc = html_parser.parse(html);
  Element? select;
  for (final candidate in doc.querySelectorAll('select')) {
    if (candidate.attributes['name'] == name) {
      select = candidate;
      break;
    }
  }
  if (select == null) throw const FormatException('电费查询页面已变化，请稍后重试');
  return [
    for (final option in select.querySelectorAll('option'))
      if (_cleanText(option.attributes['value'] ?? '').isNotEmpty)
        CardChoice(
          _cleanText(option.attributes['value']!),
          _cleanText(option.text),
        ),
  ];
}

Map<String, String> _fields(String html) {
  final doc = html_parser.parse(html);
  return {
    for (final input in doc.querySelectorAll('input'))
      if (input.attributes['name'] case final String name)
        if (input.attributes['value'] case final String value)
          _cleanText(name): _cleanText(value),
  };
}

String? _normalizeDate(String raw) {
  final m = RegExp(r'(\d{4})[-/](\d{1,2})[-/](\d{1,2})').firstMatch(raw);
  if (m == null) return null;
  final y = m[1]!;
  final mo = m[2]!.padLeft(2, '0');
  final d = m[3]!.padLeft(2, '0');
  return '$y-$mo-$d';
}

double? _parseNumber(String raw) {
  final m = RegExp(r'-?\d+(?:\.\d+)?').firstMatch(raw);
  return m == null ? null : double.tryParse(m[0]!);
}

class ElectricDailyUsage {
  const ElectricDailyUsage({
    required this.date,
    required this.costYuan,
    required this.kwh,
    this.remainingKwh,
    this.remainingYuan,
  });

  /// Normalized ISO date string (`YYYY-MM-DD`).
  final String date;
  final double costYuan;
  final double kwh;
  final double? remainingKwh;
  final double? remainingYuan;

  Map<String, dynamic> toJson() => {
    'date': date,
    'costYuan': costYuan,
    'kwh': kwh,
    if (remainingKwh != null) 'remainingKwh': remainingKwh,
    if (remainingYuan != null) 'remainingYuan': remainingYuan,
  };

  factory ElectricDailyUsage.fromJson(Map<String, dynamic> v) =>
      ElectricDailyUsage(
        date: cardText(v['date']),
        costYuan: cardNumber(v['costYuan']).toDouble(),
        kwh: cardNumber(v['kwh']).toDouble(),
        remainingKwh: v['remainingKwh'] == null
            ? null
            : cardNumber(v['remainingKwh']).toDouble(),
        remainingYuan: v['remainingYuan'] == null
            ? null
            : cardNumber(v['remainingYuan']).toDouble(),
      );
}

DateTime? parseElectricRechargeTime(String raw) {
  final m = RegExp(
    r'(\d{4})[-/年](\d{1,2})[-/月](\d{1,2})(?:[日\sT]+(\d{1,2}):(\d{1,2})(?::(\d{1,2}))?)?',
  ).firstMatch(raw.trim());
  if (m == null) return null;
  final y = int.tryParse(m.group(1)!);
  final mo = int.tryParse(m.group(2)!);
  final d = int.tryParse(m.group(3)!);
  if (y == null || mo == null || d == null) return null;
  final h = m.group(4) == null ? 0 : (int.tryParse(m.group(4)!) ?? 0);
  final mi = m.group(5) == null ? 0 : (int.tryParse(m.group(5)!) ?? 0);
  final s = m.group(6) == null ? 0 : (int.tryParse(m.group(6)!) ?? 0);
  return DateTime(y, mo, d, h, mi, s);
}

int compareElectricRechargeTimeDesc(
  ElectricRechargeRecord a,
  ElectricRechargeRecord b,
) {
  final ta = parseElectricRechargeTime(a.time);
  final tb = parseElectricRechargeTime(b.time);
  if (ta != null && tb != null) {
    final cmp = tb.compareTo(ta);
    if (cmp != 0) return cmp;
  }
  return b.time.compareTo(a.time);
}

List<ElectricRechargeRecord> sortElectricRechargesDescending(
  Iterable<ElectricRechargeRecord> records,
) => records.toList()..sort(compareElectricRechargeTimeDesc);

List<ElectricRechargeRecord> mergeElectricRecharges(
  Iterable<ElectricRechargeRecord> primary,
  Iterable<ElectricRechargeRecord> fallback,
) {
  final seen = <String>{};
  final merged = <ElectricRechargeRecord>[];
  for (final rec in [...primary, ...fallback]) {
    final key =
        '${rec.time}|${rec.amountYuan.toStringAsFixed(2)}|${rec.channel}';
    if (seen.add(key)) merged.add(rec);
  }
  merged.sort(compareElectricRechargeTimeDesc);
  return merged;
}

class ElectricRechargeRecord {
  const ElectricRechargeRecord({
    required this.time,
    required this.amountYuan,
    this.channel = '',
  });

  final String time;
  final double amountYuan;
  final String channel;

  Map<String, dynamic> toJson() => {
    'time': time,
    'amountYuan': amountYuan,
    if (channel.isNotEmpty) 'channel': channel,
  };

  factory ElectricRechargeRecord.fromJson(Map<String, dynamic> v) =>
      ElectricRechargeRecord(
        time: cardText(v['time']),
        amountYuan: cardNumber(v['amountYuan']).toDouble(),
        channel: cardText(v['channel']),
      );
}

class ElectricReading {
  const ElectricReading({
    required this.room,
    required this.balance,
    required this.kwh,
    required this.checkedAt,
    this.reportedAt,
    this.dailyUsage = const [],
    this.recharges = const [],
  });

  final CardElectricRoom room;
  final double balance, kwh;
  final DateTime checkedAt;
  final String? reportedAt;

  /// Daily electricity usage rows from `dxgvElec`, sorted ascending by date.
  final List<ElectricDailyUsage> dailyUsage;

  /// Recent recharge records from `dxgvSubInfo`, sorted newest-first.
  final List<ElectricRechargeRecord> recharges;

  String? get latestDate =>
      reportedAt ?? (dailyUsage.isNotEmpty ? dailyUsage.last.date : null);

  /// Average daily kWh over the most recent [days] reported days.
  double? averageDailyKwh({int days = 7}) {
    if (dailyUsage.isEmpty) return null;
    final start = dailyUsage.length > days ? dailyUsage.length - days : 0;
    final slice = dailyUsage.sublist(start).where((e) => e.kwh >= 0).toList();
    if (slice.isEmpty) return null;
    final total = slice.fold<double>(0, (sum, e) => sum + e.kwh);
    return total / slice.length;
  }

  /// Average daily cost (CNY) over the most recent [days] reported days.
  double? averageDailyCostYuan({int days = 7}) {
    if (dailyUsage.isEmpty) return null;
    final start = dailyUsage.length > days ? dailyUsage.length - days : 0;
    final slice = dailyUsage
        .sublist(start)
        .where((e) => e.costYuan >= 0)
        .toList();
    if (slice.isEmpty) return null;
    final total = slice.fold<double>(0, (sum, e) => sum + e.costYuan);
    return total / slice.length;
  }

  double? get recent7DayAverageKwh => averageDailyKwh(days: 7);
  double? get recent7DayAverageCostYuan => averageDailyCostYuan(days: 7);

  /// Estimated remaining days, preferring exact balance/cost ratio when available.
  double? get estimatedDays {
    if (kwh <= 0 || balance <= 0) return 0;
    final avgCost = recent7DayAverageCostYuan;
    if (avgCost != null && avgCost > 0.01) {
      return balance / avgCost;
    }
    final avgKwh = recent7DayAverageKwh;
    if (avgKwh != null && avgKwh > 0.01) {
      return kwh / avgKwh;
    }
    return null;
  }

  int? get estimatedDaysWhole {
    final days = estimatedDays;
    if (days == null) return null;
    return days.floor().clamp(0, 9999);
  }

  /// Total kWh consumed across all returned daily usage rows.
  double? get recentTotalKwh {
    if (dailyUsage.isEmpty) return null;
    var sum = 0.0;
    var count = 0;
    for (final entry in dailyUsage) {
      if (entry.kwh >= 0) {
        sum += entry.kwh;
        count++;
      }
    }
    return count == 0 ? null : sum;
  }

  /// Total yuan consumed across all returned daily usage rows.
  double? get recentTotalCostYuan {
    if (dailyUsage.isEmpty) return null;
    var sum = 0.0;
    var count = 0;
    for (final entry in dailyUsage) {
      if (entry.costYuan >= 0) {
        sum += entry.costYuan;
        count++;
      }
    }
    return count == 0 ? null : sum;
  }

  /// Total kWh consumed in the latest reported calendar month (`YYYY-MM`).
  double? get currentMonthKwh {
    if (dailyUsage.isEmpty) return null;
    final lastDate = dailyUsage.last.date;
    if (lastDate.length < 7) return null;
    final monthPrefix = lastDate.substring(0, 7);
    var sum = 0.0;
    var count = 0;
    for (final entry in dailyUsage) {
      if (entry.date.startsWith(monthPrefix) && entry.kwh >= 0) {
        sum += entry.kwh;
        count++;
      }
    }
    return count == 0 ? null : sum;
  }

  /// Total yuan consumed in the latest reported calendar month (`YYYY-MM`).
  double? get currentMonthCostYuan {
    if (dailyUsage.isEmpty) return null;
    final lastDate = dailyUsage.last.date;
    if (lastDate.length < 7) return null;
    final monthPrefix = lastDate.substring(0, 7);
    var sum = 0.0;
    var count = 0;
    for (final entry in dailyUsage) {
      if (entry.date.startsWith(monthPrefix) && entry.costYuan >= 0) {
        sum += entry.costYuan;
        count++;
      }
    }
    return count == 0 ? null : sum;
  }

  int get currentMonthDayCount {
    if (dailyUsage.isEmpty) return 0;
    final lastDate = dailyUsage.last.date;
    if (lastDate.length < 7) return 0;
    final monthPrefix = lastDate.substring(0, 7);
    return dailyUsage
        .where((e) => e.date.startsWith(monthPrefix) && e.kwh >= 0)
        .length;
  }

  Map<String, dynamic> toJson() => {
    'room': room.toJson(),
    'balance': balance,
    'kwh': kwh,
    'checkedAt': checkedAt.toIso8601String(),
    'reportedAt': reportedAt,
    if (dailyUsage.isNotEmpty)
      'dailyUsage': [for (final e in dailyUsage) e.toJson()],
    if (recharges.isNotEmpty)
      'recharges': [for (final e in recharges) e.toJson()],
  };

  factory ElectricReading.fromJson(Map<String, dynamic> v) => ElectricReading(
    room: CardElectricRoom.fromJson(cardMap(v['room'])),
    balance: cardNumber(v['balance']).toDouble(),
    kwh: cardNumber(v['kwh']).toDouble(),
    checkedAt: DateTime.parse(v['checkedAt'] as String),
    reportedAt: v['reportedAt'] as String?,
    dailyUsage: v['dailyUsage'] is List
        ? [
            for (final item in v['dailyUsage'] as List)
              ElectricDailyUsage.fromJson(cardMap(item)),
          ]
        : const [],
    recharges: v['recharges'] is List
        ? [
            for (final item in v['recharges'] as List)
              ElectricRechargeRecord.fromJson(cardMap(item)),
          ]
        : const [],
  );
}

List<String> _rowCells(Element row) => [
  for (final cell in row.children)
    if (cell.localName == 'td' || cell.localName == 'th') _cleanText(cell.text),
];

bool _isAsciiDigits(String value) {
  if (value.isEmpty) return false;
  for (var i = 0; i < value.length; i++) {
    final code = value.codeUnitAt(i);
    if (code < 0x30 || code > 0x39) return false;
  }
  return true;
}

Document _tableDocument(Document doc, String html) {
  if (doc.querySelector('tr[id^="dxgvElec_"], tr[id^="dxgvSubInfo_"]') !=
      null) {
    return doc;
  }
  if (html.contains('dxgvElec_') || html.contains('dxgvSubInfo_')) {
    return html_parser.parse('<table><tbody>$html</tbody></table>');
  }
  return doc;
}

List<Element> _gridDataRows(Document doc, String gridId) {
  final prefix = '${gridId}_DXDataRow';
  return [
    for (final row in doc.querySelectorAll('tr[id^="$prefix"]'))
      if (_isAsciiDigits(row.id.substring(prefix.length))) row,
  ];
}

/// Extracts visible column header texts from a DevExpress grid header row
/// (`<tr id="{gridId}_DXHeadersRow0">...</tr>`), handling nested header tables.
List<String> _gridHeaders(Document doc, String gridId) {
  final headerRow = doc.getElementById('${gridId}_DXHeadersRow0');
  if (headerRow == null) return const [];
  final headers = _rowCells(headerRow);
  return headers.any((h) => h.isNotEmpty) ? headers : const [];
}

int _findHeader(List<String> headers, List<String> keywords) {
  for (final keyword in keywords) {
    final idx = headers.indexWhere((h) => h.contains(keyword));
    if (idx >= 0) return idx;
  }
  return -1;
}

ElectricReading parseElectricReading(String html, CardElectricRoom room) {
  final doc = html_parser.parse(html);
  final label = doc.querySelector('label#lableft');
  final text = _cleanText(label?.text ?? '');
  final amount = RegExp(r'账户余额[：:]\s*(-?\d+(?:\.\d+)?)\s*元').firstMatch(text);
  final energy = RegExp(r'剩余电量[：:]\s*(-?\d+(?:\.\d+)?)\s*度').firstMatch(text);
  if (amount == null || energy == null) {
    throw const FormatException('未查询到该宿舍电费，请核对宿舍');
  }

  final balanceVal = double.parse(amount[1]!);
  final kwhVal = double.parse(energy[1]!);
  // Derive exact unit price (CNY/kWh) from the room's own balance & kWh when
  // positive; fall back to standard XMU dorm tariff (~0.53 CNY/kWh).
  final rawRate = (balanceVal > 0.01 && kwhVal > 0.01)
      ? balanceVal / kwhVal
      : 0.53;
  final unitPrice = (rawRate >= 0.3 && rawRate <= 1.5) ? rawRate : 0.53;

  final tableDoc = _tableDocument(doc, html);
  final elecHeaders = _gridHeaders(tableDoc, 'dxgvElec');
  final dateCol = _findHeader(elecHeaders, ['日期', '时间']);
  final costCol = _findHeader(elecHeaders, ['总用量', '用量(元)', '用量（元）']);
  final kwhCol = _findHeader(elecHeaders, ['用电量']);
  final remKwhCol = _findHeader(elecHeaders, ['剩余电量']);
  final remYuanCol = _findHeader(elecHeaders, ['总余额', '余额(元)', '余额（元）']);

  final fallbackDates = <String>[];
  final usageByDate = <String, ElectricDailyUsage>{};
  for (final row in _gridDataRows(tableDoc, 'dxgvElec')) {
    final cells = _rowCells(row);
    final rowText = _cleanText(row.text);
    final rawDate = (dateCol >= 0 && dateCol < cells.length)
        ? cells[dateCol]
        : (cells.isNotEmpty ? cells[0] : rowText);
    final date = _normalizeDate(rawDate) ?? _normalizeDate(rowText);
    if (date == null) continue; // Skip summary rows such as '小结' / '总计'.
    fallbackDates.add(date);

    double? cost;
    double? kwh;
    double? remainingKwh;
    double? remainingYuan;

    if (elecHeaders.isNotEmpty) {
      if (costCol >= 0 && costCol < cells.length) {
        cost = _parseNumber(cells[costCol]);
      }
      if (kwhCol >= 0 && kwhCol < cells.length) {
        kwh = _parseNumber(cells[kwhCol]);
      }
      if (remKwhCol >= 0 && remKwhCol < cells.length) {
        remainingKwh = _parseNumber(cells[remKwhCol]);
      }
      if (remYuanCol >= 0 && remYuanCol < cells.length) {
        remainingYuan = _parseNumber(cells[remYuanCol]);
      }
    } else if (cells.length == 7 && _normalizeDate(cells[0]) != null) {
      // Real POST table without header snippet:
      // [0] 日期 | [1] 缴费用量 | [2] 补助用量 | [3] 总用量(元) | [4] 缴费余额 | [5] 补助余额 | [6] 总余额(元)
      cost = _parseNumber(cells[3]);
      remainingYuan = _parseNumber(cells[6]);
    } else if (cells.length >= 5 && _normalizeDate(cells[1]) != null) {
      // Alternate 6-col table:
      // [0] 房间编号 | [1] 日期 | [2] 房间名称 | [3] 用量(元) | [4] 用电量(度) | [5] 剩余电量(度)
      cost = _parseNumber(cells[3]);
      kwh = _parseNumber(cells[4]);
      remainingKwh = cells.length >= 6 ? _parseNumber(cells[5]) : null;
    }

    if (cost != null || kwh != null) {
      final resolvedCost = cost ?? (kwh! * unitPrice);
      final resolvedKwh = kwh ?? (cost! / unitPrice);
      usageByDate[date] = ElectricDailyUsage(
        date: date,
        costYuan: resolvedCost,
        kwh: resolvedKwh,
        remainingKwh:
            remainingKwh ??
            (remainingYuan != null ? remainingYuan / unitPrice : null),
        remainingYuan: remainingYuan,
      );
    }
  }

  final dailyUsage = usageByDate.values.toList()
    ..sort((a, b) => a.date.compareTo(b.date));
  fallbackDates.sort((a, b) => b.compareTo(a));
  final reportedAt = dailyUsage.isNotEmpty
      ? dailyUsage.last.date
      : fallbackDates.firstOrNull;

  // Real dxgvSubInfo columns:
  // [0] 房间编号 | [1] 时间 | [2] 账号/来源 | [3] 房间名称 | [4] 金额（元）
  final recharges = <ElectricRechargeRecord>[];
  for (final row in _gridDataRows(tableDoc, 'dxgvSubInfo')) {
    final cells = _rowCells(row);
    if (cells.length >= 5) {
      final time = cells[1].trim();
      final channel = cells[2].trim();
      final yuan = _parseNumber(cells[4]);
      if (time.isNotEmpty && yuan != null) {
        recharges.add(
          ElectricRechargeRecord(
            time: time,
            amountYuan: yuan,
            channel: channel,
          ),
        );
      }
    }
  }
  recharges.sort(compareElectricRechargeTimeDesc);

  return ElectricReading(
    room: room,
    balance: balanceVal,
    kwh: kwhVal,
    checkedAt: DateTime.now(),
    reportedAt: reportedAt,
    dailyUsage: dailyUsage,
    recharges: recharges,
  );
}

enum _CampusZone { siming, xiangan, zhangzhou, unknown }

class _BuildingKey {
  const _BuildingKey({
    required this.number,
    required this.letters,
    required this.stem,
    required this.normalized,
  });

  final int? number;
  final String letters;
  final String stem;
  final String normalized;
}

/// The school's anonymous, read-only form. No WeCom cookies or IDS credentials.
class ElectricityClient {
  ElectricityClient({Dio? dio, RateLimiter? limiter})
    : dio = dio ?? Dio(),
      limiter = limiter ?? RateLimiter() {
    this.dio.interceptors.add(CookieManager(CookieJar()));
    this.dio.options.connectTimeout = const Duration(seconds: 15);
    this.dio.options.receiveTimeout = const Duration(seconds: 25);
    attachCampusHttpGuards(this.dio);
  }
  static const endpoint =
      'https://elec.xmu.edu.cn/PdmlWebSetup/Pages/SMSMain.aspx';
  final Dio dio;
  final RateLimiter limiter;
  Future<bool> Function()? identityGuard;

  Future<String> _request([Map<String, String>? form]) async {
    final response = await limiter.schedule(() async {
      if (identityGuard != null && !await identityGuard!()) {
        throw StateError('账号已切换');
      }
      return dio.request<String>(
        endpoint,
        data: form,
        options: Options(
          method: form == null ? 'GET' : 'POST',
          contentType: Headers.formUrlEncodedContentType,
          responseType: ResponseType.plain,
          followRedirects: false,
        ),
      );
    });
    if (identityGuard != null && !await identityGuard!()) {
      throw StateError('账号已切换');
    }
    if (response.statusCode != 200 || response.data == null) {
      throw const FormatException('暂时无法查询宿舍电费，请检查校园网络后重试');
    }
    return response.data!;
  }

  String? _page;
  final _pages = <String, String>{};
  Future<String> _start() async => _page ??= await _request();
  Future<List<CardChoice>> areas() async =>
      electricOptions(await _start(), 'drxiaoqu');
  Future<String> _areaPage(CardChoice area) async =>
      _pages[area.id] ??= await _request({
        ..._fields(await _start()),
        'drxiaoqu': area.id,
        'drlou': '',
        'txtRoomid': '',
        'dxbtnQuery': '查询',
      });
  Future<List<CardChoice>> buildings(CardChoice area) async =>
      electricOptions(await _areaPage(area), 'drlou');

  static const directory = CardChoice('elec.xmu.edu.cn', '宿舍电费查询');
  static CardChoice matchArea(List<CardChoice> choices, CardChoice source) {
    final area = choices
        .where((v) => v.path.join() == source.path.join())
        .singleOrNull;
    if (area == null) throw const FormatException('未能唯一对应园区，请核对宿舍');
    return area;
  }

  /// Derives the deterministic shared living-room ID for a suite bedroom ID.
  ///
  /// XMU suite bedrooms on floors 2..9 use 4-digit `F SS B` (e.g. `3021` =
  /// floor 3, suite 02, bedroom 1), whose shared living room is `0 F SS`
  /// (`0302`). Returns `null` for standard non-suite rooms (`0301`, `1205`) or
  /// floor-1 rooms (`1021`) where `0102` could collide with a non-suite room.
  static String? deriveSharedLivingRoomId(String personalRoomId) {
    final trimmed = personalRoomId.trim();
    if (!RegExp(r'^[2-9]\d{2}[1-6]$').hasMatch(trimmed)) return null;
    return '0${trimmed.substring(0, 3)}';
  }

  /// Formats a [CardElectricRoom] into a human-friendly campus address,
  /// e.g. `(翔安笃行区, DX10, 3021)` -> `翔安校区 笃行10 3021`.
  static String formatDormDisplayAddress(CardElectricRoom room) {
    final areaName = room.area.name.trim();
    final buildingName = room.building.name.trim();
    final roomName = room.name.trim();

    final campus = switch (_inferCampus(room.area.path.join())) {
      _CampusZone.siming => '思明校区',
      _CampusZone.xiangan => '翔安校区',
      _CampusZone.zhangzhou => '漳州校区',
      _CampusZone.unknown => '',
    };
    final areaStem = _normalizeAreaStem(areaName);

    String displayBuilding = buildingName;
    if (areaStem.isNotEmpty) {
      // Short Pinyin prefix + digits/suffix used by elec.xmu.edu.cn (e.g. DX10 -> 笃行10).
      final codeMatch = RegExp(r'^([A-Za-z]{1,4})(\d+.*)$').firstMatch(
        buildingName,
      );
      if (codeMatch != null) {
        final rest = codeMatch[2]!;
        // Replace the leading Pinyin/zone code with the normalized area stem
        // (e.g. 笃行 + DX10 -> 笃行10, 三期H + H1 -> 三期H1).
        displayBuilding = '$areaStem$rest';
      } else if (!buildingName.contains(areaStem)) {
        // Pure number / suffix like `1#` or `01` -> prepend area stem.
        if (RegExp(r'^[0-9#号楼栋幢一二三四五六七八九十]+$').hasMatch(buildingName)) {
          displayBuilding = '$areaStem$buildingName';
        } else {
          displayBuilding = '$areaStem $buildingName';
        }
      }
    }

    return [
      if (campus.isNotEmpty) campus,
      if (displayBuilding.isNotEmpty) displayBuilding,
      if (roomName.isNotEmpty) roomName,
    ].join(' ');
  }

  /// Minimal cross-namespace historical alias table for completely unrelated names.
  static const Map<String, List<String>> _historicalAreaAliases = {
    '竞丰': ['三期'],
  };

  static _CampusZone _inferCampus(String value) {
    if (value.contains('翔安')) return _CampusZone.xiangan;
    if (value.contains('漳州') || value.contains('嘉庚')) {
      return _CampusZone.zhangzhou;
    }
    if (value.contains('思明') ||
        value.contains('海韵') ||
        value.contains('曾厝安')) {
      return _CampusZone.siming;
    }
    return _CampusZone.unknown;
  }

  static String _normalizeAreaStem(String value) {
    var text = value
        .replaceAll(RegExp(r'[\s\-_/（）()]'), '')
        .replaceAll('学生公寓', '')
        .replaceAll('博士后公寓', '博士后')
        .replaceAll('公寓', '')
        .replaceAll('校区', '')
        .replaceAll('生活区', '')
        .replaceAll('宿舍区', '')
        .replaceAll('片区', '')
        .replaceAll('园区', '')
        .replaceAll('宿舍', '')
        .replaceAll('新区', '')
        .replaceAll('思明', '')
        .replaceAll('翔安', '')
        .replaceAll('漳州', '');
    if (text.length > 2 && (text.endsWith('区') || text.endsWith('园'))) {
      text = text.substring(0, text.length - 1);
    }
    return text;
  }

  static Set<String> _bigrams(String value) {
    if (value.length < 2) return const {};
    return {for (var i = 0; i < value.length - 1; i++) value.substring(i, i + 2)};
  }

  static double _bigramDice(String a, String b) {
    final sa = _bigrams(a);
    final sb = _bigrams(b);
    if (sa.isEmpty || sb.isEmpty) return 0;
    final overlap = sa.intersection(sb).length;
    if (overlap == 0) return 0;
    return (2.0 * overlap) / (sa.length + sb.length);
  }

  static Set<String> _extractLetterZones(String value) => RegExp(r'[A-Za-z]+')
      .allMatches(value)
      .map((m) => m[0]!.toUpperCase())
      .toSet();

  /// First-principles deterministic area resolver:
  /// 1) Partition candidates by campus (Siming/Xiangan/Zhangzhou);
  /// 2) Score within campus using lexical normalization, Bigram Dice overlap,
  ///    minimal historical cross-name aliases, and explicit letter-zone cues;
  /// 3) Require a strictly unique highest score above threshold — never guess.
  static CardChoice? matchAreaHint(
    List<CardChoice> choices, {
    required String campus,
    required String area,
    String building = '',
  }) {
    final areaStem = _normalizeAreaStem(area);
    final buildingStem = _normalizeAreaStem(
      building,
    ).replaceAll(RegExp(r'\d+'), '');
    if (areaStem.isEmpty && buildingStem.isEmpty) return null;

    // Layer 1: Campus isolation.
    var targetCampus = _inferCampus(campus);
    if (targetCampus == _CampusZone.unknown) {
      targetCampus = _inferCampus(area);
    }
    var pool = choices;
    if (targetCampus != _CampusZone.unknown) {
      final sameCampus = choices
          .where((v) => _inferCampus(v.path.join()) == targetCampus)
          .toList();
      if (sameCampus.isNotEmpty) pool = sameCampus;
    }

    // Build normalized query tokens + minimal historical aliases.
    final queryTokens = <String>[
      if (areaStem.isNotEmpty) areaStem,
      if (buildingStem.length >= 2 && buildingStem != areaStem) buildingStem,
    ];
    final combinedRaw = '$area$building';
    for (final entry in _historicalAreaAliases.entries) {
      if (combinedRaw.contains(entry.key)) {
        queryTokens.addAll(entry.value);
      }
    }
    final queryLetters = _extractLetterZones('$area $building');
    final singleQueryLetter = queryLetters.length == 1
        ? queryLetters.single
        : null;

    // Layer 2: Lexical + Bigram scoring within campus pool.
    var bestScore = 0.0;
    var secondScore = 0.0;
    CardChoice? bestChoice;

    for (final candidate in pool) {
      final candidateStem = _normalizeAreaStem(candidate.name);
      final candidateFull = _normalizeAreaStem(candidate.path.join());
      if (candidateStem.isEmpty && candidateFull.isEmpty) continue;

      var score = 0.0;
      for (var i = 0; i < queryTokens.length; i++) {
        final token = queryTokens[i];
        // Primary area stem carries full weight; secondary building/alias slightly less.
        final weight = i == 0 ? 1.0 : 0.92;
        var tokenScore = 0.0;

        if (candidateStem == token || candidateFull == token) {
          tokenScore = 100.0;
        } else if (token.length >= 2 &&
            candidateStem.length >= 2 &&
            (candidateStem.contains(token) || token.contains(candidateStem))) {
          final shorter = token.length < candidateStem.length
              ? token.length
              : candidateStem.length;
          final longer = token.length > candidateStem.length
              ? token.length
              : candidateStem.length;
          tokenScore = 70.0 + 15.0 * (shorter / longer);
        } else {
          final dice = _bigramDice(token, candidateStem);
          if (dice > 0) {
            tokenScore = dice * 60.0;
          }
        }

        final weighted = tokenScore * weight;
        if (weighted > score) score = weighted;
      }

      if (score > 0 && singleQueryLetter != null) {
        final candidateLetters = _extractLetterZones(candidate.name);
        if (candidateLetters.isNotEmpty) {
          if (candidateLetters.contains(singleQueryLetter)) {
            score += 25.0;
          } else {
            score -= 15.0;
          }
        }
      }

      if (score > bestScore) {
        secondScore = bestScore;
        bestScore = score;
        bestChoice = candidate;
      } else if (score > secondScore) {
        secondScore = score;
      }
    }

    // Layer 3: Strict uniqueness invariant.
    if (bestChoice == null || bestScore < 30.0) return null;
    if ((bestScore - secondScore).abs() < 0.001) return null;
    return bestChoice;
  }

  static int? _extractSingleBuildingNumber(String value) {
    final arabic = RegExp(r'\d+').allMatches(value).toList();
    if (arabic.length == 1) return int.tryParse(arabic.single[0]!);
    if (arabic.length > 1) return null;
    const cnDigits = {
      '一': 1,
      '二': 2,
      '三': 3,
      '四': 4,
      '五': 5,
      '六': 6,
      '七': 7,
      '八': 8,
      '九': 9,
      '十': 10,
    };
    final cnMatch = RegExp(r'[一二三四五六七八九十]+').allMatches(value).toList();
    if (cnMatch.length != 1) return null;
    final token = cnMatch.single[0]!;
    if (token.length == 1) return cnDigits[token];
    if (token.length == 2 && token.startsWith('十')) {
      final ones = cnDigits[token[1]];
      return ones == null ? null : 10 + ones;
    }
    if (token.length == 2 && token.endsWith('十')) {
      final tens = cnDigits[token[0]];
      return tens == null ? null : tens * 10;
    }
    if (token.length == 3 && token[1] == '十') {
      final tens = cnDigits[token[0]];
      final ones = cnDigits[token[2]];
      return (tens == null || ones == null) ? null : tens * 10 + ones;
    }
    return null;
  }

  static _BuildingKey _parseBuildingKey(String value) {
    final normalized = value
        .replaceAll('片区', '')
        .replaceAll('园区', '')
        .replaceAll(RegExp(r'[\s#号楼幢栋]'), '');
    final number = _extractSingleBuildingNumber(value);
    final letterMatches = RegExp(
      r'[A-Za-z]+',
    ).allMatches(value).map((m) => m[0]!.toUpperCase()).toList();
    final letters = letterMatches.join();
    final stem = normalized
        .replaceAll(RegExp(r'[A-Za-z0-9一二三四五六七八九十]'), '')
        .trim();
    return _BuildingKey(
      number: number,
      letters: letters,
      stem: stem,
      normalized: normalized,
    );
  }

  /// Structured building matcher using `(number, letterZone, stem)` inside an
  /// already-resolved area. Throws [FormatException] whenever ambiguous.
  static CardChoice matchBuilding(
    List<CardChoice> buildings,
    CardChoice source, {
    bool sameDirectory = false,
  }) {
    final sourceKey = _parseBuildingKey(source.name);
    final keyed = [
      for (final b in buildings) (choice: b, key: _parseBuildingKey(b.name)),
    ];

    // 1. Exact ID (same directory only) or exact normalized name.
    final exact = keyed
        .where(
          (e) =>
              (sameDirectory && e.choice.id == source.id) ||
              e.key.normalized == sourceKey.normalized,
        )
        .toList();
    if (exact.length == 1) return exact.single.choice;

    // 2. Structured (number, letterZone, stem) matching inside the resolved area.
    if (sourceKey.number != null) {
      final sameNum = keyed
          .where((e) => e.key.number == sourceKey.number)
          .toList();
      if (sameNum.length == 1) return sameNum.single.choice;

      if (sameNum.length > 1) {
        // Disambiguate by explicit letter zone if both sides carry letters.
        if (sourceKey.letters.isNotEmpty) {
          final sameLetter = sameNum
              .where((e) => e.key.letters == sourceKey.letters)
              .toList();
          if (sameLetter.length == 1) return sameLetter.single.choice;
        }
        // Disambiguate by Chinese stem Bigram overlap (must be strictly unique).
        if (sourceKey.stem.length >= 2) {
          var best = 0.0;
          var second = 0.0;
          CardChoice? winner;
          for (final e in sameNum) {
            final s = e.key.stem == sourceKey.stem
                ? 1.0
                : _bigramDice(sourceKey.stem, e.key.stem);
            if (s > best) {
              second = best;
              best = s;
              winner = e.choice;
            } else if (s > second) {
              second = s;
            }
          }
          if (winner != null && best > 0 && (best - second).abs() > 0.001) {
            return winner;
          }
        }
      }
    }

    throw const FormatException('两个查询站的楼栋尚未对应，请核对楼栋');
  }

  static String _formatQueryDate(DateTime d) =>
      '${d.year}年${d.month.toString().padLeft(2, '0')}月${d.day.toString().padLeft(2, '0')}日';

  Future<ElectricReading> read(
    CardElectricRoom room, {
    bool backfillHistory = true,
  }) async {
    final area = matchArea(await areas(), room.area);
    final building = matchBuilding(
      await buildings(area),
      room.building,
      sameDirectory: room.application.id == directory.id,
    );
    final baseFields = _fields(await _areaPage(area));
    final html = await _request({
      ...baseFields,
      'drxiaoqu': area.id,
      'drlou': building.id,
      'txtRoomid': room.id,
      'dxbtnQuery': '查询',
    });
    final reading = parseElectricReading(html, room);
    // SMSMain.aspx defaults dxdateStart to the 1st of the current month.
    // When backfillHistory is requested and few/no recharges exist in the
    // current month, issue one extra query spanning the past 365 days while
    // preserving the primary recent dailyUsage window.
    if (backfillHistory &&
        reading.recharges.length < 5 &&
        (baseFields.containsKey('dxdateStart_Raw') ||
            baseFields.containsKey('dxdateStart'))) {
      try {
        final now = DateTime.now();
        final yearAgo = DateTime.utc(now.year - 1, now.month, now.day);
        final historyHtml = await _request({
          ...baseFields,
          'dxdateStart_Raw': '${yearAgo.millisecondsSinceEpoch}',
          'dxdateStart': _formatQueryDate(yearAgo),
          'drxiaoqu': area.id,
          'drlou': building.id,
          'txtRoomid': room.id,
          'dxbtnQuery': '查询',
        });
        final history = parseElectricReading(historyHtml, room);
        if (history.recharges.length > reading.recharges.length) {
          final merged = mergeElectricRecharges(
            reading.recharges,
            history.recharges,
          );
          return ElectricReading(
            room: reading.room,
            balance: reading.balance,
            kwh: reading.kwh,
            checkedAt: reading.checkedAt,
            reportedAt: reading.reportedAt,
            dailyUsage: reading.dailyUsage,
            recharges: merged,
          );
        }
      } catch (_) {
        // Keep the primary reading if historical backfill fails.
      }
    }
    return reading;
  }

  void close() => dio.close(force: true);
}
