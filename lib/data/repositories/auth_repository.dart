import '../models/admin_account.dart';

class AuthException implements Exception {
  const AuthException(this.message);

  final String message;

  @override
  String toString() => message;
}

/// Contract for Identity & Access Management. A REST implementation can
/// replace the mock without touching the UI.
abstract interface class AuthRepository {
  /// Returns the authenticated account or throws [AuthException].
  Future<AdminAccount> signIn({
    required String email,
    required String password,
  });

  /// Returns the authenticated account after the Google account selected on
  /// the device has been verified by the backend.
  ///
  /// Throws [AuthException] when Google sign-in is not configured for this
  /// build, when the user cancels it, or when the verified identity does not
  /// belong to a Parking Admin account.
  Future<AdminAccount> signInWithGoogle();

  /// Requests a one-time password recovery code.
  ///
  /// The backend delivers the code by email through its configured provider
  /// (Resend) and answers the same way for known and unknown addresses.
  /// Throws [AuthException] when the provider is not configured or unavailable.
  Future<void> requestPasswordReset(String email);

  /// Applies [newPassword] using the one-time [code] and revokes every open
  /// session of the account.
  ///
  /// Throws [AuthException] when the code is invalid, already used, expired or
  /// when the password does not meet the backend password policy.
  Future<void> confirmPasswordReset({
    required String email,
    required String code,
    required String newPassword,
  });

  Future<void> signOut();
}
