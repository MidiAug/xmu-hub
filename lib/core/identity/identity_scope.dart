import 'package:flutter_riverpod/flutter_riverpod.dart';

typedef IdentityScope = ({int? ownerId, int? userId, int? assistId});

/// Resolve selection against the live roster. A stale preference must never
/// grant access to a removed account or survive a sign-out.
Provider<IdentityScope> createIdentityScopeProvider({
  required int? Function(Ref) signedInOwner,
  required int? Function(Ref) selection,
  required Iterable<int> Function(Ref) roster,
}) => Provider<IdentityScope>((ref) {
  final owner = signedInOwner(ref);
  if (owner == null) return (ownerId: null, userId: null, assistId: null);
  final selected = selection(ref);
  final assist = selected != null && roster(ref).contains(selected)
      ? selected
      : null;
  return (ownerId: owner, userId: assist ?? owner, assistId: assist);
});

typedef IdentityCleanup = Future<void> Function(int? ownerId, int userId);

/// Hosts with persistent external session data register cleanup per container.
final identityCleanupProvider = Provider<IdentityCleanup?>((ref) => null);
