import '../utils/helpers.dart';

class GroupModel {
  const GroupModel({
    required this.id,
    required this.name,
    required this.photoUrl,
    required this.members,
    required this.admins,
    required this.createdBy,
    required this.createdAt,
    required this.lastMessage,
    required this.lastMessageTime,
    required this.lastMessageSenderId,
    required this.unreadCount,
    required this.clearedAt,
    required this.deletedAt,
    this.archivedBy = const <String>[],
    this.disappearAfter = 0,
    this.inviteCode = '',
    this.permissions = const <String, String>{},
  });

  final String id;
  final String name;
  final String photoUrl;
  final List<String> members;
  final List<String> admins;
  final String createdBy;
  final DateTime? createdAt;

  // Extra fields (not in your original design) so groups can show in the chats list:
  final String lastMessage;
  final DateTime? lastMessageTime;
  final String lastMessageSenderId;
  final Map<String, int> unreadCount;
  final Map<String, DateTime> clearedAt;
  final Map<String, DateTime> deletedAt;
  final List<String> archivedBy;
  final int disappearAfter;

  /// The current invite code (admins can share it). Empty = invite link is off.
  final String inviteCode;

  /// Who may do what: {addMembers: admins|all, editInfo: admins|all, sendMessages: all|admins}
  final Map<String, String> permissions;

  factory GroupModel.fromMap(String id, Map<String, dynamic> data) {
    return GroupModel(
      id: id,
      name: (data['name'] ?? '') as String,
      photoUrl: (data['photoUrl'] ?? '') as String,
      members: parseStringList(data['members']),
      admins: parseStringList(data['admins']),
      createdBy: (data['createdBy'] ?? '') as String,
      createdAt: timestampToDate(data['createdAt']),
      lastMessage: (data['lastMessage'] ?? '') as String,
      lastMessageTime: timestampToDate(data['lastMessageTime']),
      lastMessageSenderId: (data['lastMessageSenderId'] ?? '') as String,
      unreadCount: parseIntMap(data['unreadCount']),
      clearedAt: parseTimeMap(data['clearedAt']),
      deletedAt: parseTimeMap(data['deletedAt']),
      archivedBy: parseStringList(data['archivedBy']),
      disappearAfter: (data['disappearAfter'] as num?)?.toInt() ?? 0,
      inviteCode: (data['inviteCode'] ?? '') as String,
      permissions: _permissions(data['permissions']),
    );
  }

  bool isAdmin(String uid) => admins.contains(uid);

  String get addMembersPolicy => permissions['addMembers'] ?? 'admins';
  String get editInfoPolicy => permissions['editInfo'] ?? 'admins';
  String get sendPolicy => permissions['sendMessages'] ?? 'all';

  bool canAddMembers(String uid) => isAdmin(uid) || addMembersPolicy == 'all';
  bool canEditInfo(String uid) => isAdmin(uid) || editInfoPolicy == 'all';
  bool canSend(String uid) => isAdmin(uid) || sendPolicy == 'all';

  static Map<String, String> _permissions(dynamic v) {
    final out = <String, String>{};
    if (v is Map) {
      v.forEach((key, value) => out[key.toString()] = value.toString());
    }
    return out;
  }

  bool isDeletedFor(String me) {
    final deleted = deletedAt[me];
    final last = lastMessageTime;
    if (deleted == null) return false;
    if (last == null) return true;
    return !last.isAfter(deleted);
  }

  bool isClearedFor(String me) {
    final cleared = clearedAt[me];
    final last = lastMessageTime;
    if (cleared == null || last == null) return false;
    return !last.isAfter(cleared);
  }
}
