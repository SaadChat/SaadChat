import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:uuid/uuid.dart';

import '../providers/providers.dart';
import '../services/account_api.dart';
import '../theme/app_theme.dart';
import '../utils/app_state.dart';
import '../widgets/saadchat_logo.dart';
import '../widgets/user_avatar.dart';

class SettingsScreen extends ConsumerWidget {
  const SettingsScreen({super.key});

  Future<void> _logout(BuildContext context, WidgetRef ref) async {
    final yes = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Log out?'),
        content: const Text('You will need to log in again next time.'),
        actions: [
          TextButton(onPressed: () => Navigator.of(dialogContext).pop(false), child: const Text('Cancel')),
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('Log out', style: TextStyle(color: Colors.red)),
          ),
        ],
      ),
    );
    if (yes != true) return;

    AppState.presenceSuspended = true;
    final auth = ref.read(authServiceProvider);
    final uid = auth.currentUser?.uid;
    if (uid != null) {
      try {
        // Go offline and forget this phone's push token BEFORE signing out.
        final mySession = auth.sessionId;
        final current = ref.read(myUserProvider).valueOrNull;
        await ref.read(firestoreServiceProvider).updateUser(uid, {
          'isOnline': false,
          'lastSeen': FieldValue.serverTimestamp(),
          'fcmToken': '',
          // Free the account only if THIS device is the one that owns it.
          if (current != null && current.activeSessionId == mySession) 'activeSessionId': '',
        });
      } catch (_) {}
    }
    try {
      await FirebaseMessaging.instance.deleteToken();
    } catch (_) {}
    await auth.signOut();
    // The app goes back to the login screen by itself.
  }

  /// Signs out of EVERY phone (this one too): the account's session id is replaced by one nobody has.
  Future<void> _signOutEverywhere(BuildContext context, WidgetRef ref) async {
    final yes = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Sign out of all devices?'),
        content: const Text('Every phone with your account, including this one, is signed out. You can log in again any time.'),
        actions: [
          TextButton(onPressed: () => Navigator.of(dialogContext).pop(false), child: const Text('Cancel')),
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('Sign out', style: TextStyle(color: Colors.red)),
          ),
        ],
      ),
    );
    if (yes != true) return;
    AppState.presenceSuspended = true;
    final auth = ref.read(authServiceProvider);
    final uid = auth.currentUser?.uid;
    if (uid != null) {
      try {
        await ref.read(firestoreServiceProvider).updateUser(uid, {
          'isOnline': false,
          'lastSeen': FieldValue.serverTimestamp(),
          'fcmToken': '',
          'activeSessionId': 'revoked_${const Uuid().v4()}',
        });
      } catch (_) {}
    }
    try {
      await FirebaseMessaging.instance.deleteToken();
    } catch (_) {}
    await auth.signOut();
  }

  /// Delete my account (server side). The person must type DELETE.
  Future<void> _deleteAccount(BuildContext context, WidgetRef ref) async {
    final controller = TextEditingController();
    final yes = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Delete my account?'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Your profile, username and statuses are deleted and you are logged out everywhere. '
              'Your old chats stay for the other people, but show "Deleted account". This cannot be undone.',
            ),
            const SizedBox(height: 14),
            const Text('Type DELETE to confirm:'),
            const SizedBox(height: 6),
            TextField(controller: controller, autocorrect: false, textCapitalization: TextCapitalization.characters),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.of(dialogContext).pop(false), child: const Text('Cancel')),
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(controller.text.trim() == 'DELETE'),
            child: const Text('Delete', style: TextStyle(color: Colors.red)),
          ),
        ],
      ),
    );
    controller.dispose();
    if (yes != true) return;

    try {
      await AccountApi().deleteAccount();
    } catch (e) {
      if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$e')));
      return;
    }
    AppState.presenceSuspended = true;
    try {
      await FirebaseMessaging.instance.deleteToken();
    } catch (_) {}
    await ref.read(authServiceProvider).signOut();
  }

  Future<void> _setNotifications(WidgetRef ref, bool enabled) async {
    await ref.read(notificationsEnabledProvider.notifier).setEnabled(enabled);
    final uid = ref.read(currentUidProvider);
    if (uid == null) return;
    final fs = ref.read(firestoreServiceProvider);
    try {
      if (enabled) {
        final token = await FirebaseMessaging.instance.getToken();
        if (token != null) await fs.saveFcmToken(uid, token);
      } else {
        // No token saved = the server sends no pushes to this account.
        await fs.saveFcmToken(uid, '');
      }
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final me = ref.watch(myUserProvider).valueOrNull;
    final meUid = ref.watch(currentUidProvider);
    final notificationsOn = ref.watch(notificationsEnabledProvider);
    final darkOn = ref.watch(themeModeProvider) == ThemeMode.dark;
    final accent = AppColors.isDark(context) ? AppColors.accent : AppColors.primary;
    final subtext = AppColors.subtext(context);

    return Scaffold(
      appBar: AppBar(title: const Text('Settings', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 22))),
      body: ListView(
        children: [
          Material(
            color: AppColors.surface(context),
            child: InkWell(
              onTap: meUid == null ? null : () => context.push('/profile/$meUid'),
              child: Padding(
                padding: const EdgeInsets.all(18),
                child: Row(
                  children: [
                    UserAvatar(name: me?.name ?? '', photoUrl: me?.photoUrl ?? '', radius: 36),
                    const SizedBox(width: 16),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            me?.name ?? '',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold, color: AppColors.text(context)),
                          ),
                          if ((me?.username ?? '').isNotEmpty)
                            Text('@${me!.username}', style: TextStyle(color: subtext)),
                          Text(me?.email ?? '', style: TextStyle(color: subtext)),
                        ],
                      ),
                    ),
                    Icon(Icons.chevron_right, color: subtext),
                  ],
                ),
              ),
            ),
          ),
          const SizedBox(height: 10),
          _card(context, [
            ListTile(
              leading: Icon(Icons.person_outline, color: accent),
              title: const Text('Edit profile'),
              subtitle: const Text('Photo, name, about'),
              onTap: () => context.push('/edit-profile'),
            ),
            ListTile(
              leading: Icon(Icons.lock_outline, color: accent),
              title: const Text('Privacy'),
              subtitle: const Text('Last seen, photo, read receipts, blocked contacts'),
              onTap: () => context.push('/privacy'),
            ),
            ListTile(
              leading: const Icon(Icons.star_border, color: Colors.amber),
              title: const Text('Starred messages'),
              onTap: () => context.push('/starred'),
            ),
          ]),
          const SizedBox(height: 10),
          _card(context, [
            SwitchListTile(
              secondary: Icon(Icons.notifications_outlined, color: accent),
              title: const Text('Notifications'),
              subtitle: const Text('Message and call alerts'),
              value: notificationsOn,
              onChanged: (value) => _setNotifications(ref, value),
            ),
            SwitchListTile(
              secondary: Icon(Icons.dark_mode_outlined, color: accent),
              title: const Text('Dark mode'),
              subtitle: const Text('Easier on the eyes at night'),
              value: darkOn,
              onChanged: (value) => ref.read(themeModeProvider.notifier).setDark(value),
            ),
            ListTile(
              leading: Icon(Icons.notifications_active_outlined, color: accent),
              title: const Text('Notification help'),
              subtitle: const Text('Not getting messages or calls? Check here'),
              onTap: () => context.push('/notification-help'),
            ),
          ]),
          const SizedBox(height: 10),
          _card(context, [
            SwitchListTile(
              secondary: Icon(Icons.screenshot_monitor_outlined, color: accent),
              title: const Text('Block screenshots'),
              subtitle: const Text('Screenshots and screen recording show a black picture. View-once messages are always protected.'),
              value: ref.watch(blockScreenshotsProvider),
              onChanged: (value) => ref.read(blockScreenshotsProvider.notifier).set(value),
            ),
            ListTile(
              leading: Icon(Icons.link, color: accent),
              title: const Text('Join a group with a code'),
              subtitle: const Text('Use the invite code of a group admin'),
              onTap: () => context.push('/join'),
            ),
            ListTile(
              leading: Icon(Icons.info_outline, color: accent),
              title: const Text('About SaadChat'),
              onTap: () => showAboutDialog(
                context: context,
                applicationName: 'SaadChat',
                applicationVersion: '2.0.0',
                applicationIcon: const SaadChatLogo(size: 52),
                children: const [
                  SizedBox(height: 12),
                  Text('A simple chat app with messages, photos, groups and voice / video calls.'),
                ],
              ),
            ),
            ListTile(
              leading: const Icon(Icons.logout, color: Colors.red),
              title: const Text('Log out', style: TextStyle(color: Colors.red)),
              onTap: () => _logout(context, ref),
            ),
            ListTile(
              leading: const Icon(Icons.devices_other, color: Colors.red),
              title: const Text('Sign out of all devices', style: TextStyle(color: Colors.red)),
              onTap: () => _signOutEverywhere(context, ref),
            ),
            ListTile(
              leading: const Icon(Icons.delete_forever, color: Colors.red),
              title: const Text('Delete my account', style: TextStyle(color: Colors.red)),
              onTap: () => _deleteAccount(context, ref),
            ),
          ]),
          const SizedBox(height: 28),
        ],
      ),
    );
  }

  Widget _card(BuildContext context, List<Widget> children) {
    return Material(
      color: AppColors.surface(context),
      child: Column(children: children),
    );
  }
}
