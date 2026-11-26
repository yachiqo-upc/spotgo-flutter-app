import '../../core/utils/password_policy.dart';
import '../models/admin_account.dart';
import '../models/admin_profile.dart';
import '../models/admin_session.dart';
import '../repositories/auth_repository.dart';

/// Local demo accounts used while the SpotGo backend is not reachable.
/// They are sample data, not real credentials.
class MockAuthRepository implements AuthRepository {
  MockAuthRepository({this.latency = const Duration(milliseconds: 600)});

  final Duration latency;
  AdminAccount? _currentAccount;
  final Map<String, AdminAccount> _updatedAccounts = {};
  final Map<String, String> _passwords = {};
  final Set<String> _pendingPasswordResets = {};
  final Set<String> _removedEmails = {};

  @override
  String? get warningMessage => null;

  static const demoEmail = 'admin@spotgo.pe';
  static const demoPassword = 'SpotGo2026!';

  static const _accounts = <String, AdminAccount>{
    'admin@spotgo.pe': AdminAccount(
      id: 'PA-001',
      fullName: 'Parking Admin Demo',
      email: 'admin@spotgo.pe',
      role: UserRole.parkingAdmin,
      enabled: true,
      facilityName: 'Javier Prado Parking',
      district: 'San Isidro',
      firstName: 'Parking',
      lastName: 'Admin Demo',
      phone: '+51987654321',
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
    final normalizedEmail = email.trim().toLowerCase();
    final account = _removedEmails.contains(normalizedEmail)
        ? null
        : _updatedAccounts[normalizedEmail] ?? _accounts[normalizedEmail];
    if (account == null ||
        password != (_passwords[normalizedEmail] ?? demoPassword)) {
      throw const AuthException('Invalid email or password.');
    }
    if (account.role != UserRole.parkingAdmin) {
      throw const AuthException(
        'Esta cuenta no tiene acceso a la app de administración',
      );
    }
    if (!account.enabled) {
      throw const AuthException(
        'This Parking Admin account is not enabled. Contact your SuperAdmin.',
      );
    }
    _currentAccount = account;
    return account;
  }

  @override
  Future<AdminAccount?> restoreSession() async => _currentAccount;

  @override
  Future<void> signOut() async {
    _currentAccount = null;
  }

  @override
  Future<void> requestPasswordReset(String email) async {
    final normalizedEmail = email.trim().toLowerCase();
    if (!_removedEmails.contains(normalizedEmail) &&
        (_accounts.containsKey(normalizedEmail) ||
            _updatedAccounts.containsKey(normalizedEmail))) {
      _pendingPasswordResets.add(normalizedEmail);
    }
  }

  @override
  Future<void> confirmPasswordReset({
    required String email,
    required String code,
    required String newPassword,
  }) async {
    final normalizedEmail = email.trim().toLowerCase();
    if (!_pendingPasswordResets.contains(normalizedEmail) || code != '123456') {
      throw const AuthException('The reset code is invalid.');
    }
    final policyError = passwordPolicyError(newPassword);
    if (policyError != null) throw AuthException(policyError);
    _passwords[normalizedEmail] = newPassword;
    _pendingPasswordResets.remove(normalizedEmail);
    await signOut();
  }

  @override
  Future<AdminProfile> profile() async {
    final account = _currentAccount;
    if (account == null) throw const AuthException('Sign in again.');
    return AdminProfile(
      id: 'PROFILE-${account.id}',
      accountId: account.id,
      firstName: account.firstName,
      lastName: account.lastName,
      phone: account.phone,
    );
  }

  @override
  Future<AdminAccount> updateProfile({
    required String firstName,
    required String lastName,
    required String phone,
    required String email,
  }) async {
    final current = _currentAccount;
    if (current == null) throw const AuthException('Sign in again.');
    if ([
      firstName,
      lastName,
      phone,
      email,
    ].any((value) => value.trim().isEmpty)) {
      throw const AuthException('All profile fields are required.');
    }
    final updated = AdminAccount(
      id: current.id,
      fullName: '${firstName.trim()} ${lastName.trim()}'.trim(),
      email: email.trim(),
      role: current.role,
      enabled: current.enabled,
      facilityName: current.facilityName,
      district: current.district,
      firstName: firstName.trim(),
      lastName: lastName.trim(),
      phone: phone.trim(),
    );
    final oldEmail = current.email.toLowerCase();
    _updatedAccounts.remove(oldEmail);
    _removedEmails.add(oldEmail);
    _currentAccount = updated;
    _removedEmails.remove(updated.email.toLowerCase());
    _updatedAccounts[updated.email.toLowerCase()] = updated;
    final password = _passwords.remove(oldEmail);
    if (password != null) _passwords[updated.email.toLowerCase()] = password;
    return updated;
  }

  @override
  Future<void> changePassword({
    required String currentPassword,
    required String newPassword,
  }) async {
    final current = _currentAccount;
    if (current == null) {
      throw const AuthException('Sign in again.');
    }
    final email = current.email.toLowerCase();
    if (currentPassword != (_passwords[email] ?? demoPassword)) {
      throw const AuthException('The current password is incorrect.');
    }
    final policyError = passwordPolicyError(newPassword);
    if (policyError != null) throw AuthException(policyError);
    _passwords[email] = newPassword;
    await signOut();
  }

  @override
  Future<List<AdminSession>> sessions() async {
    final account = _currentAccount;
    if (account == null) throw const AuthException('Sign in again.');
    return [
      AdminSession(
        id: 'SESSION-MOCK',
        accountId: account.id,
        status: 'ACTIVE',
        usable: true,
      ),
    ];
  }

  @override
  Future<bool> revokeSession(String sessionId) async {
    if (sessionId == 'SESSION-MOCK') {
      await signOut();
      return true;
    }
    return false;
  }
}
