import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/services.dart';

import '../../domain/parking_rules.dart';

typedef Json = Map<String, dynamic>;

class SpotGoApi {
  SpotGoApi(this.baseUrl);

  final Uri baseUrl;
  final _http = HttpClient()..connectionTimeout = const Duration(seconds: 8);
  String? _accessToken;
  String? _refreshToken;
  Future<void>? _refreshing;
  int _sessionVersion = 0;
  final _cachedReads = <Uri, _CachedRead>{};
  static const _catalog = MethodChannel('spotgo/admin-catalog');
  String? _accountId;
  String? _tenantId;

  String? get _catalogScope {
    if (!Platform.isAndroid || _accountId == null || _tenantId == null) {
      return null;
    }
    return jsonEncode([baseUrl.origin, _accountId, _tenantId]);
  }

  int get sessionVersion => _sessionVersion;
  Json? tenant;

  void setSession(Json session) {
    _accountId = session['accountId'] as String? ?? _accountId;
    _tenantId = session['tenantId'] as String? ?? _tenantId;
    _accessToken = session['accessToken'] as String;
    _refreshToken = session['refreshToken'] as String;
  }

  void clearSession() {
    _sessionVersion++;
    _cachedReads.clear();
    _refreshing = null;
    _accountId = null;
    _tenantId = null;
    _accessToken = null;
    _refreshToken = null;
    tenant = null;
  }

  void dispose() => _http.close(force: true);

  Future<Json> object(
    String path, {
    String method = 'GET',
    Json? body,
    bool auth = true,
    Duration? cacheFor,
  }) async => (await request(
    path,
    method: method,
    body: body,
    auth: auth,
    cacheFor: cacheFor,
  )) as Json;

  Future<List<Json>> list(String path, [Map<String, String>? query]) async =>
      (await request(path, query: query) as List<dynamic>).cast<Json>();

  void invalidateReads(String path) {
    _cachedReads.removeWhere((uri, _) => uri.path == '/api/v1$path');
    if (_isCatalog(path) && _catalogScope != null) {
      unawaited(_catalogCall<void>('clear', {'scope': _catalogScope}));
    }
  }

  static bool _isCatalog(String path) =>
      path == '/parking-zones' || path == '/parking-spots';

  Future<T?> _catalogCall<T>(String method, Json args) async {
    try {
      return await _catalog.invokeMethod<T>(method, args);
    } on MissingPluginException {
      return null;
    } on PlatformException {
      return null;
    }
  }

  Future<dynamic> _loadCachedRead(
    String path,
    Map<String, String>? query,
    Duration cacheFor,
    Uri key,
    _CachedRead entry,
    int version,
  ) async {
    final scope = _isCatalog(path) ? _catalogScope : null;
    final args = {'scope': ?scope, 'key': key.toString()};
    if (scope != null) {
      final cached = await _catalogCall<Map<Object?, Object?>>('read', {
        ...args,
        'maxAgeMillis': cacheFor.inMilliseconds,
      });
      _checkSession(true, version);
      if (cached != null && identical(_cachedReads[key], entry)) {
        try {
          final value = cached['value'];
          final age = cached['ageMillis'];
          if (value is String && age is int) {
            final decoded = jsonDecode(value);
            if (decoded is List<dynamic>) {
              entry.completedAt = DateTime.now().subtract(
                Duration(milliseconds: age),
              );
              return decoded;
            }
          }
        } on FormatException {
          // The API remains the source of truth if the local copy is unreadable.
        }
      }
    }
    final response = await _request(path, 'GET', null, query, true, version);
    if (scope != null &&
        identical(_cachedReads[key], entry) &&
        response is List) {
      unawaited(
        _catalogCall<void>('write', {...args, 'value': jsonEncode(response)}),
      );
    }
    return response;
  }

