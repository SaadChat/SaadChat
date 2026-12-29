import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:timeago/timeago.dart' as timeago;

import '../models/chat_list_item.dart';
import '../models/chat_model.dart';
import '../models/group_model.dart';
import '../providers/providers.dart';
import '../theme/app_theme.dart';
import '../widgets/chat_menu.dart';
import '../widgets/empty_state.dart';
import '../widgets/user_avatar.dart';

/// Builds the rows of the chats list from 1-to-1 chats and groups.
List<ChatListItem> buildChatItems(List<ChatModel> chats, List<GroupModel> groups, String me) {
  final items = <ChatListItem>[
    for (final chat in chats)
      if (chat.lastMessage.isNotEmpty && !chat.isDeletedFor(me)) ChatListItem.fromChat(chat, me),
    for (final group in groups)
      // A group with no messages yet is still shown, so you can open it.
      if (!group.isDeletedFor(me)) ChatListItem.fromGroup(group, me),
  ];
  final now = DateTime.now();
  items.sort((a, b) => (b.lastMessageTime ?? now).compareTo(a.lastMessageTime ?? now));
  return items;
}

/// The Chats tab: status row, search bar and the list of chats and groups.
class ChatsTab extends ConsumerStatefulWidget {
  const ChatsTab({super.key});

  @override
  ConsumerState<ChatsTab> createState() => _ChatsTabState();
}

class _ChatsTabState extends ConsumerState<ChatsTab> {
  final _searchController = TextEditingController();
  String _query = '';

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final me = ref.watch(currentUidProvider);
    final chatsAsync = ref.watch(myChatsProvider);
    final groupsAsync = ref.watch(myGroupsProvider);
    final muted = ref.watch(mutedChatsProvider);

    if (me == null) return const SizedBox.shrink();
    if (chatsAsync.isLoading && !chatsAsync.hasValue) {
      return const Center(child: CircularProgressIndicator());
    }
    if (chatsAsync.hasError && !chatsAsync.hasValue) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Text('Could not load chats.\n${chatsAsync.error}', textAlign: TextAlign.center),
        ),
      );
    }

    final items = buildChatItems(
      chatsAsync.valueOrNull ?? <ChatModel>[],
      groupsAsync.valueOrNull ?? <GroupModel>[],
      me,
    );
    final visible = items.where((i) => !i.archived).toList();
    final archivedCount = items.length - visible.length;
    final filtered = _query.isEmpty ? visible : visible.where((i) => i.title.toLowerCase().contains(_query)).toList();

    return ListView.builder(
      padding: const EdgeInsets.only(bottom: 96),
      // 0 = search bar, then the chats (or one empty-state card). Status lives in its own tab.
      // 0 = search bar, 1 = "Archived" (only when there are archived chats), then the chats
      itemCount: 2 + (filtered.isEmpty ? 1 : filtered.length),
      itemBuilder: (context, index) {
        if (index == 0) return _buildSearchBar();
        if (index == 1) {
          if (archivedCount == 0 || _query.isNotEmpty) return const SizedBox.shrink();
          return Material(
            color: AppColors.surface(context),
            child: ListTile(
              leading: Icon(Icons.archive_outlined, color: AppColors.subtext(context)),
              title: const Text('Archived', style: TextStyle(fontWeight: FontWeight.w600)),
              trailing: Text('$archivedCount', style: TextStyle(color: AppColors.subtext(context))),
              onTap: () => context.push('/archived'),
            ),
          );
        }
        if (filtered.isEmpty) return SizedBox(height: 420, child: _buildEmpty());
        final item = filtered[index - 2];
        return Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ChatTile(
              item: item,
              me: me,
              isMuted: muted.contains(item.id),
              onTap: () => context.push(item.route),
              onLongPress: (name) => showChatMenu(context, ref, item, me, name),
            ),
            Divider(height: 1, indent: 82, color: AppColors.divider(context)),
          ],
        );
      },
    );
  }

  Widget _buildSearchBar() {
    return Container(
      color: AppColors.surface(context),
      padding: const EdgeInsets.fromLTRB(14, 4, 14, 12),
      child: SizedBox(
        height: 44,
        child: TextField(
          controller: _searchController,
          onChanged: (value) => setState(() => _query = value.trim().toLowerCase()),
          decoration: InputDecoration(
            hintText: 'Search chats',
            prefixIcon: const Icon(Icons.search),
            filled: true,
            fillColor: AppColors.isDark(context) ? const Color(0xFF2A3942) : const Color(0xFFF0F2F5),
            contentPadding: EdgeInsets.zero,
            suffixIcon: _query.isEmpty
                ? null
                : IconButton(
                    icon: const Icon(Icons.close),
                    onPressed: () {
                      _searchController.clear();
                      setState(() => _query = '');
                    },
                  ),
            border: OutlineInputBorder(borderRadius: BorderRadius.circular(30), borderSide: BorderSide.none),
            enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(30), borderSide: BorderSide.none),
            focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(30), borderSide: BorderSide.none),
          ),
        ),
      ),
    );
  }

  Widget _buildEmpty() {
    final searching = _query.isNotEmpty;
    return EmptyState(
      icon: searching ? Icons.search_off : Icons.chat_bubble_outline_rounded,
      title: searching ? 'No chat found' : 'Start your first chat',
      message: searching
          ? 'Nothing matches "$_query".'
          : 'Tap the green button to find a friend by @username,\nor make a group.',
      actionLabel: searching ? null : 'New chat',
      onAction: searching ? null : () => context.push('/contacts'),
    );
  }
}

