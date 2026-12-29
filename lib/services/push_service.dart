import 'dart:async';

import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';

import '../utils/helpers.dart';
import 'firestore_service.dart';
import 'notification_service.dart';

/// Saves this phone's FCM token in the user document, and reacts to push taps.
class PushService {
  PushService(this._fs);

  final FirestoreService _fs;
  StreamSubscription<String>? _refreshSub;
  StreamSubscription<RemoteMessage>? _openedSub;

  Future<void> start(String uid) async {
    await NotificationService.instance.requestPermission();
    try {
      final token = await FirebaseMessaging.instance.getToken();
      if (token != null) await _fs.saveFcmToken(uid, token);
    } catch (e) {
      debugPrint('Could not save FCM token: $e');
    }

    await _refreshSub?.cancel();
    _refreshSub = FirebaseMessaging.instance.onTokenRefresh.listen((token) {
      _fs.saveFcmToken(uid, token).catchError((Object e) {
        debugPrint('Could not refresh FCM token: $e');
      });
    });

    await _openedSub?.cancel();
    _openedSub = FirebaseMessaging.onMessageOpenedApp.listen((message) {
      final chatId = message.data['chatId'] as String?;
      if (chatId != null && chatId.isNotEmpty) {
        final isGroup = message.data['isGroup'] == 'true';
        NotificationService.instance.onOpenChat?.call(payloadFor(chatId, isGroup: isGroup));
      }
    });

    final initial = await FirebaseMessaging.instance.getInitialMessage();
    final initialChat = initial?.data['chatId'] as String?;
    if (initialChat != null && initialChat.isNotEmpty) {
      final isGroup = initial?.data['isGroup'] == 'true';
      NotificationService.instance.pendingPayload = payloadFor(initialChat, isGroup: isGroup);
    }
  }

  Future<void> stop() async {
    await _refreshSub?.cancel();
    await _openedSub?.cancel();
    _refreshSub = null;
    _openedSub = null;
  }
}
