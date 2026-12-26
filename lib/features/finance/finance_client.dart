import 'package:cookie_jar/cookie_jar.dart';
import 'package:dio/dio.dart';
import 'package:dio_cookie_manager/dio_cookie_manager.dart';
import 'package:html/dom.dart' as dom;
import 'package:html/parser.dart' as html_parser;
import 'package:xmu_hub/core/network/campus_cas_client.dart';
import 'package:xmu_hub/core/network/campus_cas_session.dart';
import 'package:xmu_hub/core/network/campus_failure.dart';
import 'package:xmu_hub/core/network/rate_limiter.dart';
import 'package:xmu_hub/core/network/tron_endpoints.dart';
import 'finance_models.dart';
export 'finance_models.dart';

const _allowedFinanceHosts = {'cwcxsjf.xmu.edu.cn', 'ids.xmu.edu.cn'};

final _jsRedirectPattern = RegExp(
  r'''window\.location(?:\.href)?\s*=\s*['"]([^'"]+)['"]''',
  caseSensitive: false,
);
final _locationRedirectPattern = RegExp(
  r'''(?:(?:window|top|parent)\.)?location(?:\.href)?\s*(?:=\s*|\.replace\s*\(\s*)['"]([^'"]+)['"]''',
  caseSensitive: false,
);
final _metaRefreshUrlPattern = RegExp(
  r'''url\s*=\s*['"]?([^'";\s]+)''',
  caseSensitive: false,
);

bool _isLoginBounceTarget(String target) {
  final lower = target.toLowerCase();
  return lower.contains('ids.xmu.edu.cn') ||
      lower.contains('authserver/login') ||
      lower.contains('caslogin.aspx') ||
      lower.contains('login.aspx');
}

const _blockSeparatorTags = {'p', 'div', 'li', 'tr', 'td', 'th'};
final _whitespacePattern = RegExp(r'\s+');
final _windowOpenBillViewPattern = RegExp(
  r'''window\.open\s*\(\s*['"]([^'"]*BillView\.aspx[^'"]*)['"]''',
  caseSensitive: false,
);
final _billViewRawPattern = RegExp(
  r'((?:\.\./|/wsyh/|https?://cwcxsjf\.xmu\.edu\.cn/wsyh/)?BillView\.aspx\?pid=[A-Za-z0-9_\-%&=]+)',
  caseSensitive: false,
);

void _collectVisibleText(dom.Node node, StringBuffer buffer) {
  if (node is dom.Text) {
    buffer.write(node.text);
    return;
  }
  if (node is dom.Element) {
    final tag = node.localName?.toLowerCase();
    if (tag == 'script' || tag == 'style') return;
    if (tag == 'br') {
      buffer.write(' ');
      return;
    }
    final isBlock = tag != null && _blockSeparatorTags.contains(tag);
    if (isBlock) buffer.write(' ');
    for (final child in node.nodes) {
      _collectVisibleText(child, buffer);
    }
    if (isBlock) buffer.write(' ');
  }
}

String _extractElementText(dom.Element element) {
  final buffer = StringBuffer();
  for (final child in element.nodes) {
    _collectVisibleText(child, buffer);
  }
  return buffer.toString().replaceAll(_whitespacePattern, ' ').trim();
}

/// Finds `<table id="$tableId">` (case-insensitive) via DOM traversal.
dom.Element? _findTableById(dom.Document document, String tableId) {
  final targetId = tableId.toLowerCase();
  for (final table in document.querySelectorAll('table')) {
    if (table.id.toLowerCase() == targetId) {
      return table;
    }
  }
  return null;
}

List<dom.Element> _directTableRows(dom.Element table) {
  final rows = <dom.Element>[];
  for (final child in table.children) {
    final tag = child.localName?.toLowerCase();
    if (tag == 'tr') {
      rows.add(child);
    } else if (tag == 'thead' || tag == 'tbody' || tag == 'tfoot') {
      for (final sectionChild in child.children) {
        if (sectionChild.localName?.toLowerCase() == 'tr') {
          rows.add(sectionChild);
        }
      }
    }
  }
  return rows;
}

