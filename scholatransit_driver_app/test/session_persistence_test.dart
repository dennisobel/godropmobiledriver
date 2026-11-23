import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_drop/core/config/app_config.dart';
import 'package:go_drop/core/providers/auth_provider.dart';
import 'package:go_drop/core/services/api_service.dart';
import 'package:go_drop/core/services/storage_service.dart';
import 'package:hive/hive.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Sessions should behave like a chat app's: signed in until the user logs out,
/// regardless of connectivity. These tests pin the three things that make that
/// true — the profile cache survives a cold start, only the server's explicit
/// refusal ends a session, and the provider restores before any network call.

class _FakeAdapter implements HttpClientAdapter {
  _FakeAdapter(this._respond);
  final Future<ResponseBody> Function(RequestOptions options) _respond;
  final requests = <RequestOptions>[];

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) {
    requests.add(options);
    return _respond(options);
  }

  @override
  void close({bool force = false}) {}
}

ResponseBody _json(int status, Map<String, dynamic> body) =>
    ResponseBody.fromString(
      jsonEncode(body),
      status,
      headers: {
        Headers.contentTypeHeader: [Headers.jsonContentType],
      },
    );

ResponseBody _html(int status, String body) => ResponseBody.fromString(
  body,
  status,
  headers: {
    Headers.contentTypeHeader: ['text/html'],
  },
);

DioException _offline(RequestOptions o) =>
    DioException(requestOptions: o, type: DioExceptionType.connectionError);

bool _isRefresh(RequestOptions o) => o.path.contains('/refresh-token/');

/// A driver profile as the app saves it, plus nested maps to exercise typing.
Map<String, dynamic> _driverJson({bool mustChangePassword = false}) => {
  'id': 7,
  'driver_id': 7,
  'first_name': 'Dan',
  'last_name': 'Driver',
  'email': 'dan@example.com',
  'phone_number': '+254700000000',
  'user_type': 'driver',
  'status': 'active',
  'must_change_password': mustChangePassword,
  'profile_data': {
    'driver_info': {'license_number': 'DL-1'},
  },
  'created_at': '2026-01-01T00:00:00.000',
  'updated_at': '2026-01-02T00:00:00.000',
};

Future<void> _seedSession({
  bool withCache = true,
  bool mustChangePassword = false,
}) async {
  await StorageService.saveAuthToken('not-a-jwt'); // unreadable => "needs refresh"
  await StorageService.saveRefreshToken('old-refresh');
  await StorageService.saveDriverId(7);
  if (withCache) {
    await StorageService.saveUserProfile(
      _driverJson(mustChangePassword: mustChangePassword),
    );
  } else {
    await StorageService.clearUserProfile();
  }
}

