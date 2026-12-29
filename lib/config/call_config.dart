import 'storage_config.dart';

/// Settings for Agora calls.
class CallConfig {
  /// true  = the app asks the token server for a fresh token for every call
  ///         (the working, permanent path; also needed for group calls).
  /// false = emergency fallback: use the two 24-hour temp tokens from
  ///         lib/config/app_keys.dart (1-to-1 calls only).
  static const bool useTokenServer = true;

  /// Leave empty to use the Supabase function `agora-token` of your project.
  /// Or put the address of your own Node token server (token_server/), for
  /// example "https://my-token-server.example.com/token".
  static const String tokenServerUrlOverride = "";

  static String get tokenServerUrl =>
      tokenServerUrlOverride.isNotEmpty ? tokenServerUrlOverride : '${StorageConfig.functionsBase}/agora-token';

  /// Low-bandwidth mode: speech audio profile, smaller video (480x360 at 15 fps)
  /// and "Weak connection" handling (video pauses while the network is bad).
  static const bool lowBandwidthMode = true;

  /// Group calls are limited to this many people while testing.
  static const int maxGroupCallPeople = 8;

  /// How long (seconds) a call rings before it stops.
  static const int ringSeconds = 45;
}
