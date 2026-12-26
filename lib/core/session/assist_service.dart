import 'dart:async';
import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:uuid/uuid.dart';
import 'package:xmu_hub/core/identity/academic_credential_gate.dart';
import 'package:xmu_hub/core/identity/account_credential_keys.dart';
import 'package:xmu_hub/core/identity/device_identity.dart';
import 'package:xmu_hub/core/identity/user_profile.dart';
import 'package:xmu_hub/core/network/campus_cas_client.dart';
import 'package:xmu_hub/core/network/request_failure.dart';
import 'package:xmu_hub/core/network/tron_endpoints.dart';
import 'package:xmu_hub/core/network/tron_http_client.dart';
import 'package:xmu_hub/core/session/assist_identity.dart';
import 'package:xmu_hub/core/session/assist_identity_store.dart';
import 'package:xmu_hub/core/session/session_client_registry.dart';
import 'package:xmu_hub/core/session/session_credential.dart';
import 'package:xmu_hub/core/session/session_credential_crypto.dart';
import 'package:xmu_hub/core/session/session_key.dart';
import 'package:xmu_hub/core/storage/secure_store.dart';

class AssistProfileSnapshot {
  const AssistProfileSnapshot({
    required this.id,
    required this.name,
    this.studentNo,
  });
  final int id;
  final String name;
  final String? studentNo;
}

typedef AssistProfileProber =
    Future<AssistProfileSnapshot> Function(TronHttpClient client);

typedef AssistAccountLoginFn =
    Future<AssistProfileSnapshot> Function({
      required String username,
      required String password,
      required TronHttpClient targetClient,
    });

/// Returns course catalog for a session (owner or assist).
typedef AssistCourseCatalogFn =
    Future<List<AssistSharedCourse>> Function(TronHttpClient client);

class AssistException implements Exception {
  AssistException(this.message);
  final String message;

  @override
  String toString() => message;
}

enum AssistExportKind { session, account }

/// Export / import assist sessions (ADR-004 P3b dual track).
class AssistService {
  AssistService({
    required SecureStore store,
    required this.registry,
    AssistTokenCodec? codec,
    AssistIdentityStore? roster,
    this.probeProfile,
    this.accountLogin,
    this.courseCatalog,
  }) : _store = store,
       _codec = codec ?? AssistTokenCodec(),
       _roster = roster ?? AssistIdentityStore(store);

  // Imports without an advertised id capture the clock before login too.
  int _clock = 0;
  final _lifecycleGeneration = <int, int>{};
  bool _current(int id, int started) =>
      (_lifecycleGeneration[id] ?? 0) <= started;
  void _check(int id, int started) {
    if (!_current(id, started)) throw AssistException('协助身份已失效');
  }

  int _invalidate(int id) {
    _validated.remove(id);
    unawaited(_sessionChecks.remove(id));
    return _lifecycleGeneration[id] = ++_clock;
  }

  // Only local publication and deletion queue here, never network requests.
  final _writes = <int, Future<void>>{};
  Future<void> _serialize(int id, Future<void> Function() action) {
    final next = (_writes[id] ?? Future<void>.value()).then((_) => action());
    final tail = next.catchError((Object _) {});
    _writes[id] = tail;
    return next.whenComplete(() {
      if (identical(_writes[id], tail)) unawaited(_writes.remove(id));
    });
  }

  final Map<int, Future<void>> _sessionChecks = {};
  final Map<int, ({TronHttpClient client, int revision, DateTime at})>
  _validated = {};
  static const sessionCheckTtl = Duration(minutes: 1);

  final SecureStore _store;
  final SessionClientRegistry registry;
  final AssistTokenCodec _codec;
  final AssistIdentityStore _roster;
  final AssistProfileProber? probeProfile;

  /// Required for password imports and reauthentication. Cookie-only
  /// sessions can be handled without an authentication backend.
  final AssistAccountLoginFn? accountLogin;
  final AssistCourseCatalogFn? courseCatalog;

