import 'package:firebase_auth/firebase_auth.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart' show ThemeMode;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/app_user.dart';
import '../models/call_model.dart';
import '../models/chat_model.dart';
import '../models/group_model.dart';
import '../services/secure_screen.dart';
import '../models/login_request.dart';
import '../models/starred_message.dart';
import '../models/status_model.dart';
import '../services/auth_service.dart';
import '../services/call_token_service.dart';
import '../services/firestore_service.dart';
import '../services/image_upload_service.dart';
import '../services/push_sender.dart';

/// Filled in main.dart with the real SharedPreferences.
final sharedPrefsProvider = Provider<SharedPreferences>((ref) {
  throw UnimplementedError('sharedPrefsProvider must be overridden in main.dart');
});

final firebaseAuthProvider = Provider<FirebaseAuth>((ref) => FirebaseAuth.instance);

final firestoreProvider = Provider<FirebaseFirestore>((ref) => FirebaseFirestore.instance);

final authServiceProvider = Provider<AuthService>(
  (ref) => AuthService(
    ref.watch(firebaseAuthProvider),
    ref.watch(sharedPrefsProvider),
    ref.watch(firestoreServiceProvider),
  ),
);

final firestoreServiceProvider =
    Provider<FirestoreService>((ref) => FirestoreService(ref.watch(firestoreProvider)));

final imageUploadServiceProvider = Provider<ImageUploadService>((ref) => ImageUploadService());

final callTokenServiceProvider = Provider<CallTokenService>((ref) => CallTokenService());

final pushSenderProvider = Provider<PushSender>((ref) => PushSender());

/// Logged in / logged out, live.
final authStateProvider = StreamProvider<User?>((ref) {
  return ref.watch(firebaseAuthProvider).authStateChanges();
});

/// The uid of the logged-in user (null if logged out).
final currentUidProvider = Provider<String?>((ref) {
  return ref.watch(authStateProvider).valueOrNull?.uid;
});

/// My own user document.
final myUserProvider = StreamProvider<AppUser?>((ref) {
  final uid = ref.watch(currentUidProvider);
  if (uid == null) return Stream<AppUser?>.value(null);
  return ref.watch(firestoreServiceProvider).userStream(uid);
});

/// Any user's document (for photo, name, online status).
final userProvider = StreamProvider.autoDispose.family<AppUser?, String>((ref, uid) {
  final me = ref.watch(currentUidProvider);
  return ref.watch(firestoreServiceProvider).userStream(uid).map((user) {
    // Other people's privacy choices (hidden photo / last seen) are applied here, in ONE place.
    if (user == null || uid == me) return user;
    return user.asSeenByOthers();
  });
});

/// Where is the user in the app flow?
enum SessionState { loading, loggedOut, needsProfile, ready }

final sessionProvider = Provider<SessionState>((ref) {
  final auth = ref.watch(authStateProvider);
  if (!auth.hasValue) return SessionState.loading;
  final user = auth.value;
  if (user == null) return SessionState.loggedOut;

  final doc = ref.watch(myUserProvider);
  if (doc.hasError && !doc.hasValue) {
    // Most likely Firestore rules are not set. The profile screen will show the real error.
    return SessionState.needsProfile;
  }
  if (!doc.hasValue) return SessionState.loading;
  final me = doc.value;
  // No name or no username yet (also true for people who signed up in Phase 1).
  if (me == null || me.name.trim().isEmpty || me.username.trim().isEmpty) {
    return SessionState.needsProfile;
  }
  return SessionState.ready;
});

/// All my chats (unsorted, the screen sorts them).
final myChatsProvider = StreamProvider<List<ChatModel>>((ref) {
  final uid = ref.watch(currentUidProvider);
  if (uid == null) return Stream<List<ChatModel>>.value(<ChatModel>[]);
  return ref.watch(firestoreServiceProvider).myChatsStream(uid);
});

/// One chat document.
final chatProvider = StreamProvider.autoDispose.family<ChatModel?, String>((ref, chatId) {
  return ref.watch(firestoreServiceProvider).chatStream(chatId);
});

/// Chats whose notifications I muted (saved on this phone).
class MutedChatsNotifier extends Notifier<Set<String>> {
  static const _key = 'muted_chats';

  @override
  Set<String> build() {
    final saved = ref.watch(sharedPrefsProvider).getStringList(_key) ?? <String>[];
    return saved.toSet();
  }

  Future<void> toggle(String chatId) async {
    final next = {...state};
    if (!next.add(chatId)) next.remove(chatId);
    state = next;
    await ref.read(sharedPrefsProvider).setStringList(_key, next.toList());
  }
}

final mutedChatsProvider = NotifierProvider<MutedChatsNotifier, Set<String>>(MutedChatsNotifier.new);

/// All my groups.
final myGroupsProvider = StreamProvider<List<GroupModel>>((ref) {
  final uid = ref.watch(currentUidProvider);
  if (uid == null) return Stream<List<GroupModel>>.value(<GroupModel>[]);
  return ref.watch(firestoreServiceProvider).myGroupsStream(uid);
});