  Future<dynamic> request(
    String path, {
    String method = 'GET',
    Json? body,
    Map<String, String>? query,
    bool auth = true,
    Duration? cacheFor,
  }) async {
    final version = _sessionVersion;
    if (method == 'GET' && auth && _accessToken != null && cacheFor != null) {
      final key = _requestUri(path, query);
      final existing = _cachedReads[key];
      final completedAt = existing?.completedAt;
      if (existing != null &&
          (completedAt == null ||
              DateTime.now().difference(completedAt) < cacheFor)) {
        return existing.response;
      }

      // Keep only active requests and recent successes. In particular, images
      // and historical reports should not accumulate during a long session.
      final cutoff = DateTime.now().subtract(const Duration(minutes: 2));
      _cachedReads.removeWhere(
        (_, entry) => entry.completedAt?.isBefore(cutoff) ?? false,
      );
      if (_cachedReads.length >= 32) {
        _cachedReads.remove(_cachedReads.keys.first);
      }
      final entry = _CachedRead();
      _cachedReads[key] = entry;
      entry.response =
          _loadCachedRead(path, query, cacheFor, key, entry, version).then(
            (response) {
              entry.completedAt ??= DateTime.now();
              return response;
            },
            onError: (Object error, StackTrace stackTrace) {
              if (identical(_cachedReads[key], entry)) _cachedReads.remove(key);
              Error.throwWithStackTrace(error, stackTrace);
            },
          );
      return entry.response;
    }

    final response = await _request(path, method, body, query, auth, version);
    if (auth && method != 'GET') {
      _cachedReads.clear();
      if (_catalogScope case final scope?) {
        await _catalogCall<void>('clear', {'scope': scope});
      }
    }
    return response;
  }

  Future<dynamic> _request(
    String path,
    String method,
    Json? body,
    Map<String, String>? query,
    bool auth,
    int version,
  ) async {
    final token = auth ? _accessToken : null;
    try {
      final response = await _send(path, method, body, query, token);
      _checkSession(auth, version);
      return response;
    } on ApiException catch (error) {
      if (error.status != 401 ||
          !auth ||
          token == null ||
          version != _sessionVersion) {
        rethrow;
      }
      if (token == _accessToken) {
        final pending = _refreshing ??= _refresh(version);
        try {
          await pending;
        } finally {
          if (identical(_refreshing, pending)) _refreshing = null;
        }
      }
      if (version != _sessionVersion) rethrow;
      final response = await _send(path, method, body, query, _accessToken);
      _checkSession(auth, version);
      return response;
    }
  }

  void _checkSession(bool auth, int version) {
    if (auth && version != _sessionVersion) {
      throw const ApiException(401, 'Your session has ended. Sign in again.');
    }
  }

  Uri _requestUri(String path, Map<String, String>? query) => baseUrl.replace(
    path: '/api/v1$path',
    queryParameters: query == null
        ? null
        : {for (final key in query.keys.toList()..sort()) key: query[key]},
  );

  Future<void> _refresh(int version) async {
    final refreshToken = _refreshToken;
    if (refreshToken == null) {
      throw const ApiException(401, 'Session expired. Sign in again.');
    }
    final session = await object(
      '/authentication/refresh',
      method: 'POST',
      body: {'refreshToken': refreshToken},
      auth: false,
    );
    if (version == _sessionVersion) setSession(session);
  }

  Future<dynamic> _send(
    String path,
    String method,
    Json? body,
    Map<String, String>? query,
    String? token,
  ) async {
    final uri = _requestUri(path, query);
    final request = await _http
        .openUrl(method, uri)
        .timeout(const Duration(seconds: 8));
    request.followRedirects = false;
    request.headers.set(
      HttpHeaders.acceptHeader,
      'application/json, image/png, image/jpeg',
    );
    if (token != null) {
      request.headers.set(HttpHeaders.authorizationHeader, 'Bearer $token');
    }
    if (body != null) {
      request.headers.contentType = ContentType.json;
      request.write(jsonEncode(body));
    }
    final response = await request.close().timeout(
      const Duration(seconds: 12),
      onTimeout: () {
        request.abort();
        throw TimeoutException('The SpotGo API did not respond.');
      },
    );
    if (response.statusCode == 200 &&
        (response.headers.contentType?.mimeType == "image/png" ||
            response.headers.contentType?.mimeType == "image/jpeg")) {
      return response
          .fold(
            BytesBuilder(copy: false),
            (buffer, chunk) => buffer..add(chunk),
          )
          .then((buffer) => buffer.takeBytes())
          .timeout(const Duration(seconds: 12));
    }
    final text = await utf8.decoder
        .bind(response)
        .join()
        .timeout(const Duration(seconds: 12));
    dynamic payload;
    if (text.isNotEmpty) {
      try {
        payload = jsonDecode(text);
      } on FormatException {
        if (response.statusCode >= 200 && response.statusCode < 300) rethrow;
      }
    }
    if (response.statusCode < 200 || response.statusCode >= 300) {
      final message = payload is Json ? payload['message'] as String? : null;
      throw ApiException(
        response.statusCode,
        message ?? 'SpotGo API returned HTTP ${response.statusCode}.',
      );
    }
    return payload;
  }
}

class _CachedRead {
  late final Future<dynamic> response;
  DateTime? completedAt;
}

class ApiException extends ParkingRuleException {
  const ApiException(this.status, super.message);
  final int status;
}
