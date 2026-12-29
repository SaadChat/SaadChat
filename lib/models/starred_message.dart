import '../utils/helpers.dart';

/// A message I starred (a private copy of the important bits, only I can read it).
class StarredMessage {
  const StarredMessage({
    required this.id,
    required this.chatId,
    required this.isGroup,
    required this.chatTitle,
    required this.senderName,
    required this.type,
    required this.text,
    required this.messageTime,
  });

  final String id; // the message id
  final String chatId;
  final bool isGroup;
  final String chatTitle;
  final String senderName;
  final String type;
  final String text;
  final DateTime? messageTime;

  String get preview => messagePreviewText(type: type, text: text);

  factory StarredMessage.fromMap(String id, Map<String, dynamic> data) {
    return StarredMessage(
      id: id,
      chatId: (data['chatId'] ?? '') as String,
      isGroup: (data['isGroup'] ?? false) as bool,
      chatTitle: (data['chatTitle'] ?? '') as String,
      senderName: (data['senderName'] ?? '') as String,
      type: (data['type'] ?? 'text') as String,
      text: (data['text'] ?? '') as String,
      messageTime: timestampToDate(data['messageTime']),
    );
  }
}
