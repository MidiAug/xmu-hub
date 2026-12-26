import 'package:xmu_hub/core/identity/user_profile.dart';

export 'package:xmu_hub/core/identity/user_profile.dart';

enum AuthStatus {
  unknown,
  signedOut,
  signedIn,
  loading,
  restoreFailed,
  signOutFailed,
}

class AuthState {
  const AuthState({required this.status, this.profile, this.errorMessage});

  final AuthStatus status;
  final UserProfile? profile;
  final String? errorMessage;

  bool get isSignedIn => status == AuthStatus.signedIn && profile != null;

  AuthState copyWith({
    AuthStatus? status,
    UserProfile? profile,
    String? errorMessage,
    bool clearError = false,
    bool clearProfile = false,
  }) {
    return AuthState(
      status: status ?? this.status,
      profile: clearProfile ? null : (profile ?? this.profile),
      errorMessage: clearError ? null : (errorMessage ?? this.errorMessage),
    );
  }
}
