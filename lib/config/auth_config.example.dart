// Copy this file to auth_config.dart and paste YOUR OWN values.
// auth_config.dart is git-ignored and must never be committed.
import 'storage_config.dart';

class AuthConfig {
  static const String googleServerClientId = 'PASTE_YOUR_GOOGLE_WEB_CLIENT_ID';
  static const List<String> allowedDomains = ['gmail.com'];
  static bool get googleConfigured => !googleServerClientId.startsWith('PASTE_');
  static String get emailFunctionUrl => '${StorageConfig.functionsBase}/email-otp';
}
