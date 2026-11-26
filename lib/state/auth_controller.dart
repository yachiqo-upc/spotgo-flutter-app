import 'dart:async';

import 'package:flutter/foundation.dart';

import '../data/models/admin_account.dart';
import '../data/models/admin_profile.dart';
import '../data/models/admin_session.dart';
import '../data/repositories/auth_repository.dart';

class AuthController extends ChangeNotifier {
  AuthController(this._repository);

  final AuthRepository _repository;

  AdminAccount? _account;
  bool _loading = false;
  bool _initialized = false;
  String? _error;
  String? _warning;
  Timer? _retryTimer;
  int _retrySeconds = 0;

  AdminAccount? get account => _account;
  bool get isAuthenticated => _account != null;
  bool get loading => _loading;
  bool get initialized => _initialized;
  String? get error => _error;
  String? get warning => _warning;
  int get retrySeconds => _retrySeconds;

  Future<void> initialize() async {
    if (_initialized) return;
    _loading = true;
    notifyListeners();
    try {
      _account = await _repository.restoreSession();
    } on AuthException catch (error) {
      _error = error.message;
      _startRetryCountdown(error.retryAfter);
    } catch (_) {
      _error = 'Unable to restore the previous session.';
    } finally {
      _initialized = true;
      _loading = false;
      notifyListeners();
    }
  }

  Future<bool> signIn(String email, String password) async {
    if (_retrySeconds > 0) return false;
    _loading = true;
    _error = null;
    _warning = null;
    notifyListeners();
    try {
      final account = await _repository.signIn(
        email: email,
        password: password,
      );
      if (!account.canUseAdminApp) {
        throw const AuthException(
          'Esta cuenta no tiene acceso a la app de administración',
        );
      }
      _account = account;
      _warning = _repository.warningMessage;
      return true;
    } on AuthException catch (error) {
      _error = error.message;
      _startRetryCountdown(error.retryAfter);
      return false;
    } catch (_) {
      _error = 'Unable to reach the sign-in service. Try again.';
      return false;
    } finally {
      _loading = false;
      notifyListeners();
    }
  }

  Future<void> requestPasswordReset(String email) =>
      _withRetry(() => _repository.requestPasswordReset(email));

  Future<void> confirmPasswordReset({
    required String email,
    required String code,
    required String newPassword,
  }) => _withRetry(
    () => _repository.confirmPasswordReset(
      email: email,
      code: code,
      newPassword: newPassword,
    ),
  );

  Future<AdminProfile> profile() => _withRetry(_repository.profile);

  Future<void> updateProfile({
    required String firstName,
    required String lastName,
    required String phone,
    required String email,
  }) async {
    _account = await _withRetry(
      () => _repository.updateProfile(
        firstName: firstName,
        lastName: lastName,
        phone: phone,
        email: email,
      ),
    );
    notifyListeners();
  }

  Future<void> changePassword({
    required String currentPassword,
    required String newPassword,
  }) async {
    await _withRetry(
      () => _repository.changePassword(
        currentPassword: currentPassword,
        newPassword: newPassword,
      ),
    );
    _account = null;
    _error = null;
    notifyListeners();
  }

  Future<List<AdminSession>> sessions() => _withRetry(_repository.sessions);

  Future<void> revokeSession(String sessionId) async {
    final currentRevoked = await _withRetry(
      () => _repository.revokeSession(sessionId),
    );
    if (currentRevoked) _account = null;
    notifyListeners();
  }

  Future<T> _withRetry<T>(Future<T> Function() action) async {
    try {
      return await action();
    } on AuthException catch (error) {
      _startRetryCountdown(error.retryAfter);
      rethrow;
    }
  }

  void _startRetryCountdown(Duration? delay) {
    _retryTimer?.cancel();
    _retrySeconds = delay?.inSeconds ?? 0;
    if (_retrySeconds <= 0) return;
    _retryTimer = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (_retrySeconds <= 1) {
        _retrySeconds = 0;
        timer.cancel();
      } else {
        _retrySeconds--;
      }
      notifyListeners();
    });
  }

  Future<void> handleSessionExpired() async {
    _account = null;
    _error = 'Your session expired. Sign in again.';
    notifyListeners();
  }

  Future<void> signOut() async {
    try {
      await _repository.signOut();
    } finally {
      _account = null;
      _error = null;
      _warning = null;
      notifyListeners();
    }
  }

  @override
  void dispose() {
    _retryTimer?.cancel();
    super.dispose();
  }
}
