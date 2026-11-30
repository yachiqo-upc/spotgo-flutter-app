import '../../domain/password_policy.dart';
import '../models/admin_account.dart';
import '../repositories/auth_repository.dart';

/// Local demo accounts used while the SpotGo backend is not reachable.
/// They are sample data, not real credentials.
class MockAuthRepository implements AuthRepository {
  MockAuthRepository({this.latency = const Duration(milliseconds: 600)});

  final Duration latency;

  static const demoEmail = 'admin@spotgo.pe';
  static const demoPassword = 'SpotGo2026!';

  /// Same wording as the backend when a recovery code cannot be used.
  static const _invalidResetCode =
      'Password recovery code is invalid, already used, expired, or locked.';

  /// Demo password accepted by [signIn]. Password recovery changes it.
  String _password = demoPassword;

  static const _accounts = <String, AdminAccount>{
    'admin@spotgo.pe': AdminAccount(
      id: 'PA-001',
      fullName: 'Parking Admin Demo',
      email: 'admin@spotgo.pe',
      role: UserRole.parkingAdmin,
      enabled: true,
      facilityName: 'Javier Prado Parking',
      district: 'San Isidro',
    ),
    'suspended.admin@spotgo.pe': AdminAccount(
      id: 'PA-002',
      fullName: 'Suspended Admin Demo',
      email: 'suspended.admin@spotgo.pe',
      role: UserRole.parkingAdmin,
      enabled: false,
      facilityName: 'Javier Prado Parking',
      district: 'San Isidro',
    ),
    'driver@spotgo.pe': AdminAccount(
      id: 'DR-001',
      fullName: 'Driver Demo',
      email: 'driver@spotgo.pe',
      role: UserRole.driver,
      enabled: true,
      facilityName: '-',
      district: '-',
    ),
  };

  @override
  Future<AdminAccount> signIn({
    required String email,
    required String password,
  }) async {
    await Future<void>.delayed(latency);
    final account = _accounts[email.trim().toLowerCase()];
    final accepted = password == _password || password == demoPassword;
    if (account == null || !accepted) {
      throw const AuthException('Invalid email or password.');
    }
    if (account.role != UserRole.parkingAdmin) {
      throw const AuthException(
        'This app only accepts Parking Admin accounts provisioned by SuperAdmin.',
      );
    }
    if (!account.enabled) {
      throw const AuthException(
        'This Parking Admin account is not enabled. Contact your SuperAdmin.',
      );
    }
    return account;
  }

  @override
  Future<AdminAccount> signInWithGoogle() async {
    await Future<void>.delayed(latency);
    return _accounts[demoEmail]!;
  }

  /// No mail is sent: the backend answers the same for known and unknown
  /// addresses, and so does the local demo.
  @override
  Future<void> requestPasswordReset(String email) async {
    await Future<void>.delayed(latency);
  }

  @override
  Future<void> confirmPasswordReset({
    required String email,
    required String code,
    required String newPassword,
  }) async {
    await Future<void>.delayed(latency);
    final policyError = PasswordPolicy.errorOf(newPassword);
    if (policyError != null) throw AuthException(policyError);
    final account = _accounts[email.trim().toLowerCase()];
    if (account == null || !RegExp(r'^\d{6}$').hasMatch(code)) {
      throw const AuthException(_invalidResetCode);
    }
    _password = newPassword;
  }

  @override
  Future<void> signOut() async {}
}
