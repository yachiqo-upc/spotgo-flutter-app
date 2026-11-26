import 'dart:developer' as developer;

import 'package:firebase_app_installations/firebase_app_installations.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart';

import '../../core/utils/password_policy.dart';
import '../models/admin_account.dart';
import '../models/admin_profile.dart';
import '../models/admin_session.dart';
import '../repositories/auth_repository.dart';
import 'spotgo_api.dart';

class RemoteAuthRepository implements AuthRepository {
  RemoteAuthRepository(this.api);

  final SpotGoApi api;
  String? _warningMessage;

  @override
  String? get warningMessage => _warningMessage;

  @override
  Future<AdminAccount> signIn({
    required String email,
    required String password,
  }) async {
    _warningMessage = null;
    await api.clearSession();
    try {
      final session = await api.object(
        '/authentication/sign-in',
        method: 'POST',
        body: {'email': email.trim(), 'password': password},
        auth: false,
      );
      await api.setSession(session);
      if (session['role'] != 'PARKING_ADMIN' ||
          session['tenantId'] is! String ||
          (session['tenantId'] as String).isEmpty) {
        try {
          await api.request(
            '/authentication/sign-out',
            method: 'POST',
            body: {},
          );
        } catch (error, stackTrace) {
          developer.log(
            'AUTH-06 failed for a non-admin login',
            error: error,
            stackTrace: stackTrace,
          );
        } finally {
          await api.clearSession();
        }
        throw const AuthException(
          'Esta cuenta no tiene acceso a la app de administración',
        );
      }

      final tenantId = session['tenantId'] as String;
      final tenant = await api.object('/tenants/$tenantId');
      api.tenant = tenant;
      final profile = await _loadProfile();
      await _registerPushDevice();
      return _accountFrom(session, tenant, profile);
    } on ApiException catch (error) {
      throw AuthException(error.message, retryAfter: error.retryAfter);
    }
  }

  @override
  Future<AdminAccount?> restoreSession() async {
    final session = await api.sessionStorage.readSession();
    if (session == null) return null;
    if (session['role'] != 'PARKING_ADMIN' ||
        session['tenantId'] is! String ||
        session['accessToken'] is! String ||
        session['refreshToken'] is! String) {
      await api.clearSession();
      return null;
    }
    api.restoreSessionInMemory(session);
    try {
      final tenant = await api.object('/tenants/${session['tenantId']}');
      api.tenant = tenant;
      final profile = await _loadProfile();
      return _accountFrom(session, tenant, profile);
    } on ApiException catch (error) {
      if (error.status == 401) {
        await api.clearSession();
        return null;
      }
      rethrow;
    }
  }

  Future<AdminProfile?> _loadProfile() async {
    try {
      return AdminProfile.fromJson(await api.object('/profiles/me'));
    } on ApiException catch (error) {
      if (error.status == 404) return null;
      rethrow;
    }
  }

  AdminAccount _accountFrom(Json session, Json tenant, AdminProfile? profile) {
    final address = tenant['address'] as String? ?? '';
    final firstName = profile?.firstName ?? '';
    final lastName = profile?.lastName ?? '';
    return AdminAccount(
      id: session['accountId'] as String? ?? '',
      fullName: profile?.fullName.isNotEmpty == true
          ? profile!.fullName
          : 'Parking Admin',
      email: session['email'] as String? ?? '',
      role: UserRole.parkingAdmin,
      enabled: true,
      facilityName: tenant['name'] as String? ?? '',
      district: address.split(',').last.trim(),
      firstName: firstName,
      lastName: lastName,
      phone: profile?.phone ?? '',
    );
  }

  Future<void> _registerPushDevice() async {
    if (defaultTargetPlatform != TargetPlatform.android &&
        defaultTargetPlatform != TargetPlatform.iOS) {
      return;
    }
    try {
      if (Firebase.apps.isEmpty) await Firebase.initializeApp();
      final installationId = await FirebaseInstallations.instance.getId();
      final platform = defaultTargetPlatform == TargetPlatform.android
          ? 'ANDROID'
          : 'IOS';
      final device = await api.object(
        '/notifications/devices',
        method: 'POST',
        body: {'installationId': installationId, 'platform': platform},
      );
      final deviceTokenId = device['deviceTokenId'];
      if (deviceTokenId is String && deviceTokenId.isNotEmpty) {
        await api.sessionStorage.writeDeviceTokenId(deviceTokenId);
      }
    } catch (error, stackTrace) {
      _warningMessage =
          'Push notification registration is unavailable on this device.';
      developer.log(
        'NOT-02 failed; authentication remains active',
        error: error,
        stackTrace: stackTrace,
      );
    }
  }

