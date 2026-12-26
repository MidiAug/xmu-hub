import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:xmu_hub/core/identity/identity_scope.dart';
import 'package:xmu_hub/core/session/assist_identity.dart';
import 'package:xmu_hub/core/session/assist_service.dart';
import 'package:xmu_hub/core/session/session_credential.dart';
import 'package:xmu_hub/features/assist/assist_controller.dart';
import 'package:xmu_hub/features/assist/identity_cache.dart';
import 'package:xmu_hub/features/assist/identity_selection.dart';
import 'package:xmu_hub/features/auth/auth_controller.dart';
import 'package:xmu_hub/features/auth/auth_models.dart';
import 'package:xmu_hub/features/auth/auth_repository.dart';
import 'package:xmu_hub/features/browser/browser_session.dart';

class _Repository extends Fake implements AuthRepository {}

class _Auth extends AuthController {
  _Auth() : super(_Repository()) {
    state = const AuthState(
      status: AuthStatus.signedIn,
      profile: UserProfile(id: 11, name: 'owner'),
    );
  }

  void logout() => state = const AuthState(status: AuthStatus.signedOut);
}

class _Service extends Fake implements AssistService {
  bool removed = false;

  @override
  Future<void> removeIdentity(int userId) async {
    if (userId != 22) throw StateError('unknown identity');
    removed = true;
  }

  @override
  Future<List<AssistIdentity>> listIdentities() async => [];
}

void main() {
  test('selection, cache and profile cleanup follow the live roster', () async {
    SharedPreferences.setMockInitialValues({});
    final service = _Service();
    final auth = _Auth();
    final calls = <(int?, int, bool)>[];
    final container = ProviderContainer(
      overrides: [
        authControllerProvider.overrideWith((_) => auth),
        assistServiceProvider.overrideWith((_) async => service),
        assistControllerProvider.overrideWith(
          (ref) => AssistController(
            ref,
            bootstrap: false,
            initial: const AssistUiState(
              ready: true,
              identities: [
                AssistIdentity(
                  userId: 22,
                  displayName: 'assist',
                  kind: AssistCredentialKind.session,
                ),
              ],
            ),
          ),
        ),
        identityCleanupProvider.overrideWithValue((owner, user) async {
          calls.add((owner, user, service.removed));
        }),
      ],
    );
    addTearDown(container.dispose);
    expect(browserIdentityProvider, same(identityScopeProvider));
    final selection = container.read(selectedRollcallAccountProvider.notifier);
    const owner = (ownerId: 11, userId: 11, assistId: null);
    selection.state = 99;
    expect(container.read(identityScopeProvider), owner);
    selection.state = 22;
    expect(container.read(browserIdentityProvider), (
      ownerId: 11,
      userId: 22,
      assistId: 22,
    ));
    final cache = container.read(featureSessionCacheProvider)
      ..put('private', 42);
    final controller = container.read(assistControllerProvider.notifier);
    await expectLater(controller.removeIdentity(99), throwsStateError);
    expect(calls, isEmpty);
    await controller.removeIdentity(22);
    expect(calls, [(11, 22, true)]);
    expect(container.read(selectedRollcallAccountProvider), isNull);
    expect(container.read(identityScopeProvider), owner);
    expect(container.read(featureSessionCacheProvider), isNot(same(cache)));
    expect(cache.length, 0);
    auth.logout();
    expect(container.read(identityScopeProvider), (
      ownerId: null,
      userId: null,
      assistId: null,
    ));
  });
}
