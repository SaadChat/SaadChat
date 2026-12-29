import 'dart:math';

import 'package:cloud_firestore/cloud_firestore.dart';

import '../models/app_user.dart';
import '../models/call_model.dart';
import '../models/chat_model.dart';
import '../models/group_model.dart';
import '../models/login_request.dart';
import '../models/message_model.dart';
import '../models/starred_message.dart';
import '../models/status_model.dart';
import '../utils/helpers.dart';

class UsernameTakenException implements Exception {
  UsernameTakenException(this.username);

  final String username;

  @override
  String toString() => '@$username is already taken.';
}

/// Every talk to Firestore (the database) goes through this class.
class FirestoreService {
  FirestoreService(this._db);

  final FirebaseFirestore _db;

  CollectionReference<Map<String, dynamic>> get _users => _db.collection('users');
  CollectionReference<Map<String, dynamic>> get _chats => _db.collection('chats');
  CollectionReference<Map<String, dynamic>> get _groups => _db.collection('groups');
  CollectionReference<Map<String, dynamic>> get _calls => _db.collection('calls');
  CollectionReference<Map<String, dynamic>> get _usernames => _db.collection('usernames');
  CollectionReference<Map<String, dynamic>> get _statuses => _db.collection('statuses');

  /// Chats and groups work the same way, they just live in different collections.
  CollectionReference<Map<String, dynamic>> _container(bool isGroup) => isGroup ? _groups : _chats;

  CollectionReference<Map<String, dynamic>> _messages(String id, {bool isGroup = false}) =>
      _container(isGroup).doc(id).collection('messages');

  // ---------------------------------------------------------------- USERS

  Stream<AppUser?> userStream(String uid) {
    return _users.doc(uid).snapshots().map((doc) {
      final data = doc.data();
      if (!doc.exists || data == null) return null;
      return AppUser.fromMap(doc.id, data);
    });
  }

  Future<AppUser?> getUser(String uid) async {
    final doc = await _users.doc(uid).get();
    final data = doc.data();
    if (!doc.exists || data == null) return null;
    return AppUser.fromMap(doc.id, data);
  }

  /// Saves the profile. The first time, it also reserves the @username in one
  /// safe step (a transaction), so two people can never get the same username.
  /// The username is PERMANENT: once a profile has one, it is never changed here.
  /// Throws [UsernameTakenException] if somebody else already has it.
  Future<void> saveProfile({
    required String uid,
    required String name,
    required String username,
    required String email,
    required String photoUrl,
    required String about,
    String sessionId = '',
  }) async {
    final userRef = _users.doc(uid);
    final nameRef = _usernames.doc(username);
    await _db.runTransaction((tx) async {
      final nameSnap = await tx.get(nameRef);
      final userSnap = await tx.get(userRef);
      final existingUsername = ((userSnap.data() ?? <String, dynamic>{})['username'] ?? '') as String;

      if (existingUsername.isEmpty) {
        // First time: claim the username.
        if (nameSnap.exists && nameSnap.data()?['uid'] != uid) {
          throw UsernameTakenException(username);
        }
        if (!nameSnap.exists) tx.set(nameRef, {'uid': uid});
      }

      final common = <String, Object?>{
        'name': name,
        'email': email,
        'photoUrl': photoUrl,
        'about': about,
        'isOnline': true,
        'lastSeen': FieldValue.serverTimestamp(),
        // One-device-only login: this device now owns the account.
        if (sessionId.isNotEmpty) 'activeSessionId': sessionId,
      };
      if (userSnap.exists) {
        // Never touch the username of an existing profile (it is locked).
        tx.update(userRef, {...common, if (existingUsername.isEmpty) 'username': username});
      } else {
        tx.set(userRef, {
          ...common,
          'username': username,
          'fcmToken': '',
          'createdAt': FieldValue.serverTimestamp(),
        });
      }
    });
  }

  Future<bool> isUsernameAvailable(String username, String myUid) async {
    final doc = await _usernames.doc(username).get();
    if (!doc.exists) return true;
    return doc.data()?['uid'] == myUid;
  }

