import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../providers/providers.dart';
import '../theme/app_theme.dart';
import '../utils/helpers.dart';
import '../widgets/user_avatar.dart';

/// Privacy: who sees my last seen / photo, read receipts, blocked contacts.
class PrivacyScreen extends ConsumerWidget {
  const PrivacyScreen({super.key});

  Future<void> _save(BuildContext context, WidgetRef ref, Map<String, Object?> privacy) async {
    final me = ref.read(currentUidProvider);
    if (me == null) return;
    try {
      await ref.read(firestoreServiceProvider).setPrivacy(me, privacy);
    } catch (e) {
      if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(friendlyError(e))));
    }
  }

  Widget _choice(
    BuildContext context, {
    required IconData icon,
    required String title,
    required String value,
    required void Function(String) onChanged,
  }) {
    return ListTile(
      leading: Icon(icon, color: AppColors.isDark(context) ? AppColors.accent : AppColors.primary),
      title: Text(title),
      subtitle: Text(value == 'nobody' ? 'Nobody' : 'Everyone'),
      trailing: PopupMenuButton<String>(
        onSelected: onChanged,
        itemBuilder: (context) => const [
          PopupMenuItem(value: 'everyone', child: Text('Everyone')),
          PopupMenuItem(value: 'nobody', child: Text('Nobody')),
        ],
        child: const Padding(padding: EdgeInsets.all(8), child: Icon(Icons.arrow_drop_down)),
      ),
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final me = ref.watch(myUserProvider).valueOrNull;
    final blocked = (ref.watch(blockedProvider).valueOrNull ?? <String>{}).toList();
    final privacy = <String, Object?>{...?me?.privacy};
    final lastSeen = (privacy['lastSeen'] ?? 'everyone') as String;
    final photo = (privacy['photo'] ?? 'everyone') as String;
    final receipts = privacy['readReceipts'] != false;
    final accent = AppColors.isDark(context) ? AppColors.accent : AppColors.primary;

    return Scaffold(
      appBar: AppBar(title: const Text('Privacy')),
      body: ListView(
        padding: const EdgeInsets.only(bottom: 30),
        children: [
          Container(
            color: AppColors.surface(context),
            margin: const EdgeInsets.only(top: 10),
            child: Column(
              children: [
                _choice(
                  context,
                  icon: Icons.access_time,
                  title: 'Last seen and online',
                  value: lastSeen,
                  onChanged: (v) => _save(context, ref, {...privacy, 'lastSeen': v}),
                ),
                _choice(
                  context,
                  icon: Icons.account_circle_outlined,
                  title: 'Profile photo',
                  value: photo,
                  onChanged: (v) => _save(context, ref, {...privacy, 'photo': v}),
                ),
                SwitchListTile(
                  secondary: Icon(Icons.done_all, color: accent),
                  title: const Text('Read receipts'),
                  subtitle: const Text('If off, nobody gets blue ticks from you.'),
                  value: receipts,
                  onChanged: (v) => _save(context, ref, {...privacy, 'readReceipts': v}),
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 10, 16, 4),
            child: Text(
              'Your choices are applied by the SaadChat app on the other phones. Status is only shown to the people you chat with.',
              style: TextStyle(color: AppColors.subtext(context), fontSize: 12.5, height: 1.4),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 18, 16, 6),
            child: Text(
              'Blocked contacts (${blocked.length})',
              style: TextStyle(fontWeight: FontWeight.w800, color: accent),
            ),
          ),
          if (blocked.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
              child: Text('You have not blocked anybody.', style: TextStyle(color: AppColors.subtext(context))),
            ),
          for (final uid in blocked) _BlockedTile(uid: uid),
        ],
      ),
    );
  }
}

class _BlockedTile extends ConsumerWidget {
  const _BlockedTile({required this.uid});

  final String uid;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final user = ref.watch(userProvider(uid)).valueOrNull;
    final me = ref.watch(currentUidProvider);
    final name = user?.name ?? 'Unknown';
    return Material(
      color: AppColors.surface(context),
      child: ListTile(
        leading: UserAvatar(name: name, photoUrl: user?.photoUrl ?? ''),
        title: Text(name),
        subtitle: Text(user == null || user.username.isEmpty ? '' : '@${user.username}'),
        trailing: TextButton(
          onPressed: me == null ? null : () => ref.read(firestoreServiceProvider).unblockUser(me, uid),
          child: const Text('Unblock'),
        ),
      ),
    );
  }
}
