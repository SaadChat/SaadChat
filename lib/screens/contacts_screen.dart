import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../providers/providers.dart';
import '../theme/app_theme.dart';
import '../widgets/user_avatar.dart';

/// "New chat": start a group, find a friend by @username, or pick someone you already chat with.
class ContactsScreen extends ConsumerStatefulWidget {
  const ContactsScreen({super.key});

  @override
  ConsumerState<ContactsScreen> createState() => _ContactsScreenState();
}

class _ContactsScreenState extends ConsumerState<ContactsScreen> {
  String _query = '';

  @override
  Widget build(BuildContext context) {
    final me = ref.watch(currentUidProvider);
    final chats = ref.watch(myChatsProvider).valueOrNull ?? [];
    final q = _query.toLowerCase();

    final people = <({String chatId, String uid, String name})>[];
    if (me != null) {
      for (final chat in chats) {
        if (chat.isDeletedFor(me)) continue;
        final uid = chat.otherUid(me);
        final name = chat.participantNames[uid] ?? '';
        if (name.toLowerCase().contains(q)) people.add((chatId: chat.id, uid: uid, name: name));
      }
      people.sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
    }

    return Scaffold(
      appBar: AppBar(title: const Text('New chat')),
      body: ListView(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 12, 12, 4),
            child: TextField(
              onChanged: (v) => setState(() => _query = v.trim()),
              decoration: InputDecoration(
                hintText: 'Search your chats',
                prefixIcon: const Icon(Icons.search),
                contentPadding: EdgeInsets.zero,
                border: OutlineInputBorder(borderRadius: BorderRadius.circular(30), borderSide: BorderSide.none),
                enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(30), borderSide: BorderSide.none),
                focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(30), borderSide: BorderSide.none),
              ),
            ),
          ),
          _actionTile(
            icon: Icons.group_add,
            color: AppColors.primary,
            title: 'New group',
            subtitle: 'Chat and call with many people',
            onTap: () => context.push('/new-group'),
          ),
          _actionTile(
            icon: Icons.alternate_email,
            color: AppColors.accent,
            title: 'Find by @username',
            subtitle: 'Add a friend with their username',
            onTap: () => context.push('/add-contact'),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 20, 16, 8),
            child: Text(
              'People you chat with',
              style: TextStyle(
                color: AppColors.isDark(context) ? AppColors.accent : AppColors.primary,
                fontWeight: FontWeight.bold,
              ),
            ),
          ),
          if (people.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
              child: Text(
                _query.isEmpty
                    ? 'Nobody yet. Use "Find by @username" to start your first chat.'
                    : 'Nobody matches "$_query".',
                style: TextStyle(color: AppColors.subtext(context)),
              ),
            ),
          for (final person in people) _PersonTile(uid: person.uid, fallbackName: person.name, chatId: person.chatId),
          const SizedBox(height: 24),
        ],
      ),
    );
  }

  Widget _actionTile({
    required IconData icon,
    required Color color,
    required String title,
    required String subtitle,
    required VoidCallback onTap,
  }) {
    return Container(
      color: AppColors.surface(context),
      margin: const EdgeInsets.only(top: 8),
      child: ListTile(
        leading: CircleAvatar(radius: 24, backgroundColor: color, child: Icon(icon, color: Colors.white)),
        title: Text(title, style: const TextStyle(fontWeight: FontWeight.w600)),
        subtitle: Text(subtitle),
        onTap: onTap,
      ),
    );
  }
}

class _PersonTile extends ConsumerWidget {
  const _PersonTile({required this.uid, required this.fallbackName, required this.chatId});

  final String uid;
  final String fallbackName;
  final String chatId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final user = ref.watch(userProvider(uid)).valueOrNull;
    final name = (user != null && user.name.isNotEmpty) ? user.name : fallbackName;
    return Container(
      color: AppColors.surface(context),
      child: ListTile(
        leading: UserAvatar(name: name, photoUrl: user?.photoUrl ?? ''),
        title: Text(name, style: const TextStyle(fontWeight: FontWeight.w600)),
        subtitle: Text(user == null || user.username.isEmpty ? '' : '@${user.username}'),
        onTap: () => context.pushReplacement('/chat/$chatId'),
      ),
    );
  }
}
