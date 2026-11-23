import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:web_socket_channel/status.dart' as ws_status;
import 'package:web_socket_channel/web_socket_channel.dart';

import '../config/app_config.dart';
import 'storage_service.dart';

enum CommunicationEventType { messageCreated, chatUpdated, unreadCount }

/// Something changed in this user's chats. Carries just enough to decide what to refresh.
class CommunicationEvent {
  const CommunicationEvent({
    required this.type,
    this.chatId,
    this.unreadCount,
    this.message,
  });

  final CommunicationEventType type;
  final int? chatId;

  /// New total unread count (`unreadCount` events).
  final int? unreadCount;

  /// The new message as the server sent it (`messageCreated` events).
  final Map<String, dynamic>? message;

  /// Parses one socket frame; null for control frames and anything unrecognised.
  /// Static so the payload contract can be tested without a socket.
  static CommunicationEvent? parse(dynamic raw) {
    try {
      final decoded = raw is String ? jsonDecode(raw) : raw;
      if (decoded is! Map) return null;
      final payload = decoded['payload'];
      switch (decoded['type']) {
        case 'message_created':
          if (payload is! Map) return null;
          final chat = payload['chat'];
          final message = payload['message'];
          return CommunicationEvent(
            type: CommunicationEventType.messageCreated,
            chatId: chat is Map ? (chat['id'] as num?)?.toInt() : null,
            message: message is Map ? Map<String, dynamic>.from(message) : null,
          );
        case 'chat_updated':
          if (payload is! Map) return null;
          return CommunicationEvent(
            type: CommunicationEventType.chatUpdated,
            chatId: (payload['id'] as num?)?.toInt(),
          );
        case 'unread_count':
          if (payload is! Map) return null;
          return CommunicationEvent(
            type: CommunicationEventType.unreadCount,
            unreadCount: (payload['unread_count'] as num?)?.toInt() ?? 0,
          );
      }
    } catch (_) {}
    return null;
  }
}

/// App-wide live feed for chat (`/ws/communication/`): the server pushes an event the moment a
/// message arrives, so the app doesn't have to ask every few seconds.
///
/// The socket is a "something changed" signal. Listeners refresh over REST, so the data they
/// show is always in the REST shape, and a missed event is only ever a delay: a slow poll
/// stays on as a safety net, and runs at the old pace whenever the socket is down.
class CommunicationSocket {
  CommunicationSocket._();

  static final CommunicationSocket instance = CommunicationSocket._();

  static const _pingEvery = Duration(seconds: 25);
  // Proxies close idle sockets (Cloudflare after ~100s); a pong every 25s keeps it open, and a
  // socket that has heard nothing for this long is more likely half-open than quiet.
  static const _silenceTimeout = Duration(seconds: 70);
  static const _baseDelay = Duration(seconds: 2);
  static const _maxDelay = Duration(seconds: 60);

  final StreamController<CommunicationEvent> _events = StreamController.broadcast();
  final StreamController<bool> _liveChanges = StreamController.broadcast();

  WebSocketChannel? _channel;
  StreamSubscription? _subscription;
  Timer? _reconnectTimer;
  Timer? _pingTimer;
  Timer? _silenceTimer;
  int _attempt = 0;
  bool _wanted = false;
  bool _live = false;
  bool _connecting = false;

  Stream<CommunicationEvent> get events => _events.stream;

  /// Emits true/false as the connection comes up or goes down.
  Stream<bool> get liveChanges => _liveChanges.stream;

  bool get isLive => _live;

  /// Start (or resume) the feed. Safe to call repeatedly, e.g. on every app resume.
  void start() {
    _wanted = true;
    if (!_live && !_connecting) unawaited(_connect());
  }

  /// Stop the feed, e.g. on logout.
  void stop() {
    _wanted = false;
    _attempt = 0;
    _teardown();
    _setLive(false);
  }

  String _origin() {
    var base = AppConfig.baseUrl.trim();
    if (base.endsWith('/')) base = base.substring(0, base.length - 1);
    if (base.startsWith('https://')) return 'wss://${base.substring(8)}';
    if (base.startsWith('http://')) return 'ws://${base.substring(7)}';
    return 'ws://$base';
  }

  Future<void> _connect() async {
    if (!_wanted || _connecting || _live) return;
    final token = StorageService.getAuthToken();
    if (token == null || token.isEmpty) {
      _scheduleReconnect(); // signed out, or auth still restoring
      return;
    }
    _connecting = true;
    _reconnectTimer?.cancel();
    try {
      final channel = WebSocketChannel.connect(
        Uri.parse('${_origin()}/ws/communication/?token=${Uri.encodeComponent(token)}'),
      );
      _channel = channel;
      // `ready` throws when the server rejects the handshake (expired token) or the network is down.
      await channel.ready;
      if (!_wanted) {
        await channel.sink.close(ws_status.goingAway);
        return;
      }
      _attempt = 0;
      _setLive(true);
      _armTimers();
      _subscription = channel.stream.listen(
        _onFrame,
        onError: (_) => _onDown(),
        onDone: _onDown,
        cancelOnError: true,
      );
    } catch (_) {
      _channel = null;
      _onDown();
    } finally {
      _connecting = false;
    }
  }

  void _onFrame(dynamic raw) {
    _armSilenceTimer();
    final event = CommunicationEvent.parse(raw);
    if (event != null && !_events.isClosed) _events.add(event);
  }

  void _onDown() {
    _teardown();
    _setLive(false);
    if (_wanted) _scheduleReconnect();
  }

  void _teardown() {
    _pingTimer?.cancel();
    _silenceTimer?.cancel();
    _reconnectTimer?.cancel();
    _pingTimer = _silenceTimer = _reconnectTimer = null;
    _subscription?.cancel();
    _subscription = null;
    final channel = _channel;
    _channel = null;
    try {
      channel?.sink.close(ws_status.goingAway);
    } catch (_) {}
  }

  void _scheduleReconnect() {
    _reconnectTimer?.cancel();
    final backoff = _baseDelay * math.pow(2, math.min(_attempt, 5)).toInt();
    final delay = backoff > _maxDelay ? _maxDelay : backoff;
    _attempt++;
    _reconnectTimer = Timer(delay + Duration(milliseconds: math.Random().nextInt(1000)), () {
      unawaited(_connect());
    });
  }

  void _armTimers() {
    _pingTimer?.cancel();
    _pingTimer = Timer.periodic(_pingEvery, (_) {
      try {
        _channel?.sink.add('{"type":"ping"}');
      } catch (_) {
        _onDown();
      }
    });
    _armSilenceTimer();
  }

  void _armSilenceTimer() {
    _silenceTimer?.cancel();
    _silenceTimer = Timer(_silenceTimeout, _onDown);
  }

  void _setLive(bool value) {
    if (_live == value) return;
    _live = value;
    if (!_liveChanges.isClosed) _liveChanges.add(value);
  }
}