  Future<AppUser?> findUserByUsername(String username) async {
    final snap = await _users.where('username', isEqualTo: username.toLowerCase()).limit(1).get();
    if (snap.docs.isEmpty) return null;
    final d = snap.docs.first;
    return AppUser.fromMap(d.id, d.data());
  }

  Future<void> updateUser(String uid, Map<String, Object?> data) {
    return _users.doc(uid).update(data);
  }

  Future<void> setOnline(String uid, bool online) {
    return _users.doc(uid).update({
      'isOnline': online,
      'lastSeen': FieldValue.serverTimestamp(),
    });
  }

  Future<void> saveFcmToken(String uid, String token) {
    return _users.doc(uid).update({'fcmToken': token});
  }

  // ---------------------------------------------------------------- CHATS

  Stream<List<ChatModel>> myChatsStream(String uid) {
    // No orderBy here on purpose: that would need a manual Firestore index.
    // The screen sorts the list itself.
    return _chats.where('participants', arrayContains: uid).snapshots().map(
          (snap) => snap.docs.map((d) => ChatModel.fromMap(d.id, d.data())).toList(),
        );
  }

  Stream<ChatModel?> chatStream(String chatId) {
    return _chats.doc(chatId).snapshots().map((doc) {
      final data = doc.data();
      if (!doc.exists || data == null) return null;
      return ChatModel.fromMap(doc.id, data);
    });
  }

  /// Opens the chat between two people, creating it if it does not exist yet.
  Future<String> getOrCreateChat({
    required String myUid,
    required String myName,
    required String otherUid,
    required String otherName,
  }) async {
    final chatId = chatIdFor(myUid, otherUid);
    final ref = _chats.doc(chatId);
    await _db.runTransaction((tx) async {
      final snap = await tx.get(ref);
      if (!snap.exists) {
        tx.set(ref, {
          'participants': [myUid, otherUid],
          'participantNames': {myUid: myName, otherUid: otherName},
          'lastMessage': '',
          'lastMessageTime': null,
          'lastMessageSenderId': '',
          'unreadCount': {myUid: 0, otherUid: 0},
          'isGroup': false,
          'typing': {myUid: false, otherUid: false},
          'clearedAt': <String, dynamic>{},
        });
      }
    });
    return chatId;
  }

  /// "Clear chat": deletes all messages of this chat FOR ME. The chat itself stays
  /// in my list (empty). Works for groups too. Other people keep their copy.
  Future<void> clearChat(String id, String me, {bool isGroup = false}) {
    return _container(isGroup).doc(id).update({
      'clearedAt.$me': FieldValue.serverTimestamp(),
      'unreadCount.$me': 0,
    });
  }

  /// "Delete chat": removes the whole chat from my list (and its old messages).
  /// If somebody writes again, the chat comes back with only the new messages.
  Future<void> deleteChat(String id, String me, {bool isGroup = false}) {
    return _container(isGroup).doc(id).update({
      'clearedAt.$me': FieldValue.serverTimestamp(),
      'deletedAt.$me': FieldValue.serverTimestamp(),
      'unreadCount.$me': 0,
    });
  }

  /// Disappearing messages: 0 = off, otherwise seconds (24 hours, 7 days, 90 days).
  Future<void> setDisappearing(String id, int seconds, {bool isGroup = false}) {
    return _container(isGroup).doc(id).update({'disappearAfter': seconds});
  }

  /// Clean-up: delete MY messages whose time is over (the rules allow this only after the time).
  Future<void> deleteExpiredOwn(String id, String me, {bool isGroup = false}) async {
    final snap = await _messages(id, isGroup: isGroup).where('senderId', isEqualTo: me).limit(300).get();
    for (final d in snap.docs) {
      if (MessageModel.fromDoc(d).isDisappeared) {
        try {
          await d.reference.delete();
        } catch (_) {}
      }
    }
  }

