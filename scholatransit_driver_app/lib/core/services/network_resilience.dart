import 'dart:async';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:dio/io.dart';

/// Transport hardening shared by every request the app makes through Dio.
///
/// Why this exists: before it, a single dropped socket — a stale keep-alive
/// connection after the phone switched between Wi-Fi and mobile data, a carrier
/// resetting an idle NAT mapping, a momentary radio gap — surfaced straight to
/// the user as "Connection error", on the login screen of all places. A retry a
/// second later almost always succeeds, so the app now does that itself, and
/// when it genuinely can't connect it says *which* server it couldn't reach so
/// a wrong build (localhost / LAN address baked in) is obvious at a glance.
///
/// NOTE: this file is duplicated verbatim in the parent and driver apps (they
/// are separate packages). Keep the two copies identical.

/// Set on a retried request so the interceptor doesn't retry the retry.
const String _kRetrying = 'gd_net_retrying';

/// Set on the final connection failure when the OS reports no network at all.
/// [describeConnectionFailure] reads it to pick the right wording.
const String kOfflineExtra = 'gd_net_offline';

/// Makes the underlying [HttpClient] drop idle pooled sockets quickly.
///
/// dart:io keeps idle connections for 15 s by default and happily reuses one
/// that a mobile carrier has already torn down, which fails the *next* request
/// with a reset. A short idle window means the next call opens a fresh
/// connection instead of gambling on a dead one. Polling loops (live tracking,
/// GPS posts) are more frequent than this, so they keep their warm socket.
void hardenTransport(Dio dio) {
  final adapter = dio.httpClientAdapter;
  if (adapter is IOHttpClientAdapter) {
    adapter.createHttpClient = () {
      final client = HttpClient();
      client.idleTimeout = const Duration(seconds: 5);
      return client;
    };
  }
}

/// True when [e] means "the request never produced an HTTP response because the
/// connection failed or dropped" — as opposed to the server answering with an
/// error, which must never be retried here.
bool isConnectionFailure(DioException e) {
  switch (e.type) {
    case DioExceptionType.connectionError:
    case DioExceptionType.connectionTimeout:
      return true;
    case DioExceptionType.unknown:
      final err = e.error;
      if (err is SocketException || err is TlsException) return true;
      if (err is HttpException) {
        final m = err.message.toLowerCase();
        return m.contains('connection closed') || m.contains('connection reset');
      }
      return false;
    default:
      return false;
  }
}

/// True when the failure happened while *establishing* the connection, so the
/// server cannot have seen — let alone acted on — the request. Only then is it
/// safe to replay a non-idempotent POST.
bool neverReachedServer(DioException e) {
  if (e.type == DioExceptionType.connectionTimeout) return true;
  final err = e.error;
  if (err is SocketException) {
    final m = '${err.message} ${err.osError?.message ?? ''}'.toLowerCase();
    return m.contains('failed host lookup') ||
        m.contains('refused') ||
        m.contains('unreachable') ||
        m.contains('no route to host') ||
        m.contains('network is down') ||
        m.contains('timed out');
  }
  return false;
}

/// POSTs that are safe to replay even if the first attempt might have landed:
/// signing in only issues a new code, and a refresh only extends a session.
bool _isReplaySafePost(String path) =>
    path.contains('/login/') || path.contains('/refresh-token/');

/// Retries requests that failed at the connection level, with a short backoff.
///
/// Register it *first* so connection errors are retried before the other error
/// interceptors (401 refresh, logging) ever see them.
class ConnectionRetryInterceptor extends Interceptor {
  ConnectionRetryInterceptor({
    required this.dio,
    required this.isOffline,
    this.backoff = const [Duration(milliseconds: 600), Duration(milliseconds: 1500)],
  });

  final Dio dio;

  /// Whether the OS currently reports no network. Only used to pick the final
  /// error wording — it is never trusted enough to *skip* a retry, because
  /// connectivity reporting is unreliable behind VPNs and captive portals.
  final Future<bool> Function() isOffline;

  /// Delay before each retry; its length is the number of retries.
  final List<Duration> backoff;

  bool _canReplay(DioException e) {
    final opts = e.requestOptions;
    // A multipart/streamed body is consumed by the first attempt.
    if (opts.data is FormData || opts.data is Stream) return false;
    switch (opts.method.toUpperCase()) {
      case 'GET':
      case 'HEAD':
      case 'OPTIONS':
      case 'PUT':
      case 'DELETE':
        return true;
      default:
        return _isReplaySafePost(opts.path) || neverReachedServer(e);
    }
  }

  @override
  Future<void> onError(DioException err, ErrorInterceptorHandler handler) async {
    if (!isConnectionFailure(err) ||
        err.requestOptions.extra[_kRetrying] == true ||
        !_canReplay(err)) {
      return handler.next(await _flagOffline(err));
    }

    var last = err;
    for (var attempt = 0; attempt < backoff.length; attempt++) {
      // A connect timeout already cost ~20 s: waiting on a black-holed route
      // twice more would feel like a hang, so those get a single extra try.
      if (last.type == DioExceptionType.connectionTimeout && attempt >= 1) break;

      await Future<void>.delayed(backoff[attempt]);
      try {
        final opts = err.requestOptions.copyWith(
          extra: {...err.requestOptions.extra, _kRetrying: true},
        );
        return handler.resolve(await dio.fetch<dynamic>(opts));
      } on DioException catch (e) {
        last = e;
        if (!isConnectionFailure(e)) return handler.next(e);
      }
    }
    return handler.next(await _flagOffline(last));
  }

  Future<DioException> _flagOffline(DioException e) async {
    if (!isConnectionFailure(e)) return e;
    try {
      e.requestOptions.extra[kOfflineExtra] = await isOffline();
    } catch (_) {
      // Connectivity lookup failing must never mask the real error.
    }
    return e;
  }
}

/// "api.godrop.co.ke", or "192.168.100.40:8001" when a port is part of the
/// address — exactly what the user needs to see to spot a wrong-server build.
String _hostLabel(Uri uri) => uri.hasPort && uri.port != 80 && uri.port != 443
    ? '${uri.host}:${uri.port}'
    : uri.host;

/// The text shown to the user when [e] is a connection failure.
String describeConnectionFailure(DioException e) {
  if (e.requestOptions.extra[kOfflineExtra] == true) {
    return 'No internet connection. Turn on Wi-Fi or mobile data and try again.';
  }
  final host = _hostLabel(e.requestOptions.uri);
  if (e.type == DioExceptionType.connectionTimeout ||
      e.type == DioExceptionType.receiveTimeout ||
      e.type == DioExceptionType.sendTimeout ||
      e.type == DioExceptionType.transformTimeout) {
    return 'GoDrop ($host) is taking too long to respond. Please try again.';
  }
  return "Couldn't reach GoDrop ($host). Check your connection and try again.";
}
