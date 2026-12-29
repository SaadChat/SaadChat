import 'package:dio/dio.dart';
import 'package:firebase_auth/firebase_auth.dart';

import '../config/storage_config.dart';
import 'app_check_header.dart';

class JoinResult {
  const JoinResult({required this.groupId, required this.groupName, required this.already});

  final String groupId;
  final String groupName;
  final bool already;
}

/// Calls the Supabase function `join-group` (joins a group with an invite code).
class GroupInviteApi {
  final Dio _dio = Dio(BaseOptions(
    connectTimeout: const Duration(seconds: 15),
    receiveTimeout: const Duration(seconds: 30),
  ));

  /// Throws a readable message if it did not work.
  Future<JoinResult> join(String code) async {
    final idToken = await FirebaseAuth.instance.currentUser?.getIdToken();
    if (idToken == null) throw 'You are not logged in.';
    try {
      final response = await _dio.post<Map<String, dynamic>>(
        '${StorageConfig.functionsBase}/join-group',
        data: {'code': code},
        options: Options(
          contentType: Headers.jsonContentType,
          headers: {'Authorization': 'Bearer $idToken', ...await appCheckHeaders()},
        ),
      );
      final data = response.data ?? const <String, dynamic>{};
      return JoinResult(
        groupId: (data['groupId'] ?? '') as String,
        groupName: (data['groupName'] ?? '') as String,
        already: data['already'] == true,
      );
    } on DioException catch (e) {
      final data = e.response?.data;
      final message = data is Map ? data['message'] : null;
      if (message is String && message.isNotEmpty) throw message;
      if (e.response?.statusCode == 404) throw 'The "join-group" function is not deployed yet (README).';
      throw 'No connection to the server. Check your internet.';
    }
  }
}