  /// A new message id, made before sending (a live location needs it to keep updating the message).
  String newMessageId(String id, {bool isGroup = false}) => _messages(id, isGroup: isGroup).doc().id;

  /// One message, live (the location screen follows a live location with this).
  Stream<MessageModel?> messageStream(String id, String messageId, {bool isGroup = false}) {
    return _messages(id, isGroup: isGroup).doc(messageId).snapshots().map((d) => d.exists ? MessageModel.fromDoc(d) : null);
  }

  /// Live location: the sender's phone writes the new place (or the sealed place) here.
  Future<void> updateLiveLocation(String id, String messageId, Map<String, Object?> data, {bool isGroup = false}) {
    return _messages(id, isGroup: isGroup).doc(messageId).update({...data, 'updatedAt': FieldValue.serverTimestamp()});
  }

  /// Groups: "my phone received the newest messages" (two grey ticks once every member did).
  Future<void> markGroupDelivered(String groupId, String me, int unread) async {
    final snap = await _messages(groupId, isGroup: true)
        .orderBy('timestamp', descending: true)
        .limit(unread.clamp(1, 50))
        .get();
    final batch = _db.batch();
    var count = 0;
    for (final d in snap.docs) {
      final data = d.data();
      final delivered = parseStringList(data['deliveredTo']);
      if (data['senderId'] != me && !delivered.contains(me)) {
        batch.update(d.reference, {'deliveredTo': FieldValue.arrayUnion([me])});
        count++;
      }
    }
    if (count > 0) await batch.commit();
  }

  Future<void> setArchived(String id, String me, bool archived, {bool isGroup = false}) {
    return _container(isGroup).doc(id).update({
      'archivedBy': archived ? FieldValue.arrayUnion([me]) : FieldValue.arrayRemove([me]),
    });
  }

  Future<void> setTyping(String chatId, String me, bool typing) {
    return _chats.doc(chatId).update({'typing.$me': typing});
  }

  Future<void> clearUnread(String id, String me, {bool isGroup = false}) {
    return _container(isGroup).doc(id).update({'unreadCount.$me': 0});
  }

  // ------------------------------------------------------------- MESSAGES

  Query<Map<String, dynamic>> _messageQuery(String id, DateTime? clearedAt, bool isGroup) {
    Query<Map<String, dynamic>> q = _messages(id, isGroup: isGroup);
    if (clearedAt != null) {
      q = q.where('timestamp', isGreaterThan: Timestamp.fromDate(clearedAt));
    }
    return q.orderBy('timestamp', descending: true);
  }

  /// Live stream of the newest [limit] messages (newest first).
  Stream<List<MessageModel>> messagesStream(
    String id, {
    DateTime? clearedAt,
    int limit = 50,
    bool isGroup = false,
  }) {
    return _messageQuery(id, clearedAt, isGroup).limit(limit).snapshots().map(
          (snap) => snap.docs.map(MessageModel.fromDoc).toList(),
        );
  }

  /// One page of older messages, starting after [last].
  Future<List<MessageModel>> olderMessages(
    String id,
    MessageModel last, {
    DateTime? clearedAt,
    int limit = 50,
    bool isGroup = false,
  }) async {
    final lastDoc = last.doc;
    if (lastDoc == null) return [];
    final snap = await _messageQuery(id, clearedAt, isGroup).startAfterDocument(lastDoc).limit(limit).get();
    return snap.docs.map(MessageModel.fromDoc).toList();
  }

  Future<void> sendMessage({
    required String chatId,
    required String me,
    required String otherUid,
    required String type,
    required String preview,
    String text = '',
    String imageUrl = '',
    int ttl = 0,
    String? messageId,
    Map<String, Object?> extra = const <String, Object?>{},
  }) {
    final chatRef = _chats.doc(chatId);
    final msgRef = chatRef.collection('messages').doc(messageId);
    final batch = _db.batch();
    batch.set(msgRef, {
      'senderId': me,
      'text': text,
      'type': type,
      'imageUrl': imageUrl,
      'timestamp': FieldValue.serverTimestamp(),
      'status': 'sent',
      'deletedForEveryone': false,
      'deletedFor': <String>[],
      'ttl': ttl,
      ...extra,
    });
    batch.update(chatRef, {
      'lastMessage': preview,
      'lastMessageTime': FieldValue.serverTimestamp(),
      'lastMessageSenderId': me,
      'unreadCount.$otherUid': FieldValue.increment(1),
      'unreadCount.$me': 0,
      'typing.$me': false,
    });
    return batch.commit();
  }

