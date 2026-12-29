import 'package:dio/dio.dart';
import 'package:firebase_auth/firebase_auth.dart';

import '../config/storage_config.dart';
import 'app_check_header.dart';

/// Calls the Supabase function `delete-account` (deletes the account on the server).
class AccountApi {
  final Dio _dio = Dio(BaseOptions(
    connectTimeout: const Duration(seconds: 15),
    receiveTimeout: const Duration(seconds: 40),
  ));

  /// Throws a readable message if the server could not do it.
  Future<void> deleteAccount() async {
    final idToken = await FirebaseAuth.instance.currentUser?.getIdToken();
    if (idToken == null) throw 'You are not logged in.';
    try {
      await _dio.post<dynamic>(
        '${StorageConfig.functionsBase}/delete-account',
        data: {'confirm': 'DELETE'},
        options: Options(
          contentType: Headers.jsonContentType,
          headers: {'Authorization': 'Bearer $idToken', ...await appCheckHeaders()},
        ),
      );
    } on DioException catch (e) {
      final code = e.response?.statusCode;
      if (code == 404) throw 'The "delete-account" function is not deployed yet (README).';
      if (code != null) throw 'The server could not delete the account ($code). Try again.';
      throw 'No connection to the server. Check your internet.';
    }
  }
}
