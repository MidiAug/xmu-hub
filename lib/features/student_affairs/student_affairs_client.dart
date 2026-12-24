import 'package:cookie_jar/cookie_jar.dart';
import 'package:dio/dio.dart';
import 'package:dio_cookie_manager/dio_cookie_manager.dart';
import 'package:xmu_hub/core/network/campus_cas_client.dart';
import 'package:xmu_hub/core/network/rate_limiter.dart';
import 'package:xmu_hub/core/network/tron_endpoints.dart';
import 'student_affairs_models.dart';
export 'student_affairs_models.dart';

({List<XmuxgProcessInstance> items, int total}) parseXmuxgProcesses(
  Object? raw,
) {
  final body = studentAffairsMap(raw);
  if (body['state'] == false) {
    final msg = '${body['message'] ?? body['msg'] ?? ''}'.trim();
    throw FormatException(msg.isEmpty ? '无法读取我的申请列表' : msg);
  }
  final data = body['data'];
  final items = <XmuxgProcessInstance>[
    if (data is List)
      for (final entry in data)
        if (entry is Map)
          XmuxgProcessInstance.fromJson(Map<String, dynamic>.from(entry)),
  ];
  final totalRaw = body['total'];
  final total = totalRaw is int
      ? totalRaw
      : (totalRaw is num ? totalRaw.toInt() : items.length);
  return (items: items, total: total);
}

({List<XmuxgTodoTask> items, int total}) parseXmuxgTodos(Object? raw) {
  final body = studentAffairsMap(raw);
  if (body['state'] == false) {
    final msg = '${body['message'] ?? body['msg'] ?? ''}'.trim();
    throw FormatException(msg.isEmpty ? '无法读取待办事项' : msg);
  }
  final data = body['data'];
  if (data is List) {
    final items = [
      for (final entry in data)
        if (entry is Map)
          XmuxgTodoTask.fromJson(Map<String, dynamic>.from(entry)),
    ];
    return (items: items, total: items.length);
  }
  if (data is! Map) {
    return (items: const [], total: 0);
  }
  final page = Map<String, dynamic>.from(data);
  final content = page['content'];
  final items = <XmuxgTodoTask>[
    if (content is List)
      for (final entry in content)
        if (entry is Map)
          XmuxgTodoTask.fromJson(Map<String, dynamic>.from(entry)),
  ];
  final totalRaw = page['totalElements'];
  final total = totalRaw is int
      ? totalRaw
      : (totalRaw is num ? totalRaw.toInt() : items.length);
  return (items: items, total: total);
}

List<XmuxgMenuItem> parseXmuxgMenus(Object? raw) {
  final body = studentAffairsMap(raw);
  if (body['state'] == false) {
    final msg = '${body['message'] ?? body['msg'] ?? ''}'.trim();
    throw FormatException(msg.isEmpty ? '无法读取学工服务菜单' : msg);
  }
  final data = body['data'];
  if (data is! List) return const [];
  final items = <XmuxgMenuItem>[
    for (final entry in data)
      if (entry is Map)
        XmuxgMenuItem.fromJson(Map<String, dynamic>.from(entry)),
  ];
  items.sort((a, b) => a.sort.compareTo(b.sort));
  return items;
}

class XmuxgDormInfo {
  const XmuxgDormInfo({
    required this.campus,
    required this.area,
    required this.building,
    required this.roomCode,
    this.bedNumber = '',
  });

  final String campus;
  final String area;
  final String building;
  final String roomCode;
  final String bedNumber;

  /// Extracts a 4-digit dorm door number from either a 3-4 digit door number
  /// or an 8-digit school room code (`ssbh`) whose last 4 digits are the room.
  String? get roomNumber {
    final digits = RegExp(r'\d+').allMatches(roomCode).map((m) => m[0]!).join();
    if (digits.length < 3) return null;
    if (digits.length <= 4) return digits.padLeft(4, '0');
    return digits.substring(digits.length - 4);
  }
}

