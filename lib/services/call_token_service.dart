import 'package:dio/dio.dart';
import 'package:firebase_auth/firebase_auth.dart';

import '../config/app_keys.dart';
import '../config/call_config.dart';
import '../config/storage_config.dart';
import 'app_check_header.dart';

class CallSetupException implements Exception {
  CallSetupException(this.message);

  final String message;

  @override
  String toString() => message;
}

/// Everything Agora needs to join: the token AND the UID the token was made for.
/// The UID in the token and the UID used in joinChannel() must be the same.
class AgoraCredentials {
  const AgoraCredentials({required this.token, required this.uid});

  final String token;
  final int uid;
}

/// Gives the Agora token. Agora in this project needs "App ID + Token", so
/// a call can NEVER start without a token.
///
///  - Normal path: the token server (Supabase function `agora-token`, or your own
///    Node server). The SERVER decides the UID (a stable, unique number for each
///    user), puts it in the token and sends it back. Works for group calls too.
///  - Emergency fallback (CallConfig.useTokenServer = false): the two 24-hour
///    temp tokens in lib/config/app_keys.dart, UID 1 = caller, UID 2 = callee.
///    1-to-1 only (a temp token cannot cover several different UIDs).
class CallTokenService {
  final Dio _dio = Dio(BaseOptions(
    connectTimeout: const Duration(seconds: 15),
    receiveTimeout: const Duration(seconds: 15),
  ));

  static bool get appIdSet => !AppKeys.agoraAppId.startsWith('PASTE_');
  static bool get tempTokenSet => !AppKeys.agoraTempToken.startsWith('PASTE_');
  static bool get tempTokenCalleeSet => !AppKeys.agoraTempTokenCallee.startsWith('PASTE_');
  static bool get usesServer => CallConfig.useTokenServer;

  /// Text that explains what is missing, or null if everything is ready.
  static String? setupProblem() {
    if (!appIdSet) {
      return 'The Agora App ID is missing. Paste it in lib/config/app_keys.dart (agoraAppId).';
    }
    if (usesServer) {
      if (CallConfig.tokenServerUrlOverride.isEmpty && !StorageConfig.isConfigured) {
        return 'The token server address is missing. Paste your Supabase URL in lib/config/storage_config.dart '
            '(or set tokenServerUrlOverride in lib/config/call_config.dart).';
      }
      return null;
    }
    if (!tempTokenSet || !tempTokenCalleeSet) {
      return 'An Agora token is missing. Generate TWO temp tokens in Agora Console (RTC UID 1 for the caller, '
          'RTC UID 2 for the callee) and paste them in lib/config/app_keys.dart.';
    }
    return null;
  }

  static String tokenProblemMessage(String channelId) {
    if (usesServer) {
      return 'The call token was refused or has expired. Close the call and try again.\n\n'
          'If it keeps happening: check that the token server has the right Agora App ID and App Certificate.\n'
          'Channel: $channelId';
    }
    return 'Token expired, generate a new one from Agora Console.\n\n'
        'Also check that the token was made for this exact channel name:\n$channelId';
  }

  Future<AgoraCredentials> getCredentials(String channelId, {required bool isCaller}) async {
    final problem = setupProblem();
    if (problem != null) throw CallSetupException(problem);

    if (!usesServer) {
      return AgoraCredentials(
        token: isCaller ? AppKeys.agoraTempToken : AppKeys.agoraTempTokenCallee,
        uid: isCaller ? 1 : 2,
      );
    }

    try {
      final idToken = await FirebaseAuth.instance.currentUser?.getIdToken();
      if (idToken == null) throw CallSetupException('You are not logged in.');
      final response = await _dio.get<dynamic>(
        CallConfig.tokenServerUrl,
        queryParameters: {'channel': channelId},
        options: Options(headers: {'Authorization': 'Bearer $idToken', ...await appCheckHeaders()}),
      );
      final data = response.data;
      if (data is Map && data['token'] is String && data['uid'] is num) {
        return AgoraCredentials(token: data['token'] as String, uid: (data['uid'] as num).toInt());
      }
      throw CallSetupException('The token server sent an answer the app does not understand.');
    } on DioException catch (e) {
      final code = e.response?.statusCode;
      if (code == 401) throw CallSetupException('The token server did not accept your login. Log out and log in again.');
      if (code == 403) throw CallSetupException('You are not a member of this chat or group.');
      if (code == 404) {
        throw CallSetupException('The token server was not found. Deploy the "agora-token" function (README).');
      }
      if (code != null) throw CallSetupException('The token server had a problem ($code). Try again in a minute.');
      throw CallSetupException('Could not reach the token server. Check your internet connection.');
    }
  }
}
