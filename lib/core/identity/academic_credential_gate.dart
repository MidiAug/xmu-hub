import 'package:xmu_hub/core/identity/account_credential_keys.dart';
import 'package:xmu_hub/core/storage/secure_store.dart';

/// Serializes academic cookie commits per store and account.
final class AcademicCredentialGate {
  AcademicCredentialGate._();

  static final _gates = Expando<Map<int, AcademicCredentialGate>>();

  static AcademicCredentialGate forAccount(SecureStore store, int uid) =>
      (_gates[store] ??= {}).putIfAbsent(uid, AcademicCredentialGate._);

  int _generation = 0;
  int get generation => _generation;
  Future<void> _tail = Future.value();

  Future<void> run(Future<void> Function() action) {
    final result = _tail.then((_) => action());
    _tail = result.catchError((Object _) {});
    return result;
  }

  static Future<void> deleteCredentials(SecureStore store, int uid) {
    final gate = forAccount(store, uid);
    // Revoke old sessions immediately, then delete after any in-flight write.
    gate._generation++;
    return gate.run(() => store.delete(academicCredentialKey(uid)));
  }
}
