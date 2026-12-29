import 'chat_model.dart';
import 'group_model.dart';

/// One row of the chats list: either a 1-to-1 chat or a group.
class ChatListItem {
  const ChatListItem({
    required this.id,
    required this.isGroup,
    required this.title,
    required this.photoUrl,
    required this.lastMessage,
    required this.lastMessageTime,
    required this.lastMessageSenderId,
    required this.unread,
    this.otherUid = '',
    this.cleared = false,
    this.archived = false,
  });

  final String id;
  final bool isGroup;
  final String title;
  final String photoUrl;
  final String lastMessage;
  final DateTime? lastMessageTime;
  final String lastMessageSenderId;
  final int unread;

  /// Only for 1-to-1 chats: the other person.
  final String otherUid;

  /// The person pressed "Clear chat": the chat stays in the list but is empty.
  final bool cleared;
  final bool archived;

  String get route => isGroup ? '/group/$id' : '/chat/$id';

  factory ChatListItem.fromChat(ChatModel chat, String me) {
    final other = chat.otherUid(me);
    return ChatListItem(
      id: chat.id,
      isGroup: false,
      title: chat.participantNames[other] ?? 'Unknown',
      photoUrl: '',
      lastMessage: chat.lastMessage,
      lastMessageTime: chat.lastMessageTime,
      lastMessageSenderId: chat.lastMessageSenderId,
      unread: chat.unreadCount[me] ?? 0,
      otherUid: other,
      cleared: chat.isClearedFor(me),
      archived: chat.archivedBy.contains(me),
    );
  }

  factory ChatListItem.fromGroup(GroupModel group, String me) {
    return ChatListItem(
      id: group.id,
      isGroup: true,
      title: group.name,
      photoUrl: group.photoUrl,
      lastMessage: group.lastMessage,
      lastMessageTime: group.lastMessageTime,
      lastMessageSenderId: group.lastMessageSenderId,
      unread: group.unreadCount[me] ?? 0,
      cleared: group.isClearedFor(me),
      archived: group.archivedBy.contains(me),
    );
  }
}