  /// Blue ticks: marks the other person's messages as read.
  Future<void> markMessagesRead(String chatId, String me, List<MessageModel> messages) async {
    final batch = _db.batch();
    var count = 0;
    for (final m in messages) {
      if (m.senderId != me && m.status != 'read' && count < 400) {
        batch.update(_messages(chatId).doc(m.id), {'status': 'read'});
        count++;
      }
    }
    batch.update(_chats.doc(chatId), {'unreadCount.$me': 0});
    await batch.commit();
  }

  /// Two grey ticks: my phone received the other person's new messages.
  Future<void> markDelivered(String chatId, String me) async {
    final snap = await _messages(chatId).where('status', isEqualTo: 'sent').limit(200).get();
    final batch = _db.batch();
    var count = 0;
    for (final d in snap.docs) {
      if (d.data()['senderId'] != me) {
        batch.update(d.reference, {'status': 'delivered'});
        count++;
      }
    }
    if (count > 0) await batch.commit();
  }

  /// Edit the text of my own message (allowed for 15 minutes; the rules check it too).
  Future<void> editMessage(
    String id,
    MessageModel message,
    String newText,
    DateTime? lastMessageTime, {
    bool isGroup = false,
    String senderName = '',
  }) {
    final batch = _db.batch();
    batch.update(_messages(id, isGroup: isGroup).doc(message.id), {'text': newText, 'edited': true});
    if (lastMessageTime != null && message.timestamp != null && lastMessageTime == message.timestamp) {
      batch.update(_container(isGroup).doc(id), {
        'lastMessage': isGroup && senderName.isNotEmpty ? '$senderName: $newText' : newText,
      });
    }
    return batch.commit();
  }

  /// One emoji per person: [emoji] null removes mine.
  Future<void> setReaction(String id, String messageId, String me, String? emoji, {bool isGroup = false}) {
    return _messages(id, isGroup: isGroup).doc(messageId).update({
      'reactions.$me': emoji ?? FieldValue.delete(),
    });
  }

  /// View once: the receiver opened it. The link is wiped from the database, so it cannot be
  /// opened a second time.
  Future<void> markViewOnceOpened(String chatId, String messageId) {
    return _messages(chatId).doc(messageId).update({'opened': true, 'imageUrl': '', 'audioUrl': '', 'videoUrl': ''});
  }

  Future<void> deleteForMe(String id, String messageId, String me, {bool isGroup = false}) {
    return _messages(id, isGroup: isGroup).doc(messageId).update({
      'deletedFor': FieldValue.arrayUnion([me]),
    });
  }

  Future<void> deleteForEveryone(
    String id,
    MessageModel message,
    DateTime? lastMessageTime, {
    bool isGroup = false,
  }) {
    final batch = _db.batch();
    batch.update(_messages(id, isGroup: isGroup).doc(message.id), {
      'deletedForEveryone': true,
      'text': '',
      'imageUrl': '',
      if (message.isAudio) 'audioUrl': '',
      if (message.isVideo) 'videoUrl': '',
      if (message.isDocument) 'fileUrl': '',
      if (message.isLocation) 'lat': FieldValue.delete(),
      if (message.isLocation) 'lng': FieldValue.delete(),
      if (message.isLocation) 'locEnc': '',
      if (message.isLocation) 'liveEnded': true,
    });
    // If this was the last message, do not leave its text in the chats list.
    if (lastMessageTime != null && message.timestamp != null && lastMessageTime == message.timestamp) {
      batch.update(_container(isGroup).doc(id), {'lastMessage': 'This message was deleted'});
    }
    return batch.commit();
  }