  @override
  Future<void> signOut() async {
    final deviceTokenId = await api.sessionStorage.readDeviceTokenId();
    if (deviceTokenId != null) {
      try {
        await api.request(
          '/notifications/devices/$deviceTokenId',
          method: 'DELETE',
        );
      } catch (error, stackTrace) {
        developer.log(
          'NOT-03 failed during sign-out',
          error: error,
          stackTrace: stackTrace,
        );
      }
    }
    try {
      if (api.hasSession) {
        await api.request('/authentication/sign-out', method: 'POST', body: {});
      }
    } catch (error, stackTrace) {
      developer.log(
        'AUTH-06 failed during sign-out',
        error: error,
        stackTrace: stackTrace,
      );
    } finally {
      await api.clearSession();
    }
  }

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
      throw AuthException(error.message, retryAfter: error.retryAfter);
    }
  }

  @override
  Future<void> confirmPasswordReset({
    required String email,
    required String code,
    required String newPassword,
  }) async {
    if (!RegExp(r'^\d{6}$').hasMatch(code)) {
      throw const AuthException('Enter the 6-digit code.');
    }
    final policyError = passwordPolicyError(newPassword);
    if (policyError != null) throw AuthException(policyError);
    try {
      await api.request(
        '/authentication/password-reset/confirm',
        method: 'POST',
        body: {'email': email.trim(), 'code': code, 'newPassword': newPassword},
        auth: false,
      );
      await api.clearSession();
    } on ApiException catch (error) {
      throw AuthException(error.message, retryAfter: error.retryAfter);
    }
  }

  @override
  Future<AdminProfile> profile() async {
    try {
      return AdminProfile.fromJson(await api.object('/profiles/me'));
    } on ApiException catch (error) {
      throw AuthException(error.message, retryAfter: error.retryAfter);
    }
  }

  @override
  Future<AdminAccount> updateProfile({
    required String firstName,
    required String lastName,
    required String phone,
    required String email,
  }) async {
    if ([
      firstName,
      lastName,
      phone,
      email,
    ].any((value) => value.trim().isEmpty)) {
      throw const AuthException('All profile fields are required.');
    }
    try {
      final profile = AdminProfile.fromJson(
        await api.object(
          '/profiles/me',
          method: 'PUT',
          body: {
            'firstName': firstName.trim(),
            'lastName': lastName.trim(),
            'phone': phone.trim(),
          },
        ),
      );
      final ownDetails = await api.object(
        '/accounts/me',
        method: 'PUT',
        body: {
          'email': email.trim(),
          'firstName': firstName.trim(),
          'lastName': lastName.trim(),
          'phone': phone.trim(),
        },
      );
      final storedSession = await api.sessionStorage.readSession();
      if (storedSession != null) {
        await api.sessionStorage.writeSession({
          ...storedSession,
          'email': ownDetails['account'] is Json
              ? (ownDetails['account'] as Json)['email'] as String? ??
                    email.trim()
              : email.trim(),
        });
      }
      final account = ownDetails['account'] is Json
          ? ownDetails['account'] as Json
          : const <String, dynamic>{};
      return AdminAccount(
        id: account['id'] as String? ?? profile.accountId,
        fullName: profile.fullName,
        email: account['email'] as String? ?? email.trim(),
        role: UserRole.parkingAdmin,
        enabled: true,
        facilityName: api.tenant?['name'] as String? ?? '',
        district: (api.tenant?['address'] as String? ?? '')
            .split(',')
            .last
            .trim(),
        firstName: profile.firstName,
        lastName: profile.lastName,
        phone: profile.phone,
      );
    } on ApiException catch (error) {
      throw AuthException(error.message, retryAfter: error.retryAfter);
    }
  }

  @override
  Future<void> changePassword({
    required String currentPassword,
    required String newPassword,
  }) async {
    if (currentPassword.isEmpty) {
      throw const AuthException('Enter your current password.');
    }
    final policyError = passwordPolicyError(newPassword);
    if (policyError != null) throw AuthException(policyError);
    try {
      await api.request(
        '/accounts/me/password',
        method: 'PATCH',
        body: {'currentPassword': currentPassword, 'newPassword': newPassword},
      );
      await api.clearSession();
    } on ApiException catch (error) {
      throw AuthException(error.message, retryAfter: error.retryAfter);
    }
  }

  @override
  Future<List<AdminSession>> sessions() async {
    try {
      final rows = await api.list('/sessions/me');
      return rows
          .map(AdminSession.fromJson)
          .where((session) => session.usable)
          .toList();
    } on ApiException catch (error) {
      throw AuthException(error.message, retryAfter: error.retryAfter);
    }
  }

  @override
  Future<bool> revokeSession(String sessionId) async {
    try {
      await api.request('/sessions/$sessionId', method: 'DELETE');
      final currentSession = sessionId == api.sessionId;
      if (currentSession) await api.clearSession();
      return currentSession;
    } on ApiException catch (error) {
      throw AuthException(error.message, retryAfter: error.retryAfter);
    }
  }
}
