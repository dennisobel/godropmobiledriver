import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter/foundation.dart' show visibleForTesting;
import '../config/app_config.dart';
import '../utils/jwt_utils.dart';
import 'network_resilience.dart';
import 'storage_service.dart';

/// How a token refresh ended. The split between [rejected] and [unavailable] is
/// the whole point: a session is only over when the server *says* so. A timeout,
/// a dead connection or a 5xx says nothing about the refresh token, and treating
/// it as a verdict would sign out users whose credentials are perfectly good.
enum SessionRefresh {
  /// New tokens were issued and saved.
  refreshed,

  /// The server answered and refused the refresh token (expired, revoked by
  /// logout, or the account was suspended). The session is over.
  rejected,

  /// No verdict: network failure, server error, or nothing to refresh with.
  /// Keep the session and try again later.
  unavailable,
}

class ApiService {
  static late Dio _dio;
  static final Connectivity _connectivity = Connectivity();
  static void Function(String message)? _onSuspensionDetected;
  static void Function()? _onSessionRejected;
  static Future<SessionRefresh>? _refreshInProgress;

  /// The underlying client, so tests can swap in a fake HTTP adapter.
  @visibleForTesting
  static Dio get dioForTesting => _dio;

  /// Delay before each retry of a dropped connection; its length is the number
  /// of retries. Tests that script "offline" responses set this to `const []`
  /// so they exercise session logic rather than waiting out real backoff timers
  /// (which would also leak into the next test via [_refreshInProgress]).
  @visibleForTesting
  static List<Duration> retryBackoff = const [
    Duration(milliseconds: 600),
    Duration(milliseconds: 1500),
  ];

  /// Register callback for when API returns suspension/deactivation (401/403).
  /// Used to log out immediately when any API call hits a suspended account.
  static void setSuspensionCallback(void Function(String message)? callback) {
    _onSuspensionDetected = callback;
  }

  /// Register callback for when the server refuses the refresh token, i.e. the
  /// session has been revoked or has expired. This is the only automatic route
  /// to being signed out besides suspension.
  static void setSessionRejectedCallback(void Function()? callback) {
    _onSessionRejected = callback;
  }

  /// Refresh the access token, collapsing concurrent callers onto one request.
  /// Reports a rejected refresh token to the session-rejected callback exactly
  /// once per attempt, whoever triggered it.
  static Future<SessionRefresh> _attemptTokenRefresh() async {
    final inFlight = _refreshInProgress;
    if (inFlight != null) return inFlight;
    final attempt = _doTokenRefresh();
    _refreshInProgress = attempt;
    try {
      final outcome = await attempt;
      if (outcome == SessionRefresh.rejected) _onSessionRejected?.call();
      return outcome;
    } finally {
      _refreshInProgress = null;
    }
  }

  /// Force a refresh and report how it ended. Lets a caller tell "the server
  /// refused my credentials" apart from "I couldn't reach the server".
  static Future<SessionRefresh> refreshSession() => _attemptTokenRefresh();

  /// Refresh now if the access token is gone or about to lapse.
  ///
  /// Call on startup and on resume: it turns the "returning after a long gap"
  /// case into one quiet refresh before the first screen loads, instead of a
  /// visible failed request that only then repairs itself.
  static Future<void> ensureFreshSession() async {
    if (StorageService.getRefreshToken()?.isEmpty ?? true) return;
    if (!JwtUtils.isExpiringSoon(StorageService.getAuthToken())) return;
    await _attemptTokenRefresh();
  }

