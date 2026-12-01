import 'package:flutter/services.dart';
import 'package:google_sign_in/google_sign_in.dart';

import '../../domain/password_policy.dart';
import '../models/admin_account.dart';
import '../repositories/auth_repository.dart';
import 'spotgo_api.dart';

/// Identity & Access Management against the SpotGo REST API.
///
/// Password and Google sign-in converge on the same session handling, so the
/// Parking Admin authorization rules are applied identically to both.
class RemoteAuthRepository implements AuthRepository {
  RemoteAuthRepository(this.api, {this.googleClientId = ''});

  final SpotGoApi api;

  /// OAuth client ID of the Google backend, taken from
  /// `--dart-define=GOOGLE_CLIENT_ID=...`. It is the same value configured in
  /// the backend `GOOGLE_CLIENT_ID` environment variable. An empty value keeps
  /// Google sign-in disabled for this build.
  final String googleClientId;

  GoogleSignIn? _google;

  @override
  Future<AdminAccount> signIn({
    required String email,
    required String password,
  }) async {
    api.clearSession();
    try {
      final session = await api.object(
        '/authentication/sign-in',
        method: 'POST',
        body: {'email': email.trim(), 'password': password},
        auth: false,
      );
      final account = await _openSession(session);
      await _linkGoogleIdentity();
      return account;
    } on ApiException catch (error) {
      throw AuthException(
        error.status == 401 ? 'Invalid email or password.' : error.message,
      );
    }
  }

  @override
  Future<AdminAccount> signInWithGoogle() async {
    final clientId = googleClientId.trim();
    if (clientId.isEmpty) {
      throw const AuthException(
        'Google sign-in is not configured for this build.',
      );
    }
    api.clearSession();

    final idToken = await _googleIdToken(clientId);
    try {
      final session = await api.object(
        '/authentication/google',
        method: 'POST',
        body: {'idToken': idToken},
        auth: false,
      );
      return await _openSession(session);
    } on ApiException catch (error) {
      // 401: rejected token. 409: the email already belongs to an account that
      // has no Google identity. 503: GOOGLE_CLIENT_ID missing on the backend.
      if (error.status == 401) {
        throw const AuthException(
          'Google sign-in was rejected. Use your password instead.',
        );
      }
      throw AuthException(error.message);
    }
  }

  /// Requests a one-time recovery code.
  ///
  /// The endpoint answers `204 No Content` for every well formed address, so
  /// the response body is ignored on purpose.
  @override
  Future<void> requestPasswordReset(String email) async {
    try {
      await api.request(
        '/authentication/password-reset/request',
        method: 'POST',
        body: {'email': email.trim()},
        auth: false,
      );
    } on ApiException catch (error) {
      // 503 when the backend has no RESEND_API_KEY or sender configured.
      throw AuthException(error.message);
    }
  }

  /// Applies the new password with the one-time code.
  @override
  Future<void> confirmPasswordReset({
    required String email,
    required String code,
    required String newPassword,
  }) async {
    final policyError = PasswordPolicy.errorOf(newPassword);
    if (policyError != null) throw AuthException(policyError);
    try {
      await api.request(
        '/authentication/password-reset/confirm',
        method: 'POST',
        body: {
          'email': email.trim(),
          'code': code.trim(),
          'newPassword': newPassword,
        },
        auth: false,
      );
    } on ApiException catch (error) {
      // 400: invalid, used, expired or locked code; password already used.
      throw AuthException(error.message);
    }
  }

  /// Runs the interactive Google flow and returns its ID token.
  Future<String> _googleIdToken(String clientId) async {
    try {
      final account = await _buildGoogleSignIn(clientId).signIn();
      if (account == null) {
        throw const AuthException('Google sign-in was cancelled.');
      }
      final idToken = (await account.authentication).idToken;
      if (idToken == null || idToken.isEmpty) {
        throw const AuthException('Google did not return an ID token.');
      }
      return idToken;
    } on AuthException {
      rethrow;
    } on PlatformException catch (error) {
      if (error.code == GoogleSignIn.kSignInCanceledError) {
        throw const AuthException('Google sign-in was cancelled.');
      }
      throw AuthException(error.message ?? 'Google sign-in failed. Try again.');
    } catch (_) {
      throw const AuthException('Google sign-in failed. Try again.');
    }
  }

  /// Links the Google identity already available on the device to the Parking
  /// Admin account that was just opened with credentials.
  ///
  /// `POST /authentication/google/link` requires an authenticated session, so
  /// the moment right after a password sign-in is the only one where linking
  /// can happen automatically. It runs silently (no account chooser) and is
  /// best effort: without a Google session on the device nothing happens and a
  /// failure never interrupts a successful sign-in.
  Future<void> _linkGoogleIdentity() async {
    if (googleClientId.trim().isEmpty) return;
    try {
      final google = _buildGoogleSignIn(googleClientId.trim());
      final account = await google.signInSilently();
      if (account == null) return;
      final idToken = (await account.authentication).idToken;
      if (idToken == null || idToken.isEmpty) return;
      await api.request(
        '/authentication/google/link',
        method: 'POST',
        body: {'idToken': idToken},
      );
    } catch (_) {
      // Best effort: linking is retried on the next credential sign-in.
    }
  }

  GoogleSignIn _buildGoogleSignIn(String clientId) => _google ??= GoogleSignIn(
    // Android resolves the ID token audience from `serverClientId`, iOS
    // from `clientId`; both receive the same web OAuth client ID.
    clientId: clientId,
    serverClientId: clientId,
    scopes: const ['email'],
  );

  /// Stores the session and resolves the Parking Admin account it belongs to.
  Future<AdminAccount> _openSession(Json session) async {
    api.setSession(session);
    try {
      if (session['role'] != 'PARKING_ADMIN' || session['tenantId'] == null) {
        throw const AuthException('Account not authorized for Parking Admin.');
      }
      final tenantId = session['tenantId'] as String;
      final tenant = await api.object('/tenants/$tenantId');
      api.tenant = tenant;
      final address = tenant['address'] as String? ?? '';
      final contact = tenant['contactData'] as Map<String, dynamic>?;
      return AdminAccount(
        id: session['accountId'] as String,
        fullName: session['email'] as String,
        email: session['email'] as String,
        role: UserRole.parkingAdmin,
        enabled: true,
        facilityName: tenant['name'] as String,
        district: address.split(',').last.trim(),
        facilityEmail: contact?['email'] as String?,
        facilityPhone: contact?['phone'] as String?,
        facilityWebsite: contact?['website'] as String?,
      );
    } catch (_) {
      // The device Google session is kept so linking can still run on the
      // next credential sign-in.
      await _closeSession();
      rethrow;
    }
  }

  /// Revokes the backend session and clears the local tokens.
  Future<void> _closeSession() async {
    try {
      await api.request('/authentication/sign-out', method: 'POST', body: {});
    } catch (_) {
      // Clear local access even when Spring is unreachable.
    }
    api.clearSession();
  }

  @override
  Future<void> signOut() async {
    await _closeSession();
    try {
      await _google?.signOut();
    } catch (_) {
      // The next sign-in shows the account chooser again.
    }
  }
}
