import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../models/app_user.dart';
import '../providers/providers.dart';
import '../services/user_lookup.dart';
import '../theme/app_theme.dart';
import '../utils/helpers.dart';
import '../widgets/user_avatar.dart';

class SelectMembersArgs {
  const SelectMembersArgs({this.excludeUids = const [], this.title = 'Select members'});

  /// People already in the group.
  final List<String> excludeUids;
  final String title;
}

/// Pick people for a group: people you already chat with, or any @username.
/// Gives back a List<AppUser> with context.pop(list).
class SelectMembersScreen extends ConsumerStatefulWidget {
  const SelectMembersScreen({super.key, required this.args});

  final SelectMembersArgs args;

  @override
  ConsumerState<SelectMembersScreen> createState() => _SelectMembersScreenState();
}

class _SelectMembersScreenState extends ConsumerState<SelectMembersScreen> {
  final _addController = TextEditingController();
  final Map<String, AppUser> _selected = {};
  List<AppUser> _known = [];
  bool _loading = true;
  bool _adding = false;
  String _query = '';

  @override
  void initState() {
    super.initState();
    _loadKnownPeople();
  }

  @override
  void dispose() {
    _addController.dispose();
    super.dispose();
  }

  void _snack(String text) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
  }

  /// People I already chat with (they are easy to pick).
  Future<void> _loadKnownPeople() async {
    final me = ref.read(currentUidProvider);
    final fs = ref.read(firestoreServiceProvider);
    try {
      final chats = await fs.myChatsStream(me ?? '').first;
      final uids = <String>{};
      for (final chat in chats) {
        if (me == null || chat.isDeletedFor(me)) continue;
        final other = chat.otherUid(me);
        if (!widget.args.excludeUids.contains(other)) uids.add(other);
      }
      final users = await Future.wait(uids.map(fs.getUser));
      if (!mounted) return;
      setState(() {
        _known = users.whereType<AppUser>().toList()
          ..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _loading = false);
      _snack(friendlyError(e));
    }
  }

  Future<void> _addByUsername() async {
    final text = _addController.text.trim();
    if (text.isEmpty || _adding) return;
    setState(() => _adding = true);
    try {
      final user = await lookupUser(ref.read(firestoreServiceProvider), text);
      if (!mounted) return;
      if (user == null) {
        _snack('"$text" was not found on SaadChat.');
      } else if (user.uid == ref.read(currentUidProvider)) {
        _snack('You are already in the group.');
      } else if (widget.args.excludeUids.contains(user.uid)) {
        _snack('${user.name} is already in the group.');
      } else {
        setState(() {
          _selected[user.uid] = user;
          _addController.clear();
        });
      }
    } catch (e) {
      _snack(friendlyError(e));
    }
    if (mounted) setState(() => _adding = false);
  }

  void _toggle(AppUser user, bool value) {
    setState(() {
      if (value) {
        _selected[user.uid] = user;
      } else {
        _selected.remove(user.uid);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final q = _query.toLowerCase();
    final known = _known.where((u) => u.name.toLowerCase().contains(q) || u.username.contains(q)).toList();
    final knownIds = _known.map((u) => u.uid).toSet();
    final manual = _selected.values.where((u) => !knownIds.contains(u.uid)).toList();

    return Scaffold(
      appBar: AppBar(title: Text(widget.args.title)),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 12, 12, 8),
            child: TextField(
              controller: _addController,
              autocorrect: false,
              textInputAction: TextInputAction.done,
              onSubmitted: (_) => _addByUsername(),
              decoration: InputDecoration(
                hintText: 'Add by @username',
                prefixIcon: const Icon(Icons.alternate_email),
                suffixIcon: _adding
                    ? const Padding(
                        padding: EdgeInsets.all(14),
                        child: SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2)),
                      )
                    : IconButton(
                        icon: const Icon(Icons.add_circle, color: AppColors.primary),
                        onPressed: _addByUsername,
                      ),
              ),
            ),
          ),
          Expanded(
            child: _loading
                ? const Center(child: CircularProgressIndicator())
                : ListView(
                    children: [
                      if (manual.isNotEmpty) ...[
                        _sectionTitle('Added by @username'),
                        for (final user in manual)
                          CheckboxListTile(
                            value: true,
                            onChanged: (v) => _toggle(user, v ?? false),
                            secondary: UserAvatar(name: user.name, photoUrl: user.photoUrl),
                            title: Text(user.name),
                            subtitle: Text('@${user.username}'),
                            activeColor: AppColors.accent,
                          ),
                      ],
                      _sectionTitle('People you chat with'),
                      if (_known.isNotEmpty)
                        Padding(
                          padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
                          child: TextField(
                            onChanged: (v) => setState(() => _query = v.trim()),
                            decoration: const InputDecoration(
                              hintText: 'Search',
                              prefixIcon: Icon(Icons.search),
                            ),
                          ),
                        ),
                      if (known.isEmpty)
                        Padding(
                          padding: const EdgeInsets.all(16),
                          child: Text(
                            'Nobody to show here. Use the box above to add people by @username.',
                            style: TextStyle(color: AppColors.subtext(context)),
                          ),
                        ),
                      for (final user in known)
                        CheckboxListTile(
                          value: _selected.containsKey(user.uid),
                          onChanged: (v) => _toggle(user, v ?? false),
                          secondary: UserAvatar(name: user.name, photoUrl: user.photoUrl),
                          title: Text(user.name),
                          subtitle: Text(user.username.isEmpty ? '' : '@${user.username}'),
                          activeColor: AppColors.accent,
                        ),
                      const SizedBox(height: 90),
                    ],
                  ),
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _selected.isEmpty ? null : () => context.pop(_selected.values.toList()),
        backgroundColor: _selected.isEmpty ? Colors.grey : AppColors.accent,
        icon: const Icon(Icons.check),
        label: Text('Done (${_selected.length})'),
      ),
    );
  }

  Widget _sectionTitle(String text) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 6),
      child: Text(
        text,
        style: TextStyle(
          color: AppColors.isDark(context) ? AppColors.accent : AppColors.primary,
          fontWeight: FontWeight.bold,
        ),
      ),
    );
  }
}