  static Future<SessionRefresh> _doTokenRefresh() async {
    final refreshToken = StorageService.getRefreshToken();
    if (refreshToken == null || refreshToken.isEmpty) {
      return SessionRefresh.unavailable;
    }
    try {
      final response = await _dio.post<Map<String, dynamic>>(
        AppConfig.refreshTokenEndpoint,
        data: {'refresh': refreshToken},
      );
      final data = response.data;
      if (response.statusCode == 200 && data != null) {
        final access = data['access'] ?? data['access_token'] ?? '';
        if (access is String && access.isNotEmpty) {
          await StorageService.saveAuthToken(access);
          // The server re-issues the refresh token on every refresh, and its new
          // expiry is what keeps the session alive. Dropping it here would strand
          // the session on the original token's expiry and force a re-login then.
          final newRefresh = data['refresh'] ?? data['refresh_token'] ?? '';
          if (newRefresh is String && newRefresh.isNotEmpty) {
            await StorageService.saveRefreshToken(newRefresh);
          }
          return SessionRefresh.refreshed;
        }
      }
    } on DioException catch (e) {
      final code = e.response?.statusCode;
      // Only the app's own JSON error counts as a verdict. A proxy or captive
      // portal can also answer 400/403, and that says nothing about the token.
      if ((code == 400 || code == 401 || code == 403) &&
          e.response?.data is Map) {
        if (code == 403) {
          // The backend refuses refresh for suspended/deactivated drivers with a
          // 403; surface the reason instead of a silent bounce to login.
          final msg = _extractSuspensionMessage(e.response?.data);
          if (msg != null && _onSuspensionDetected != null) {
            _onSuspensionDetected!(msg);
          }
        }
        return SessionRefresh.rejected;
      }
    } catch (_) {
      // Parse/IO fault: not a statement about the token.
    }
    return SessionRefresh.unavailable;
  }

  static Future<void> init() async {
    _dio = Dio(
      BaseOptions(
        baseUrl: AppConfig.apiBaseUrl,
        connectTimeout: AppConfig.connectionTimeout,
        receiveTimeout: AppConfig.apiTimeout,
        sendTimeout: AppConfig.apiTimeout,
        headers: {
          'Content-Type': 'application/json',
          'Accept': 'application/json',
        },
      ),
    );

    // DEBUG: Print the actual base URL being used
    print('🔥 Driver API Base URL: ${AppConfig.apiBaseUrl}');

    hardenTransport(_dio);

    // Add interceptors. The retry interceptor goes first so a dropped
    // connection is retried before the 401-refresh/suspension logic sees it.
    _dio.interceptors.add(
      ConnectionRetryInterceptor(
        dio: _dio,
        isOffline: _isOffline,
        backoff: retryBackoff,
      ),
    );
    _dio.interceptors.add(_authInterceptor());
    _dio.interceptors.add(_suspensionInterceptor());
    _dio.interceptors.add(_loggingInterceptor());
    _dio.interceptors.add(_errorInterceptor());
  }

  /// Whether the OS reports no network at all (used only to word the error).
  static Future<bool> _isOffline() async {
    final result = await _connectivity.checkConnectivity();
    return result.contains(ConnectivityResult.none);
  }

  /// Paths that return the current driver's account status. Only these can trigger suspension.
  /// Trips, assignments, vehicles, etc. may contain "inactive" for entities and must NOT
  /// trigger false logout.
  static bool _isProfilePath(String path) {
    return path.contains('/users/me') || path.contains('/drivers/profile');
  }

  /// Checks successful responses (200) for suspended/inactive account indicators.
  /// Only runs on profile-related endpoints to avoid false logouts from trips,
  /// assignments, etc. where "inactive" may refer to entities, not the driver.
  static Interceptor _suspensionInterceptor() {
    return InterceptorsWrapper(
      onResponse: (response, handler) {
        final path = response.requestOptions.path;
        final isAuthEndpoint = path.contains('/login/') ||
            path.contains('/register/') ||
            path.contains('/otp/') ||
            path.contains('/password/reset/') ||
            path.contains('/refresh-token/') ||
            path.contains('/logout');
        if (isAuthEndpoint) {
          handler.next(response);
          return;
        }
        if (response.statusCode == 200 &&
            StorageService.getAuthToken() != null &&
            response.data != null &&
            _isProfilePath(path)) {
          final suspensionMsg = _extractSuspensionMessage(response.data);
          if (suspensionMsg != null && _onSuspensionDetected != null) {
            _onSuspensionDetected!(suspensionMsg);
          }
        }
        handler.next(response);
      },
    );
  }

