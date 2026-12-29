import 'dart:typed_data';

import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../utils/helpers.dart';

/// Shows notifications on the phone (the small pop-ups at the top).
class NotificationService {
  NotificationService._();

  static final NotificationService instance = NotificationService._();

  static const String channelId = 'saadchat_messages';
  static const String channelName = 'Messages';
  // v2: a new channel id, because Android never changes the sound of an existing channel.
  static const String callChannelId = 'saadchat_calls_v2';
  static const String callChannelName = 'Calls';
  static const int _callNotificationId = 9999;

  final FlutterLocalNotificationsPlugin _plugin = FlutterLocalNotificationsPlugin();

  /// Called when the user taps a message notification. Gets the payload.
  void Function(String payload)? onOpenChat;

  /// Set when the app was opened from a notification while it was closed.
  String? pendingPayload;

  bool _initialized = false;

  Future<void> init() async {
    if (_initialized) return;
    const androidSettings = AndroidInitializationSettings('@mipmap/ic_launcher');
    await _plugin.initialize(
      const InitializationSettings(android: androidSettings),
      onDidReceiveNotificationResponse: (NotificationResponse response) {
        final payload = response.payload;
        // A call notification only brings the app to the front.
        // The call watcher then shows the incoming call screen.
        if (payload == null || payload.isEmpty || payload.startsWith('call:') || payload.startsWith('login:')) return;
        final callback = onOpenChat;
        if (callback != null) {
          callback(payload);
        } else {
          pendingPayload = payload;
        }
      },
    );

    final android = _plugin.resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>();
    await android?.createNotificationChannel(const AndroidNotificationChannel(
      channelId,
      channelName,
      description: 'New message notifications',
      importance: Importance.high,
    ));
    await android?.createNotificationChannel(const AndroidNotificationChannel(
      callChannelId,
      callChannelName,
      description: 'Incoming call notifications',
      importance: Importance.max,
      playSound: true,
      enableVibration: true,
      sound: UriAndroidNotificationSound('content://settings/system/ringtone'),
    ));

    final launch = await _plugin.getNotificationAppLaunchDetails();
    if (launch != null && launch.didNotificationLaunchApp) {
      final payload = launch.notificationResponse?.payload;
      if (payload != null && payload.isNotEmpty && !payload.startsWith('call:') && !payload.startsWith('login:')) {
        pendingPayload = payload;
      }
    }
    _initialized = true;
  }

  /// Android 13+ asks the user "Allow notifications?".
  Future<void> requestPermission() async {
    try {
      await _plugin
          .resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>()
          ?.requestNotificationsPermission();
      await FirebaseMessaging.instance.requestPermission();
    } catch (e) {
      debugPrint('Notification permission error: $e');
    }
  }

  Future<void> showMessage({
    required String chatId,
    required String title,
    required String body,
    bool isGroup = false,
  }) async {
    const details = NotificationDetails(
      android: AndroidNotificationDetails(
        channelId,
        channelName,
        channelDescription: 'New message notifications',
        importance: Importance.high,
        priority: Priority.high,
      ),
    );
    await _plugin.show(
      chatId.hashCode & 0x7fffffff,
      title,
      body,
      details,
      payload: payloadFor(chatId, isGroup: isGroup),
    );
  }

  Future<void> showIncomingCall({required String callerName, required bool isVideo}) async {
    final details = NotificationDetails(
      android: AndroidNotificationDetails(
        callChannelId,
        callChannelName,
        channelDescription: 'Incoming call notifications',
        importance: Importance.max,
        priority: Priority.max,
        category: AndroidNotificationCategory.call,
        fullScreenIntent: true,
        timeoutAfter: 45000,
        // FLAG_INSISTENT (4): the ringtone repeats until you answer or it times out.
        additionalFlags: Int32List.fromList(<int>[4]),
      ),
    );
    await _plugin.show(
      _callNotificationId,
      callerName,
      isVideo ? 'Incoming video call' : 'Incoming voice call',
      details,
      payload: 'call:incoming',
    );
  }

  /// A plain information notification (login request, logged out...).
  Future<void> showInfo({
    required int id,
    required String title,
    required String body,
    String? payload,
  }) async {
    const details = NotificationDetails(
      android: AndroidNotificationDetails(
        channelId,
        channelName,
        channelDescription: 'New message notifications',
        importance: Importance.high,
        priority: Priority.high,
      ),
    );
    await _plugin.show(id, title, body, details, payload: payload);
  }

  Future<void> cancelCallNotification() async {
    await _plugin.cancel(_callNotificationId);
  }
}

/// Runs when a push arrives while the app is closed or in the background.
/// Must be a top-level function.
///
/// The Supabase function `send-push` sends DATA-ONLY messages:
///   {type: "message", chatId, isGroup, title, body}
///   {type: "call", callId, title, body, isVideo}
/// so this handler decides what to show. A message notification uses the same
/// notification id as the in-app watcher, so you never get the same message twice.
@pragma('vm:entry-point')
Future<void> firebaseMessagingBackgroundHandler(RemoteMessage message) async {
  await Firebase.initializeApp();
  final data = message.data;
  final type = data['type'] as String?;
  final title = data['title'] as String?;
  final body = data['body'] as String?;

  // If the push has a "notification" part (for example from the optional
  // Cloud Function), Android shows it by itself.
  if (message.notification != null) return;

  if (type == 'login_request') {
    // Security: shown even if message notifications are switched off.
    await NotificationService.instance.init();
    await NotificationService.instance.showInfo(
      id: 7001,
      title: title ?? 'Login request',
      body: body ?? 'Someone is trying to log in to your SaadChat account.',
      payload: 'login:request',
    );
    return;
  }

  // Respect the Settings switch and muted chats (they are saved on this phone).
  final prefs = await SharedPreferences.getInstance();
  if (!(prefs.getBool('notifications_enabled') ?? true)) return;

  if (type == 'call_cancel') {
    // The caller hung up: stop the repeating call notification.
    await NotificationService.instance.init();
    await NotificationService.instance.cancelCallNotification();
    return;
  }

  if (type == 'call') {
    await NotificationService.instance.init();
    await NotificationService.instance.showIncomingCall(
      callerName: title ?? 'Incoming call',
      isVideo: data['isVideo'] == 'true',
    );
    return;
  }

  final chatId = data['chatId'] as String?;
  final muted = prefs.getStringList('muted_chats') ?? <String>[];
  if (chatId != null && muted.contains(chatId)) return;
  if (title != null && body != null && chatId != null) {
    await NotificationService.instance.init();
    await NotificationService.instance.showMessage(
      chatId: chatId,
      title: title,
      body: body,
      isGroup: data['isGroup'] == 'true',
    );
  }
}
