import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:dio/dio.dart';

import '../../core/api/role_guard.dart';
import '../../domain/parking_rules.dart';
import 'session_storage.dart';

typedef Json = Map<String, dynamic>;

class SpotGoApi {
  SpotGoApi(this.baseUrl, {Dio? dio, SessionStorage? sessionStorage})
    : _dio =
          dio ??
          Dio(
            BaseOptions(
              baseUrl: baseUrl.resolve('/api/v1/').toString(),
              connectTimeout: const Duration(seconds: 8),
              receiveTimeout: const Duration(seconds: 12),
              headers: const {'Accept': 'application/json'},
            ),
          ),
      sessionStorage = sessionStorage ?? SecureSessionStorage() {
    _dio.interceptors.add(_SessionInterceptor(this));
  }

  final Uri baseUrl;
  final Dio _dio;
  final SessionStorage sessionStorage;
  String? _accessToken;
  String? _refreshToken;
  String? authenticatedTenantId;
  String? sessionId;
  String? role;
  String? accessExpiresAt;
  bool get hasSession => _accessToken != null;
  Completer<void>? _refreshing;
  int _sessionVersion = 0;
  Json? tenant;
  Future<void> Function()? onSessionExpired;

  Future<void> setSession(Json session) async {
    final accessToken = session['accessToken'];
    final refreshToken = session['refreshToken'];
    if (accessToken is! String || refreshToken is! String) {
      throw const ApiException(200, 'The authentication response is invalid.');
    }
    await sessionStorage.writeSession({
      ...session,
      'accessToken': accessToken,
      'refreshToken': refreshToken,
      'accessExpiresAt': session['accessExpiresAt'],
      'role': session['role'],
      'tenantId': session['tenantId'],
      'sessionId': session['sessionId'],
    });
    _accessToken = accessToken;
    _refreshToken = refreshToken;
    authenticatedTenantId = session['tenantId'] as String?;
    sessionId = session['sessionId'] as String?;
    role = session['role'] as String?;
    accessExpiresAt = session['accessExpiresAt'] as String?;
  }

  void restoreSessionInMemory(Json session) {
    _accessToken = session['accessToken'] as String?;
    _refreshToken = session['refreshToken'] as String?;
    authenticatedTenantId = session['tenantId'] as String?;
    sessionId = session['sessionId'] as String?;
    role = session['role'] as String?;
    accessExpiresAt = session['accessExpiresAt'] as String?;
  }

  Future<void> clearSession() async {
    _sessionVersion++;
    _refreshing = null;
    _accessToken = null;
    _refreshToken = null;
    authenticatedTenantId = null;
    sessionId = null;
    role = null;
    accessExpiresAt = null;
    tenant = null;
    await sessionStorage.clearSession();
  }

  void dispose() => _dio.close(force: true);

  Future<Json> object(
    String path, {
    String method = 'GET',
    Json? body,
    Map<String, String>? query,
    bool auth = true,
  }) async => (await request(
    path,
    method: method,
    body: body,
    query: query,
    auth: auth,
  )) as Json;

  Future<List<Json>> list(String path, [Map<String, String>? query]) async =>
      (await request(path, query: query) as List<dynamic>).cast<Json>();

  Future<dynamic> request(
    String path, {
    String method = 'GET',
    Json? body,
    Map<String, String>? query,
    bool auth = true,
  }) async {
    RoleGuard.ensureCanCall(method, path);
    try {
      final response = await _dio.request<dynamic>(
        path,
        data: body,
        queryParameters: query,
        options: Options(method: method, extra: {'spotgo.auth': auth}),
      );
      return response.data;
    } on DioException catch (error) {
      throw _convertDioError(error);
    }
  }

  Future<List<int>> bytes(String path) async {
    RoleGuard.ensureCanCall('GET', path);
    try {
      final response = await _dio.get<List<int>>(
        path,
        options: Options(
          responseType: ResponseType.bytes,
          headers: const {'Accept': 'image/*'},
          extra: const {'spotgo.auth': true},
        ),
      );
      return response.data ?? const [];
    } on DioException catch (error) {
      throw _convertDioError(error);
    }
  }

  Future<void> uploadImage(
    String path, {
    required List<int> bytes,
    required String contentType,
  }) async {
    RoleGuard.ensureCanCall('PUT', path);
    final extension = contentType == 'image/png' ? 'png' : 'jpg';
    final form = FormData.fromMap({
      'image': MultipartFile.fromBytes(
        bytes,
        filename: 'evidence.$extension',
        contentType: DioMediaType.parse(contentType),
      ),
    });
    try {
      await _dio.put<dynamic>(
        path,
        data: form,
        options: Options(extra: const {'spotgo.auth': true}),
      );
    } on DioException catch (error) {
      throw _convertDioError(error);
    }
  }

  Future<void> _refreshSession() async {
    final refreshToken = _refreshToken;
    final version = _sessionVersion;
    if (refreshToken == null) {
      throw const ApiException(401, 'Session expired. Sign in again.');
    }
    try {
      final response = await _dio.post<dynamic>(
        '/authentication/refresh',
        data: {'refreshToken': refreshToken},
        options: Options(extra: const {'spotgo.skipRefresh': true}),
      );
      final refreshedSession = response.data;
      if (refreshedSession is! Json) {
        throw const ApiException(200, 'The refresh response is invalid.');
      }
      final storedSession = await sessionStorage.readSession() ?? const {};
      final session = <String, dynamic>{...storedSession, ...refreshedSession};
      if (version == _sessionVersion) await setSession(session);
    } catch (error) {
      await _expireSession();
      if (error is DioException) throw _convertDioError(error);
      rethrow;
    }
  }