  static Interceptor _authInterceptor() {
    return InterceptorsWrapper(
      onRequest: (options, handler) async {
        // Only add auth token for non-auth endpoints
        final path = options.path;
        final isAuthEndpoint =
            path.contains('/login/') ||
            path.contains('/register/') ||
            path.contains('/password/reset/') ||
            path.contains('/otp/') ||
            path.contains('/refresh-token/');

        if (!isAuthEndpoint) {
          final token = StorageService.getAuthToken();
          if (token != null && token.isNotEmpty) {
            options.headers['Authorization'] = 'Bearer $token';
          }
        }

        // Don't override Content-Type if it's already set (e.g., for FormData)
        // Dio will automatically set multipart/form-data with boundary for FormData
        if (options.data is FormData) {
          // Remove Content-Type header to let Dio set it automatically with boundary
          options.headers.remove('Content-Type');
        }

        handler.next(options);
      },
      onError: (error, handler) async {
        // Don't automatically clear tokens on 401 - let the calling code handle it
        // This prevents unwanted logouts when retrying profile loading
        handler.next(error);
      },
    );
  }

  static Interceptor _loggingInterceptor() {
    return InterceptorsWrapper(
      onRequest: (options, handler) {
        if (AppConfig.enableLogging) {
          print('🚀 API Request: ${options.method} ${options.uri}');
          print('📤 Headers: ${options.headers}');
          print('📤 Data: ${options.data}');
        }
        handler.next(options);
      },
      onResponse: (response, handler) {
        if (AppConfig.enableLogging) {
          print(
            '✅ API Response: ${response.statusCode} ${response.requestOptions.uri}',
          );
          print('📥 Data: ${response.data}');
        }
        handler.next(response);
      },
      onError: (error, handler) {
        if (AppConfig.enableLogging) {
          final status = error.response?.statusCode;
          final body = error.response?.data;
          // When response is null, the failure is connection-level (timeout, unreachable, etc.)
          if (error.response == null) {
            print(
              '❌ API Error: no response (${error.type}) ${error.requestOptions.uri}',
            );
            print('📥 Error: ${error.error ?? "connection failed or timeout"}');
          } else {
            print(
              '❌ API Error: $status ${error.requestOptions.uri}',
            );
            print('📥 Error: $body');
          }
        }
        handler.next(error);
      },
    );
  }

  static Interceptor _errorInterceptor() {
    return InterceptorsWrapper(
      onError: (error, handler) async {
        final code = error.response?.statusCode;
        final path = error.requestOptions.path;
        final isAuthEndpoint = path.contains('/login/') ||
            path.contains('/register/') ||
            path.contains('/otp/') ||
            path.contains('/password/reset/') ||
            path.contains('/refresh-token/') ||
            path.contains('/logout');
        final hasToken = StorageService.getAuthToken() != null;

        // If 401 on non-auth endpoints: try token refresh first
        if (!isAuthEndpoint && code == 401 && hasToken) {
          final refreshed =
              await _attemptTokenRefresh() == SessionRefresh.refreshed;
          if (refreshed) {
            try {
              final response = await _dio.fetch(error.requestOptions);
              handler.resolve(response);
              return;
            } catch (e) {
              // Retry failed - pass error through
            }
          }
        }

        // Suspended/inactive account: any 401/403 with suspension message -> logout
        if (!isAuthEndpoint && (code == 401 || code == 403) && hasToken) {
          final data = error.response?.data;
          final suspensionMsg = _extractSuspensionMessage(data);
          if (suspensionMsg != null && _onSuspensionDetected != null) {
            _onSuspensionDetected!(suspensionMsg);
          }
        }

        handler.next(error);
      },
    );
  }

