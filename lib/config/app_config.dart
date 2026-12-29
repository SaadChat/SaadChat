class AppConfig {
  /// Set this to true ONLY if you also deployed the optional Firebase Cloud
  /// Function (functions/index.js, needs the Blaze plan). The normal push path
  /// (Supabase Edge Function `send-push`) does not need this.
  static const bool serverPushEnabled = false;

  /// Firebase App Check. The app asks for App Check tokens (Play Integrity).
  /// Firebase only REFUSES requests without a token after you switch on
  /// "Enforce" in the Firebase Console (see README before you do that).
  static const bool appCheckEnabled = true;

  /// End-to-end encryption of 1-to-1 text messages (Signal Protocol). false = switched off completely.
  static const bool e2eeEnabled = true;

  /// false = "optional": a message is encrypted when the other person has keys, otherwise it is sent
  /// as before and the chat shows "Not encrypted yet". true = refuse to send without encryption.
  static const bool e2eeRequired = false;
}