class _ParsedTableRow {
  const _ParsedTableRow({
    required this.element,
    required this.cells,
    required this.hasHeaderCells,
  });

  final dom.Element element;
  final List<String> cells;
  final bool hasHeaderCells;
}

List<_ParsedTableRow> _extractRows(dom.Element table) {
  final rows = <_ParsedTableRow>[];
  for (final tr in _directTableRows(table)) {
    final cells = <String>[];
    var hasTh = false;
    for (final child in tr.children) {
      final tag = child.localName?.toLowerCase();
      if (tag != 'td' && tag != 'th') continue;
      if (tag == 'th') {
        hasTh = true;
      }
      cells.add(_extractElementText(child));
    }
    if (cells.isNotEmpty) {
      rows.add(
        _ParsedTableRow(element: tr, cells: cells, hasHeaderCells: hasTh),
      );
    }
  }
  return rows;
}

bool _isEmptyPlaceholderRow(List<String> cells) {
  if (cells.isEmpty) return true;
  if (cells.every((c) => c.isEmpty)) return true;
  if (cells.first == '总共' ||
      cells.contains('条记录') ||
      cells.contains('最首页') ||
      cells.contains('前一页')) {
    return true;
  }
  if (cells.length == 1) {
    final text = cells.first;
    if (text.contains('暂无') ||
        text.contains('没有欠费') ||
        text.contains('无记录') ||
        text.contains('无数据') ||
        text.contains('总共')) {
      return true;
    }
  }
  return false;
}

String? _extractBillViewTarget(dom.Element rowElement) {
  for (final anchor in rowElement.querySelectorAll('a')) {
    final href = anchor.attributes['href']?.trim();
    if (href == null || href.isEmpty) continue;
    if (!href.toLowerCase().contains('billview.aspx')) continue;
    if (href.toLowerCase().startsWith('javascript:')) {
      final jsTarget =
          _windowOpenBillViewPattern.firstMatch(href)?.group(1) ??
          _billViewRawPattern.firstMatch(href)?.group(1);
      if (jsTarget != null && jsTarget.trim().isNotEmpty) {
        return jsTarget.trim();
      }
      continue;
    }
    return href;
  }

  for (final element in rowElement.querySelectorAll('[onclick]')) {
    final onclick = element.attributes['onclick'];
    if (onclick == null || onclick.isEmpty) continue;
    final target =
        _windowOpenBillViewPattern.firstMatch(onclick)?.group(1) ??
        _billViewRawPattern.firstMatch(onclick)?.group(1);
    if (target != null && target.trim().isNotEmpty) {
      return target.trim();
    }
  }

  for (final script in rowElement.querySelectorAll('script')) {
    final text = script.text;
    final target =
        _windowOpenBillViewPattern.firstMatch(text)?.group(1) ??
        _billViewRawPattern.firstMatch(text)?.group(1);
    if (target != null && target.trim().isNotEmpty) {
      return target.trim();
    }
  }

  return _billViewRawPattern.firstMatch(rowElement.text)?.group(1)?.trim();
}

String? _extractBillViewUrl(dom.Element rowElement, Uri baseUri) {
  final rawTarget = _extractBillViewTarget(rowElement);
  if (rawTarget == null || rawTarget.isEmpty) return null;
  final resolved = baseUri.resolve(rawTarget);
  if (resolved.host != FinanceClient.origin.host) return null;
  return _normalizeAllowedFinanceUri(resolved).toString();
}

