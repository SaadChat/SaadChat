import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../config/app_config.dart';
import '../models/chat_model.dart';
import '../models/group_model.dart';
import '../utils/app_state.dart';
import 'firestore_service.dart';
import 'notification_service.dart';

/// Watches all my chats and groups while I am logged in. Two jobs:
///  1. When a new message reaches this phone -> mark it "delivered" (2 grey ticks).
///  2. If the app is in the background -> show a local notification.
/// This works with no server at all: it only needs the app to be running.
class MessageWatcher {
  MessageWatcher({
    required FirestoreService fs,
    required SharedPreferences prefs,
    required Set<String> Function() blockedIds,
  })  : _fs = fs,
        _prefs = prefs,
        _blockedIds = blockedIds;

  final FirestoreService _fs;
  final SharedPreferences _prefs;
  final Set<String> Function() _blockedIds;

  StreamSubscription<List<ChatModel>>? _chatSub;
  StreamSubscription<List<GroupModel>>? _groupSub;
  final Map<String, int?> _handled = {};
  bool _firstChatEvent = true;
  bool _firstGroupEvent = true;

  void start(String me) {
    stop();
    _firstChatEvent = true;
    _firstGroupEvent = true;
    _chatSub = _fs.myChatsStream(me).listen(
      (chats) {
        for (final chat in chats) {
          _handleChat(me, chat);
        }
        _firstChatEvent = false;
      },
      onError: (Object e) => debugPrint('MessageWatcher chats error: $e'),
    );
    _groupSub = _fs.myGroupsStream(me).listen(
      (groups) {
        for (final group in groups) {
          _handleGroup(me, group);
        }
        _firstGroupEvent = false;
      },
      onError: (Object e) => debugPrint('MessageWatcher groups error: $e'),
    );
  }

  bool _canNotify(String id) {
    if (AppConfig.serverPushEnabled) return false;
    if (AppState.isForeground) return false;
    if (!(_prefs.getBool('notifications_enabled') ?? true)) return false;
    final muted = _prefs.getStringList('muted_chats') ?? <String>[];
    return !muted.contains(id);
  }

  void _handleChat(String me, ChatModel chat) {
    final unread = chat.unreadCount[me] ?? 0;
    final fromOther = chat.lastMessageSenderId.isNotEmpty && chat.lastMessageSenderId != me;
    if (!fromOther || unread == 0) return;

    final key = chat.lastMessageTime?.microsecondsSinceEpoch;
    if (_handled.containsKey(chat.id) && _handled[chat.id] == key) return;
    _handled[chat.id] = key;

    // 1) delivered ticks
    _fs.markDelivered(chat.id, me).catchError((Object e) {
      debugPrint('markDelivered failed: $e');
    });

    // 2) local notification
    if (_firstChatEvent || !_canNotify(chat.id) || _blockedIds().contains(chat.lastMessageSenderId)) return;
    final name = chat.participantNames[chat.lastMessageSenderId] ?? 'New message';
    NotificationService.instance.showMessage(
      chatId: chat.id,
      title: unread > 1 ? '$name ($unread messages)' : name,
      body: chat.lastMessage,
    );
  }

  void _handleGroup(String me, GroupModel group) {
    final unread = group.unreadCount[me] ?? 0;
    final fromOther = group.lastMessageSenderId.isNotEmpty && group.lastMessageSenderId != me;
    if (!fromOther || unread == 0) return;

    final key = group.lastMessageTime?.microsecondsSinceEpoch;
    final mapKey = 'g_${group.id}';
    if (_handled.containsKey(mapKey) && _handled[mapKey] == key) return;
    _handled[mapKey] = key;

    // Two grey ticks for the sender: my phone has the new messages.
    _fs.markGroupDelivered(group.id, me, unread).catchError((Object e) {
      debugPrint('markGroupDelivered failed: $e');
    });

    if (_firstGroupEvent || !_canNotify(group.id)) return;
    NotificationService.instance.showMessage(
      chatId: group.id,
      title: unread > 1 ? '${group.name} ($unread messages)' : group.name,
      body: group.lastMessage,
      isGroup: true,
    );
  }

  void stop() {
    _chatSub?.cancel();
    _groupSub?.cancel();
    _chatSub = null;
    _groupSub = null;
    _handled.clear();
  }
}
