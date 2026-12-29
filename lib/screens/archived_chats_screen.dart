import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../models/chat_model.dart';
import '../models/group_model.dart';
import '../providers/providers.dart';
import '../theme/app_theme.dart';
import '../widgets/chat_menu.dart';
import '../widgets/empty_state.dart';
import 'chats_list_screen.dart';

/// The chats and groups I archived. Long-press one to unarchive it.
class ArchivedChatsScreen extends ConsumerWidget {
  const ArchivedChatsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final me = ref.watch(currentUidProvider);
    final muted = ref.watch(mutedChatsProvider);
    final items = me == null
        ? const []
        : buildChatItems(
            ref.watch(myChatsProvider).valueOrNull ?? <ChatModel>[],
            ref.watch(myGroupsProvider).valueOrNull ?? <GroupModel>[],
            me,
          ).where((i) => i.archived).toList();

    return Scaffold(
      appBar: AppBar(title: const Text('Archived chats')),
      body: items.isEmpty || me == null
          ? const EmptyState(
              icon: Icons.archive_outlined,
              title: 'Nothing archived',
              message: 'Long-press a chat in the Chats tab and choose "Archive chat" to hide it here.',
            )
          : ListView.separated(
              itemCount: items.length,
              separatorBuilder: (context, index) => Divider(height: 1, indent: 82, color: AppColors.divider(context)),
              itemBuilder: (context, index) {
                final item = items[index];
                return ChatTile(
                  item: item,
                  me: me,
                  isMuted: muted.contains(item.id),
                  onTap: () => context.push(item.route),
                  onLongPress: (name) => showChatMenu(context, ref, item, me, name),
                );
              },
            ),
    );
  }
}