  Future<void> _expireSession() async {
    await clearSession();
    await onSessionExpired?.call();
  }

  Future<void> _handleUnauthorized(
    DioException error,
    ErrorInterceptorHandler handler,
  ) async {
    final uri = baseUrl.replace(path: '/api/v1$path', queryParameters: query);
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
        handler.resolve(await _dio.fetch<dynamic>(request));
      } on DioException catch (retryError) {
        handler.reject(retryError);
      }
      return;
    }

    if (_refreshing == null) {
      final completer = Completer<void>();
      _refreshing = completer;
      unawaited(
        completer.future.then<void>(
          (_) {},
          onError: (Object error, StackTrace stackTrace) {},
        ),
      );
      try {
        await _refreshSession();
        completer.complete();
      } catch (refreshError, stackTrace) {
        completer.completeError(refreshError, stackTrace);
        handler.reject(
          refreshError is DioException
              ? refreshError
              : DioException(
                  requestOptions: request,
                  error: refreshError,
                  stackTrace: stackTrace,
                ),
        );
        return;
      } finally {
        if (identical(_refreshing, completer)) _refreshing = null;
      }
    } else {
      try {
        await _refreshing!.future;
      } catch (refreshError, stackTrace) {
        handler.reject(
          refreshError is DioException
              ? refreshError
              : DioException(
                  requestOptions: request,
                  error: refreshError,
                  stackTrace: stackTrace,
                ),
        );
        return;
      }
    }

    if (observedVersion != _sessionVersion || _accessToken == null) {
      handler.reject(error);
      return;
    }
    request
      ..headers['Authorization'] = 'Bearer $_accessToken'
      ..extra['spotgo.retried'] = true;
    try {
      handler.resolve(await _dio.fetch<dynamic>(request));
    } on DioException catch (retryError) {
      handler.reject(retryError);
    }
  }

  ApiException _convertDioError(DioException error) {
    if (error.error is ApiException) return error.error! as ApiException;
    final response = error.response;
    if (response != null) {
      return _apiException(
        response.data,
        response.statusCode ?? 500,
        response.headers.value('retry-after'),
      );
    }
    return ApiException(0, error.message ?? 'Could not reach the SpotGo API.');
  }

  /// Tolerant error parser (contract §0.4): `message` → `details` → `error`.
  static String errorMessage(dynamic payload, int status) {
    if (payload is Json) {
      for (final key in const ['message', 'details', 'error']) {
        final value = payload[key];
        if (value is String && value.trim().isNotEmpty) return value.trim();
      }
    }
    return 'SpotGo API returned HTTP $status.';
  }

  static ApiException _apiException(
    dynamic payload,
    int status,
    String? retryAfter,
  ) => ApiException(
    status,
    errorMessage(payload, status),
    code: payload is Json && payload['code'] is String
        ? payload['code'] as String
        : null,
    retryAfter: _retryDelay(retryAfter),
  );

  static Duration? _retryDelay(String? value) {
    if (value == null) return null;
    final seconds = int.tryParse(value);
    if (seconds != null) return Duration(seconds: seconds.clamp(0, 3600));
    final date = DateTime.tryParse(value) ?? _parseHttpDate(value);
    if (date == null) return null;
    final remaining = date.difference(DateTime.now().toUtc());
    return remaining.isNegative ? Duration.zero : remaining;
  }

  static DateTime? _parseHttpDate(String value) {
    final match = RegExp(
      r'^[A-Za-z]{3},\s+(\d{1,2})\s+([A-Za-z]{3})\s+(\d{4})\s+(\d{2}):(\d{2}):(\d{2})\s+GMT$',
    ).firstMatch(value);
    if (match == null) return null;
    const months = {
      'Jan': 1,
      'Feb': 2,
      'Mar': 3,
      'Apr': 4,
      'May': 5,
      'Jun': 6,
      'Jul': 7,
      'Aug': 8,
      'Sep': 9,
      'Oct': 10,
      'Nov': 11,
      'Dec': 12,
    };
    final month = months[match[2]];
    if (month == null) return null;
    return DateTime.utc(
      int.parse(match[3]!),
      month,
      int.parse(match[1]!),
      int.parse(match[4]!),
      int.parse(match[5]!),
      int.parse(match[6]!),
    );
  }
}

class _SessionInterceptor extends Interceptor {
  _SessionInterceptor(this.api);
  final SpotGoApi api;

  static const _unprotectedAuthPaths = {
    '/authentication/sign-in',
    '/authentication/google',
    '/authentication/refresh',
    '/authentication/password-reset/request',
    '/authentication/password-reset/confirm',
  };

  bool _isUnprotectedAuthPath(RequestOptions options) =>
      _unprotectedAuthPaths.contains(Uri.parse(options.path).path);

  @override
  void onRequest(RequestOptions options, RequestInterceptorHandler handler) {
    if (options.extra['spotgo.auth'] == true &&
        !_isUnprotectedAuthPath(options) &&
        api._accessToken != null) {
      options.headers['Authorization'] = 'Bearer ${api._accessToken}';
    }
    handler.next(options);
  }

  @override
  void onError(DioException error, ErrorInterceptorHandler handler) {
    if (_isUnprotectedAuthPath(error.requestOptions)) {
      handler.next(error);
    } else if (error.response?.statusCode == 401) {
      api._handleUnauthorized(error, handler);
    } else {
      handler.next(error);
    }
  }
}

class ApiException extends ParkingRuleException {
  const ApiException(int status, super.message, {this.code, this.retryAfter})
    : super(status: status);

  @override
  int get status => super.status!;

  final String? code;
  final Duration? retryAfter;
}