Uri _normalizeAllowedFinanceUri(Uri uri) {
  if (!_allowedFinanceHosts.contains(uri.host)) {
    throw const FormatException('财务缴费登录地址异常');
  }
  if (uri.scheme == 'https') return uri;
  if (uri.scheme == 'http') {
    return Uri(
      scheme: 'https',
      userInfo: uri.userInfo.isEmpty ? null : uri.userInfo,
      host: uri.host,
      port: uri.hasPort && uri.port != 80 ? uri.port : null,
      path: uri.path,
      query: uri.hasQuery ? uri.query : null,
      fragment: uri.hasFragment ? uri.fragment : null,
    );
  }
  throw const FormatException('财务缴费登录地址异常');
}

/// Parses `Modules/xmcx/xmcx.aspx` (`table#table_xm`) into [FinanceFeeItem]s.
List<FinanceFeeItem> parseFinanceCurrentFeesHtml(String html) {
  final document = html_parser.parse(html);
  final table = _findTableById(document, 'table_xm');
  if (table == null) {
    throw const FormatException('财务待缴费用页面结构异常，结果不确定');
  }
  final items = <FinanceFeeItem>[];
  for (final row in _extractRows(table)) {
    if (row.hasHeaderCells || _isEmptyPlaceholderRow(row.cells)) continue;
    if (row.cells.length < 10) continue;
    if (row.cells[0] == '收费期间' && row.cells[1] == '收费项目') continue;
    final name = row.cells[1];
    final period = row.cells[0];
    if (name.isEmpty && period.isEmpty) continue;
    items.add(
      FinanceFeeItem(
        period: period,
        name: name,
        startDate: row.cells[2],
        endDate: row.cells[3],
        feeStatus: row.cells[4],
        feeType: row.cells[5],
        payableAmount: parseFinanceAmount(row.cells[6]),
        paidAmount: parseFinanceAmount(row.cells[7]),
        arrearsAmount: parseFinanceAmount(row.cells[8]),
        payStatus: row.cells[9],
      ),
    );
  }
  return items;
}

/// Parses `Modules/xmcx/jfxx.aspx` (`table#Table1`) into [FinanceReceiptRecord]s.
List<FinanceReceiptRecord> parseFinanceReceiptsHtml(
  String html, {
  Uri? baseUri,
}) {
  final document = html_parser.parse(html);
  final table = _findTableById(document, 'Table1');
  if (table == null) {
    throw const FormatException('财务已缴记录页面结构异常，结果不确定');
  }
  final effectiveBase = baseUri ?? FinanceClient.receiptsUrl;
  final records = <FinanceReceiptRecord>[];
  for (final row in _extractRows(table)) {
    if (row.hasHeaderCells || _isEmptyPlaceholderRow(row.cells)) continue;
    if (row.cells.length < 4) continue;
    if (row.cells[0] == '收费单号' && row.cells[1] == '收费日期') continue;
    final billNo = row.cells[0];
    final payDate = row.cells[1];
    if (billNo.isEmpty && payDate.isEmpty) continue;
    records.add(
      FinanceReceiptRecord(
        billNo: billNo,
        payDate: payDate,
        creator: row.cells[2],
        electronicReceipt: row.cells[3],
        receiptUrl: _extractBillViewUrl(row.element, effectiveBase),
        note: row.cells.length > 5 ? row.cells[5] : '',
      ),
    );
  }
  return records;
}

