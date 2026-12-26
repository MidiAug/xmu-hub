import 'dart:async';

import 'package:cookie_jar/cookie_jar.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:xmu_hub/core/identity/account_credential_keys.dart';
import 'package:xmu_hub/core/network/campus_cas_client.dart';
import 'package:xmu_hub/core/network/tron_http_client.dart';
import 'package:xmu_hub/core/session/assist_identity.dart';
import 'package:xmu_hub/core/session/assist_identity_store.dart';
import 'package:xmu_hub/core/session/assist_service.dart';
import 'package:xmu_hub/core/session/session_client_registry.dart';
import 'package:xmu_hub/core/session/session_credential.dart';
import 'package:xmu_hub/core/session/session_credential_crypto.dart';
import 'package:xmu_hub/core/session/session_key.dart';
import 'package:xmu_hub/core/storage/secure_store.dart';
import 'package:xmu_hub/features/academic/academic_session.dart';

class _RosterFailureStore extends SecureStore {
  _RosterFailureStore() : super.memory();
  bool fail = false;

  @override
  Future<void> write(String key, String value) async {
    await super.write(key, value);
    if (fail && key == AssistIdentityStore.rosterKey) {
      fail = false;
      throw StateError('roster write interrupted');
    }
  }
}

class _PausedAcademicStore extends SecureStore {
  _PausedAcademicStore() : super.memory();

  final writing = Completer<void>();
  final resume = Completer<void>();

  @override
  Future<void> write(String key, String value) async {
    if (key == academicCredentialKey(8) && !writing.isCompleted) {
      writing.complete();
      await resume.future;
    }
    await super.write(key, value);
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'removeIdentity drains academic writes and revokes the old session',
    () async {
      final store = _PausedAcademicStore();
      final service = AssistService(
        store: store,
        registry: SessionClientRegistry(store: store),
      );
      await AssistIdentityStore(store).upsert(
        const AssistIdentity(
          userId: 8,
          displayName: 'Assist',
          kind: AssistCredentialKind.account,
        ),
      );
      final session = AcademicSession(store: store)
        ..identityGuard = () async => true;
      addTearDown(session.close);
      await session.jar.saveFromResponse(AcademicSession.jw, [
        Cookie('jw', 'old'),
      ]);
      final writing = session.persist(8);
      await store.writing.future;
      final removing = service.removeIdentity(8);
      await pumpEventQueue();
      store.resume.complete();
      await Future.wait([writing, removing]);

      expect(await store.read(academicCredentialKey(8)), isNull);
      await expectLater(
        session.persist(8),
        throwsA(isA<AccountSwitchedException>()),
      );
      expect(await store.read(academicCredentialKey(8)), isNull);
    },
  );

  group('AssistIdentityStore', () {
    test('upsert and remove persist metadata', () async {
      final store = SecureStore.memory();
      final roster = AssistIdentityStore(store);
      await roster.upsert(
        const AssistIdentity(
          userId: 9,
          displayName: '张三',
          kind: AssistCredentialKind.session,
          importedAt: null,
        ),
      );
      expect((await roster.list()).single.displayName, '张三');
      expect((await roster.list()).single.kind, AssistCredentialKind.session);
      await roster.remove(9);
      expect(await roster.list(), isEmpty);
    });

    test('corrupt JSON returns empty list without crashing', () async {
      final store = SecureStore.memory();
      await store.write(AssistIdentityStore.rosterKey, '{corrupt-json');
      final roster = AssistIdentityStore(store);
      expect(await roster.list(), isEmpty);
      expect(await store.read(AssistIdentityStore.rosterKey), '{corrupt-json');
    });

    test(
      'upsert and remove refuse overwrite, preserve original key, and write corrupt backup',
      () async {
        const corruptRaw = '{"unexpected":"object"}';
        final store = SecureStore.memory();
        await store.write(AssistIdentityStore.rosterKey, corruptRaw);
        final roster = AssistIdentityStore(store);

        await expectLater(
          roster.upsert(
            const AssistIdentity(
              userId: 10,
              displayName: '李四',
              kind: AssistCredentialKind.session,
            ),
          ),
          throwsA(isA<FormatException>()),
        );
        expect(await store.read(AssistIdentityStore.rosterKey), corruptRaw);
        expect(
          await store.read(AssistIdentityStore.corruptBackupKey),
          corruptRaw,
        );

        await expectLater(roster.remove(10), throwsA(isA<FormatException>()));
        expect(await store.read(AssistIdentityStore.rosterKey), corruptRaw);
        expect(
          await store.read(AssistIdentityStore.corruptBackupKey),
          corruptRaw,
        );
      },
    );
  });

