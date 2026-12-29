import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../models/chat_list_item.dart';
import '../models/chat_model.dart';
import '../models/group_model.dart';
import '../models/message_model.dart';
import '../providers/providers.dart';
import '../theme/app_theme.dart';
import '../widgets/empty_state.dart';
import '../widgets/user_avatar.dart';
import 'chats_list_screen.dart';

/// Pick up to 5 chats / groups and forward ONE message to them. Gives back how many were sent.
class ForwardScreen extends ConsumerStatefulWidget {
  const ForwardScreen({super.key, required this.message});

  final MessageModel message;

  @override
  ConsumerState<ForwardScreen> createState() => _ForwardScreenState();
}

class _ForwardScreenState extends ConsumerState<ForwardScreen> {
  static const int _maxTargets = 5;
  final Set<String> _selected = {};
  bool _busy = false;

  Future<void> _send(List<ChatListItem> items, List<ChatModel> chats, List<GroupModel> groups) async {
    final me = ref.read(currentUidProvider);
    final myName = ref.read(myUserProvider).valueOrNull?.name ?? 'Someone';
    if (me == null || _selected.isEmpty) return;
    setState(() => _busy = true);

    final fs = ref.read(firestoreServiceProvider);
    final push = ref.read(pushSenderProvider);
    final message = widget.message;
    final extra = <String, Object?>{
      'forwarded': true,
      if (message.audioUrl.isNotEmpty) 'audioUrl': message.audioUrl,
      if (message.videoUrl.isNotEmpty) 'videoUrl': message.videoUrl,
      if (message.duration > 0) 'duration': message.duration,
      if (message.fileUrl.isNotEmpty) 'fileUrl': message.fileUrl,
      if (message.fileUrl.isNotEmpty) 'fileName': message.fileName,
      if (message.fileUrl.isNotEmpty) 'fileSize': message.fileSize,
      if (message.fileUrl.isNotEmpty) 'mime': message.mime,
      if (message.linkPreview != null) 'linkPreview': message.linkPreview!.toMap(),
    };
    final text = message.type == 'text' ? message.text : '';
    final preview = message.previewText;

    var sent = 0;
    for (final item in items.where((i) => _selected.contains(i.id))) {
      try {
        if (item.isGroup) {
          final group = groups.firstWhere((g) => g.id == item.id);
          await fs.sendGroupMessage(
            groupId: group.id,
            me: me,
            myName: myName,
            memberIds: group.members,
            type: message.type,
            preview: preview,
            text: text,
            imageUrl: message.imageUrl,
            ttl: group.disappearAfter, // must match the group's timer (the rules check it)
            extra: extra,
          );
        } else {
          final chat = chats.firstWhere((c) => c.id == item.id);
          await fs.sendMessage(
            chatId: item.id,
            me: me,
            otherUid: item.otherUid,
            type: message.type,
            preview: preview,
            text: text,
            imageUrl: message.imageUrl,
            ttl: chat.disappearAfter,
            extra: extra,
          );
        }
        push.notifyMessage(chatId: item.id, isGroup: item.isGroup, preview: preview);
        sent++;
      } catch (e) {
        debugPrint('Forward to ${item.id} failed: $e');
      }
    }
    if (!mounted) return;
    if (sent == 0) {
      setState(() => _busy = false);
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Could not forward the message.')));
      return;
    }
    context.pop(sent);
  }

  @override
  Widget build(BuildContext context) {
    final me = ref.watch(currentUidProvider);
    final chats = ref.watch(myChatsProvider).valueOrNull ?? <ChatModel>[];
    final groups = ref.watch(myGroupsProvider).valueOrNull ?? <GroupModel>[];
    final items = me == null ? <ChatListItem>[] : buildChatItems(chats, groups, me);

    // Groups set to "only admins can send" are not possible targets for normal members.
    bool canSendTo(ChatListItem i) {
      if (!i.isGroup || me == null) return true;
      final matches = groups.where((g) => g.id == i.id);
      return matches.isEmpty || matches.first.canSend(me);
    }

    return Scaffold(
      appBar: AppBar(title: const Text('Forward to...')),
      body: items.isEmpty
          ? const EmptyState(
              icon: Icons.forward,
              title: 'No chats yet',
              message: 'Start a chat first, then you can forward messages to it.',
            )
          : ListView.separated(
              itemCount: items.length,
              separatorBuilder: (context, index) => Divider(height: 1, indent: 72, color: AppColors.divider(context)),
              itemBuilder: (context, index) {
                final item = items[index];
                return _ForwardTile(
                  item: item,
                  selected: _selected.contains(item.id),
                  enabled: canSendTo(item),
                  onChanged: (value) {
                    setState(() {
                      if (value) {
                        if (_selected.length >= _maxTargets) {
                          ScaffoldMessenger.of(context).showSnackBar(
                            const SnackBar(content: Text('You can forward to 5 chats at most.')),
                          );
                        } else {
                          _selected.add(item.id);
                        }
                      } else {
                        _selected.remove(item.id);
                      }
                    });
                  },
                );
              },
            ),
      floatingActionButton: _selected.isEmpty
          ? null
          : FloatingActionButton.extended(
              onPressed: _busy ? null : () => _send(items, chats, groups),
              icon: _busy
                  ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                  : const Icon(Icons.send_rounded),
              label: Text('Send (${_selected.length})'),
            ),
    );
  }
}

class _ForwardTile extends ConsumerWidget {
  const _ForwardTile({required this.item, required this.selected, required this.enabled, required this.onChanged});

  final ChatListItem item;
  final bool selected;
  final bool enabled;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    var name = item.title;
    var photo = item.photoUrl;
    if (!item.isGroup) {
      final other = ref.watch(userProvider(item.otherUid)).valueOrNull;
      if (other != null && other.name.isNotEmpty) name = other.name;
      photo = other?.photoUrl ?? '';
    }
    return CheckboxListTile(
      value: selected,
      onChanged: enabled ? (v) => onChanged(v ?? false) : null,
      activeColor: AppColors.accent,
      secondary: UserAvatar(name: name, photoUrl: photo),
      title: Text(name, style: const TextStyle(fontWeight: FontWeight.w600)),
      subtitle: Text(enabled ? (item.isGroup ? 'Group' : '') : 'Only admins can send here'),
    );
  }
}