/// Parses `Modules/ddcx/jyjl.aspx?type=0` (`table#table`) into [FinanceBankOrder]s.
List<FinanceBankOrder> parseFinanceOrdersHtml(String html) {
  final document = html_parser.parse(html);
  final table = _findTableById(document, 'table');
  if (table == null) {
    throw const FormatException('财务交易流水页面结构异常，结果不确定');
  }
  final orders = <FinanceBankOrder>[];
  for (final row in _extractRows(table)) {
    if (row.hasHeaderCells || _isEmptyPlaceholderRow(row.cells)) continue;
    if (row.cells.length < 8) continue;
    if (row.cells[0] == '银行订单' && row.cells[1] == '订单日期') continue;
    final orderNo = row.cells[0];
    if (orderNo.isEmpty) continue;
    final statusText = row.cells[7];
    final normalizedStatus = statusText.toLowerCase();
    final success =
        statusText.contains('成功') ||
        statusText.contains('已支付') ||
        statusText == '是' ||
        normalizedStatus == 'true' ||
        normalizedStatus == 'success';
    orders.add(
      FinanceBankOrder(
        orderNo: orderNo,
        orderDate: row.cells[1],
        orderTime: row.cells[2],
        bankName: row.cells[3],
        orderAmount: parseFinanceAmount(row.cells[4]),
        feeAmount: parseFinanceAmount(row.cells[5]),
        tradeAmount: parseFinanceAmount(row.cells[6]),
        paySuccess: success,
        payStatusText: statusText,
      ),
    );
  }
  return orders;
}

/// Read-only HTTP client for `cwcxsjf.xmu.edu.cn/wsyh/` via IDS CAS login.
class FinanceClient {
  FinanceClient({Dio? dio, RateLimiter? limiter})
    : dio = dio ?? Dio(),
      limiter =
          limiter ??
          RateLimiter(minInterval: const Duration(milliseconds: 150)) {
    this.dio.interceptors.add(CookieManager(jar));
    this.dio.options.connectTimeout = const Duration(seconds: 20);
    this.dio.options.receiveTimeout = const Duration(seconds: 30);
    attachCampusHttpGuards(this.dio);
  }

  static final origin = Uri.parse('https://cwcxsjf.xmu.edu.cn');
  static final portalUrl = Uri.parse('https://cwcxsjf.xmu.edu.cn/wsyh/');
  static final casLoginUrl = Uri.parse(
    'https://cwcxsjf.xmu.edu.cn/wsyh/CasLogin.aspx',
  );
  static final mainUrl = Uri.parse('https://cwcxsjf.xmu.edu.cn/wsyh/main.aspx');
  static final currentFeesUrl = Uri.parse(
    'https://cwcxsjf.xmu.edu.cn/wsyh/Modules/xmcx/xmcx.aspx',
  );
  static final receiptsUrl = Uri.parse(
    'https://cwcxsjf.xmu.edu.cn/wsyh/Modules/xmcx/jfxx.aspx',
  );
  static final bankOrdersUrl = Uri.parse(
    'https://cwcxsjf.xmu.edu.cn/wsyh/Modules/ddcx/jyjl.aspx?type=0',
  );

  final Dio dio;
  final RateLimiter limiter;
  final jar = CookieJar();
  Future<bool> Function()? identityGuard;

  late final _session = CampusCasSession(
    identityGuard: () async => await identityGuard?.call() ?? true,
  );

  Future<Response<dynamic>> _hop(
    String method,
    Uri uri, {
    Object? data,
    String? contentType,
  }) async {
    final normalized = _normalizeAllowedFinanceUri(uri);
    final result = await limiter.schedule(() async {
      await _session.guard();
      return dio.requestUri<dynamic>(
        normalized,
        data: data,
        options: Options(
          method: method,
          contentType: contentType,
          responseType: ResponseType.plain,
          followRedirects: false,
          validateStatus: (s) => s != null && s < 400,
          headers: {'User-Agent': TronEndpoints.userAgent},
        ),
      );
    });
    await _session.guard();
    return result;
  }