int? parseXmuxgBusinessId(Object? raw) {
  final body = studentAffairsMap(raw);
  if (body['state'] == false) return null;
  final data = body['data'];
  Iterable<Object?> candidates = const [];
  if (data is Map) {
    candidates = data.values;
  } else if (data is List) {
    candidates = data;
  }
  for (final item in candidates) {
    if (item is! Map) continue;
    final business = item['business'];
    final idRaw = business is Map ? business['id'] : item['id'];
    if (idRaw is int && idRaw > 0) return idRaw;
    if (idRaw is num && idRaw > 0) return idRaw.toInt();
    final parsed = int.tryParse('$idRaw');
    if (parsed != null && parsed > 0) return parsed;
  }
  return null;
}

XmuxgDormInfo? parseXmuxgDormInfo(Object? raw) {
  final body = studentAffairsMap(raw);
  if (body['state'] == false) return null;
  final data = body['data'];
  if (data is! Map) return null;
  final formData = data['formData'];
  if (formData is! List) return null;

  String campus = '';
  String area = '';
  String building = '';
  String roomCode = '';
  String bedNumber = '';

  String readValue(Map<dynamic, dynamic> field) {
    final value = field['value'];
    if (value is Map) {
      final str = '${value['stringValue'] ?? ''}'.trim();
      if (str.isNotEmpty) return str;
      final intVal = value['integerValue'];
      if (intVal != null) return '$intVal'.trim();
    } else if (value is String) {
      return value.trim();
    }
    return '';
  }

  for (final entry in formData) {
    if (entry is! Map) continue;
    final title = '${entry['title'] ?? ''}'.trim();
    if (title.isEmpty) continue;
    final text = readValue(entry);
    if (text.isEmpty) continue;
    if (campus.isEmpty && (title == '校区' || title == '宿舍校区')) {
      campus = text;
    } else if (area.isEmpty &&
        (title == '园区' || title == '宿舍园区' || title == '原宿舍园区')) {
      area = text;
    } else if (building.isEmpty &&
        (title == '楼栋' ||
            title == '宿舍楼栋' ||
            title == '宿舍楼栋号' ||
            title == '原宿舍楼栋')) {
      building = text;
    } else if (roomCode.isEmpty &&
        (title == '房间号' || title == '宿舍房间号' || title == '原宿舍房间号')) {
      roomCode = text;
    } else if (bedNumber.isEmpty &&
        (title == '床位号' || title == '宿舍床号' || title == '床号')) {
      bedNumber = text;
    }
  }

  if (area.isEmpty || building.isEmpty || roomCode.isEmpty) return null;
  final info = XmuxgDormInfo(
    campus: campus,
    area: area,
    building: building,
    roomCode: roomCode,
    bedNumber: bedNumber,
  );
  return info.roomNumber == null ? null : info;
}

class StudentAffairsClient {
  StudentAffairsClient({Dio? dio, RateLimiter? limiter})
    : dio = dio ?? Dio(),
      limiter = limiter ?? RateLimiter() {
    this.dio.interceptors.add(CookieManager(jar));
    this.dio.options.connectTimeout = const Duration(seconds: 20);
    this.dio.options.receiveTimeout = const Duration(seconds: 35);
    attachCampusHttpGuards(this.dio);
  }

  static final origin = Uri.parse('https://xmuxg.xmu.edu.cn');
  static final casLoginUrl = origin.resolve('/login/cas/xmu');
  static final messageBoxUrl = origin.resolve('/messageBox/myMessage');

  static const _allowedHosts = {'xmuxg.xmu.edu.cn', 'ids.xmu.edu.cn'};

  final Dio dio;
  final RateLimiter limiter;
  final jar = CookieJar();
  Future<bool> Function()? identityGuard;

  String? _username;
  bool _authenticated = false;
  Future<void>? _connecting;

  Future<void> _guard() async {
    if (identityGuard != null && !await identityGuard!()) {
      throw AccountSwitchedException();
    }
  }

  Future<Response<dynamic>> _hop(
    String method,
    Uri uri, {
    Object? data,
    String? contentType,
    Map<String, String>? extraHeaders,
  }) async {
    if (uri.scheme != 'https' || !_allowedHosts.contains(uri.host)) {
      throw const FormatException('学工平台登录地址异常');
    }
    final result = await limiter.schedule(() async {
      await _guard();
      return dio.requestUri<dynamic>(
        uri,
        data: data,
        options: Options(
          method: method,
          contentType: contentType,
          responseType: ResponseType.plain,
          followRedirects: false,
          validateStatus: (s) => s != null && s < 500,
          headers: {
            'User-Agent': TronEndpoints.userAgent,
            'Accept': 'application/json, text/plain, */*',
            ...?extraHeaders,
          },
        ),
      );
    });
    await _guard();
    return result;
  }

