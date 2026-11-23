import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_drop/core/services/network_resilience.dart';

/// A dropped connection must be retried quietly, a server's answer must never
/// be, and when the app finally gives up the message must name the server it
/// tried (so a wrong-build/LAN address is obvious) and tell "offline" apart
/// from "server unreachable".

class _Scripted implements HttpClientAdapter {
  _Scripted(this._outcomes);

  /// Each entry is consumed by one attempt: a [DioException]-producing
  /// function, or a status code to answer with.
  final List<Object> _outcomes;
  int attempts = 0;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    final step = _outcomes[attempts < _outcomes.length ? attempts : _outcomes.length - 1];
    attempts++;
    if (step is int) {
      return ResponseBody.fromString(
        jsonEncode({'ok': step < 400, 'message': 'status $step'}),
        step,
        headers: {
          Headers.contentTypeHeader: [Headers.jsonContentType],
        },
      );
    }
    throw (step as DioException Function(RequestOptions))(options);
  }

  @override
  void close({bool force = false}) {}
}

DioException Function(RequestOptions) _socketFail(String message, {int code = 0}) =>
    (o) => DioException(
      requestOptions: o,
      type: DioExceptionType.connectionError,
      error: SocketException(message, osError: OSError(message, code)),
    );

final _reset = _socketFail('Connection reset by peer', code: 104);
final _refused = _socketFail('Connection refused', code: 111);
final _noDns = _socketFail("Failed host lookup: 'api.godrop.co.ke'", code: 7);

DioException _connectTimeout(RequestOptions o) =>
    DioException(requestOptions: o, type: DioExceptionType.connectionTimeout);

Dio _dio(
  _Scripted adapter, {
  bool offline = false,
  String baseUrl = 'https://api.godrop.co.ke/',
}) {
  final dio = Dio(BaseOptions(baseUrl: baseUrl))..httpClientAdapter = adapter;
  dio.interceptors.add(
    ConnectionRetryInterceptor(
      dio: dio,
      isOffline: () async => offline,
      backoff: const [Duration.zero, Duration.zero],
    ),
  );
  return dio;
}

void main() {
  group('retrying', () {
    test('a GET survives two dropped connections', () async {
      final a = _Scripted([_reset, _reset, 200]);
      final res = await _dio(a).get('/api/v1/users/me/');
      expect(res.statusCode, 200);
      expect(a.attempts, 3);
    });

    test('gives up after the configured retries and reports the failure', () async {
      final a = _Scripted([_reset]);
      await expectLater(
        _dio(a).get('/api/v1/users/me/'),
        throwsA(
          isA<DioException>().having((e) => e.type, 'type', DioExceptionType.connectionError),
        ),
      );
      expect(a.attempts, 3, reason: '1 attempt + 2 retries');
    });

    test('login is replayed even after a reset (safe: it only issues a code)', () async {
      final a = _Scripted([_reset, 200]);
      final res = await _dio(a).post('/api/v1/users/login/', data: {'email': 'a@b.c'});
      expect(res.statusCode, 200);
      expect(a.attempts, 2);
    });

    test('a non-idempotent POST is NOT replayed after a mid-flight reset', () async {
      final a = _Scripted([_reset, 200]);
      await expectLater(
        _dio(a).post('/api/v1/tracking/trips/location/', data: {'lat': 1}),
        throwsA(isA<DioException>()),
      );
      expect(a.attempts, 1, reason: 'the server may already have recorded it');
    });

    test('a non-idempotent POST IS replayed when the connect was refused', () async {
      final a = _Scripted([_refused, 200]);
      final res = await _dio(a).post('/api/v1/tracking/trips/location/', data: {'lat': 1});
      expect(res.statusCode, 200);
      expect(a.attempts, 2);
    });

    test('DNS failure counts as "never reached the server"', () async {
      final a = _Scripted([_noDns, 200]);
      final res = await _dio(a).post('/api/v1/students/', data: {'n': 1});
      expect(res.statusCode, 200);
      expect(a.attempts, 2);
    });

    test('multipart uploads are never replayed (the body is consumed)', () async {
      final a = _Scripted([_refused, 200]);
      await expectLater(
        _dio(a).post('/api/v1/checkin/face/', data: FormData.fromMap({'f': 'x'})),
        throwsA(isA<DioException>()),
      );
      expect(a.attempts, 1);
    });

    test("the server's answer is never retried, even a 500", () async {
      for (final status in [400, 401, 429, 500]) {
        final a = _Scripted([status, 200]);
        await expectLater(
          _dio(a).get('/api/v1/users/me/'),
          throwsA(isA<DioException>().having((e) => e.response?.statusCode, 'status', status)),
        );
        expect(a.attempts, 1, reason: 'HTTP $status is an answer, not a dropped connection');
      }
    });

    test('a connect timeout gets one extra try, not two (it already cost ~20 s)', () async {
      final a = _Scripted([_connectTimeout]);
      await expectLater(
        _dio(a).get('/api/v1/users/me/'),
        throwsA(
          isA<DioException>().having((e) => e.type, 'type', DioExceptionType.connectionTimeout),
        ),
      );
      expect(a.attempts, 2);
    });
  });

  group('wording', () {
    Future<DioException> failWith({required bool offline, String? baseUrl}) async {
      try {
        await _dio(_Scripted([_refused]), offline: offline, baseUrl: baseUrl ?? 'https://api.godrop.co.ke/')
            .post('/api/v1/users/login/', data: {});
      } on DioException catch (e) {
        return e;
      }
      fail('expected a DioException');
    }

    test('names the server when it cannot be reached', () async {
      final e = await failWith(offline: false);
      expect(describeConnectionFailure(e), contains('api.godrop.co.ke'));
      expect(describeConnectionFailure(e), isNot(contains('internet')));
    });

    test('shows host:port for a non-standard address (exposes a wrong build)', () async {
      final e = await failWith(offline: false, baseUrl: 'http://192.168.100.40:8001/');
      expect(describeConnectionFailure(e), contains('192.168.100.40:8001'));
    });

    test('says "no internet" only when the OS reports no network', () async {
      final e = await failWith(offline: true);
      expect(describeConnectionFailure(e), startsWith('No internet connection'));
    });

    test('a failing connectivity lookup never masks the real error', () async {
      final a = _Scripted([_refused]);
      final dio = Dio(BaseOptions(baseUrl: 'https://api.godrop.co.ke/'))..httpClientAdapter = a;
      dio.interceptors.add(
        ConnectionRetryInterceptor(
          dio: dio,
          isOffline: () async => throw StateError('no plugin'),
          backoff: const [Duration.zero],
        ),
      );
      await expectLater(
        dio.get('/x'),
        throwsA(isA<DioException>().having((e) => e.type, 'type', DioExceptionType.connectionError)),
      );
    });
  });
}
