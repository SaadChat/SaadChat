// Copy this file to storage_config.dart and paste YOUR OWN Supabase values.
// storage_config.dart is git-ignored and must never be committed.
class StorageConfig {
  static const String supabaseUrl = 'PASTE_YOUR_SUPABASE_URL';
  static const String supabaseAnonKey = 'PASTE_YOUR_SUPABASE_ANON_KEY';
  static const String bucket = 'chat-images';
  static bool get isConfigured =>
      !supabaseUrl.startsWith('PASTE_') && !supabaseAnonKey.startsWith('PASTE_');
  static String get functionsBase => '$supabaseUrl/functions/v1';
}
