import 'package:dio/dio.dart';
import 'package:cookie_jar/cookie_jar.dart';
import 'package:dio_cookie_manager/dio_cookie_manager.dart';
import 'package:xmu_hub/core/network/rate_limiter.dart';
import 'campus_card_models.dart';

String _text(String html) => html
    .replaceAll(RegExp(r'<[^>]*>'), '')
    .replaceAll('&nbsp;', ' ')
    .replaceAll('&amp;', '&')
    .replaceAll('&quot;', '"')
    .replaceAll('&#39;', "'")
    .trim();
Map<String, String> _attrs(String tag) => {
  for (final m in RegExp(
    r'''([\w-]+)\s*=\s*(["'])(.*?)\2''',
    dotAll: true,
  ).allMatches(tag))
    m[1]!.toLowerCase(): _text(m[3]!),
};
List<CardChoice> electricOptions(String html, String name) {
  final select = RegExp(
    '<select[^>]*name="$name"[^>]*>(.*?)</select>',
    dotAll: true,
  ).firstMatch(html)?.group(1);
  if (select == null) throw const FormatException('电费查询页面已变化，请稍后重试');
  return [
    for (final m in RegExp(
      r'<option\b([^>]*)>(.*?)</option>',
      dotAll: true,
    ).allMatches(select))
      if ((_attrs(m[1]!)['value'] ?? '').isNotEmpty)
        CardChoice(_attrs(m[1]!)['value']!, _text(m[2]!)),
  ];
}

Map<String, String> _fields(String html) => {
  for (final m in RegExp(
    r'<input\b[^>]*>',
    caseSensitive: false,
  ).allMatches(html))
    if (_attrs(m[0]!) case {
      'name': final String name,
      'value': final String value,
    })
      name: value,
};

class ElectricReading {
  const ElectricReading({
    required this.room,
    required this.balance,
    required this.kwh,
    required this.checkedAt,
    this.reportedAt,
  });
  final CardElectricRoom room;
  final double balance, kwh;
  final DateTime checkedAt;
  final String? reportedAt;
  Map<String, dynamic> toJson() => {
    'room': room.toJson(),
    'balance': balance,
    'kwh': kwh,
    'checkedAt': checkedAt.toIso8601String(),
    'reportedAt': reportedAt,
  };
  factory ElectricReading.fromJson(Map<String, dynamic> v) => ElectricReading(
    room: CardElectricRoom.fromJson(cardMap(v['room'])),
    balance: cardNumber(v['balance']).toDouble(),
    kwh: cardNumber(v['kwh']).toDouble(),
    checkedAt: DateTime.parse(v['checkedAt'] as String),
    reportedAt: v['reportedAt'] as String?,
  );
}

ElectricReading parseElectricReading(String html, CardElectricRoom room) {
  final label = RegExp(
    r'<label[^>]*id="lableft"[^>]*>(.*?)</label>',
    dotAll: true,
  ).firstMatch(html)?.group(1);
  final text = _text(label ?? '');
  final amount = RegExp(r'账户余额[：:]\s*(-?\d+(?:\.\d+)?)\s*元').firstMatch(text);
  final energy = RegExp(r'剩余电量[：:]\s*(-?\d+(?:\.\d+)?)\s*度').firstMatch(text);
  if (amount == null || energy == null) {
    throw const FormatException('未查询到该宿舍电费，请核对宿舍');
  }
  final dates = <String>[];
  for (final row in RegExp(
    r'<tr[^>]*id="dxgvElec_DXDataRow\d+"[^>]*>(.*?)</tr>',
    dotAll: true,
  ).allMatches(html)) {
    final date = RegExp(
      r'\d{4}[-/]\d{1,2}[-/]\d{1,2}',
    ).firstMatch(_text(row[1]!))?.group(0);
    if (date != null) dates.add(date.replaceAll('/', '-'));
  }
  dates.sort((a, b) => DateTime.parse(b).compareTo(DateTime.parse(a)));
  return ElectricReading(
    room: room,
    balance: double.parse(amount[1]!),
    kwh: double.parse(energy[1]!),
    checkedAt: DateTime.now(),
    reportedAt: dates.firstOrNull,
  );
}

