import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../models/chat_list_item.dart';
import '../providers/providers.dart';

/// Asks "are you sure?" and runs [run] if the answer is yes.
Future<void> confirmAndRun(
  BuildContext context, {
  required String title,
  required String body,
  required String action,
  required Future<void> Function() run,
}) async {
  final yes = await showDialog<bool>(
    context: context,
    builder: (dialogContext) => AlertDialog(
      title: Text(title),
      content: Text(body),
      actions: [
        TextButton(onPressed: () => Navigator.of(dialogContext).pop(false), child: const Text('Cancel')),
        TextButton(
          onPressed: () => Navigator.of(dialogContext).pop(true),
          child: Text(action, style: const TextStyle(color: Colors.red)),
        ),
      ],
    ),
  );
  if (yes != true) return;
  try {
    await run();
  } catch (e) {
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Something went wrong. Try again.')));
    }
  }
}

/// The long-press menu of a chat or group: Mute, Archive, Clear chat, Delete chat.
void showChatMenu(BuildContext context, WidgetRef ref, ChatListItem item, String me, String displayName) {
  final isMuted = ref.read(mutedChatsProvider).contains(item.id);
  final fs = ref.read(firestoreServiceProvider);
  showModalBottomSheet<void>(
    context: context,
    builder: (sheetContext) => SafeArea(
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const SizedBox(height: 14),
            Text(displayName, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
            const SizedBox(height: 6),
            ListTile(
              leading: Icon(isMuted ? Icons.notifications_active_outlined : Icons.notifications_off_outlined),
              title: Text(isMuted ? 'Unmute notifications' : 'Mute notifications'),
              onTap: () {
                Navigator.of(sheetContext).pop();
                ref.read(mutedChatsProvider.notifier).toggle(item.id);
              },
            ),
            ListTile(
              leading: Icon(item.archived ? Icons.unarchive_outlined : Icons.archive_outlined),
              title: Text(item.archived ? 'Unarchive chat' : 'Archive chat'),
              subtitle: Text(item.archived ? 'Show it in the Chats list again' : 'Hide it from the Chats list'),
              onTap: () {
                Navigator.of(sheetContext).pop();
                fs.setArchived(item.id, me, !item.archived, isGroup: item.isGroup).catchError((Object e) {
                  debugPrint('archive failed: $e');
                });
              },
            ),
            ListTile(
              leading: const Icon(Icons.cleaning_services_outlined),
              title: const Text('Clear chat'),
              subtitle: const Text('Delete all messages, keep the chat'),
              onTap: () {
                Navigator.of(sheetContext).pop();
                confirmAndRun(
                  context,
                  title: 'Clear this chat?',
                  body: 'All messages are deleted for you. The chat stays in your list. Other people keep their copy.',
                  action: 'Clear',
                  run: () => fs.clearChat(item.id, me, isGroup: item.isGroup),
                );
              },
            ),
            ListTile(
              leading: const Icon(Icons.delete_outline, color: Colors.red),
              title: const Text('Delete chat', style: TextStyle(color: Colors.red)),
              subtitle: const Text('Remove the whole chat from your list'),
              onTap: () {
                Navigator.of(sheetContext).pop();
                confirmAndRun(
                  context,
                  title: 'Delete this chat?',
                  body: 'The whole chat is removed from your list. Other people keep their copy.',
                  action: 'Delete',
                  run: () => fs.deleteChat(item.id, me, isGroup: item.isGroup),
                );
              },
            ),
            const SizedBox(height: 8),
          ],
        ),
      ),
    ),
  );
}