  bool _looksLikeLoginBounce(Uri uri, Response<dynamic> response, String html) {
    if (uri.host == 'ids.xmu.edu.cn') return true;
    final status = response.statusCode ?? 0;
    if ({301, 302, 303, 307, 308}.contains(status)) {
      final location = response.headers.value('location') ?? '';
      if (_isLoginBounceTarget(location)) {
        return true;
      }
    }
    final lowerHtml = html.toLowerCase();
    if (html.contains('pwdEncryptSalt') ||
        lowerHtml.contains('authserver/login') ||
        html.contains('统一身份认证') ||
        html.contains('会话超时') ||
        html.contains('会话已过期') ||
        html.contains('登录超时') ||
        html.contains('登录已过期') ||
        html.contains('请重新登录')) {
      return true;
    }
    final document = html_parser.parse(html);
    for (final meta in document.querySelectorAll('meta')) {
      final httpEquiv = meta.attributes['http-equiv']?.trim().toLowerCase();
      if (httpEquiv != 'refresh') continue;
      final content = meta.attributes['content'] ?? '';
      final target = _metaRefreshUrlPattern.firstMatch(content)?.group(1);
      if (target != null && _isLoginBounceTarget(target)) {
        return true;
      }
    }
    for (final form in document.querySelectorAll('form')) {
      final action = form.attributes['action']?.trim();
      if (action != null && _isLoginBounceTarget(action)) {
        return true;
      }
    }
    for (final script in document.querySelectorAll('script')) {
      for (final match in _locationRedirectPattern.allMatches(script.text)) {
        final target = match.group(1) ?? '';
        if (_isLoginBounceTarget(target)) {
          return true;
        }
      }
    }
    for (final element in document.querySelectorAll('[onload]')) {
      final onload = element.attributes['onload'] ?? '';
      for (final match in _locationRedirectPattern.allMatches(onload)) {
        final target = match.group(1) ?? '';
        if (_isLoginBounceTarget(target)) {
          return true;
        }
      }
    }
    return false;
  }

  Future<void> connect({
    required String username,
    String? password,
    CookieJar? sso,
  }) {
    return _session.connect(
      username: username,
      login: () => _connect(username, password, sso),
      renew: () => _renew(username),
    );
  }

  // Silent renewal uses the account's SSO pool without retaining a password.
  Future<void> _renew(String username) => _connect(username, null, null);

  Future<void> _connect(
    String username,
    String? password,
    CookieJar? sso,
  ) async {
    await CampusSsoCookiePool.seedFromSso(jar, username: username, sso: sso);

    var verifiedMain = false;
    await runCampusCasRedirectLoop(
      initialUri: casLoginUrl,
      hop: _hop,
      username: username,
      password: password,
      normalizeUri: _normalizeAllowedFinanceUri,
      tooManyRedirectsMessage: '财务缴费平台登录跳转过多',
      onLoginRequired: () => const CampusAuthExpiredFailure(),
      onAuthError: CampusCasSession.authError,
      onResponse: CampusCasSession.checkChallenge,
      onNonRedirect: (uri, response, html) {
        if (uri.host == origin.host && response.statusCode == 200) {
          final document = html_parser.parse(html);
          for (final script in document.querySelectorAll('script')) {
            final jsMatch = _jsRedirectPattern.firstMatch(script.text);
            if (jsMatch != null) {
              final target = jsMatch.group(1)?.trim();
              if (target != null && target.isNotEmpty) {
                return CasLoopContinue(
                  _normalizeAllowedFinanceUri(uri.resolve(target)),
                );
              }
            }
          }

          final lowerPath = uri.path.toLowerCase();
          final isLoggedInLanding =
              lowerPath.endsWith('/main.aspx') ||
              lowerPath.endsWith('/aapppage/index.aspx');
          if (isLoggedInLanding &&
              !_looksLikeLoginBounce(uri, response, html)) {
            return CasLoopDone(uri);
          }

          if (!verifiedMain) {
            verifiedMain = true;
            return CasLoopContinue(mainUrl);
          }
        }
        throw const FormatException('财务缴费平台登录未完成，请更新后重试');
      },
    );
    await _session.guard();
    await CampusSsoCookiePool.captureFromJar(jar, username: username);
  }

