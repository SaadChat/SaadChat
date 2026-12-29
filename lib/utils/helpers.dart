import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';

import '../config/auth_config.dart';

/// Same id for both people, no matter who starts the chat.
String chatIdFor(String a, String b) {
  final ids = [a, b]..sort();
  return ids.join('_');
}

/// "3:05 PM"
String formatClock(DateTime t) {
  final hour = t.hour % 12 == 0 ? 12 : t.hour % 12;
  final minute = t.minute.toString().padLeft(2, '0');
  final suffix = t.hour >= 12 ? 'PM' : 'AM';
  return '$hour:$minute $suffix';
}

DateTime? timestampToDate(dynamic value) {
  if (value is Timestamp) return value.toDate();
  return null;
}

/// Turns scary technical errors into simple English.
String friendlyError(Object e) {
  if (e is FirebaseAuthException) {
    final msg = (e.message ?? '').toUpperCase();
    switch (e.code) {
      case 'invalid-custom-token':
      case 'custom-token-mismatch':
        return 'Login failed on the server side. Check that the Firebase service account secret is set (README).';
      case 'too-many-requests':
        return 'Too many tries. Please wait a while and try again.';
      case 'user-disabled':
        return 'This account has been disabled.';
      case 'network-request-failed':
        return 'No internet connection.';
      default:
        return e.message ?? 'Login failed (${e.code}).';
    }
  }
  if (e is FirebaseException) {
    if (e.code == 'permission-denied') {
      return 'Firestore blocked this action. Paste the latest security rules from firebase/firestore.rules in Firebase Console > Firestore > Rules (and make sure you logged in with the email code).';
    }
    if (e.code == 'unavailable') return 'No internet connection.';
    return e.message ?? 'Firebase error (${e.code}).';
  }
  return e.toString();
}

/// {uid: number} maps from Firestore.
Map<String, int> parseIntMap(dynamic v) {
  final out = <String, int>{};
  if (v is Map) {
    v.forEach((key, value) => out[key.toString()] = value is num ? value.toInt() : 0);
  }
  return out;
}

/// {uid: time} maps from Firestore.
Map<String, DateTime> parseTimeMap(dynamic v) {
  final out = <String, DateTime>{};
  if (v is Map) {
    v.forEach((key, value) {
      final d = timestampToDate(value);
      if (d != null) out[key.toString()] = d;
    });
  }
  return out;
}

List<String> parseStringList(dynamic v) {
  if (v is List) return v.map((e) => e.toString()).toList();
  return <String>[];
}

/// What we store inside a notification so a tap can open the right screen.
String payloadFor(String id, {bool isGroup = false}) => isGroup ? 'group:$id' : id;

/// Turns a notification payload into a screen address. Returns null for calls and login
/// requests (they only bring the app to the front, the app then shows the right screen).
String? routeForPayload(String payload) {
  if (payload.startsWith('call:') || payload.startsWith('login:')) return null;
  if (payload.startsWith('group:')) return '/group/${payload.substring(6)}';
  return '/chat/$payload';
}

const List<String> _months = [
  'January', 'February', 'March', 'April', 'May', 'June',
  'July', 'August', 'September', 'October', 'November', 'December',
];

bool isSameDay(DateTime a, DateTime b) => a.year == b.year && a.month == b.month && a.day == b.day;

/// "Today", "Yesterday" or "12 March 2026" (for the date lines in a chat).
String dayLabel(DateTime date) {
  final now = DateTime.now();
  final today = DateTime(now.year, now.month, now.day);
  final day = DateTime(date.year, date.month, date.day);
  final diff = today.difference(day).inDays;
  if (diff == 0) return 'Today';
  if (diff == 1) return 'Yesterday';
  return '${date.day} ${_months[date.month - 1]} ${date.year}';
}

final RegExp _usernamePattern = RegExp(r'^[a-z0-9_]{3,20}$');

/// Returns an error text, or null if the username is fine.
String? validateUsername(String value) {
  if (value.isEmpty) return 'Choose a username.';
  if (value.length < 3) return 'Use at least 3 characters.';
  if (value.length > 20) return 'Use at most 20 characters.';
  if (!_usernamePattern.hasMatch(value)) return 'Only lowercase letters, numbers and _ are allowed.';
  return null;
}


/// 61 -> "1:01"   3725 -> "1:02:05"
String formatDuration(int totalSeconds) {
  final seconds = totalSeconds < 0 ? 0 : totalSeconds;
  final h = seconds ~/ 3600;
  final m = (seconds % 3600) ~/ 60;
  final s = seconds % 60;
  final ss = s.toString().padLeft(2, '0');
  if (h > 0) return '$h:${m.toString().padLeft(2, '0')}:$ss';
  return '$m:$ss';
}

/// Quick check on the phone before asking the server (the server checks again).
bool isAllowedEmailDomain(String email) {
  final text = email.trim().toLowerCase();
  final at = text.lastIndexOf('@');
  if (at <= 0 || at == text.length - 1) return false;
  return AuthConfig.allowedDomains.contains(text.substring(at + 1));
}

/// Text shown for a call entry inside a chat, from the point of view of the viewer.
/// [sentByMe] is true when I was the caller.
String callLogLabel({
  required String callType,
  required String callStatus,
  required int duration,
  required bool sentByMe,
}) {
  final label = callType == 'video' ? 'Video call' : 'Voice call';
  switch (callStatus) {
    case 'answered':
      return '$label • ${formatDuration(duration)}';
    case 'declined':
      return '$label • Declined';
    default:
      return sentByMe ? '$label • No answer' : '$label • Missed';
  }
}

/// Shown after another device took over the account.
const String kOtherDeviceLogoutText = 'You were logged out because your account was signed in on another device.';

/// A short text for a message (reply bars, forward, chat list).
String messagePreviewText({required String type, String text = '', bool viewOnce = false}) {
  switch (type) {
    case 'image':
      return viewOnce ? '🔒 Photo (view once)' : '📷 Photo';
    case 'audio':
      return viewOnce ? '🔒 Voice message (view once)' : '🎤 Voice message';
    case 'video':
      return viewOnce ? '🔒 Video (view once)' : '🎥 Video';
    case 'document':
      return '📄 Document';
    case 'location':
      return '📍 Location';
    case 'call':
      return '📞 Call';
    default:
      return text;
  }
}