  Future<List<AssistIdentity>> listIdentities() async {
    final started = _clock;
    final list = await _roster.list();
    final out = <AssistIdentity>[];
    for (final e in list) {
      final healed = await _device(e, started);
      out.add(healed);
    }
    return out.where((row) => _current(row.userId, started)).toList();
  }

  /// Never reuse the owner install [DeviceIdentity] for assists (same rollcall
  /// multi-student collision). Empty → mint and persist a stable UUID.
  Future<AssistIdentity> ensureDeviceId(AssistIdentity identity) =>
      _device(identity, _clock);

  Future<AssistIdentity> _device(AssistIdentity identity, int started) async {
    final stored = (await _roster.list())
        .where((i) => i.userId == identity.userId)
        .firstOrNull;
    var student = identity.studentNo ?? stored?.studentNo;
    if (student == null) {
      final raw = await _store.read(accountCredKey(identity.userId));
      if (raw != null) {
        try {
          student = (jsonDecode(raw) as Map)['username'] as String?;
        } catch (_) {}
      }
    }
    final existing = (stored?.deviceId ?? identity.deviceId)?.trim() ?? '';
    final derived = DeviceIdentity.forStudentNumber(student);
    final id = derived ?? (existing.isNotEmpty ? existing : _newDeviceId());
    final next = identity.copyWith(
      deviceId: id,
      studentNo: derived == null ? null : student,
    );
    if (id != existing || next.studentNo != stored?.studentNo) {
      await _roster.updateIfPresent(
        identity.userId,
        isCurrent: () => _current(identity.userId, started),
        update: (row) => row.copyWith(deviceId: id, studentNo: next.studentNo),
      );
    }
    return next;
  }

  static String _newDeviceId() => const Uuid().v4();

  static String _nonEmptyDeviceId(String? raw) {
    final t = raw?.trim() ?? '';
    if (t.isNotEmpty) return t;
    return _newDeviceId();
  }

  Future<String> exportOwnerPackage({
    required AssistExportKind kind,
    required int profileId,
    required String profileName,
    required String deviceId,
    String? username,
    String? password,
    DateTime? now,
  }) async {
    final at = (now ?? DateTime.now()).toUtc();
    if (deviceId.trim().isEmpty) {
      throw AssistException('缺少设备 ID，无法导出');
    }

    switch (kind) {
      case AssistExportKind.session:
        final owner = registry.owner();
        await owner.init();
        final cookies = await owner.exportCookiesJson();
        if (cookies == null || cookies.isEmpty) {
          throw AssistException('当前没有可导出的登录会话，请先登录');
        }
        return _codec.seal(
          AssistPackagePlain(
            kind: AssistCredentialKind.session,
            deviceId: deviceId,
            profileId: profileId,
            profileName: profileName,
            exportedAt: at,
            cookiesJson: cookies,
          ),
        );
      case AssistExportKind.account:
        final user = username?.trim() ?? '';
        final pass = password ?? '';
        if (user.isEmpty || pass.isEmpty) {
          throw AssistException('导出凭证需要学号和密码');
        }
        return _codec.seal(
          AssistPackagePlain(
            kind: AssistCredentialKind.account,
            deviceId: deviceId,
            profileId: profileId,
            profileName: profileName,
            exportedAt: at,
            username: user,
            password: pass,
          ),
        );
    }
  }

  /// Import a sealed `xmu2.…` token (session or account).
  Future<AssistIdentity> importToken(
    String token, {
    DateTime? now,
    int? ownerUserId,
  }) async {
    final plain = _codec.open(token);
    final clock = (now ?? DateTime.now()).toUtc();
    return _ingestPackage(
      plain,
      clock: clock,
      ownerUserId: ownerUserId,
      expected: plain.profileId,
    );
  }

