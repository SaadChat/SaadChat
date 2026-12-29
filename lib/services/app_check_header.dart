import 'package:firebase_app_check/firebase_app_check.dart';
import 'package:flutter/foundation.dart';

import '../config/app_config.dart';

/// The App Check token as an HTTP header for our Supabase functions.
/// The functions only REFUSE requests without it if you switch on
/// APP_CHECK_ENFORCE on the server (see README). Until then it is only checked
/// and logged, so a sideloaded APK keeps working.
/// Never throws and never waits long.
Future<Map<String, String>> appCheckHeaders() async {
  if (!AppConfig.appCheckEnabled) return const <String, String>{};
  try {
    final token = await FirebaseAppCheck.instance.getToken().timeout(const Duration(seconds: 4));
    if (token != null && token.isNotEmpty) return {'X-Firebase-AppCheck': token};
  } catch (e) {
    debugPrint('No App Check token (fine while App Check is not enforced): $e');
  }
  return const <String, String>{};
}