/// The school's anonymous, read-only form. No WeCom cookies or IDS credentials.
class ElectricityClient {
  ElectricityClient({Dio? dio, RateLimiter? limiter})
    : dio = dio ?? Dio(),
      limiter = limiter ?? RateLimiter() {
    this.dio.interceptors.add(CookieManager(CookieJar()));
    this.dio.options.connectTimeout = const Duration(seconds: 15);
    this.dio.options.receiveTimeout = const Duration(seconds: 25);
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

  /// Resolves a unique area choice from student-affairs campus/area hints.
  /// Returns null when no unique match exists instead of guessing.
  static CardChoice? matchAreaHint(
    List<CardChoice> choices, {
    required String campus,
    required String area,
    String building = '',
  }) {
    String clean(String value) {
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
          .replaceAll(RegExp(r'[一二四]期'), '');
      if (text.length > 2 && (text.endsWith('区') || text.endsWith('园'))) {
        text = text.substring(0, text.length - 1);
      }
      return text;
    }

    final targetArea = clean(area);
    final targetCampus = clean(campus);
    final cleanBuilding = clean(building).replaceAll(RegExp(r'\d+'), '');
    if (targetArea.isEmpty) return null;

    List<CardChoice> narrowByCampus(List<CardChoice> list) {
      if (list.length <= 1 || targetCampus.isEmpty) return list;
      final narrowed = list
          .where((v) => clean(v.path.join()).contains(targetCampus))
          .toList();
      return narrowed.isEmpty ? list : narrowed;
    }

    CardChoice? resolveByBuildingLetter(List<CardChoice> list) {
      if (list.length <= 1 || building.isEmpty) return null;
      final letters = RegExp(r'[A-Za-z]+')
          .allMatches(building)
          .map((m) => m[0]!.toUpperCase())
          .toSet();
      if (letters.length == 1) {
        final letter = letters.single;
        final byLetter = list
            .where((v) => v.name.toUpperCase().contains(letter))
            .toList();
        if (byLetter.length == 1) return byLetter.single;
      }
      return null;
    }

    // Strip leading campus prefix from area when student form includes it (e.g. 翔安笃行).
    final areaCore =
        targetCampus.isNotEmpty &&
            targetArea.startsWith(targetCampus) &&
            targetArea.length > targetCampus.length
        ? targetArea.substring(targetCampus.length)
        : targetArea;

    final searchTokens = <String>[
      targetArea,
      if (areaCore != targetArea && areaCore.length >= 2) areaCore,
      if (areaCore.length >= 2) areaCore.substring(0, 2),
      if (cleanBuilding.length >= 2) cleanBuilding,
      if (cleanBuilding.length >= 2) cleanBuilding.substring(0, 2),
      if (area.contains('竞丰') || building.contains('竞丰')) '三期',
    ];

    for (final token in searchTokens) {
      var candidates = choices.where((v) {
        final full = clean(v.path.join());
        final leaf = clean(v.name);
        return leaf == token || full.endsWith(token) || full.contains(token);
      }).toList();
      candidates = narrowByCampus(candidates);
      if (candidates.length == 1) return candidates.single;
      final byLetter = resolveByBuildingLetter(candidates);
      if (byLetter != null) return byLetter;
    }
    return null;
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

  static CardChoice matchBuilding(
    List<CardChoice> buildings,
    CardChoice source, {
    bool sameDirectory = false,
  }) {
    String normal(String value) => value
        .replaceAll('片区', '')
        .replaceAll('园区', '')
        .replaceAll(RegExp(r'[\s#号楼幢栋]'), '');
    var building = buildings
        .where(
          (v) =>
              (sameDirectory && v.id == source.id) ||
              normal(v.name) == normal(source.name),
        )
        .singleOrNull;
    // Legacy directories use e.g. DX1 or 芙蓉六, while student forms use 笃行园区01 / 芙蓉园区06.
    // A single building number is only resolved inside the already matched area.
    if (building == null) {
      final number = _extractSingleBuildingNumber(source.name);
      if (number != null) {
        final candidates = buildings
            .where((v) => _extractSingleBuildingNumber(v.name) == number)
            .toList();
        if (candidates.length == 1) building = candidates.single;
      }
    }
    if (building == null) throw const FormatException('两个查询站的楼栋尚未对应，请核对楼栋');
    return building;
  }

  Future<ElectricReading> read(CardElectricRoom room) async {
    final area = matchArea(await areas(), room.area);
    final building = matchBuilding(
      await buildings(area),
      room.building,
      sameDirectory: room.application.id == directory.id,
    );
    final html = await _request({
      ..._fields(await _areaPage(area)),
      'drxiaoqu': area.id,
      'drlou': building.id,
      'txtRoomid': room.id,
      'dxbtnQuery': '查询',
    });
    return parseElectricReading(html, room);
  }

  void close() => dio.close(force: true);
}