  /// Import plain IDS username/password (no sealed token).
  Future<AssistIdentity> importPlainAccount({
    required String username,
    required String password,
    DateTime? now,
    int? ownerUserId,
    String? deviceId,
  }) async {
    final clock = (now ?? DateTime.now()).toUtc();
    final id = _nonEmptyDeviceId(deviceId);
    final plain = AssistPackagePlain(
      kind: AssistCredentialKind.account,
      deviceId: id,
      profileId: 0,
      profileName: username.trim(),
      exportedAt: clock,
      username: username.trim(),
      password: password,
    );
    return _ingestPackage(plain, clock: clock, ownerUserId: ownerUserId);
  }

  Future<AssistIdentity> _ingestPackage(
    AssistPackagePlain plain, {
    required DateTime clock,
    int? ownerUserId,
    int? expected,
  }) async {
    final started = _clock;
    final session = plain.kind == AssistCredentialKind.session;
    final user = plain.username?.trim() ?? '';
    final pass = plain.password ?? '';
    if (expected != null && expected <= 0) {
      throw AssistException('协助码缺少有效用户信息');
    }
    if (session && (plain.cookiesJson?.isEmpty ?? true)) {
      throw AssistException('协助码中缺少登录信息');
    }
    if (!session && (user.isEmpty || pass.isEmpty)) {
      throw AssistException('协助码缺少学号或密码');
    }
    if (expected != null) _rejectSelf(expected, ownerUserId);
    final staged = _ephemeralClient();
    final AssistProfileSnapshot profile;
    final String cookies;
    try {
      if (session) {
        await staged.importCookiesJson(plain.cookiesJson!);
        profile = await _probe(staged);
      } else {
        profile = await _loginAccount(
          username: user,
          password: pass,
          targetClient: staged,
        );
      }
      _rejectSelf(profile.id, ownerUserId);
      await _verify(profile.id, expected);
      cookies = await _cookies(staged);
    } finally {
      staged.dio.close(force: true);
    }
    final id = profile.id;
    final student =
        profile.studentNo ??
        (!session && DeviceIdentity.forStudentNumber(user) != null
            ? user
            : null);
    final identity = AssistIdentity(
      userId: id,
      displayName: profile.name,
      kind: plain.kind,
      deviceId:
          DeviceIdentity.forStudentNumber(student) ??
          _nonEmptyDeviceId(plain.deviceId),
      studentNo: student,
      importedAt: clock,
    );
    late final int published;
    await _serialize(id, () async {
      _check(id, started);
      final client = registry.forKey(SessionKey.assist(id));
      final key = accountCredKey(id);
      final old = await _store.read(key);
      final previous = await client.exportCookiesJson();
      await _verify(id, expected);
      _check(id, started);
      try {
        await client.importCookiesJson(cookies);
        _check(id, started);
        if (session) {
          await _store.delete(key);
        } else {
          await _store.write(
            key,
            jsonEncode({'username': user, 'password': pass}),
          );
        }
        _check(id, started);
        await _roster.upsert(identity);
        _check(id, started);
        published = _invalidate(id);
      } catch (_) {
        await Future.wait([
          previous == null
              ? client.clearSession()
              : client.importCookiesJson(previous),
          old == null ? _store.delete(key) : _store.write(key, old),
        ]);
        rethrow;
      }
    });
    _check(id, published);
    if (courseCatalog == null) return identity;
    try {
      final updated = await syncSharedCourses(id);
      _check(id, published);
      return updated;
    } catch (_) {
      _check(id, published);
      return identity;
    }
  }

  Future<void> _verify(int actual, int? expected) async {
    if (actual <= 0 || (expected != null && actual != expected)) {
      throw AssistException('协助账号身份不匹配，请重新导入');
    }
    _rejectSelf(
      actual,
      int.tryParse(await _store.read(SecureStore.keyUserId) ?? ''),
    );
  }

  Future<String> _cookies(TronHttpClient staged) async {
    final cookies = await staged.exportCookiesJson();
    if (cookies == null || cookies.isEmpty) {
      throw AssistException('登录成功但会话未建立，请重试');
    }
    return cookies;
  }

