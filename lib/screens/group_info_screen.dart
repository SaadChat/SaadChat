import 'dart:io';

import 'package:flutter/material.dart';
import 'package:share_plus/share_plus.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:image_picker/image_picker.dart';

import '../models/app_user.dart';
import '../models/group_model.dart';
import '../providers/providers.dart';
import '../services/call_launcher.dart';
import '../services/image_upload_service.dart';
import '../theme/app_theme.dart';
import '../utils/helpers.dart';
import '../widgets/user_avatar.dart';
import 'select_members_screen.dart';

/// Group info: photo, name, members, admin tools (add / remove), group calls, leave.
class GroupInfoScreen extends ConsumerWidget {
  const GroupInfoScreen({super.key, required this.groupId});

  final String groupId;

  void _snack(BuildContext context, String text) {
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
    }
  }

  Future<void> _addMembers(BuildContext context, WidgetRef ref, GroupModel group) async {
    final result = await context.push<List<AppUser>>(
      '/select-members',
      extra: SelectMembersArgs(excludeUids: group.members, title: 'Add members'),
    );
    if (result == null || result.isEmpty) return;
    try {
      await ref.read(firestoreServiceProvider).addGroupMembers(group.id, result.map((u) => u.uid).toList());
      _snack(context, '${result.length} added');
    } catch (e) {
      _snack(context, friendlyError(e));
    }
  }

  Future<void> _remove(BuildContext context, WidgetRef ref, GroupModel group, AppUser user) async {
    final yes = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text('Remove ${user.name}?'),
        content: const Text('They will no longer see this group.'),
        actions: [
          TextButton(onPressed: () => Navigator.of(dialogContext).pop(false), child: const Text('Cancel')),
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('Remove', style: TextStyle(color: Colors.red)),
          ),
        ],
      ),
    );
    if (yes != true) return;
    try {
      await ref.read(firestoreServiceProvider).removeGroupMember(group.id, user.uid);
    } catch (e) {
      _snack(context, friendlyError(e));
    }
  }

  Future<void> _showInvite(BuildContext context, WidgetRef ref, GroupModel group, String me) async {
    final fs = ref.read(firestoreServiceProvider);
    var code = group.inviteCode;
    try {
      if (code.isEmpty) code = await fs.createGroupInvite(group.id, me);
    } catch (e) {
      _snack(context, friendlyError(e));
      return;
    }
    if (!context.mounted) return;
    final link = 'saadchat://join/$code';
    final text = 'Join my group "${group.name}" on SaadChat: $link\n'
        'Or open SaadChat > Settings > Join a group with a code, and type: $code';
    await showModalBottomSheet<void>(
      context: context,
      builder: (sheetContext) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Text('Invite link', style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
              const SizedBox(height: 4),
              const Text('Anybody with this code can join the group. Share it only with people you trust.'),
              const SizedBox(height: 16),
              SelectableText(
                code,
                textAlign: TextAlign.center,
                style: const TextStyle(fontSize: 28, letterSpacing: 4, fontWeight: FontWeight.w800),
              ),
              const SizedBox(height: 16),
              ElevatedButton.icon(
                icon: const Icon(Icons.share),
                label: const Text('Share'),
                onPressed: () {
                  Navigator.of(sheetContext).pop();
                  Share.share(text);
                },
              ),
              OutlinedButton.icon(
                icon: const Icon(Icons.copy),
                label: const Text('Copy link'),
                onPressed: () {
                  Navigator.of(sheetContext).pop();
                  Clipboard.setData(ClipboardData(text: text));
                  _snack(context, 'Link copied');
                },
              ),
              TextButton(
                onPressed: () async {
                  Navigator.of(sheetContext).pop();
                  try {
                    await fs.createGroupInvite(group.id, me, oldCode: code);
                    if (context.mounted) _snack(context, 'New link created. The old one stopped working.');
                  } catch (e) {
                    if (context.mounted) _snack(context, friendlyError(e));
                  }
                },
                child: const Text('Reset link (the old one stops working)'),
              ),
              TextButton(
                onPressed: () async {
                  Navigator.of(sheetContext).pop();
                  try {
                    await fs.revokeGroupInvite(group.id, code);
                    if (context.mounted) _snack(context, 'Invite link turned off.');
                  } catch (e) {
                    if (context.mounted) _snack(context, friendlyError(e));
                  }
                },
                child: const Text('Turn off the link', style: TextStyle(color: Colors.red)),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _setAdmin(BuildContext context, WidgetRef ref, GroupModel group, AppUser user, bool makeAdmin) async {
    try {
      final fs = ref.read(firestoreServiceProvider);
      if (makeAdmin) {
        await fs.makeAdmin(group.id, user.uid);
      } else {
        await fs.dismissAdmin(group.id, user.uid);
      }
      _snack(context, makeAdmin ? '${user.name} is now an admin' : '${user.name} is no longer an admin');
    } catch (e) {
      _snack(context, friendlyError(e));
    }
  }

  Future<void> _leave(BuildContext context, WidgetRef ref, GroupModel group, String me) async {
    final yes = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Leave this group?'),
        content: const Text('You will not get messages or calls from this group any more.'),
        actions: [
          TextButton(onPressed: () => Navigator.of(dialogContext).pop(false), child: const Text('Cancel')),
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('Leave', style: TextStyle(color: Colors.red)),
          ),
        ],
      ),
    );
    if (yes != true) return;
    try {
      await ref.read(firestoreServiceProvider).leaveGroup(group, me);
      if (context.mounted) context.go('/chats');
    } catch (e) {
      _snack(context, friendlyError(e));
    }
  }

  Future<void> _editGroup(BuildContext context, WidgetRef ref, GroupModel group) async {
    final nameController = TextEditingController(text: group.name);
    File? newPhoto;
    var busy = false;

    await showDialog<void>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          title: const Text('Edit group'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              GestureDetector(
                onTap: busy
                    ? null
                    : () async {
                        final picked = await ImagePicker()
                            .pickImage(source: ImageSource.gallery, imageQuality: 80, maxWidth: 900);
                        if (picked != null) setDialogState(() => newPhoto = File(picked.path));
                      },
                child: newPhoto != null
                    ? CircleAvatar(radius: 40, backgroundImage: FileImage(newPhoto!))
                    : UserAvatar(name: group.name, photoUrl: group.photoUrl, radius: 40),
              ),
              const SizedBox(height: 6),
              const Text('Tap the picture to change it', style: TextStyle(fontSize: 12)),
              const SizedBox(height: 12),
              TextField(
                controller: nameController,
                maxLength: 30,
                decoration: const InputDecoration(labelText: 'Group name', counterText: ''),
              ),
            ],
          ),
          actions: [
            TextButton(onPressed: busy ? null : () => Navigator.of(dialogContext).pop(), child: const Text('Cancel')),
            TextButton(
              onPressed: busy
                  ? null
                  : () async {
                      final name = nameController.text.trim();
                      if (name.isEmpty) return;
                      setDialogState(() => busy = true);
                      String? photoUrl;
                      final photo = newPhoto;
                      if (photo != null) {
                        try {
                          photoUrl = await ref.read(imageUploadServiceProvider).uploadImage(
                                file: photo,
                                folder: 'groups',
                              );
                        } on ImageUploadException catch (e) {
                          _snack(context, e.message);
                        }
                      }
                      try {
                        await ref
                            .read(firestoreServiceProvider)
                            .updateGroupInfo(group.id, name: name, photoUrl: photoUrl);
                      } catch (e) {
                        _snack(context, friendlyError(e));
                      }
                      if (dialogContext.mounted) Navigator.of(dialogContext).pop();
                    },
              child: const Text('Save'),
            ),
          ],
        ),
      ),
    );
    nameController.dispose();
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final me = ref.watch(currentUidProvider) ?? '';
    final groupAsync = ref.watch(groupProvider(groupId));
    final group = groupAsync.valueOrNull;

    if (group == null || !group.members.contains(me)) {
      return Scaffold(
        appBar: AppBar(title: const Text('Group info')),
        body: Center(
          child: groupAsync.isLoading
              ? const CircularProgressIndicator()
              : const Text('You are not a member of this group.'),
        ),
      );
    }

    final isAdmin = group.isAdmin(me);
    final canEditInfo = group.canEditInfo(me);
    final canAdd = group.canAddMembers(me);
    final accent = AppColors.isDark(context) ? AppColors.accent : AppColors.primary;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Group info'),
        actions: [
          if (canEditInfo)
            IconButton(
              icon: const Icon(Icons.edit),
              tooltip: 'Edit group',
              onPressed: () => _editGroup(context, ref, group),
            ),
        ],
      ),
      body: ListView(
        children: [
          Container(
            color: AppColors.surface(context),
            padding: EdgeInsets.zero,
            child: Column(
              children: [
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.only(top: 10, bottom: 24),
                  decoration: const BoxDecoration(
                    gradient: LinearGradient(
                      colors: [AppColors.primary, AppColors.dark],
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                    ),
                  ),
                  child: Column(
                    children: [
                      GestureDetector(
                        onTap: group.photoUrl.isEmpty ? null : () => context.push('/image', extra: group.photoUrl),
                        child: Container(
                          padding: const EdgeInsets.all(4),
                          decoration: const BoxDecoration(color: Colors.white, shape: BoxShape.circle),
                          child: UserAvatar(name: group.name, photoUrl: group.photoUrl, radius: 58),
                        ),
                      ),
                      const SizedBox(height: 14),
                      Text(
                        group.name,
                        style: const TextStyle(fontSize: 24, fontWeight: FontWeight.w800, color: Colors.white),
                      ),
                      const SizedBox(height: 4),
                      Text('Group · ${group.members.length} members', style: const TextStyle(color: Colors.white70)),
                    ],
                  ),
                ),
                const SizedBox(height: 18),
                Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    _roundAction(context, Icons.call, 'Voice call', accent, () {
                      startCall(
                        context: context,
                        ref: ref,
                        channelId: group.id,
                        isVideo: false,
                        isGroup: true,
                        title: group.name,
                        photoUrl: group.photoUrl,
                        receiverIds: group.members.where((m) => m != me).toList(),
                      );
                    }),
                    const SizedBox(width: 28),
                    _roundAction(context, Icons.videocam, 'Video call', accent, () {
                      startCall(
                        context: context,
                        ref: ref,
                        channelId: group.id,
                        isVideo: true,
                        isGroup: true,
                        title: group.name,
                        photoUrl: group.photoUrl,
                        receiverIds: group.members.where((m) => m != me).toList(),
                      );
                    }),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: 10),
          Container(
            color: AppColors.surface(context),
            child: Column(
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 14, 16, 4),
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: Text(
                      '${group.members.length} members',
                      style: TextStyle(fontWeight: FontWeight.bold, color: accent),
                    ),
                  ),
                ),
                if (canAdd)
                  ListTile(
                    leading: const CircleAvatar(
                      backgroundColor: AppColors.accent,
                      child: Icon(Icons.person_add, color: Colors.white),
                    ),
                    title: const Text('Add members', style: TextStyle(fontWeight: FontWeight.w600)),
                    onTap: () => _addMembers(context, ref, group),
                  ),
                for (final uid in group.members)
                  _MemberTile(
                    uid: uid,
                    isMe: uid == me,
                    isAdminMember: group.isAdmin(uid),
                    isCreator: uid == group.createdBy,
                    canManage: isAdmin && uid != me,
                    onRemove: (user) => _remove(context, ref, group, user),
                    onMakeAdmin: (user) => _setAdmin(context, ref, group, user, true),
                    onDismissAdmin: (user) => _setAdmin(context, ref, group, user, false),
                  ),
              ],
            ),
          ),
          if (isAdmin) ...[
            const SizedBox(height: 10),
            Container(
              color: AppColors.surface(context),
              child: ListTile(
                leading: Icon(Icons.link, color: accent),
                title: const Text('Invite link', style: TextStyle(fontWeight: FontWeight.w600)),
                subtitle: Text(group.inviteCode.isEmpty ? 'Off. Tap to create a link' : 'On. Tap to share, reset or turn off'),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => _showInvite(context, ref, group, me),
              ),
            ),
            const SizedBox(height: 10),
            Container(
              color: AppColors.surface(context),
              child: ListTile(
                leading: Icon(Icons.admin_panel_settings_outlined, color: accent),
                title: const Text('Group permissions', style: TextStyle(fontWeight: FontWeight.w600)),
                subtitle: const Text('Who can add members, edit info and send messages'),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => context.push('/group/${group.id}/permissions'),
              ),
            ),
          ],
          const SizedBox(height: 10),
          Container(
            color: AppColors.surface(context),
            child: ListTile(
              leading: const Icon(Icons.exit_to_app, color: Colors.red),
              title: const Text('Leave group', style: TextStyle(color: Colors.red, fontWeight: FontWeight.w600)),
              onTap: () => _leave(context, ref, group, me),
            ),
          ),
          const SizedBox(height: 28),
        ],
      ),
    );
  }

  Widget _roundAction(BuildContext context, IconData icon, String label, Color color, VoidCallback onTap) {
    return Column(
      children: [
        InkWell(
          onTap: onTap,
          customBorder: const CircleBorder(),
          child: Container(
            width: 54,
            height: 54,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              border: Border.all(color: color, width: 1.5),
            ),
            child: Icon(icon, color: color),
          ),
        ),
        const SizedBox(height: 6),
        Text(label, style: TextStyle(fontSize: 12, color: AppColors.subtext(context))),
      ],
    );
  }
}

