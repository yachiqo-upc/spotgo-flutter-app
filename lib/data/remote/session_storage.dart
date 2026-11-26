import 'dart:convert';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';

abstract interface class SessionStorage {
  Future<Map<String, dynamic>?> readSession();
  Future<void> writeSession(Map<String, dynamic> session);
  Future<void> clearSession();
  Future<String?> readDeviceTokenId();
  Future<void> writeDeviceTokenId(String? deviceTokenId);
}

class SecureSessionStorage implements SessionStorage {
  SecureSessionStorage([FlutterSecureStorage? storage])
    : _storage = storage ?? const FlutterSecureStorage();

  static const _sessionKey = 'spotgo.authenticated-session';
  static const _deviceTokenKey = 'spotgo.push-device-token-id';

  final FlutterSecureStorage _storage;

  @override
  Future<Map<String, dynamic>?> readSession() async {
    final serialized = await _storage.read(key: _sessionKey);
    if (serialized == null) return null;
    final decoded = jsonDecode(serialized);
    return decoded is Map<String, dynamic> ? decoded : null;
  }

  @override
  Future<void> writeSession(Map<String, dynamic> session) =>
      _storage.write(key: _sessionKey, value: jsonEncode(session));

  @override
  Future<void> clearSession() async {
    await _storage.delete(key: _sessionKey);
    await _storage.delete(key: _deviceTokenKey);
  }

  @override
  Future<String?> readDeviceTokenId() => _storage.read(key: _deviceTokenKey);

  @override
  Future<void> writeDeviceTokenId(String? deviceTokenId) async {
    if (deviceTokenId == null) {
      await _storage.delete(key: _deviceTokenKey);
    } else {
      await _storage.write(key: _deviceTokenKey, value: deviceTokenId);
    }
  }
}

class MemorySessionStorage implements SessionStorage {
  Map<String, dynamic>? session;
  String? deviceTokenId;

  @override
  Future<void> clearSession() async {
    session = null;
    deviceTokenId = null;
  }

  @override
  Future<String?> readDeviceTokenId() async => deviceTokenId;

  @override
  Future<Map<String, dynamic>?> readSession() async =>
      session == null ? null : Map<String, dynamic>.of(session!);

  @override
  Future<void> writeDeviceTokenId(String? deviceTokenId) async {
    this.deviceTokenId = deviceTokenId;
  }

  @override
  Future<void> writeSession(Map<String, dynamic> session) async {
    this.session = Map<String, dynamic>.of(session);
  }
}