  void _rejectSelf(int profileId, int? ownerUserId) {
    if (ownerUserId != null && ownerUserId > 0 && profileId == ownerUserId) {
      throw AssistException('不能导入当前登录账号自己的凭证');
    }
  }

  /// Owner ∩ assist courses → persist on identity (import / manual refresh).
  Future<AssistIdentity> syncSharedCourses(int assistUserId) async {
    final started = _clock;
    final catalog = courseCatalog;
    if (catalog == null) {
      throw AssistException('未配置课程目录探测，无法同步同课');
    }
    final list = await _roster.list();
    AssistIdentity? identity;
    for (final e in list) {
      if (e.userId == assistUserId) {
        identity = e;
        break;
      }
    }
    if (identity == null) {
      throw AssistException('协助身份不存在');
    }

    _check(assistUserId, started);
    await ensureSession(identity);
    _check(assistUserId, started);

    final owner = registry.owner();
    await owner.init();
    final ownerCourses = await catalog(owner);
    final ownerIds = {for (final c in ownerCourses) c.id};

    if (!_current(assistUserId, started)) return identity;
    final assistClient = registry.forKey(SessionKey.assist(assistUserId));
    await assistClient.init();
    if (!_current(assistUserId, started)) return identity;
    final assistCourses = await catalog(assistClient);

    String titleFor(AssistSharedCourse c) {
      if (c.title.isNotEmpty) return c.title;
      for (final o in ownerCourses) {
        if (o.id == c.id && o.title.isNotEmpty) return o.title;
      }
      return '';
    }

    final shared = <AssistSharedCourse>[
      for (final c in assistCourses)
        if (ownerIds.contains(c.id))
          AssistSharedCourse(id: c.id, title: titleFor(c)),
    ];

    var updated = identity;
    await _roster.updateIfPresent(
      assistUserId,
      isCurrent: () => _current(assistUserId, started),
      update: (row) {
        updated = row.copyWith(
          sharedCourses: shared,
          sharedCoursesSyncedAt: DateTime.now().toUtc(),
        );
        return updated;
      },
    );
    return updated;
  }

  /// If account cookies died, re-login using stored credentials.
  /// Heal missing device metadata only after identity verification.
  Future<void> ensureSession(AssistIdentity identity) async {
    final existing = _sessionChecks[identity.userId];
    if (existing != null) return existing;
    final work = _ensureSession(identity, _clock);
    _sessionChecks[identity.userId] = work;
    try {
      await work;
    } finally {
      if (identical(_sessionChecks[identity.userId], work)) {
        unawaited(_sessionChecks.remove(identity.userId));
      }
    }
  }

  Future<void> _ensureSession(AssistIdentity identity, int started) async {
    final id = identity.userId;
    if (_lifecycleGeneration.containsKey(id) &&
        !(await _roster.list()).any((row) => row.userId == id)) {
      throw AssistException('协助身份不存在');
    }
    await _verify(id, null);
    _check(id, started);
    final client = registry.forKey(SessionKey.assist(id));
    await client.init();
    _check(id, started);
    final stamp = _validated[identity.userId];
    final age = stamp == null ? null : DateTime.now().difference(stamp.at);
    if (stamp != null &&
        identical(stamp.client, client) &&
        stamp.revision == client.sessionRevision &&
        age != null &&
        !age.isNegative &&
        age < sessionCheckTtl) {
      return;
    }
    final revision = client.sessionRevision;
    final staged = _ephemeralClient();
    try {
      final original = await client.exportCookiesJson();
      await staged.importCookiesJson(original ?? '[]');
      _check(id, started);
      AssistProfileSnapshot profile;
      var relogin = false;
      try {
        profile = await _probe(staged);
      } catch (error) {
        if (identity.kind != AssistCredentialKind.account ||
            (error is DioException && !isSessionExpired(error))) {
          rethrow;
        }
        _check(id, started);
        await staged.clearSession();
        profile = await _relogin(identity, staged, started);
        relogin = true;
      }
      final cookies = relogin
          ? await _cookies(staged)
          : await staged.exportCookiesJson();
      await _serialize(id, () async {
        await _verify(profile.id, id);
        _check(id, started);
        if (client.sessionRevision != revision) {
          throw AssistException('协助会话已变更');
        }
        try {
          if (cookies != original) {
            await client.importCookiesJson(cookies ?? '[]');
          }
          _check(id, started);
          await _device(
            identity.copyWith(studentNo: profile.studentNo),
            started,
          );
          _check(id, started);
        } catch (_) {
          if (cookies != original) {
            if (original == null) {
              await client.clearSession();
            } else {
              await client.importCookiesJson(original);
            }
          }
          rethrow;
        }
        _validated[id] = (
          client: client,
          revision: client.sessionRevision,
          at: DateTime.now(),
        );
      });
    } finally {
      staged.dio.close(force: true);
    }
  }