/// One group document.
final groupProvider = StreamProvider.autoDispose.family<GroupModel?, String>((ref, groupId) {
  return ref.watch(firestoreServiceProvider).groupStream(groupId);
});

/// All my calls: call history and incoming calls.
final callsProvider = StreamProvider<List<CallModel>>((ref) {
  final uid = ref.watch(currentUidProvider);
  if (uid == null) return Stream<List<CallModel>>.value(<CallModel>[]);
  return ref.watch(firestoreServiceProvider).myCallsStream(uid);
});

/// Dark mode on/off (saved on this phone).
class ThemeModeNotifier extends Notifier<ThemeMode> {
  static const _key = 'dark_mode';

  @override
  ThemeMode build() {
    final dark = ref.watch(sharedPrefsProvider).getBool(_key) ?? false;
    return dark ? ThemeMode.dark : ThemeMode.light;
  }

  Future<void> setDark(bool dark) async {
    state = dark ? ThemeMode.dark : ThemeMode.light;
    await ref.read(sharedPrefsProvider).setBool(_key, dark);
  }
}

final themeModeProvider = NotifierProvider<ThemeModeNotifier, ThemeMode>(ThemeModeNotifier.new);

/// Notifications on/off (saved on this phone).
class NotificationsEnabledNotifier extends Notifier<bool> {
  static const _key = 'notifications_enabled';

  @override
  bool build() => ref.watch(sharedPrefsProvider).getBool(_key) ?? true;

  Future<void> setEnabled(bool enabled) async {
    state = enabled;
    await ref.read(sharedPrefsProvider).setBool(_key, enabled);
  }
}

final notificationsEnabledProvider =
    NotifierProvider<NotificationsEnabledNotifier, bool>(NotificationsEnabledNotifier.new);

/// Every status I may see (the 24-hour filter is applied in [statusGroupsProvider]).
final statusesProvider = StreamProvider<List<StatusModel>>((ref) {
  final uid = ref.watch(currentUidProvider);
  if (uid == null) return Stream<List<StatusModel>>.value(<StatusModel>[]);
  return ref.watch(firestoreServiceProvider).statusesStream(uid);
});

/// My statuses, and my people's statuses grouped per person.
class StatusGroups {
  const StatusGroups({required this.mine, required this.others});

  final List<StatusModel> mine;
  final List<UserStatuses> others;
}

final statusGroupsProvider = Provider<StatusGroups>((ref) {
  final me = ref.watch(currentUidProvider);
  final all = ref.watch(statusesProvider).valueOrNull ?? <StatusModel>[];
  if (me == null) return const StatusGroups(mine: [], others: []);

  final alive = all.where((s) => !s.isExpired).toList()..sort((a, b) => a.time.compareTo(b.time));
  final mine = alive.where((s) => s.userId == me).toList();

  final byUser = <String, List<StatusModel>>{};
  for (final status in alive) {
    if (status.userId == me) continue;
    byUser.putIfAbsent(status.userId, () => <StatusModel>[]).add(status);
  }
  final others = [
    for (final entry in byUser.entries)
      UserStatuses(
        userId: entry.key,
        name: entry.value.last.userName,
        photoUrl: entry.value.last.userPhotoUrl,
        statuses: entry.value,
      ),
  ];
  // Not seen yet first, then the newest.
  others.sort((a, b) {
    final aSeen = a.allSeenBy(me);
    final bSeen = b.allSeenBy(me);
    if (aSeen != bSeen) return aSeen ? 1 : -1;
    return b.latest.compareTo(a.latest);
  });
  return StatusGroups(mine: mine, others: others);
});

/// Login requests for the device that is already logged in.
final loginRequestsProvider = StreamProvider<List<LoginRequest>>((ref) {
  final uid = ref.watch(currentUidProvider);
  if (uid == null) return Stream<List<LoginRequest>>.value(<LoginRequest>[]);
  return ref.watch(firestoreServiceProvider).pendingLoginRequests(uid);
});

/// The people I blocked.
final blockedProvider = StreamProvider<Set<String>>((ref) {
  final uid = ref.watch(currentUidProvider);
  if (uid == null) return Stream<Set<String>>.value(<String>{});
  return ref.watch(firestoreServiceProvider).blockedStream(uid);
});

/// Settings > "Block screenshots": FLAG_SECURE for the whole app.
class BlockScreenshotsNotifier extends Notifier<bool> {
  @override
  bool build() => ref.read(sharedPrefsProvider).getBool('block_screenshots') ?? false;

  Future<void> set(bool on) async {
    state = on;
    await ref.read(sharedPrefsProvider).setBool('block_screenshots', on);
    await SecureScreen.setGlobal(on);
  }
}

final blockScreenshotsProvider = NotifierProvider<BlockScreenshotsNotifier, bool>(BlockScreenshotsNotifier.new);

/// My starred messages.
final starredProvider = StreamProvider<List<StarredMessage>>((ref) {
  final uid = ref.watch(currentUidProvider);
  if (uid == null) return Stream<List<StarredMessage>>.value(<StarredMessage>[]);
  return ref.watch(firestoreServiceProvider).starredStream(uid);
});
