import '../utils/helpers.dart';

class ChatModel {
  const ChatModel({
    required this.id,
    required this.participants,
    required this.participantNames,
    required this.lastMessage,
    required this.lastMessageTime,
    required this.lastMessageSenderId,
    required this.unreadCount,
    required this.isGroup,
    required this.typing,
    required this.clearedAt,
    required this.deletedAt,
    this.archivedBy = const <String>[],
    this.disappearAfter = 0,
  });

  final String id;
  final List<String> participants;
  final Map<String, String> participantNames;
  final String lastMessage;
  final DateTime? lastMessageTime;
  final String lastMessageSenderId;
  final Map<String, int> unreadCount;
  final bool isGroup;
  final Map<String, bool> typing;

  /// Extra field (not in your original design): when each person pressed
  /// "Delete chat". Messages older than this are hidden for that person only.
  final Map<String, DateTime> clearedAt;

  /// When each person pressed "Delete chat" (the chat is hidden from their list
  /// until a newer message arrives). Extra field.
  final Map<String, DateTime> deletedAt;

  /// People who archived this chat (it is hidden from their Chats list).
  final List<String> archivedBy;

  /// Disappearing messages: 0 = off, otherwise the lifetime of new messages in seconds.
  final int disappearAfter;

  factory ChatModel.fromMap(String id, Map<String, dynamic> data) {
    return ChatModel(
      id: id,
      participants: ((data['participants'] ?? <dynamic>[]) as List).map((e) => e.toString()).toList(),
      participantNames: _stringMap(data['participantNames']),
      lastMessage: (data['lastMessage'] ?? '') as String,
      lastMessageTime: timestampToDate(data['lastMessageTime']),
      lastMessageSenderId: (data['lastMessageSenderId'] ?? '') as String,
      unreadCount: _intMap(data['unreadCount']),
      isGroup: (data['isGroup'] ?? false) as bool,
      typing: _boolMap(data['typing']),
      clearedAt: _timeMap(data['clearedAt']),
      deletedAt: _timeMap(data['deletedAt']),
      archivedBy: parseStringList(data['archivedBy']),
      disappearAfter: (data['disappearAfter'] as num?)?.toInt() ?? 0,
    );
  }

  String otherUid(String me) {
    for (final p in participants) {
      if (p != me) return p;
    }
    return me;
  }

  bool isClearedFor(String me) {
    final cleared = clearedAt[me];
    final last = lastMessageTime;
    if (cleared == null || last == null) return false;
    return !last.isAfter(cleared);
  }

  /// "Delete chat" was pressed and nothing new arrived since.
  bool isDeletedFor(String me) {
    final deleted = deletedAt[me];
    final last = lastMessageTime;
    if (deleted == null || last == null) return false;
    return !last.isAfter(deleted);
  }

  static Map<String, String> _stringMap(dynamic v) {
    final out = <String, String>{};
    if (v is Map) {
      v.forEach((key, value) => out[key.toString()] = value.toString());
    }
    return out;
  }

  static Map<String, int> _intMap(dynamic v) {
    final out = <String, int>{};
    if (v is Map) {
      v.forEach((key, value) => out[key.toString()] = value is num ? value.toInt() : 0);
    }
    return out;
  }

  static Map<String, bool> _boolMap(dynamic v) {
    final out = <String, bool>{};
    if (v is Map) {
      v.forEach((key, value) => out[key.toString()] = value == true);
    }
    return out;
  }

  static Map<String, DateTime> _timeMap(dynamic v) {
    final out = <String, DateTime>{};
    if (v is Map) {
      v.forEach((key, value) {
        final d = timestampToDate(value);
        if (d != null) out[key.toString()] = d;
      });
    }
    return out;
  }
}