class ChatTile extends ConsumerWidget {
  const ChatTile({
    super.key,
    required this.item,
    required this.me,
    required this.isMuted,
    required this.onTap,
    required this.onLongPress,
  });

  final ChatListItem item;
  final String me;
  final bool isMuted;
  final VoidCallback onTap;
  final void Function(String displayName) onLongPress;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    var name = item.title;
    var photoUrl = item.photoUrl;
    if (!item.isGroup) {
      final other = ref.watch(userProvider(item.otherUid)).valueOrNull;
      if (other != null && other.name.isNotEmpty) name = other.name;
      photoUrl = other?.photoUrl ?? '';
    }

    final unread = item.cleared ? 0 : item.unread;
    final lastTime = item.cleared ? null : item.lastMessageTime;
    final mine = item.lastMessageSenderId == me;
    final preview = item.cleared
        ? 'No messages'
        : item.lastMessage.isEmpty
            ? (item.isGroup ? 'You were added to this group' : '')
            : (mine && !item.isGroup ? 'You: ${item.lastMessage}' : item.lastMessage);
    final accent = AppColors.isDark(context) ? AppColors.accent : AppColors.primary;

    return Material(
      color: AppColors.surface(context),
      child: InkWell(
        onTap: onTap,
        onLongPress: () => onLongPress(name),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          child: Row(
            children: [
              UserAvatar(name: name, photoUrl: photoUrl, radius: 28),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        if (item.isGroup)
                          Padding(
                            padding: const EdgeInsets.only(right: 5),
                            child: Icon(Icons.group, size: 16, color: AppColors.subtext(context)),
                          ),
                        Expanded(
                          child: Text(
                            name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 16.5,
                              fontWeight: FontWeight.w600,
                              color: AppColors.text(context),
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Text(
                          lastTime == null ? '' : timeago.format(lastTime, locale: 'en_short'),
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: unread > 0 ? FontWeight.w700 : FontWeight.normal,
                            color: unread > 0 ? accent : AppColors.subtext(context),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            preview,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 14,
                              color: unread > 0 ? AppColors.text(context) : AppColors.subtext(context),
                              fontWeight: unread > 0 ? FontWeight.w600 : FontWeight.normal,
                            ),
                          ),
                        ),
                        if (isMuted)
                          Padding(
                            padding: const EdgeInsets.only(left: 6),
                            child: Icon(Icons.notifications_off, size: 16, color: AppColors.subtext(context)),
                          ),
                        if (unread > 0)
                          Container(
                            margin: const EdgeInsets.only(left: 8),
                            constraints: const BoxConstraints(minWidth: 22, minHeight: 22),
                            padding: const EdgeInsets.symmetric(horizontal: 6),
                            decoration: BoxDecoration(
                              color: AppColors.accent,
                              borderRadius: BorderRadius.circular(11),
                            ),
                            alignment: Alignment.center,
                            child: Text(
                              unread > 99 ? '99+' : '$unread',
                              style: const TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.bold),
                            ),
                          ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
