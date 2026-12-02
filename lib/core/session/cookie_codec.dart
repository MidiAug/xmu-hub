import 'dart:convert';
import 'dart:io';

/// Cookie ↔ JSON helpers shared by owner / assist sessions.
Map<String, dynamic> cookieToJson(Cookie c, {DateTime? now}) => {
  'name': c.name,
  'value': c.value,
  'domain': c.domain,
  'path': c.path,
  'secure': c.secure,
  'httpOnly': c.httpOnly,
  if (c.expires != null)
    'expires': c.expires!.toUtc().toIso8601String()
  else if (c.maxAge != null)
    'expires': (now ?? DateTime.now())
        .toUtc()
        .add(Duration(seconds: c.maxAge!))
        .toIso8601String(),
};

Cookie cookieFromJson(Map<String, dynamic> json) {
  return Cookie(json['name'] as String, json['value'] as String)
    ..domain = json['domain'] as String?
    ..path = json['path'] as String? ?? '/'
    ..secure = json['secure'] as bool? ?? false
    ..httpOnly = json['httpOnly'] as bool? ?? false
    ..expires = json['expires'] is String
        ? DateTime.tryParse(json['expires'] as String)
        : null;
}

String encodeCookies(Iterable<Cookie> cookies, {DateTime? now}) {
  final stamp = now ?? DateTime.now();
  return jsonEncode(cookies.map((c) => cookieToJson(c, now: stamp)).toList());
}

List<Cookie> decodeCookies(String? raw) {
  if (raw == null || raw.isEmpty) return const [];
  try {
    final list = jsonDecode(raw) as List<dynamic>;
    return list
        .map((e) => cookieFromJson(Map<String, dynamic>.from(e as Map)))
        .toList();
  } catch (_) {
    return const [];
  }
}

List<Cookie> parseCookieHeader(String cookieHeader, {required String domain}) {
  final cookies = <Cookie>[];
  for (final part in cookieHeader.split(';')) {
    final trimmed = part.trim();
    if (trimmed.isEmpty) continue;
    final eq = trimmed.indexOf('=');
    if (eq <= 0) continue;
    final name = trimmed.substring(0, eq).trim();
    final value = trimmed.substring(eq + 1).trim();
    if (name.isEmpty) continue;
    cookies.add(
      Cookie(name, value)
        ..domain = domain
        ..path = '/',
    );
  }
  return cookies;
}