  group('AssistService', () {
    late SecureStore store;
    late SessionClientRegistry registry;
    late AssistService service;

    setUp(() async {
      store = _RosterFailureStore();
      registry = SessionClientRegistry(
        store: store,
        createClient:
            ({required store, required sessionKey, required rateLimiter}) {
              return TronHttpClient(
                store: store,
                sessionKey: sessionKey,
                rateLimiter: rateLimiter,
                cookieJar: CookieJar(),
              );
            },
      );
      service = AssistService(
        store: store,
        registry: registry,
        codec: AssistTokenCodec(),
        courseCatalog: (client) async {
          final jar = client.cookieJar!;
          final cookies = await jar.loadForRequest(
            Uri.parse('https://lnt.xmu.edu.cn'),
          );
          String? sid;
          for (final c in cookies) {
            if (c.name == 'session') {
              sid = c.value;
              break;
            }
          }
          if (sid == null || sid.isEmpty) return const [];
          if (sid == '1001' || sid == '8') {
            return const [
              AssistSharedCourse(id: '501', title: '高等数学A'),
              AssistSharedCourse(id: '502', title: '大学英语'),
            ];
          }
          if (sid == '2002') {
            return const [AssistSharedCourse(id: '501', title: '高等数学A')];
          }
          return const [];
        },
        probeProfile: (client) async {
          final jar = client.cookieJar!;
          final cookies = await jar.loadForRequest(
            Uri.parse('https://lnt.xmu.edu.cn'),
          );
          String? sid;
          for (final c in cookies) {
            if (c.name == 'session') {
              sid = c.value;
              break;
            }
          }
          if (sid == null) throw AssistException('会话无效');
          return AssistProfileSnapshot(id: int.parse(sid), name: '导入用户$sid');
        },
        accountLogin:
            ({
              required username,
              required password,
              required targetClient,
            }) async {
              await targetClient.init();
              await targetClient.importCookieHeader('session=2002');
              return const AssistProfileSnapshot(id: 2002, name: '账密用户');
            },
      );
    });

    test('export session then import without passphrase', () async {
      final owner = registry.owner();
      await owner.init();
      await owner.importCookieHeader('session=1001');

      final sealed = await service.exportOwnerPackage(
        kind: AssistExportKind.session,
        profileId: 1001,
        profileName: '本人',
        deviceId: 'owner-dev',
      );
      expect(sealed.startsWith('xmu2.'), isTrue);

      await owner.clearSession();
      expect(await store.read(SecureStore.keySessionCookies), isNull);

      final identity = await service.importToken(sealed);
      expect(identity.userId, 1001);
      expect(identity.kind, AssistCredentialKind.session);
      expect(identity.deviceId, 'owner-dev');
      expect(identity.displayName, '导入用户1001');
      // Owner jar was cleared above → sync cannot intersect; shared stays empty.
      expect(identity.sharedCourses, isEmpty);
      expect((await service.listIdentities()).map((e) => e.userId), [1001]);
      expect(await store.read(SecureStore.keySessionCookies), isNull);
      expect(
        await store.read(SessionKey.assist(1001).secureCookieKey),
        isNotNull,
      );

      // Re-login owner then refresh shared courses.
      await owner.importCookieHeader('session=1001');
      final synced = await service.syncSharedCourses(1001);
      expect(synced.sharedCourses.map((e) => e.id), ['501', '502']);
      expect(synced.sharedCoursesSyncedAt, isNotNull);
    });

    test('rejects importing owner self package', () async {
      final owner = registry.owner();
      await owner.init();
      await owner.importCookieHeader('session=1001');

      final sealed = await service.exportOwnerPackage(
        kind: AssistExportKind.session,
        profileId: 1001,
        profileName: '本人',
        deviceId: 'd',
      );

      expect(
        () => service.importToken(sealed, ownerUserId: 1001),
        throwsA(
          isA<AssistException>().having(
            (e) => e.message,
            'message',
            contains('自己的凭证'),
          ),
        ),
      );
    });

    test(
      'failed roster publication restores previous cookies, credentials and row',
      () async {
        final key = SessionKey.assist(2002);
        final client = registry.forKey(key);
        await client.importCookieHeader('session=old');
        final before = await client.exportCookiesJson();
        await store.write(accountCredKey(2002), 'previous');
        await AssistIdentityStore(store).upsert(
          const AssistIdentity(
            userId: 2002,
            displayName: 'Previous',
            kind: AssistCredentialKind.account,
          ),
        );
        final row = await store.read(AssistIdentityStore.rosterKey);
        (store as _RosterFailureStore).fail = true;
        await expectLater(
          service.importPlainAccount(username: 'demo', password: 'fixture'),
          throwsStateError,
        );
        expect(await client.exportCookiesJson(), before);
        expect(await store.read(key.secureCookieKey), before);
        expect(await store.read(accountCredKey(2002)), 'previous');
        expect(await store.read(AssistIdentityStore.rosterKey), row);
      },
    );

    for (final kind in AssistExportKind.values) {
      test(
        'rejects mismatched ${kind.name} package without publication',
        () async {
          final client = registry.forKey(SessionKey.assist(42));
          await client.importCookieHeader('session=42');
          final before = await client.exportCookiesJson();
          final revision = client.sessionRevision;
          await store.write(accountCredKey(42), 'original');
          await AssistIdentityStore(store).upsert(
            const AssistIdentity(
              userId: 42,
              displayName: 'Original',
              kind: AssistCredentialKind.account,
            ),
          );
          final roster = await store.read(AssistIdentityStore.rosterKey);
          await registry.owner().importCookieHeader('session=2002');
          final token = await service.exportOwnerPackage(
            kind: kind,
            profileId: 42,
            profileName: 'Other',
            deviceId: 'd',
            username: 'demo',
            password: 'fixture',
          );
          await expectLater(
            service.importToken(token),
            throwsA(isA<AssistException>()),
          );
          expect(client.sessionRevision, revision);
          expect(await client.exportCookiesJson(), before);
          expect(await store.read(accountCredKey(42)), 'original');
          expect(await store.read(AssistIdentityStore.rosterKey), roster);
          expect(
            await store.read(SessionKey.assist(2002).secureCookieKey),
            isNull,
          );
          expect(await store.read(accountCredKey(2002)), isNull);
        },
      );
    }

    test(
      'plain login rejects persisted owner even without an explicit owner id',
      () async {
        await store.write(SecureStore.keyUserId, '2002');
        await expectLater(
          service.importPlainAccount(username: 'demo', password: 'fixture'),
          throwsA(isA<AssistException>()),
        );
        expect(
          await store.read(SessionKey.assist(2002).secureCookieKey),
          isNull,
        );
        expect(await store.read(accountCredKey(2002)), isNull);
        expect(await service.listIdentities(), isEmpty);
      },
    );

    for (final (pauseOwner, readd) in [
      (false, false),
      (false, true),
      (true, false),
    ]) {
      test(
        'remove during course sync discards stale courses (owner=$pauseOwner, readd=$readd)',
        () async {
          final roster = AssistIdentityStore(store);
          const identity = AssistIdentity(
            userId: 42,
            displayName: 'Original',
            kind: AssistCredentialKind.session,
            deviceId: 'stable',
          );
          await roster.upsert(identity);
          final entered = Completer<void>();
          final release = Completer<void>();
          final syncing = AssistService(
            store: store,
            registry: registry,
            probeProfile: (_) async =>
                const AssistProfileSnapshot(id: 42, name: 'Original'),
            courseCatalog: (client) async {
              if (identical(client, registry.owner()) == pauseOwner) {
                entered.complete();
                await release.future;
              }
              return const [AssistSharedCourse(id: 'old')];
            },
          );
          final pending = syncing.syncSharedCourses(42);
          await entered.future;
          await syncing.removeIdentity(42);
          if (readd) await roster.upsert(identity.copyWith(displayName: 'New'));
          release.complete();
          await pending;
          final rows = await roster.list();
          if (readd) {
            expect(rows.single.displayName, 'New');
            expect(rows.single.sharedCoursesSyncedAt, isNull);
          } else {
            expect(rows, isEmpty);
          }
        },
      );
    }

    test('export account package and import stores creds', () async {
      final sealed = await service.exportOwnerPackage(
        kind: AssistExportKind.account,
        profileId: 2002,
        profileName: '本人',
        deviceId: 'acc-dev',
        username: '318xxx',
        password: 'pw',
      );
      final identity = await service.importToken(sealed);
      expect(identity.userId, 2002);
      expect(identity.kind, AssistCredentialKind.account);
      expect(identity.deviceId, 'acc-dev');
      expect(await store.read(accountCredKey(2002)), isNotNull);
    });

    test('import plain account without deviceId mints a stable uuid', () async {
      final identity = await service.importPlainAccount(
        username: '318zzz',
        password: 'pw',
      );
      expect(identity.deviceId, isNotNull);
      expect(identity.deviceId!.trim(), isNotEmpty);
      expect(identity.deviceId!.contains('-'), isTrue);

      final again = await service.listIdentities();
      expect(again.single.deviceId, identity.deviceId);
    });

    test('listIdentities heals roster rows missing deviceId', () async {
      final roster = AssistIdentityStore(store);
      await roster.upsert(
        const AssistIdentity(
          userId: 42,
          displayName: '缺设备',
          kind: AssistCredentialKind.session,
          importedAt: null,
        ),
      );
      expect((await roster.list()).single.deviceId, isNull);

      final listed = await service.listIdentities();
      expect(listed.single.userId, 42);
      expect(listed.single.deviceId, isNotNull);
      expect(listed.single.deviceId!.trim(), isNotEmpty);

      final listed2 = await service.listIdentities();
      expect(listed2.single.deviceId, listed.single.deviceId);
    });

    test('ensureDeviceId is idempotent once minted', () async {
      final raw = const AssistIdentity(
        userId: 7,
        displayName: 'A',
        kind: AssistCredentialKind.session,
      );
      final a = await service.ensureDeviceId(raw);
      final b = await service.ensureDeviceId(a);
      expect(b.deviceId, a.deviceId);
      expect(a.deviceId, isNot(equals('')));
    });

    test('import plain account', () async {
      final identity = await service.importPlainAccount(
        username: '318yyy',
        password: 'pw',
        deviceId: 'plain-dev',
      );
      expect(identity.kind, AssistCredentialKind.account);
      expect(identity.deviceId, 'plain-dev');
      expect(identity.userId, 2002);
    });

    test('removeIdentity clears jar roster and account creds', () async {
      final owner = registry.owner();
      await owner.init();
      await owner.importCookieHeader('session=8');
      final sealed = await service.exportOwnerPackage(
        kind: AssistExportKind.session,
        profileId: 8,
        profileName: 'B',
        deviceId: 'd',
      );
      await service.importToken(sealed);
      await service.removeIdentity(8);
      expect(await service.listIdentities(), isEmpty);
      expect(await store.read(SessionKey.assist(8).secureCookieKey), isNull);
    });
  });
}