  static String? _extractSuspensionMessage(dynamic data) {
    if (data == null) return null;
    final dataMap = data is Map ? Map<String, dynamic>.from(data) : null;
    if (dataMap == null) return null;

    // 1. Explicitly check user/driver status in nested objects (profile, trips, etc.)
    final status = _getStatusFromResponse(dataMap);
    if (status != null) {
      final s = status.toLowerCase();
      if (s == 'suspended') {
        return 'Your account has been suspended. Please contact your administrator.';
      }
      if (s == 'inactive' || s == 'deactivated') {
        return 'Your account has been deactivated. Please contact your administrator.';
      }
    }

    // 2. Check error message content
    final dataStr = dataMap.toString().toLowerCase();
    if (!dataStr.contains('suspended') &&
        !dataStr.contains('inactive') &&
        !dataStr.contains('deactivated')) {
      return null;
    }
    String? raw;
    final errorData = dataMap['error'];
    if (errorData is Map) {
      final errMap = Map<String, dynamic>.from(errorData);
      final nonFieldErrors = errMap['non_field_errors'];
      if (nonFieldErrors is List && nonFieldErrors.isNotEmpty) {
        final first = nonFieldErrors.first;
        if (first is String) raw = first;
      }
    }
    if (raw == null && dataMap['non_field_errors'] is List) {
      final list = dataMap['non_field_errors'] as List;
      raw = list.isNotEmpty ? list.first.toString() : null;
    }
    raw ??= dataMap['message']?.toString() ?? dataMap['detail']?.toString();
    final lower = (raw ?? dataStr).toLowerCase();
    if (lower.contains('inactive') || lower.contains('deactivated')) {
      return 'Your account has been deactivated. Please contact your administrator.';
    }
    if (lower.contains('suspended')) {
      return 'Your account has been suspended. Please contact your administrator.';
    }
    return raw ?? 'Your account is not active. Please contact your administrator.';
  }

  /// Extracts status from user/driver in response (supports nested profile_data, driver_info).
  static String? _getStatusFromResponse(Map<String, dynamic> data) {
    String? getStatus(Map<String, dynamic>? m) {
      if (m == null) return null;
      final s = m['status']?.toString();
      if (s != null && s.trim().isNotEmpty) return s;
      final isActive = m['is_active'];
      if (isActive is bool && !isActive) return 'inactive';
      return null;
    }
    Map<String, dynamic>? fromDynamic(dynamic v) =>
        v is Map ? Map<String, dynamic>.from(v) : null;
    // Check data.driver, data.driver_profile, data.user (common profile wrappers)
    final driver = fromDynamic(data['driver']) ?? fromDynamic(data['driver_profile']);
    if (driver != null) {
      final s = getStatus(driver);
      if (s != null) return s;
    }
    final user = fromDynamic(data['user']);
    if (user != null) {
      final s = getStatus(user);
      if (s != null) return s;
      final pd = fromDynamic(user['profile_data']);
      if (pd != null) {
        final ps = getStatus(pd);
        if (ps != null) return ps;
        final di = fromDynamic(pd['driver_info']) ?? fromDynamic(pd['driver']);
        if (di != null) return getStatus(di);
      }
    }
    final nested = fromDynamic(data['data']);
    if (nested != null) return _getStatusFromResponse(nested);
    return getStatus(data);
  }

  // Generic HTTP methods
  static Future<ApiResponse<T>> get<T>(
    String path, {
    Map<String, dynamic>? queryParameters,
    Options? options,
  }) async {
    try {
      final response = await _dio.get(
        path,
        queryParameters: queryParameters,
        options: options,
      );
      return ApiResponse<T>.success(response.data);
    } on DioException catch (e) {
      return ApiResponse<T>.error(
        _handleDioError(e),
        e.response?.statusCode,
      );
    } catch (e) {
      return ApiResponse<T>.error('Unexpected error: $e');
    }
  }

