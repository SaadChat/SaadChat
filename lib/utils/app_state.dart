/// Tiny global flags shared by services and screens.
class AppState {
  /// true while the app is on screen.
  static bool isForeground = true;

  /// The chat the user is looking at right now (null if none).
  static String? activeChatId;

  /// Set to true while logging out so the heartbeat does not mark us online again.
  static bool presenceSuspended = false;

  /// true while a call screen is open.
  static bool inCall = false;

  /// true while the incoming-call screen is open.
  static bool incomingCallShowing = false;

  /// true for a moment while a new login writes its session to Firestore
  /// (so the one-device check does not sign the NEW device out).
  static bool claimingSession = false;

  /// true while the "login code for another device" screen is open.
  static bool loginRequestShowing = false;
}

/// A message to show on the login screen after a forced sign-out
/// ("you logged in on another device").
class SessionNotice {
  static String? message;

  /// Reads the message once.
  static String? take() {
    final text = message;
    message = null;
    return text;
  }
}
