import '../models/conversation_model.dart';
import 'communication_service.dart';
import 'navigation_service.dart';

/// Opens a chat from a notification tap, which only knows the chat's id.
class ChatNavigation {
  /// The chat id carried by a push `data` map (`chat_id`) or a local-notification
  /// payload (`chat_12`); null when the notification isn't about a chat.
  static int? chatIdFrom({Map<String, dynamic>? data, String? payload}) {
    final fromData = data?['chat_id'];
    if (fromData != null && fromData.toString().isNotEmpty) {
      return int.tryParse(fromData.toString());
    }
    if (payload != null && payload.startsWith('chat_')) {
      return int.tryParse(payload.substring(5));
    }
    return null;
  }

  /// Loads the chat and opens it on top of the current screen. Falls back to the chat list.
  static Future<bool> openChat(int chatId) async {
    final response = await CommunicationService.getChatDetails(chatId: chatId);
    var data = response.data;
    if (!response.success || data is! Map<String, dynamic>) {
      NavigationService.go('/conversations');
      return false;
    }
    if (data['data'] is Map<String, dynamic>) {
      data = data['data'] as Map<String, dynamic>;
    }
    final conversation = Conversation.fromJson(data);
    NavigationService.push(
      '/conversations/chat/$chatId',
      extra: {'conversation': conversation},
    );
    return true;
  }
}