  static Future<ApiResponse<T>> post<T>(
    String path, {
    dynamic data,
    Map<String, dynamic>? queryParameters,
    Options? options,
  }) async {
    try {
      final response = await _dio.post(
        path,
        data: data,
        queryParameters: queryParameters,
        options: options,
      );
      return ApiResponse<T>.success(response.data, response.statusCode);
    } on DioException catch (e) {
      // statusCode stays null for connection failures, which lets callers
      // tell "offline, retry later" apart from "the server refused".
      return ApiResponse<T>.error(_handleDioError(e), e.response?.statusCode);
    } catch (e) {
      return ApiResponse<T>.error('Unexpected error: $e');
    }
  }

  static Future<ApiResponse<T>> put<T>(
    String path, {
    dynamic data,
    Map<String, dynamic>? queryParameters,
    Options? options,
  }) async {
    try {
      final response = await _dio.put(
        path,
        data: data,
        queryParameters: queryParameters,
        options: options,
      );
      return ApiResponse<T>.success(response.data);
    } on DioException catch (e) {
      return ApiResponse<T>.error(_handleDioError(e));
    } catch (e) {
      return ApiResponse<T>.error('Unexpected error: $e');
    }
  }

  static Future<ApiResponse<T>> patch<T>(
    String path, {
    dynamic data,
    Map<String, dynamic>? queryParameters,
    Options? options,
  }) async {
    try {
      final response = await _dio.patch(
        path,
        data: data,
        queryParameters: queryParameters,
        options: options,
      );
      return ApiResponse<T>.success(response.data);
    } on DioException catch (e) {
      return ApiResponse<T>.error(_handleDioError(e));
    } catch (e) {
      return ApiResponse<T>.error('Unexpected error: $e');
    }
  }

  static Future<ApiResponse<T>> delete<T>(
    String path, {
    dynamic data,
    Map<String, dynamic>? queryParameters,
    Options? options,
  }) async {
    try {
      final response = await _dio.delete(
        path,
        data: data,
        queryParameters: queryParameters,
        options: options,
      );
      return ApiResponse<T>.success(response.data);
    } on DioException catch (e) {
      return ApiResponse<T>.error(_handleDioError(e));
    } catch (e) {
      return ApiResponse<T>.error('Unexpected error: $e');
    }
  }

  /// Pulls the first meaningful string from [non_field_errors] (list or string) or list items.
  static String? _firstNonFieldMessage(dynamic nonFieldErrors) {
    if (nonFieldErrors is String) {
      final t = nonFieldErrors.trim();
      return t.isEmpty ? null : t;
    }
    if (nonFieldErrors is! List || nonFieldErrors.isEmpty) return null;
    final first = nonFieldErrors.first;
    if (first is String) {
      final t = first.trim();
      return t.isEmpty ? null : t;
    }
    if (first is Map) {
      final fm = Map<String, dynamic>.from(first);
      final s = fm['string'] ?? fm['message'] ?? fm['detail'];
      if (s != null && s.toString().trim().isNotEmpty) return s.toString().trim();
    }
    final raw = first.toString();
    final m = RegExp(r"string='([^']*)'").firstMatch(raw);
    if (m != null) return m.group(1);
    return raw.isNotEmpty ? raw : null;
  }