  // ---------------------------------------------------------------- GROUPS

  Stream<List<GroupModel>> myGroupsStream(String uid) {
    return _groups.where('members', arrayContains: uid).snapshots().map(
          (snap) => snap.docs.map((d) => GroupModel.fromMap(d.id, d.data())).toList(),
        );
  }

  Stream<GroupModel?> groupStream(String groupId) {
    return _groups.doc(groupId).snapshots().map((doc) {
      final data = doc.data();
      if (!doc.exists || data == null) return null;
      return GroupModel.fromMap(doc.id, data);
    });
  }

  Future<String> createGroup({
    required String creatorId,
    required String name,
    required String photoUrl,
    required List<String> otherMemberIds,
  }) async {
    final ref = _groups.doc();
    final members = <String>[creatorId, ...otherMemberIds.where((id) => id != creatorId)];
    await ref.set({
      'name': name,
      'photoUrl': photoUrl,
      'members': members,
      'admins': [creatorId],
      'createdBy': creatorId,
      'createdAt': FieldValue.serverTimestamp(),
      'lastMessage': '',
      'lastMessageTime': null,
      'lastMessageSenderId': '',
      'unreadCount': {for (final m in members) m: 0},
      'clearedAt': <String, dynamic>{},
    });
    return ref.id;
  }

  Future<void> addGroupMembers(String groupId, List<String> uids) {
    return _groups.doc(groupId).update({
      'members': FieldValue.arrayUnion(uids),
      for (final uid in uids) 'unreadCount.$uid': 0,
    });
  }

  /// Admin removes someone.
  Future<void> removeGroupMember(String groupId, String uid) {
    return _groups.doc(groupId).update({
      'members': FieldValue.arrayRemove([uid]),
      'admins': FieldValue.arrayRemove([uid]),
    });
  }

  /// I leave the group. If I was the only admin, the next member becomes admin.
  Future<void> leaveGroup(GroupModel group, String me) {
    final newMembers = group.members.where((m) => m != me).toList();
    var newAdmins = group.admins.where((a) => a != me).toList();
    if (newAdmins.isEmpty && newMembers.isNotEmpty) {
      newAdmins = [newMembers.first];
    }
    final data = <String, Object?>{'members': newMembers};
    if (group.admins.contains(me)) {
      data['admins'] = newAdmins;
    }
    return _groups.doc(group.id).update(data);
  }

  // ------------------------------------------------------------ INVITE LINKS

  static const String _inviteAlphabet = 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789';

  /// A new invite code (the old one stops working). Only admins can do this (rules).
  Future<String> createGroupInvite(String groupId, String me, {String oldCode = ''}) async {
    final random = Random.secure();
    final code = List<String>.generate(10, (_) => _inviteAlphabet[random.nextInt(_inviteAlphabet.length)]).join();
    final batch = _db.batch();
    batch.set(_db.collection('groupInvites').doc(code), {
      'groupId': groupId,
      'createdBy': me,
      'enabled': true,
      'createdAt': FieldValue.serverTimestamp(),
    });
    if (oldCode.isNotEmpty) batch.update(_db.collection('groupInvites').doc(oldCode), {'enabled': false});
    batch.update(_groups.doc(groupId), {'inviteCode': code});
    await batch.commit();
    return code;
  }

  /// Switches the invite link off.
  Future<void> revokeGroupInvite(String groupId, String code) {
    final batch = _db.batch();
    batch.update(_db.collection('groupInvites').doc(code), {'enabled': false});
    batch.update(_groups.doc(groupId), {'inviteCode': ''});
    return batch.commit();
  }

  Future<void> makeAdmin(String groupId, String uid) {
    return _groups.doc(groupId).update({'admins': FieldValue.arrayUnion([uid])});
  }

  Future<void> dismissAdmin(String groupId, String uid) {
    return _groups.doc(groupId).update({'admins': FieldValue.arrayRemove([uid])});
  }