  Future<T> _fetchReadOnlyPage<T>(Uri uri, T Function(String) parse) =>
      _session.read(() async {
        final response = await _hop('GET', uri);
        final html = '${response.data ?? ''}';
        if (_looksLikeLoginBounce(uri, response, html)) {
          throw const CampusAuthExpiredFailure();
        }
        if (response.statusCode != 200) {
          throw const FormatException('财务缴费页面暂时不可用');
        }
        return parse(html);
      });

  /// Fetches current fees, paid receipts, and bank orders concurrently with
  /// partial failure tolerance. Strictly read-only (never submits payments).
  Future<FinanceSnapshot> fetchSnapshot() async {
    var currentFees = const <FinanceFeeItem>[];
    var receipts = const <FinanceReceiptRecord>[];
    var bankOrders = const <FinanceBankOrder>[];
    final warnings = <String>[];
    final sectionSuccess = <String, bool>{};
    var successes = 0;
    Object? lastError;

    await Future.wait([
      () async {
        try {
          currentFees = await _fetchReadOnlyPage(
            currentFeesUrl,
            parseFinanceCurrentFeesHtml,
          );
          sectionSuccess['currentFees'] = true;
          successes += 1;
        } on StateError {
          rethrow;
        } catch (error) {
          lastError = error;
          warnings.add('待缴费用读取失败');
        }
      }(),
      () async {
        try {
          receipts = await _fetchReadOnlyPage(
            receiptsUrl,
            (html) => parseFinanceReceiptsHtml(html, baseUri: receiptsUrl),
          );
          sectionSuccess['receipts'] = true;
          successes += 1;
        } on StateError {
          rethrow;
        } catch (error) {
          lastError = error;
          warnings.add('已缴记录读取失败');
        }
      }(),
      () async {
        try {
          bankOrders = await _fetchReadOnlyPage(
            bankOrdersUrl,
            parseFinanceOrdersHtml,
          );
          sectionSuccess['bankOrders'] = true;
          successes += 1;
        } on StateError {
          rethrow;
        } catch (error) {
          lastError = error;
          warnings.add('交易流水读取失败');
        }
      }(),
    ]);

    if (successes == 0) {
      final err = lastError;
      throw err ?? const CampusProtocolChangedFailure();
    }

    return FinanceFetchResult(
      FinanceSnapshot(
        currentFees: currentFees,
        receipts: receipts,
        bankOrders: bankOrders,
        partialWarnings: warnings,
        fetchedAt: DateTime.now(),
      ),
      {
        for (final field in const ['currentFees', 'receipts', 'bankOrders'])
          field: sectionSuccess[field] == true,
      },
    );
  }

  void close() {
    _session.close();
    dio.close();
  }
}

/// Records transport success independently of empty, successful lists.
class FinanceFetchResult extends FinanceSnapshot {
  FinanceFetchResult(FinanceSnapshot snapshot, Map<String, bool> success)
    : sectionSuccess = Map.unmodifiable(success),
      super(
        currentFees: snapshot.currentFees,
        receipts: snapshot.receipts,
        bankOrders: snapshot.bankOrders,
        partialWarnings: snapshot.partialWarnings,
        fetchedAt: snapshot.fetchedAt,
      );
  final Map<String, bool> sectionSuccess;
}

FinanceSnapshot mergeFinanceSnapshot(
  FinanceSnapshot next,
  FinanceSnapshot? previous,
) {
  if (next.partialWarnings.isEmpty) return next;
  final success = next is FinanceFetchResult
      ? next.sectionSuccess
      : const <String, bool>{};
  final json = next.toJson();
  final old = previous?.toJson();
  for (final field in const ['currentFees', 'receipts', 'bankOrders']) {
    if (success[field] != true && old != null) json[field] = old[field];
  }
  json['fetchedAt'] =
      (previous?.fetchedAt ?? DateTime.fromMillisecondsSinceEpoch(0))
          .toIso8601String();
  return FinanceSnapshot.fromJson(json);
}
