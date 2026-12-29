import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../providers/providers.dart';
import '../theme/app_theme.dart';
import '../utils/helpers.dart';
import '../widgets/user_avatar.dart';

/// Profile of me or of another person: photo, name, username, phone, about.
class ProfileScreen extends ConsumerWidget {
  const ProfileScreen({super.key, required this.uid});

  final String uid;

  Future<void> _openChat(BuildContext context, WidgetRef ref) async {
    final me = ref.read(currentUidProvider);
    final myName = ref.read(myUserProvider).valueOrNull?.name ?? '';
    final other = ref.read(userProvider(uid)).valueOrNull;
    if (me == null || other == null) return;
    try {
      final chatId = await ref.read(firestoreServiceProvider).getOrCreateChat(
            myUid: me,
            myName: myName,
            otherUid: other.uid,
            otherName: other.name,
          );
      if (!context.mounted) return;
      context.push('/chat/$chatId');
    } catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(friendlyError(e))));
      }
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final me = ref.watch(currentUidProvider);
    final isMe = me == uid;
    final userAsync = ref.watch(userProvider(uid));
    final user = userAsync.valueOrNull;

    if (user == null) {
      return Scaffold(
        appBar: AppBar(title: const Text('Profile')),
        body: Center(
          child: userAsync.isLoading
              ? const CircularProgressIndicator()
              : const Text('This profile was not found.'),
        ),
      );
    }

    return Scaffold(
      appBar: AppBar(
        title: Text(isMe ? 'My profile' : 'Profile'),
        actions: [
          if (isMe)
            IconButton(
              icon: const Icon(Icons.edit),
              tooltip: 'Edit profile',
              onPressed: () => context.push('/edit-profile'),
            ),
        ],
      ),
      body: ListView(
        children: [
          Container(
            decoration: const BoxDecoration(
              gradient: LinearGradient(
                colors: [AppColors.primary, AppColors.dark],
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
              ),
            ),
            padding: const EdgeInsets.only(top: 8, bottom: 30),
            child: Column(
              children: [
                GestureDetector(
                  onTap: user.photoUrl.isEmpty ? null : () => context.push('/image', extra: user.photoUrl),
                  child: Container(
                    padding: const EdgeInsets.all(4),
                    decoration: const BoxDecoration(color: Colors.white, shape: BoxShape.circle),
                    child: UserAvatar(name: user.name, photoUrl: user.photoUrl, radius: 68),
                  ),
                ),
                const SizedBox(height: 16),
                Text(
                  user.name,
                  style: const TextStyle(fontSize: 25, fontWeight: FontWeight.w800, color: Colors.white),
                ),
                if (user.username.isNotEmpty)
                  Container(
                    margin: const EdgeInsets.only(top: 8),
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 5),
                    decoration: BoxDecoration(
                      color: const Color(0x33FFFFFF),
                      borderRadius: BorderRadius.circular(16),
                    ),
                    child: Text('@${user.username}', style: const TextStyle(fontSize: 15, color: Colors.white)),
                  ),
                if (!isMe && user.isReallyOnline)
                  const Padding(
                    padding: EdgeInsets.only(top: 8),
                    child: Text('online', style: TextStyle(color: AppColors.accent, fontWeight: FontWeight.w700)),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 10),
          _infoTile(context, Icons.info_outline, 'About', user.about.isEmpty ? 'Hey there! I am using SaadChat.' : user.about),
          if (user.username.isNotEmpty)
            _infoTile(context, Icons.alternate_email, 'Username', '@${user.username}'),
          // Only YOU see your own email. It is never shown on other people's screens.
          if (isMe && user.email.isNotEmpty)
            _infoTile(context, Icons.verified_user_outlined, 'Verified email', user.email),
          if (!isMe) ...[
            const SizedBox(height: 20),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 24),
              child: ElevatedButton.icon(
                onPressed: () => _openChat(context, ref),
                icon: const Icon(Icons.chat_bubble),
                label: const Text('Send message', style: TextStyle(fontSize: 16)),
              ),
            ),
          ],
          if (isMe) ...[
            const SizedBox(height: 20),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 24),
              child: ElevatedButton.icon(
                onPressed: () => context.push('/edit-profile'),
                icon: const Icon(Icons.edit),
                label: const Text('Edit profile', style: TextStyle(fontSize: 16)),
              ),
            ),
          ],
          const SizedBox(height: 24),
        ],
      ),
    );
  }

  Widget _infoTile(BuildContext context, IconData icon, String label, String value) {
    return Container(
      color: AppColors.surface(context),
      margin: const EdgeInsets.only(bottom: 1),
      child: ListTile(
        leading: Icon(icon, color: AppColors.primary),
        title: Text(label, style: TextStyle(fontSize: 13, color: AppColors.subtext(context))),
        subtitle: Padding(
          padding: const EdgeInsets.only(top: 2),
          child: Text(value, style: TextStyle(fontSize: 16, color: AppColors.text(context))),
        ),
      ),
    );
  }
}