class _MemberTile extends ConsumerWidget {
  const _MemberTile({
    required this.uid,
    required this.isMe,
    required this.isAdminMember,
    required this.isCreator,
    required this.canManage,
    required this.onRemove,
    required this.onMakeAdmin,
    required this.onDismissAdmin,
  });

  final String uid;
  final bool isMe;
  final bool isAdminMember;
  final bool isCreator;

  /// The viewer is an admin and this is somebody else.
  final bool canManage;
  final void Function(AppUser user) onRemove;
  final void Function(AppUser user) onMakeAdmin;
  final void Function(AppUser user) onDismissAdmin;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final user = ref.watch(userProvider(uid)).valueOrNull;
    final name = user?.name ?? '...';
    return ListTile(
      leading: UserAvatar(name: name, photoUrl: user?.photoUrl ?? ''),
      title: Text(isMe ? '$name (You)' : name, style: const TextStyle(fontWeight: FontWeight.w600)),
      subtitle: Text(user == null || user.username.isEmpty ? '' : '@${user.username}'),
      onTap: isMe ? null : () => context.push('/profile/$uid'),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (isAdminMember)
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
              decoration: BoxDecoration(
                color: AppColors.accent.withAlpha(40),
                borderRadius: BorderRadius.circular(8),
              ),
              child: Text(
                isCreator ? 'Creator' : 'Admin',
                style: const TextStyle(fontSize: 12, color: AppColors.accent, fontWeight: FontWeight.bold),
              ),
            ),
          if (canManage && user != null)
            PopupMenuButton<String>(
              tooltip: 'Manage',
              onSelected: (value) {
                if (value == 'make') onMakeAdmin(user);
                if (value == 'dismiss') onDismissAdmin(user);
                if (value == 'remove') onRemove(user);
              },
              itemBuilder: (context) => [
                if (!isAdminMember) const PopupMenuItem<String>(value: 'make', child: Text('Make admin')),
                if (isAdminMember && !isCreator) const PopupMenuItem<String>(value: 'dismiss', child: Text('Remove as admin')),
                if (!isCreator)
                  const PopupMenuItem<String>(
                    value: 'remove',
                    child: Text('Remove from group', style: TextStyle(color: Colors.red)),
                  ),
              ],
            ),
        ],
      ),
    );
  }
}