  /// Reads nested `error` / `non_field_errors` shapes (including JSON string `error`).
  static String? _extractNestedApiErrorMessage(Map<String, dynamic> dataMap) {
    dynamic err = dataMap['error'];
    if (err is String) {
      final trimmed = err.trim();
      if (trimmed.startsWith('{') || trimmed.startsWith('[')) {
        try {
          err = jsonDecode(err);
        } catch (_) {}
      }
      // Plain string errors (e.g. "Trip cannot be completed until all
      // required student check-ins are recorded.") don't decode above —
      // return them as-is instead of falling through to a generic message.
      if (err is String) {
        return err.trim().isEmpty ? null : err.trim();
      }
    }
    if (err is Map) {
      final errMap = Map<String, dynamic>.from(err);
      final fromNf = _firstNonFieldMessage(errMap['non_field_errors']);
      if (fromNf != null) return fromNf;
      final em = errMap['message'];
      if (em != null && em.toString().trim().isNotEmpty) return em.toString().trim();
    }
    if (err is List && err.isNotEmpty) {
      final f = err.first;
      if (f is String && f.trim().isNotEmpty) return f.trim();
    }
    final root = _firstNonFieldMessage(dataMap['non_field_errors']);
    if (root != null) return root;
    return null;
  }

  static String _handleDioError(DioException error) {
    switch (error.type) {
      case DioExceptionType.connectionTimeout:
      case DioExceptionType.receiveTimeout:
      case DioExceptionType.sendTimeout:
      case DioExceptionType.transformTimeout:
        return describeConnectionFailure(error);
      case DioExceptionType.badResponse:
        final statusCode = error.response?.statusCode;
        final data = error.response?.data;

        // Handle specific error messages from the API
        if (data is Map) {
          final dataMap = Map<String, dynamic>.from(data);
          final nested = _extractNestedApiErrorMessage(dataMap);
          if (nested != null && nested.isNotEmpty) {
            final lower = nested.toLowerCase();
            if (lower.contains('inactive') || lower.contains('deactivated')) {
              return 'Your account has been deactivated. Please contact your administrator.';
            }
            if (lower.contains('suspended')) {
              return 'Your account has been suspended. Please contact your administrator.';
            }
            if (lower.contains('invalid credential')) {
              return 'Invalid credentials. Please check your email and password.';
            }
            return nested;
          }
          final dataStr = dataMap.toString().toLowerCase();
          if (dataStr.contains('inactive') || dataStr.contains('deactivated')) {
            return 'Your account has been deactivated. Please contact your administrator.';
          }
          if (dataStr.contains('suspended')) {
            return 'Your account has been suspended. Please contact your administrator.';
          }
          if (dataMap['message'] != null) return dataMap['message'].toString();
          if (dataMap['detail'] != null) return dataMap['detail'].toString();
        }

        if (statusCode == 400) {
          return 'Bad request. Please check your input.';
        } else if (statusCode == 401) {
          return 'Invalid credentials. Please check your email and password.';
        } else if (statusCode == 403) {
          return 'Forbidden. You do not have permission to perform this action.';
        } else if (statusCode == 404) {
          return 'Resource not found.';
        } else if (statusCode == 422) {
          return 'Validation error. Please check your input.';
        } else if (statusCode == 500) {
          return 'Server error. Please try again later.';
        } else {
          return 'Request failed with status code $statusCode.';
        }
      case DioExceptionType.cancel:
        return 'Request was cancelled.';
      case DioExceptionType.connectionError:
        return describeConnectionFailure(error);
      case DioExceptionType.badCertificate:
        return 'Certificate error. Please check your connection.';
      case DioExceptionType.unknown:
        // A reset/closed socket or cut TLS handshake is a connection problem
        // too, even though Dio files it under "unknown".
        if (isConnectionFailure(error)) return describeConnectionFailure(error);
        return 'Connection failed. Please try again in a moment.';
    }
  }
}

class ApiResponse<T> {
  final bool success;
  final T? data;
  final String? error;
  final int? statusCode;

  ApiResponse._({
    required this.success,
    this.data,
    this.error,
    this.statusCode,
  });

  factory ApiResponse.success(T data, [int? statusCode]) {
    return ApiResponse._(success: true, data: data, statusCode: statusCode);
  }

  factory ApiResponse.error(String error, [int? statusCode]) {
    return ApiResponse._(success: false, error: error, statusCode: statusCode);
  }
}