  /// {addMembers: admins|all, editInfo: admins|all, sendMessages: all|admins}
  Future<void> setGroupPermissions(String groupId, Map<String, String> permissions) {
    return _groups.doc(groupId).update({'permissions': permissions});
  }

  Future<void> updateGroupInfo(String groupId, {required String name, String? photoUrl}) {
    final data = <String, Object?>{'name': name};
    if (photoUrl != null) data['photoUrl'] = photoUrl;
    return _groups.doc(groupId).update(data);
  }

  Future<void> sendGroupMessage({
    required String groupId,
    required String me,
    required String myName,
    required List<String> memberIds,
    required String type,
    required String preview,
    String text = '',
    String imageUrl = '',
    int ttl = 0,
    String? messageId,
    Map<String, Object?> extra = const <String, Object?>{},
  }) {
    final groupRef = _groups.doc(groupId);
    final msgRef = groupRef.collection('messages').doc(messageId);
    final batch = _db.batch();
    batch.set(msgRef, {
      'senderId': me,
      'senderName': myName,
      'text': text,
      'type': type,
      'imageUrl': imageUrl,
      'timestamp': FieldValue.serverTimestamp(),
      'status': 'sent',
      'deletedForEveryone': false,
      'deletedFor': <String>[],
      'readBy': <String>[],
      'ttl': ttl,
      ...extra,
    });
    batch.update(groupRef, {
      'lastMessage': '$myName: $preview',
      'lastMessageTime': FieldValue.serverTimestamp(),
      'lastMessageSenderId': me,
      for (final m in memberIds)
        if (m != me) 'unreadCount.$m': FieldValue.increment(1),
      'unreadCount.$me': 0,
    });
    return batch.commit();
  }

  /// "Read by 3": adds me to the readBy list of every message I have now seen.
  Future<void> markGroupMessagesRead(String groupId, String me, List<MessageModel> messages) async {
    final batch = _db.batch();
    var count = 0;
    for (final m in messages) {
      if (m.senderId != me && !m.readBy.contains(me) && count < 400) {
        batch.update(_messages(groupId, isGroup: true).doc(m.id), {
          'readBy': FieldValue.arrayUnion([me]),
        });
        count++;
      }
    }
    batch.update(_groups.doc(groupId), {'unreadCount.$me': 0});
    await batch.commit();
  }

  // --------------------------------------------------------- ONE-DEVICE LOGIN

  /// This device takes over the account. The OTHER device notices that the
  /// session id changed and signs itself out. Does nothing if the profile does
  /// not exist yet (the first profile save writes the session id).
  Future<void> claimSession(String uid, String sessionId) async {
    final ref = _users.doc(uid);
    final snap = await ref.get();
    if (!snap.exists) return;
    await ref.update({'activeSessionId': sessionId});
  }

  // --------------------------------------------------- LOGIN CODE FOR ANOTHER DEVICE

  /// Login requests that the SERVER wrote for me ("someone wants to log in").
  Stream<List<LoginRequest>> pendingLoginRequests(String uid) {
    return _users
        .doc(uid)
        .collection('loginRequests')
        .where('status', isEqualTo: 'pending')
        .snapshots()
        .map((snap) => snap.docs.map((d) => LoginRequest.fromMap(d.id, d.data())).toList());
  }

  Future<void> setLoginRequestStatus(String uid, String requestId, String status) {
    return _users.doc(uid).collection('loginRequests').doc(requestId).update({'status': status});
  }

  // ---------------------------------------------------------------------- STARRED

  CollectionReference<Map<String, dynamic>> _starredOf(String me) => _users.doc(me).collection('starred');

  Stream<List<StarredMessage>> starredStream(String me) {
    return _starredOf(me).snapshots().map(
          (snap) => snap.docs.map((d) => StarredMessage.fromMap(d.id, d.data())).toList(),
        );
  }

