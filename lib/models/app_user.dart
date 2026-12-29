import '../utils/helpers.dart';

class AppUser {
  const AppUser({
    required this.uid,
    required this.name,
    this.username = '',
    this.email = '',
    this.photoUrl = '',
    this.about = '',
    this.isOnline = false,
    this.lastSeen,
    this.fcmToken = '',
    this.createdAt,
    this.activeSessionId = '',
    this.privacy = const <String, Object?>{},
  });

  final String uid;
  final String name;
  final String username;
  final String email;
  final String photoUrl;
  final String about;
  final bool isOnline;
  final DateTime? lastSeen;
  final String fcmToken;
  final DateTime? createdAt;

  /// One-device-only login: the id of the login that is allowed right now.
  /// A device whose own session id is different is signed out.
  final String activeSessionId;

  /// {lastSeen: everyone|nobody, photo: everyone|nobody, readReceipts: bool}
  final Map<String, Object?> privacy;

  factory AppUser.fromMap(String uid, Map<String, dynamic> data) {
    return AppUser(
      uid: uid,
      name: (data['name'] ?? '') as String,
      username: (data['username'] ?? '') as String,
      email: (data['email'] ?? '') as String,
      photoUrl: (data['photoUrl'] ?? '') as String,
      about: (data['about'] ?? '') as String,
      isOnline: (data['isOnline'] ?? false) as bool,
      lastSeen: timestampToDate(data['lastSeen']),
      fcmToken: (data['fcmToken'] ?? '') as String,
      createdAt: timestampToDate(data['createdAt']),
      activeSessionId: (data['activeSessionId'] ?? '') as String,
      privacy: data['privacy'] is Map ? Map<String, Object?>.from(data['privacy'] as Map) : const <String, Object?>{},
    );
  }

  bool get showLastSeen => privacy['lastSeen'] != 'nobody';
  bool get showPhoto => privacy['photo'] != 'nobody';
  bool get sendReadReceipts => privacy['readReceipts'] != false;

  /// How OTHER people see this person: hidden photo / last seen / online status are removed.
  /// (The app applies this; Firestore cannot hide single fields.)
  AppUser asSeenByOthers() {
    if (showLastSeen && showPhoto) return this;
    return AppUser(
      uid: uid,
      name: name,
      username: username,
      email: email,
      photoUrl: showPhoto ? photoUrl : '',
      about: about,
      isOnline: showLastSeen ? isOnline : false,
      lastSeen: showLastSeen ? lastSeen : null,
      fcmToken: fcmToken,
      createdAt: createdAt,
      activeSessionId: activeSessionId,
      privacy: privacy,
    );
  }

  /// If the app was killed, "isOnline" can stay true by mistake.
  /// While online we refresh lastSeen every ~90 seconds, so an old lastSeen
  /// means the person is really offline.
  bool get isReallyOnline {
    if (!isOnline) return false;
    final seen = lastSeen;
    if (seen == null) return true;
    return DateTime.now().difference(seen) < const Duration(minutes: 3);
  }
}