  Future<AssistProfileSnapshot> _relogin(
    AssistIdentity identity,
    TronHttpClient staged,
    int started,
  ) async {
    final raw = await _store.read(accountCredKey(identity.userId));
    if (raw == null || raw.isEmpty) {
      throw AssistException('登录已失效，且没有可用于重新登录的密码，请重新导入');
    }
    final map = Map<String, dynamic>.from(jsonDecode(raw) as Map);
    final user = map['username'] as String? ?? '';
    final pass = map['password'] as String? ?? '';
    if (user.isEmpty || pass.isEmpty) {
      throw AssistException('保存的账号信息不完整，请重新导入');
    }
    _check(identity.userId, started);
    return _loginAccount(username: user, password: pass, targetClient: staged);
  }

  Future<void> removeIdentity(int userId) {
    _invalidate(userId);
    return _serialize(userId, () async {
      try {
        await _removeIdentity(userId);
      } finally {
        // Also revoke checks started while credentials were being deleted.
        _invalidate(userId);
      }
    });
  }

  Future<void> _removeIdentity(int userId) async {
    final list = await _roster.list();
    final target = list.where((e) => e.userId == userId).firstOrNull;
    var studentNo = target?.studentNo;
    if (studentNo == null) {
      final raw = await _store.read(accountCredKey(userId));
      if (raw != null) {
        try {
          studentNo = (jsonDecode(raw) as Map)['username'] as String?;
        } catch (_) {}
      }
    }
    CampusSsoCookiePool.clear(userId);
    if (studentNo != null && studentNo.isNotEmpty) {
      CampusSsoCookiePool.clearAccount(studentNo);
    }
    await registry.disposeAssist(userId);
    await _store.delete(accountCredKey(userId));
    await AcademicCredentialGate.deleteCredentials(_store, userId);
    final ownerId = int.tryParse(
      await _store.read(SecureStore.keyUserId) ?? '',
    );
    if (ownerId != null) {
      await _store.delete('lecture_session_v1_${ownerId}_$userId');
    }
    await _store.delete('academic_student_profile_v1_$userId');
    await _roster.remove(userId);
  }

  TronHttpClient _ephemeralClient() => registry.createEphemeral();

  Future<AssistProfileSnapshot> _loginAccount({
    required String username,
    required String password,
    required TronHttpClient targetClient,
  }) async {
    final custom = accountLogin;
    if (custom != null) {
      return custom(
        username: username,
        password: password,
        targetClient: targetClient,
      );
    }
    throw StateError('Account login requires an AssistAccountLoginFn');
  }

  Future<AssistProfileSnapshot> _probe(TronHttpClient client) async {
    final custom = probeProfile;
    if (custom != null) return custom(client);
    final res = await client.getUri<Map<String, dynamic>>(
      TronEndpoints.profile(),
    );
    final data = res.data;
    if (data == null) throw AssistException('协助账号验证失败，请重新导入');
    final profile = UserProfile.fromJson(data);
    if (profile.id <= 0) throw AssistException('协助账号无效，请重新导入');
    return AssistProfileSnapshot(
      id: profile.id,
      name: profile.name,
      studentNo: profile.studentNo,
    );
  }
}