  Future<void> starMessage({
    required String me,
    required String chatId,
    required bool isGroup,
    required String chatTitle,
    required MessageModel message,
  }) {
    return _starredOf(me).doc(message.id).set({
      'chatId': chatId,
      'isGroup': isGroup,
      'chatTitle': chatTitle,
      'senderName': message.senderName,
      'senderId': message.senderId,
      'type': message.type,
      'text': message.type == 'text' ? message.text : '',
      'messageTime': message.timestamp == null ? FieldValue.serverTimestamp() : Timestamp.fromDate(message.timestamp!),
      'starredAt': FieldValue.serverTimestamp(),
    });
  }

  Future<void> unstarMessage(String me, String messageId) => _starredOf(me).doc(messageId).delete();

  Future<void> setPrivacy(String uid, Map<String, Object?> privacy) {
    return _users.doc(uid).update({'privacy': privacy});
  }

  // ----------------------------------------------------------- BLOCK / REPORT

  CollectionReference<Map<String, dynamic>> _blockedOf(String me) => _users.doc(me).collection('blocked');

  /// The people I blocked (their messages are refused by the rules).
  Stream<Set<String>> blockedStream(String me) {
    return _blockedOf(me).snapshots().map((snap) => snap.docs.map((d) => d.id).toSet());
  }

  Future<void> blockUser(String me, String other) {
    return _blockedOf(me).doc(other).set({'createdAt': FieldValue.serverTimestamp()});
  }

  Future<void> unblockUser(String me, String other) => _blockedOf(me).doc(other).delete();

  /// Report a person (only the SaadChat team can read reports).
  Future<void> reportUser({
    required String reporterId,
    required String reportedId,
    required String reason,
    String note = '',
    String chatId = '',
  }) {
    return _db.collection('reports').add({
      'reporterId': reporterId,
      'reportedId': reportedId,
      'reason': reason,
      'note': note.length > 500 ? note.substring(0, 500) : note,
      'chatId': chatId,
      'createdAt': FieldValue.serverTimestamp(),
    });
  }

  // ------------------------------------------------- STATUS AUDIENCE (fix)

  /// The people I chat with (chats I did not delete). Read straight from the SERVER list,
  /// so it never depends on a provider that may not be loaded yet.
  Future<Set<String>> chatPartnerIds(String me) async {
    final snap = await _chats.where('participants', arrayContains: me).get();
    final people = <String>{};
    for (final d in snap.docs) {
      final chat = ChatModel.fromMap(d.id, d.data());
      if (!chat.isDeletedFor(me)) people.add(chat.otherUid(me));
    }
    people.remove(me);
    return people;
  }

  /// Keeps the audience of MY live statuses in line with the people I chat with: friends I start
  /// chatting with later are added, and statuses that were posted with an empty / wrong audience
  /// are repaired. Returns how many statuses were changed.
  Future<int> syncMyStatusAudience(String me, Set<String> partners, [Set<String> blocked = const <String>{}]) async {
    final snap = await _statuses.where('userId', isEqualTo: me).get();
    var changed = 0;
    for (final d in snap.docs) {
      final status = StatusModel.fromMap(d.id, d.data());
      if (status.isExpired) continue;
      final current = status.audience.toSet();
      final missing = partners.difference(blocked).difference(current);
      final toRemove = current.intersection(blocked);
      if (missing.isEmpty && toRemove.isEmpty && current.contains(me)) continue;
      await d.reference.update({'audience': <String>{...current, ...missing, me}.difference(blocked).toList()});
      changed++;
    }
    return changed;
  }

  // -------------------------------------------------------------- STATUSES

  /// Every status I am allowed to see (mine and my people's).
  /// The 24-hour limit is applied by the app (a time filter here would need an index).
  Stream<List<StatusModel>> statusesStream(String uid) {
    return _statuses.where('audience', arrayContains: uid).snapshots().map(
          (snap) => snap.docs.map((d) => StatusModel.fromMap(d.id, d.data())).toList(),
        );
  }

