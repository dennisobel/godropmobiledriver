import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:go_drop/core/services/chat_navigation.dart';
import 'package:go_drop/core/services/communication_socket.dart';

/// The frames the server pushes on `/ws/communication/` (apps/communication/realtime.py),
/// and the notification-tap routing that opens the right chat.
void main() {
  group('CommunicationEvent.parse', () {
    test('a new message names its chat and carries the message', () {
      final event = CommunicationEvent.parse(jsonEncode({
        'type': 'message_created',
        'payload': {
          'chat': {'id': 12, 'unread_count': 1},
          'message': {'id': 301, 'content': 'Running 5 minutes late'},
        },
      }));
      expect(event, isNotNull);
      expect(event!.type, CommunicationEventType.messageCreated);
      expect(event.chatId, 12);
      expect(event.message!['id'], 301);
    });

    test('chat_updated names the chat', () {
      final event = CommunicationEvent.parse(jsonEncode({
        'type': 'chat_updated',
        'payload': {'id': 7},
      }));
      expect(event!.type, CommunicationEventType.chatUpdated);
      expect(event.chatId, 7);
    });

    test('unread_count carries the new total', () {
      final event = CommunicationEvent.parse(jsonEncode({
        'type': 'unread_count',
        'payload': {'unread_count': 4},
      }));
      expect(event!.type, CommunicationEventType.unreadCount);
      expect(event.unreadCount, 4);
    });

    test('control frames and garbage are ignored, never thrown', () {
      expect(CommunicationEvent.parse(jsonEncode({'type': 'communication.connected'})), isNull);
      expect(CommunicationEvent.parse(jsonEncode({'type': 'pong'})), isNull);
      expect(CommunicationEvent.parse('not json'), isNull);
      expect(CommunicationEvent.parse(jsonEncode([1, 2, 3])), isNull);
      expect(CommunicationEvent.parse(jsonEncode({'type': 'message_created'})), isNull);
      expect(CommunicationEvent.parse(null), isNull);
    });
  });

  group('ChatNavigation.chatIdFrom', () {
    test('reads the chat id from a push payload', () {
      expect(ChatNavigation.chatIdFrom(data: {'type': 'chat_message', 'chat_id': '42'}), 42);
      expect(ChatNavigation.chatIdFrom(data: {'chat_id': 7}), 7);
    });

    test('reads it from a local notification payload', () {
      expect(ChatNavigation.chatIdFrom(payload: 'chat_15'), 15);
    });

    test('anything else is not a chat', () {
      expect(ChatNavigation.chatIdFrom(data: {'trip_id': '9'}), isNull);
      expect(ChatNavigation.chatIdFrom(data: {'chat_id': ''}), isNull);
      expect(ChatNavigation.chatIdFrom(payload: 'trip_9'), isNull);
      expect(ChatNavigation.chatIdFrom(), isNull);
    });
  });
}
