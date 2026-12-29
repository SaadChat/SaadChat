import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:timeago/timeago.dart' as timeago;

import '../models/starred_message.dart';
import '../providers/providers.dart';
import '../theme/app_theme.dart';
import '../widgets/empty_state.dart';

/// My starred messages (a private list: only I can read it). Swipe left to un-star.
class StarredScreen extends ConsumerWidget {
  const StarredScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final me = ref.watch(currentUidProvider);
    final now = DateTime.now();
    final items = [...(ref.watch(starredProvider).valueOrNull ?? <StarredMessage>[])]
      ..sort((a, b) => (b.messageTime ?? now).compareTo(a.messageTime ?? now));

    return Scaffold(
      appBar: AppBar(title: const Text('Starred messages')),
      body: items.isEmpty || me == null
          ? const EmptyState(
              icon: Icons.star_border_rounded,
              title: 'No starred messages',
              message: 'Long-press a message and choose "Star" to keep it here.',
            )
          : ListView.separated(
              itemCount: items.length,
              separatorBuilder: (context, index) => Divider(height: 1, color: AppColors.divider(context)),
              itemBuilder: (context, index) {
                final item = items[index];
                return Dismissible(
                  key: ValueKey(item.id),
                  direction: DismissDirection.endToStart,
                  background: Container(
                    color: Colors.red,
                    alignment: Alignment.centerRight,
                    padding: const EdgeInsets.only(right: 24),
                    child: const Icon(Icons.star_border, color: Colors.white),
                  ),
                  onDismissed: (_) => ref.read(firestoreServiceProvider).unstarMessage(me, item.id),
                  child: Material(
                    color: AppColors.surface(context),
                    child: ListTile(
                      leading: const Icon(Icons.star, color: Colors.amber),
                      title: Text(
                        item.senderName.isEmpty ? item.chatTitle : '${item.chatTitle} • ${item.senderName}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 14),
                      ),
                      subtitle: Text(item.preview, maxLines: 2, overflow: TextOverflow.ellipsis),
                      trailing: Text(
                        item.messageTime == null ? '' : timeago.format(item.messageTime!),
                        style: TextStyle(fontSize: 12, color: AppColors.subtext(context)),
                      ),
                      onTap: () => context.push(item.isGroup ? '/group/${item.chatId}' : '/chat/${item.chatId}'),
                    ),
                  ),
                );
              },
            ),
    );
  }
}