  Future<void> postStatus({
    required String userId,
    required String userName,
    required String userPhotoUrl,
    required String type,
    required List<String> audience,
    String text = '',
    String imageUrl = '',
    String videoUrl = '',
    int bgColor = 0xFF0B7A5F,
  }) {
    final people = <String>{userId, ...audience}.toList();
    if (people.length < 2) {
      // A status that only the poster can see reaches nobody: never post it.
      throw StateError('A status needs at least one person to share it with.');
    }
    return _statuses.add({
      'userId': userId,
      'userName': userName,
      'userPhotoUrl': userPhotoUrl,
      'type': type,
      'text': text,
      'imageUrl': imageUrl,
      'videoUrl': videoUrl,
      'bgColor': bgColor,
      'audience': people,
      'viewedBy': <String>[],
      'createdAt': FieldValue.serverTimestamp(),
    });
  }

  /// "Seen": adds me to the viewedBy list.
  Future<void> markStatusViewed(String statusId, String me) {
    return _statuses.doc(statusId).update({
      'viewedBy': FieldValue.arrayUnion([me]),
    });
  }

  Future<void> deleteStatus(String statusId) => _statuses.doc(statusId).delete();

  /// Tidy up: remove MY statuses older than 24 hours.
  Future<void> deleteMyExpiredStatuses(String uid) async {
    final snap = await _statuses.where('userId', isEqualTo: uid).get();
    for (final d in snap.docs) {
      final status = StatusModel.fromMap(d.id, d.data());
      if (status.createdAt != null && status.isExpired) {
        await d.reference.delete();
      }
    }
  }

  // ----------------------------------------------------------------- CALLS

  /// All calls I am part of (history + incoming). Sorted by the screen.
  Stream<List<CallModel>> myCallsStream(String uid) {
    return _calls.where('participants', arrayContains: uid).snapshots().map(
          (snap) => snap.docs.map((d) => CallModel.fromMap(d.id, d.data())).toList(),
        );
  }

  Stream<CallModel?> callStream(String callId) {
    return _calls.doc(callId).snapshots().map((doc) {
      final data = doc.data();
      if (!doc.exists || data == null) return null;
      return CallModel.fromMap(doc.id, data);
    });
  }

  Future<CallModel?> getCall(String callId) async {
    final doc = await _calls.doc(callId).get();
    final data = doc.data();
    if (!doc.exists || data == null) return null;
    return CallModel.fromMap(doc.id, data);
  }

  Future<String> createCall({
    required String callerId,
    required String callerName,
    required String callerPhotoUrl,
    required String channelId,
    required bool isVideo,
    required bool isGroup,
    required String groupName,
    required List<String> receiverIds,
  }) async {
    final ref = _calls.doc();
    await ref.set({
      'callerId': callerId,
      'callerName': callerName,
      'callerPhotoUrl': callerPhotoUrl,
      'channelId': channelId,
      'isVideo': isVideo,
      'isGroup': isGroup,
      'groupName': groupName,
      'receiverIds': receiverIds,
      'participants': [callerId, ...receiverIds],
      'status': 'ringing',
      'responses': <String, dynamic>{},
      'hiddenFor': <String>[],
      'createdAt': FieldValue.serverTimestamp(),
    });
    return ref.id;
  }

  Future<void> respondToCall(String callId, String me, String response) {
    return _calls.doc(callId).update({'responses.$me': response});
  }

  /// Delete a call from MY history only (the other person keeps theirs).
  Future<void> hideCall(String callId, String me) {
    return _calls.doc(callId).update({
      'hiddenFor': FieldValue.arrayUnion([me]),
    });
  }

  Future<void> hideCalls(List<String> callIds, String me) async {
    for (var i = 0; i < callIds.length; i += 400) {
      final end = i + 400 > callIds.length ? callIds.length : i + 400;
      final batch = _db.batch();
      for (final id in callIds.sublist(i, end)) {
        batch.update(_calls.doc(id), {
          'hiddenFor': FieldValue.arrayUnion([me]),
        });
      }
      await batch.commit();
    }
  }

  Future<void> endCall(String callId, String status) {
    return _calls.doc(callId).update({'status': status});
  }
}