Future<void> _wipeSession() async {
  await StorageService.clearAuthTokens();
  await StorageService.clearUserProfile();
  await StorageService.clearDriverId();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory hiveDir;

  setUpAll(() async {
    // These tests are about session logic, so a scripted "offline" must fail
    // once and immediately (no real-time connection retries between tests).
    ApiService.retryBackoff = const [];
    SharedPreferences.setMockInitialValues({});
    hiveDir = await Directory.systemTemp.createTemp('driver_session_test');
    Hive.init(hiveDir.path);
  });

  tearDownAll(() async {
    await Hive.close();
    try {
      await hiveDir.delete(recursive: true);
    } catch (_) {
      // Windows can hold the box file briefly; the OS temp cleaner gets it.
    }
  });

  // Must run before anything else uses StorageService: it reads the box the way
  // a freshly launched app does, where Hive returns Map<dynamic, dynamic>.
  test('saved profile reads back typed after a cold start', () async {
    final box = await Hive.openBox('go_drop');
    await box.put(AppConfig.userProfileKey, _driverJson());
    await box.close(); // next open reads from disk, as after an app restart

    await StorageService.init();

    final profile = StorageService.getUserProfile();
    expect(profile, isNotNull);
    expect(profile, isA<Map<String, dynamic>>());
    expect(
      profile!['profile_data'],
      isA<Map<String, dynamic>>(),
      reason: 'nested maps must be typed too, not Map<dynamic, dynamic>',
    );
    expect(
      (profile['profile_data'] as Map<String, dynamic>)['driver_info'],
      isA<Map<String, dynamic>>(),
    );
  });

  group('refresh verdicts', () {
    late _FakeAdapter adapter;
    late int rejected;
    late List<String> suspended;

    Future<void> arrange(
      Future<ResponseBody> Function(RequestOptions) respond,
    ) async {
      await ApiService.init();
      adapter = _FakeAdapter(respond);
      ApiService.dioForTesting.httpClientAdapter = adapter;
      rejected = 0;
      suspended = [];
      ApiService.setSessionRejectedCallback(() => rejected++);
      ApiService.setSuspensionCallback(suspended.add);
      await _seedSession();
    }

    tearDown(() async {
      ApiService.setSessionRejectedCallback(null);
      ApiService.setSuspensionCallback(null);
      await _wipeSession();
    });

    test('200 stores both new tokens', () async {
      await arrange(
        (_) async =>
            _json(200, {'success': true, 'access': 'a2', 'refresh': 'r2'}),
      );
      expect(await ApiService.refreshSession(), SessionRefresh.refreshed);
      expect(StorageService.getAuthToken(), 'a2');
      expect(
        StorageService.getRefreshToken(),
        'r2',
        reason: 'the rotated refresh token is what keeps the session sliding',
      );
      expect(rejected, 0);
    });

    for (final code in [400, 401, 403]) {
      test('$code with the app\'s JSON error is a verdict: rejected', () async {
        await arrange(
          (_) async => _json(code, {'success': false, 'message': 'no'}),
        );
        expect(await ApiService.refreshSession(), SessionRefresh.rejected);
        expect(rejected, 1);
      });
    }

    test('403 for a suspended driver surfaces the reason', () async {
      await arrange(
        (_) async => _json(403, {
          'success': false,
          'message':
              'Your account is inactive or suspended. Please contact your school administrator.',
        }),
      );
      expect(await ApiService.refreshSession(), SessionRefresh.rejected);
      expect(suspended, hasLength(1));
      // The app rewrites the backend's wording into its own canonical message.
      expect(suspended.single.toLowerCase(), contains('contact your administrator'));
    });

    test('400 from a proxy (HTML) is not a verdict', () async {
      await arrange((_) async => _html(400, '<html>Bad Request</html>'));
      expect(await ApiService.refreshSession(), SessionRefresh.unavailable);
      expect(rejected, 0);
    });

    test('502 from a proxy is not a verdict', () async {
      await arrange((_) async => _html(502, '<html>Bad Gateway</html>'));
      expect(await ApiService.refreshSession(), SessionRefresh.unavailable);
      expect(rejected, 0);
    });

    test('500 (server fault, e.g. DB down) is not a verdict', () async {
      await arrange((_) async => _json(500, {'success': false}));
      expect(await ApiService.refreshSession(), SessionRefresh.unavailable);
      expect(rejected, 0);
    });

    test('no connection is not a verdict', () async {
      await arrange((o) async => throw _offline(o));
      expect(await ApiService.refreshSession(), SessionRefresh.unavailable);
      expect(rejected, 0);
    });

    test('nothing to refresh with makes no request', () async {
      await arrange((_) async => _json(200, {'access': 'x'}));
      await StorageService.clearAuthTokens();
      expect(await ApiService.refreshSession(), SessionRefresh.unavailable);
      expect(adapter.requests, isEmpty);
    });

    test('concurrent callers share one request and one notification', () async {
      await arrange((_) async {
        await Future<void>.delayed(const Duration(milliseconds: 20));
        return _json(400, {'success': false});
      });
      final results = await Future.wait([
        ApiService.refreshSession(),
        ApiService.refreshSession(),
        ApiService.refreshSession(),
      ]);
      expect(results, everyElement(SessionRefresh.rejected));
      expect(adapter.requests.where(_isRefresh), hasLength(1));
      expect(rejected, 1);
    });
  });

  group('AuthNotifier', () {
    late AuthNotifier notifier;
    late _FakeAdapter adapter;

    Future<void> arrange(
      Future<ResponseBody> Function(RequestOptions) respond, {
      bool withCache = true,
      bool withSession = true,
      bool mustChangePassword = false,
    }) async {
      await ApiService.init();
      adapter = _FakeAdapter(respond);
      ApiService.dioForTesting.httpClientAdapter = adapter;
      await _wipeSession();
      if (withSession) {
        await _seedSession(
          withCache: withCache,
          mustChangePassword: mustChangePassword,
        );
      }
      // Wired exactly as main.dart does. Late-bound: the notifier starts its
      // check inside the constructor, and the callback only fires afterwards.
      ApiService.setSessionRejectedCallback(() => notifier.onSessionRejected());
      notifier = AuthNotifier();
    }

    tearDown(() async {
      // Let any in-flight startup check finish before tearing the notifier down.
      await pumpEventQueue(times: 300);
      ApiService.setSessionRejectedCallback(null);
      notifier.dispose();
      await _wipeSession();
    });

    test('is signed in the instant it is built, before any network call', () async {
      final gate = Completer<ResponseBody>();
      // The request may not have reached the adapter yet when the test releases
      // the gate; without this Dart reports the early error as unhandled.
      gate.future.ignore();
      await arrange((_) => gate.future);
      expect(notifier.state.isAuthenticated, isTrue);
      expect(notifier.state.driver?.email, 'dan@example.com');
      expect(notifier.state.isRestoring, isFalse);
      gate.completeError(
        DioException(
          requestOptions: RequestOptions(path: '/'),
          type: DioExceptionType.connectionError,
        ),
      );
      await pumpEventQueue();
    });

    test('stays signed in when the network is down', () async {
      await arrange((o) async => throw _offline(o));
      await pumpEventQueue(times: 200);
      expect(notifier.state.isAuthenticated, isTrue);
      expect(StorageService.getRefreshToken(), 'old-refresh');
      expect(StorageService.getDriverId(), 7);
    });

    test('stays signed in when the server errors (5xx)', () async {
      await arrange((_) async => _json(500, {'success': false}));
      await pumpEventQueue(times: 200);
      expect(notifier.state.isAuthenticated, isTrue);
      expect(StorageService.getRefreshToken(), 'old-refresh');
    });

    test('stays signed in when the profile 401s but refresh just timed out', () async {
      // Access token expired, so the profile call 401s; the refresh then fails
      // for lack of signal. That is not a verdict on the session.
      await arrange((o) async {
        if (_isRefresh(o)) throw _offline(o);
        return _json(401, {'detail': 'token expired'});
      });
      await pumpEventQueue(times: 200);
      expect(notifier.state.isAuthenticated, isTrue);
      expect(StorageService.getRefreshToken(), 'old-refresh');
    });

    test('signs out, and clears the device, when the server rejects the refresh token', () async {
      await arrange((o) async {
        if (_isRefresh(o)) return _json(400, {'success': false});
        return _json(401, {'detail': 'nope'});
      });
      await pumpEventQueue(times: 300);
      expect(notifier.state.isAuthenticated, isFalse);
      expect(StorageService.getRefreshToken(), isNull);
      expect(StorageService.getAuthToken(), isNull);
      expect(StorageService.getDriverId(), isNull);
    });

    test('a rejected refresh ends the session once, without request pile-up', () async {
      await arrange((o) async {
        if (_isRefresh(o)) return _json(400, {'success': false});
        return _json(401, {'detail': 'nope'});
      });
      await pumpEventQueue(times: 300);
      expect(adapter.requests.where(_isRefresh), hasLength(1));
      // Only the logout call itself; no profile loads piled on a dead session.
      expect(
        adapter.requests.where((o) => !_isRefresh(o)).map((o) => o.path),
        everyElement(contains('/logout')),
      );
    });

    test('a suspended driver is signed out with the reason, not a bare login screen', () async {
      await arrange((o) async {
        if (_isRefresh(o)) {
          return _json(403, {
            'success': false,
            'message':
                'Your account is inactive or suspended. Please contact your school administrator.',
          });
        }
        return _json(401, {'detail': 'nope'});
      });
      ApiService.setSuspensionCallback(
        (message) => notifier.logout(suspensionError: message),
      );
      await pumpEventQueue(times: 300);
      expect(notifier.state.isAuthenticated, isFalse);
      expect(
        notifier.state.error?.toLowerCase(),
        contains('contact your administrator'),
      );
      ApiService.setSuspensionCallback(null);
    });

    test('tokens without a cached profile hold the splash, then settle', () async {
      final gate = Completer<ResponseBody>();
      gate.future.ignore();
      await arrange((_) => gate.future, withCache: false);
      expect(notifier.state.isAuthenticated, isFalse);
      expect(
        notifier.state.isRestoring,
        isTrue,
        reason: 'the splash must wait instead of guessing "logged out"',
      );
      gate.completeError(
        DioException(
          requestOptions: RequestOptions(path: '/'),
          type: DioExceptionType.connectionError,
        ),
      );
      await pumpEventQueue(times: 200);
      expect(notifier.state.isRestoring, isFalse);
      expect(
        StorageService.getRefreshToken(),
        'old-refresh',
        reason: 'being offline must not destroy the stored session',
      );
    });

    test('logout renews a lapsed access token so the server really revokes', () async {
      await arrange((o) async {
        if (_isRefresh(o)) {
          return _json(200, {'success': true, 'access': 'fresh', 'refresh': 'r2'});
        }
        if (o.path.contains('/logout')) return _json(200, {'success': true});
        throw _offline(o); // profile loads etc.
      });
      await pumpEventQueue(times: 300); // let the startup check settle
      adapter.requests.clear();
      await StorageService.saveAuthToken('not-a-jwt'); // lapsed again

      await notifier.logout();

      expect(
        adapter.requests.first.path,
        contains('/refresh-token/'),
        reason: 'the access token is renewed before the logout request',
      );
      final logoutRequest = adapter.requests.firstWhere(
        (o) => o.path.contains('/logout'),
      );
      expect(
        logoutRequest.headers['Authorization'],
        'Bearer fresh',
        reason: 'the server rejects an unauthenticated logout and keeps the session',
      );
      expect((logoutRequest.data as Map)['refresh'], isNotEmpty);
      expect(StorageService.getRefreshToken(), isNull);
      expect(StorageService.getDriverId(), isNull);
    });

    test('no stored session means signed out and not restoring', () async {
      await arrange((o) async => throw _offline(o), withSession: false);
      await pumpEventQueue();
      expect(notifier.state.isAuthenticated, isFalse);
      expect(notifier.state.isRestoring, isFalse);
      expect(adapter.requests, isEmpty);
    });

    test('a pending password change survives a restart', () async {
      await arrange((o) async => throw _offline(o), mustChangePassword: true);
      expect(notifier.state.mustChangePassword, isTrue);
    });

    test('a completed password change is not re-demanded after a restart', () async {
      await arrange((o) async {
        if (o.path.contains(AppConfig.passwordChangeEndpoint)) {
          return _json(200, {'success': true, 'must_change_password': false});
        }
        throw _offline(o);
      }, mustChangePassword: true);
      expect(notifier.state.mustChangePassword, isTrue);

      final ok = await notifier.changePassword(
        currentPassword: 'old',
        newPassword: 'new-pass-1',
        newPasswordConfirm: 'new-pass-1',
      );
      expect(ok, isTrue);
      expect(
        StorageService.getUserProfile()?['must_change_password'],
        isFalse,
        reason: 'the cache seeds the next cold start',
      );
    });
  });
}
