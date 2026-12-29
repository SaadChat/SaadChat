import 'package:dio/dio.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';
import 'package:google_sign_in/google_sign_in.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:uuid/uuid.dart';

import '../config/auth_config.dart';
import '../config/storage_config.dart';
import '../utils/app_state.dart';
import '../utils/helpers.dart';
import 'app_check_header.dart';
import 'firestore_service.dart';

/// A login problem with a message that is safe to show to the person.
class AuthFailure implements Exception {
  AuthFailure(this.message);

  final String message;

  @override
  String toString() => message;
}

/// Passwordless login:
///  - email -> 6-digit code by email -> logged in  (no password, no magic link)
///  - Google Sign-In
/// Both go through the Supabase Edge Function "email-otp". The function checks
/// the email (only @gmail.com, dots / +tags removed), applies rate limits and
/// answers with a Firebase "custom token". The app signs in to Firebase with it.
class AuthService {
  AuthService(this._auth, this._prefs, this._fs);

  final FirebaseAuth _auth;
  final SharedPreferences _prefs;
  final FirestoreService _fs;
  final Dio _dio = Dio(BaseOptions(
    connectTimeout: const Duration(seconds: 15),
    receiveTimeout: const Duration(seconds: 20),
  ));
  bool _googleReady = false;

  User? get currentUser => _auth.currentUser;

  /// The verified email of the logged-in person (stored in the login token).
  Future<String> currentEmail() async {
    final user = _auth.currentUser;
    if (user == null) return '';
    try {
      final result = await user.getIdTokenResult();
      final claim = result.claims?['gmail'];
      if (claim is String) return claim;
    } catch (e) {
      debugPrint('Could not read the email claim: $e');
    }
    return user.email ?? '';
  }

  /// The id of the login that owns this account on THIS phone (one-device-only login).
  String get sessionId => _prefs.getString('session_id') ?? '';

  /// A random id for this phone (used by the server for rate limits).
  String get deviceId {
    var id = _prefs.getString('device_id');
    if (id == null || id.length < 8) {
      id = const Uuid().v4();
      _prefs.setString('device_id', id);
    }
    return id;
  }

  Future<Map<String, dynamic>> _callFunction(Map<String, Object?> body) async {
    if (!StorageConfig.isConfigured) {
      throw AuthFailure(
        'Login is not set up yet. Open lib/config/storage_config.dart and paste your Supabase URL and anon key (README).',
      );
    }
    try {
      final response = await _dio.post<dynamic>(
        AuthConfig.emailFunctionUrl,
        data: {...body, 'deviceId': deviceId},
        options: Options(
          contentType: Headers.jsonContentType,
          headers: {
            'apikey': StorageConfig.supabaseAnonKey,
            'Authorization': 'Bearer ${StorageConfig.supabaseAnonKey}',
            ...await appCheckHeaders(),
          },
        ),
      );
      final data = response.data;
      if (data is Map) return Map<String, dynamic>.from(data);
      throw AuthFailure('The login server sent an answer the app does not understand.');
    } on DioException catch (e) {
      final data = e.response?.data;
      if (data is Map && data['message'] is String) {
        throw AuthFailure(data['message'] as String);
      }
      if (e.response?.statusCode == 404) {
        throw AuthFailure('The login function is not deployed yet. Deploy "email-otp" to Supabase (README).');
      }
      if (e.response != null) {
        throw AuthFailure('Login server error (${e.response?.statusCode}). Try again in a minute.');
      }
      throw AuthFailure('No connection to the login server. Check your internet.');
    }
  }

  void _checkCooldown() {
    // A small pause on the phone too (the server has its own, stronger limits).
    final last = _prefs.getInt('otp_last_request_ms') ?? 0;
    final waitMs = 20000 - (DateTime.now().millisecondsSinceEpoch - last);
    if (waitMs > 0) {
      throw AuthFailure('Please wait ${(waitMs / 1000).ceil()} seconds before asking for a new code.');
    }
  }

  /// Step 1 (WhatsApp style): ask for a code. If this account is already logged in on another
  /// phone, the code appears INSIDE the SaadChat app on that phone and this answers "device".
  /// If there is no such phone, the code goes to the Gmail and this answers "email".
  Future<String> requestLoginCode(String email) async {
    if (!isAllowedEmail(email)) {
      throw AuthFailure('Only @gmail.com addresses can be used.');
    }
    _checkCooldown();
    final data = await _callFunction({'action': 'request_device', 'email': email.trim()});
    await _prefs.setInt('otp_last_request_ms', DateTime.now().millisecondsSinceEpoch);
    return data['via'] == 'device' ? 'device' : 'email';
  }

  /// "Try another way": ALWAYS send the code to the Gmail.
  /// [skipCooldown] is true when the person just asked for the phone code and the phone is not nearby.
  Future<void> requestEmailCode(String email, {bool skipCooldown = false}) async {
    if (!isAllowedEmail(email)) {
      throw AuthFailure('Only @gmail.com addresses can be used.');
    }
    if (!skipCooldown) _checkCooldown();
    await _callFunction({'action': 'request', 'email': email.trim()});
    await _prefs.setInt('otp_last_request_ms', DateTime.now().millisecondsSinceEpoch);
  }

