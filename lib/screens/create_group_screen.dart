import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:image_picker/image_picker.dart';

import '../models/app_user.dart';
import '../providers/providers.dart';
import '../services/image_upload_service.dart';
import '../theme/app_theme.dart';
import '../utils/helpers.dart';
import '../widgets/user_avatar.dart';
import 'select_members_screen.dart';

/// Create a group: name, optional photo, and at least 2 other people.
class CreateGroupScreen extends ConsumerStatefulWidget {
  const CreateGroupScreen({super.key});

  @override
  ConsumerState<CreateGroupScreen> createState() => _CreateGroupScreenState();
}

class _CreateGroupScreenState extends ConsumerState<CreateGroupScreen> {
  final _name = TextEditingController();
  final _picker = ImagePicker();
  final List<AppUser> _members = [];
  File? _photo;
  bool _busy = false;

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  void _snack(String text) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
  }

  Future<void> _pickPhoto() async {
    try {
      final picked = await _picker.pickImage(source: ImageSource.gallery, imageQuality: 80, maxWidth: 900);
      if (picked != null) setState(() => _photo = File(picked.path));
    } catch (e) {
      _snack('Could not open the gallery.');
    }
  }

  Future<void> _addPeople() async {
    final result = await context.push<List<AppUser>>(
      '/select-members',
      extra: SelectMembersArgs(
        excludeUids: _members.map((m) => m.uid).toList(),
        title: 'Add participants',
      ),
    );
    if (result == null || !mounted) return;
    setState(() {
      for (final user in result) {
        if (!_members.any((m) => m.uid == user.uid)) _members.add(user);
      }
    });
  }

  Future<void> _create() async {
    final name = _name.text.trim();
    final me = ref.read(currentUidProvider);
    if (me == null) return;
    if (name.isEmpty) {
      _snack('Please enter a group name.');
      return;
    }
    if (_members.length < 2) {
      _snack('Add at least 2 people to make a group.');
      return;
    }
    setState(() => _busy = true);
    try {
      var photoUrl = '';
      final photo = _photo;
      if (photo != null) {
        try {
          photoUrl = await ref.read(imageUploadServiceProvider).uploadImage(file: photo, folder: 'groups');
        } on ImageUploadException catch (e) {
          _snack('Group photo not saved: ${e.message}');
        }
      }
      final groupId = await ref.read(firestoreServiceProvider).createGroup(
            creatorId: me,
            name: name,
            photoUrl: photoUrl,
            otherMemberIds: _members.map((m) => m.uid).toList(),
          );
      if (!mounted) return;
      context.pushReplacement('/group/$groupId');
    } catch (e) {
      if (!mounted) return;
      setState(() => _busy = false);
      _snack(friendlyError(e));
    }
  }

  @override
  Widget build(BuildContext context) {
    final subtext = AppColors.subtext(context);
    return Scaffold(
      appBar: AppBar(title: const Text('New group')),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(20),
          children: [
            Center(
              child: GestureDetector(
                onTap: _busy ? null : _pickPhoto,
                child: Stack(
                  children: [
                    if (_photo != null)
                      CircleAvatar(radius: 52, backgroundImage: FileImage(_photo!))
                    else
                      CircleAvatar(
                        radius: 52,
                        backgroundColor: AppColors.divider(context),
                        child: Icon(Icons.groups_rounded, size: 52, color: subtext),
                      ),
                    Positioned(
                      right: 0,
                      bottom: 0,
                      child: CircleAvatar(
                        radius: 18,
                        backgroundColor: AppColors.primary,
                        child: const Icon(Icons.camera_alt, size: 18, color: Colors.white),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 8),
            Center(child: Text('Group photo (optional)', style: TextStyle(color: subtext))),
            const SizedBox(height: 24),
            TextField(
              controller: _name,
              maxLength: 30,
              textCapitalization: TextCapitalization.words,
              decoration: const InputDecoration(
                labelText: 'Group name',
                counterText: '',
                prefixIcon: Icon(Icons.group_outlined),
              ),
            ),
            const SizedBox(height: 20),
            Row(
              children: [
                Expanded(
                  child: Text(
                    'Participants (${_members.length})',
                    style: TextStyle(
                      fontWeight: FontWeight.bold,
                      color: AppColors.isDark(context) ? AppColors.accent : AppColors.primary,
                    ),
                  ),
                ),
                TextButton.icon(
                  onPressed: _busy ? null : _addPeople,
                  icon: const Icon(Icons.person_add_alt_1),
                  label: const Text('Add people'),
                ),
              ],
            ),
            if (_members.isEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 12),
                child: Text('Pick at least 2 people you chat with, or add them by @username.',
                    style: TextStyle(color: subtext)),
              ),
            for (final user in _members)
              Container(
                margin: const EdgeInsets.only(bottom: 6),
                decoration: BoxDecoration(
                  color: AppColors.surface(context),
                  borderRadius: BorderRadius.circular(14),
                ),
                child: ListTile(
                  leading: UserAvatar(name: user.name, photoUrl: user.photoUrl),
                  title: Text(user.name, style: const TextStyle(fontWeight: FontWeight.w600)),
                  subtitle: Text(user.username.isEmpty ? '' : '@${user.username}'),
                  trailing: IconButton(
                    icon: const Icon(Icons.close),
                    onPressed: _busy ? null : () => setState(() => _members.remove(user)),
                  ),
                ),
              ),
            const SizedBox(height: 20),
            ElevatedButton(
              onPressed: _busy ? null : _create,
              child: _busy
                  ? const SizedBox(
                      width: 22,
                      height: 22,
                      child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                    )
                  : const Text('Create group', style: TextStyle(fontSize: 16)),
            ),
          ],
        ),
      ),
    );
  }
}
