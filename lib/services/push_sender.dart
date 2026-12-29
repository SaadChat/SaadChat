import 'package:dio/dio.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';

import '../config/storage_config.dart';
import 'app_check_header.dart';

/// Asks the Supabase Edge Function "send-push" to notify the other people
/// (Firebase Blaze is NOT needed). The function checks that you are really in
/// the chat / call, then sends the push through Firebase Cloud Messaging (FCM).
///
/// Everything here is "best effort": if it fails, chatting and calling still
/// work, the other person just does not get a notification while the app is closed.
class PushSender {
  final Dio _dio = Dio(BaseOptions(
    connectTimeout: const Duration(seconds: 10),
    receiveTimeout: const Duration(seconds: 15),
  ));

  Future<void> _post(Map<String, Object?> body) async {
    if (!StorageConfig.isConfigured) return;
    try {
      final idToken = await FirebaseAuth.instance.currentUser?.getIdToken();
      if (idToken == null) return;
      await _dio.post<dynamic>(
        '${StorageConfig.functionsBase}/send-push',
        data: body,
        options: Options(
          contentType: Headers.jsonContentType,
          headers: {'Authorization': 'Bearer $idToken', ...await appCheckHeaders()},
        ),
      );
    } catch (e) {
      debugPrint('Push request failed (not a problem for chatting): $e');
    }
  }

  /// A new message was written in [chatId] (a 1-to-1 chat or a group).
  Future<void> notifyMessage({
    required String chatId,
    required bool isGroup,
    required String preview,
  }) {
    final text = preview.length > 200 ? preview.substring(0, 200) : preview;
    return _post({'type': 'message', 'chatId': chatId, 'isGroup': isGroup, 'preview': text});
  }

  /// A new call document was created: make the other phones ring.
  Future<void> notifyCall(String callId) => _post({'type': 'call', 'callId': callId});

  /// The caller hung up (or nobody answered): stop the ringing on the other phones.
  Future<void> notifyCallEnded(String callId) => _post({'type': 'call_end', 'callId': callId});
}