  /// The phone that is logged in says "it was not me": the code is destroyed on the server.
  Future<void> denyLoginRequest() async {
    final email = await currentEmail();
    final idToken = await _auth.currentUser?.getIdToken();
    if (email.isEmpty || idToken == null) return;
    await _callFunction({'action': 'deny', 'email': email, 'idToken': idToken});
  }

  /// Step 2: check the code and log in.
  Future<void> verifyEmailCode(String email, String code) async {
    final data = await _callFunction({'action': 'verify', 'email': email.trim(), 'code': code.trim()});
    await _signInWithCustomToken(data);
  }

  /// Google Sign-In. Returns false if the person closed the Google window.
  Future<bool> signInWithGoogle() async {
    if (!AuthConfig.googleConfigured) {
      throw AuthFailure(
        'Google Sign-In is not set up yet. Paste the Web client ID in lib/config/auth_config.dart (README).',
      );
    }
    try {
      if (!_googleReady) {
        await GoogleSignIn.instance.initialize(serverClientId: AuthConfig.googleServerClientId);
        _googleReady = true;
      }
      final account = await GoogleSignIn.instance.authenticate();
      final idToken = account.authentication.idToken;
      if (idToken == null || idToken.isEmpty) {
        throw AuthFailure('Google did not give a login token. Check the Web client ID and SHA keys (README).');
      }
      final data = await _callFunction({'action': 'google', 'idToken': idToken});
      await _signInWithCustomToken(data);
      return true;
    } on GoogleSignInException catch (e) {
      if (e.code.name == 'canceled') return false;
      throw AuthFailure('Google Sign-In failed (${e.code.name}). Check the SHA keys and the Web client ID (README).');
    }
  }

  Future<void> _signInWithCustomToken(Map<String, dynamic> data) async {
    final token = data['customToken'];
    if (token is! String || token.isEmpty) {
      throw AuthFailure('The login server did not send a login token.');
    }
    // One-device-only login: this new login takes the account over. The other
    // phone sees the new session id and signs itself out.
    final newSessionId = const Uuid().v4();
    AppState.claimingSession = true;
    try {
      await _auth.signInWithCustomToken(token);
      final uid = _auth.currentUser?.uid;
      if (uid != null) {
        await _prefs.setString('session_id', newSessionId);
        // Take the account over on this device. Try three times (slow networks);
        // if it cannot be written, do not leave a half-open login behind.
        Object? lastError;
        var claimed = false;
        for (var attempt = 0; attempt < 3 && !claimed; attempt++) {
          if (attempt > 0) await Future<void>.delayed(Duration(seconds: attempt));
          try {
            await _fs.claimSession(uid, newSessionId);
            claimed = true;
          } catch (e) {
            lastError = e;
            debugPrint('Could not claim the session (try ${attempt + 1}): $e');
          }
        }
        if (!claimed) {
          await _prefs.remove('session_id');
          await _auth.signOut();
          throw AuthFailure(
            'Could not finish signing in (${lastError.runtimeType}). Check your internet and the Firestore rules, then try again.',
          );
        }
      }
    } finally {
      AppState.claimingSession = false;
    }
  }

  /// Used when this account was opened on ANOTHER device: sign out here
  /// without touching the account's data (the new device owns it now).
  Future<void> signOutBecauseOfOtherDevice() async {
    SessionNotice.message = kOtherDeviceLogoutText;
    // Saved too, so the message is still there if the app restarts before the login screen shows it.
    await _prefs.setString('session_notice', kOtherDeviceLogoutText);
    await signOut();
  }

  /// Claims the session for a login that is older than this feature.
  Future<void> claimCurrentSession() async {
    final uid = _auth.currentUser?.uid;
    if (uid == null) return;
    final id = const Uuid().v4();
    AppState.claimingSession = true;
    try {
      await _prefs.setString('session_id', id);
      await _fs.claimSession(uid, id);
    } catch (e) {
      debugPrint('Could not claim the session: $e');
    } finally {
      AppState.claimingSession = false;
    }
  }

  /// Quick local check (the server checks again).
  static bool isAllowedEmail(String email) {
    final text = email.trim().toLowerCase();
    final at = text.lastIndexOf('@');
    if (at <= 0) return false;
    return AuthConfig.allowedDomains.contains(text.substring(at + 1));
  }

  Future<void> signOut() async {
    try {
      if (_googleReady) await GoogleSignIn.instance.signOut();
    } catch (e) {
      debugPrint('Google sign out: $e');
    }
    await _prefs.remove('session_id');
    await _auth.signOut();
  }

  /// The message to show once on the login screen (after a forced sign-out).
  String? takeSessionNotice() {
    final text = _prefs.getString('session_notice') ?? SessionNotice.take();
    SessionNotice.message = null;
    _prefs.remove('session_notice');
    return text;
  }
}
