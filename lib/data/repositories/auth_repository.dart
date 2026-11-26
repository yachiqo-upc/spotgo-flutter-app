import '../models/admin_account.dart';
import '../models/admin_profile.dart';
import '../models/admin_session.dart';

class AuthException implements Exception {
  const AuthException(this.message, {this.retryAfter});

  final String message;
  final Duration? retryAfter;

  @override
  String toString() => message;
}

/// Contract for Identity & Access Management. A REST implementation can
/// replace the mock without touching the UI.
abstract interface class AuthRepository {
  String? get warningMessage;

  /// Returns the authenticated account or throws [AuthException].
  Future<AdminAccount> signIn({
    required String email,
    required String password,
  });

  Future<AdminAccount?> restoreSession();
  Future<void> signOut();
  Future<void> requestPasswordReset(String email);
  Future<void> confirmPasswordReset({
    required String email,
    required String code,
    required String newPassword,
  });
  Future<AdminProfile> profile();
  Future<AdminAccount> updateProfile({
    required String firstName,
    required String lastName,
    required String phone,
    required String email,
  });
  Future<void> changePassword({
    required String currentPassword,
    required String newPassword,
  });
  Future<List<AdminSession>> sessions();
  Future<bool> revokeSession(String sessionId);
}