  Future<void> connect({
    required String username,
    String? password,
    CookieJar? sso,
  }) {
    if (_username != null && _username != username) {
      throw const FormatException('学工会话与所选账号不一致');
    }
    return _connecting ??= _connect(
      username,
      password,
      sso,
    ).whenComplete(() => _connecting = null);
  }

  Future<void> _connect(
    String username,
    String? password,
    CookieJar? sso,
  ) async {
    if (_authenticated) return;
    await CampusSsoCookiePool.seedFromSso(
      jar,
      username: username,
      sso: sso,
    );
    await runCampusCasRedirectLoop(
      initialUri: CampusSsoCookiePool.idsLoginUri.replace(
        queryParameters: {'service': casLoginUrl.toString()},
      ),
      hop: _hop,
      username: username,
      password: password,
      normalizeUri: (next) =>
          next.scheme == 'http' && _allowedHosts.contains(next.host)
          ? next.replace(scheme: 'https')
          : next,
      tooManyRedirectsMessage: '学工平台登录跳转过多',
      onLoginRequired: () => const FormatException('请重新登录所选账号以连接学工平台'),
      onNonRedirect: (uri, response, _) {
        if (uri.host == origin.host &&
            response.statusCode == 200 &&
            !uri.path.toLowerCase().endsWith('/login')) {
          return CasLoopDone(uri);
        }
        throw const FormatException('学工平台登录未完成，请更新后重试');
      },
    );
    _authenticated = true;
    _username = username;
    await CampusSsoCookiePool.captureFromJar(jar, username: username);
  }

  static bool _looksLikeLoginBounce(
    Response<dynamic> response,
    String rawText,
  ) {
    final lowerText = rawText.toLowerCase();
    final contentType = (response.headers.value(Headers.contentTypeHeader) ?? '')
        .toLowerCase();
    final trimmed = rawText.trimLeft();
    final isHtml =
        contentType.contains('text/html') ||
        trimmed.startsWith('<') ||
        lowerText.contains('<!doctype') ||
        lowerText.contains('<html');
    if (!isHtml) return false;
    return rawText.contains('pwdEncryptSalt') ||
        lowerText.contains('authserver/login') ||
        lowerText.contains('/login/cas/') ||
        lowerText.contains('ids.xmu.edu.cn') ||
        rawText.contains('统一身份认证');
  }

  Future<Object?> _getJson(String path, {Map<String, String>? query}) async {
    final uri = origin.resolve(path).replace(queryParameters: query);
    final response = await _hop('GET', uri);
    if (response.statusCode == 401 || response.statusCode == 403) {
      _authenticated = false;
      throw const FormatException('学工会话已过期，请刷新重试');
    }
    if ({301, 302, 303, 307, 308}.contains(response.statusCode)) {
      _authenticated = false;
      throw const FormatException('学工会话已过期，请刷新重试');
    }
    if (response.statusCode != 200) {
      throw const FormatException('学工平台暂时不可用');
    }
    final rawText = response.data is String ? response.data as String : '';
    if (_looksLikeLoginBounce(response, rawText)) {
      _authenticated = false;
      throw const FormatException('学工会话已过期，请刷新重试');
    }
    return response.data;
  }

  Future<({List<XmuxgProcessInstance> items, int total})>
  fetchApplicationsPage({int page = 1, int size = 20}) async {
    if (page < 1 || size < 1) throw ArgumentError('Invalid page or size');
    return parseXmuxgProcesses(
      await _getJson(
        '/table-data/processEngine/myProcessInstances',
        query: {'page': '$page', 'size': '$size'},
      ),
    );
  }

  Future<({List<XmuxgTodoTask> items, int total})> fetchTodosPage({
    int page = 1,
    int size = 20,
  }) async {
    if (page < 1 || size < 1) throw ArgumentError('Invalid page or size');
    return parseXmuxgTodos(
      await _getJson(
        '/api/processEngine/tasks/todo/transfer/page',
        query: {'page': '$page', 'size': '$size'},
      ),
    );
  }

