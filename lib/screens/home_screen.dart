import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../providers/providers.dart';
import '../theme/app_theme.dart';
import 'calls_screen.dart';
import 'chats_list_screen.dart';
import 'status_tab.dart';

/// The home screen: three tabs (Chats | Status | Calls) under a green header.
class HomeScreen extends ConsumerStatefulWidget {
  const HomeScreen({super.key});

  @override
  ConsumerState<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends ConsumerState<HomeScreen> with SingleTickerProviderStateMixin {
  late final TabController _tabs;

  @override
  void initState() {
    super.initState();
    _tabs = TabController(length: 3, vsync: this);
    _tabs.addListener(() {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _tabs.dispose();
    super.dispose();
  }

  Widget _tabLabel(String text, {int badge = 0}) {
    return Tab(
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(text, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 15)),
          if (badge > 0) ...[
            const SizedBox(width: 6),
            Container(
              constraints: const BoxConstraints(minWidth: 20, minHeight: 20),
              padding: const EdgeInsets.symmetric(horizontal: 6),
              decoration: BoxDecoration(color: AppColors.accent, borderRadius: BorderRadius.circular(10)),
              alignment: Alignment.center,
              child: Text(
                badge > 99 ? '99+' : '$badge',
                style: const TextStyle(color: Colors.white, fontSize: 11.5, fontWeight: FontWeight.bold),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget? _buildFab() {
    switch (_tabs.index) {
      case 0:
        return FloatingActionButton(
          heroTag: null,
          tooltip: 'New chat',
          onPressed: () => context.push('/contacts'),
          child: const Icon(Icons.chat_rounded),
        );
      case 1:
        return Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            FloatingActionButton.small(
              heroTag: null,
              tooltip: 'Text status',
              backgroundColor: AppColors.surface(context),
              foregroundColor: AppColors.primary,
              onPressed: () => context.push('/status-compose'),
              child: const Icon(Icons.edit),
            ),
            const SizedBox(height: 12),
            FloatingActionButton(
              heroTag: null,
              tooltip: 'Photo status',
              onPressed: () => startPhotoStatus(context),
              child: const Icon(Icons.photo_camera),
            ),
          ],
        );
      default:
        return FloatingActionButton(
          heroTag: null,
          tooltip: 'New call',
          onPressed: () => context.push('/contacts'),
          child: const Icon(Icons.add_call),
        );
    }
  }

  @override
  Widget build(BuildContext context) {
    final me = ref.watch(currentUidProvider);
    var totalUnread = 0;
    if (me != null) {
      final items = buildChatItems(
        ref.watch(myChatsProvider).valueOrNull ?? [],
        ref.watch(myGroupsProvider).valueOrNull ?? [],
        me,
      );
      for (final item in items) {
        if (!item.archived) totalUnread += item.cleared ? 0 : item.unread;
      }
    }

    return Scaffold(
      appBar: AppBar(
        title: const Text('SaadChat', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 22)),
        actions: [
          PopupMenuButton<String>(
            onSelected: (value) {
              if (value == 'group') context.push('/new-group');
              if (value == 'add') context.push('/add-contact');
              if (value == 'profile' && me != null) context.push('/profile/$me');
              if (value == 'settings') context.push('/settings');
            },
            itemBuilder: (context) => const [
              PopupMenuItem(value: 'group', child: Text('New group')),
              PopupMenuItem(value: 'add', child: Text('Find by @username')),
              PopupMenuItem(value: 'profile', child: Text('My profile')),
              PopupMenuItem(value: 'settings', child: Text('Settings')),
            ],
          ),
        ],
        bottom: TabBar(
          controller: _tabs,
          indicatorColor: AppColors.accent,
          indicatorWeight: 3.5,
          labelColor: Colors.white,
          unselectedLabelColor: Colors.white70,
          tabs: [
            _tabLabel('Chats', badge: totalUnread),
            _tabLabel('Status'),
            _tabLabel('Calls'),
          ],
        ),
      ),
      body: TabBarView(
        controller: _tabs,
        children: const [
          ChatsTab(),
          StatusTab(),
          CallsTab(),
        ],
      ),
      floatingActionButton: _buildFab(),
    );
  }
}