  Future<StudentAffairsSnapshot> fetchSnapshot() async {
    var processes = const <XmuxgProcessInstance>[];
    var processTotal = 0;
    var todos = const <XmuxgTodoTask>[];
    var todoTotal = 0;
    var menus = const <XmuxgMenuItem>[];
    final warnings = <String>[];
    final sectionSuccess = <String, bool>{};
    Object? firstError;
    var succeeded = 0;

    await Future.wait([
      () async {
        try {
          final parsed = await fetchApplicationsPage();
          processes = parsed.items;
          processTotal = parsed.total;
          sectionSuccess['processes'] = true;
          succeeded += 1;
        } on StateError {
          rethrow;
        } catch (e) {
          firstError ??= e;
          warnings.add('我的申请暂未获取成功');
        }
      }(),
      () async {
        try {
          final parsed = await fetchTodosPage();
          todos = parsed.items;
          todoTotal = parsed.total;
          sectionSuccess['todos'] = true;
          succeeded += 1;
        } on StateError {
          rethrow;
        } catch (e) {
          firstError ??= e;
          warnings.add('待办事项暂未获取成功');
        }
      }(),
      () async {
        try {
          final raw = await _getJson('/api/currentUser/menus');
          menus = parseXmuxgMenus(raw);
          sectionSuccess['menus'] = true;
          succeeded += 1;
        } on StateError {
          rethrow;
        } catch (e) {
          firstError ??= e;
          warnings.add('快捷服务菜单暂未获取成功');
        }
      }(),
    ]);

    final err = firstError;
    if (succeeded == 0 && err != null) {
      throw err;
    }

    return StudentAffairsFetchResult(
      StudentAffairsSnapshot(
        processes: processes,
        processTotal: processTotal,
        todos: todos,
        todoTotal: todoTotal,
        menus: menus,
        partialWarnings: warnings,
      ),
      {
        for (final field in const ['processes', 'todos', 'menus'])
          field: sectionSuccess[field] == true,
      },
    );
  }

  Future<XmuxgDormInfo?> fetchPersonalDorm({
    List<int> appIds = const [169, 493],
  }) async {
    for (final appId in appIds) {
      try {
        final bizRaw = await _getJson(
          '/api/app/$appId/business/now',
          query: const {'getFirst': 'true'},
        );
        final bid = parseXmuxgBusinessId(bizRaw);
        if (bid == null) continue;
        final formRaw = await _getJson(
          '/api/formEngine/business/$bid/myFormInstance',
        );
        final dorm = parseXmuxgDormInfo(formRaw);
        if (dorm != null) return dorm;
      } on StateError {
        rethrow;
      } catch (_) {
        // Best-effort read-only probe across fallback student forms.
      }
    }
    return null;
  }

  void close() {
    dio.close();
  }
}

/// Records transport success independently of empty, successful lists.
class StudentAffairsFetchResult extends StudentAffairsSnapshot {
  StudentAffairsFetchResult(
    StudentAffairsSnapshot snapshot,
    Map<String, bool> success,
  ) : sectionSuccess = Map.unmodifiable(success),
      super(
        processes: snapshot.processes,
        todos: snapshot.todos,
        menus: snapshot.menus,
        processTotal: snapshot.processTotal,
        todoTotal: snapshot.todoTotal,
        partialWarnings: snapshot.partialWarnings,
      );
  final Map<String, bool> sectionSuccess;
}

StudentAffairsSnapshot mergeStudentAffairsSnapshot(
  StudentAffairsSnapshot next,
  StudentAffairsSnapshot? previous,
) {
  if (previous == null || next.partialWarnings.isEmpty) return next;
  final success = next is StudentAffairsFetchResult
      ? next.sectionSuccess
      : const <String, bool>{};
  final json = next.toJson();
  final old = previous.toJson();
  for (final field in const ['processes', 'todos', 'menus']) {
    if (success[field] != true) json[field] = old[field];
  }
  if (success['processes'] != true) json['processTotal'] = old['processTotal'];
  if (success['todos'] != true) json['todoTotal'] = old['todoTotal'];
  return StudentAffairsSnapshot.fromJson(json);
}
