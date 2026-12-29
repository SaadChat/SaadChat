import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../providers/providers.dart';
import '../theme/app_theme.dart';
import '../utils/helpers.dart';

/// Group permissions (admins only): who can add members, edit the group, send messages.
class GroupPermissionsScreen extends ConsumerWidget {
  const GroupPermissionsScreen({super.key, required this.groupId});

  final String groupId;

  Future<void> _set(BuildContext context, WidgetRef ref, Map<String, String> current, String key, String value) async {
    try {
      await ref.read(firestoreServiceProvider).setGroupPermissions(groupId, {...current, key: value});
    } catch (e) {
      if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(friendlyError(e))));
    }
  }

  Widget _section(
    BuildContext context,
    WidgetRef ref,
    Map<String, String> current, {
    required String key,
    required String title,
    required String hint,
    required String selected,
  }) {
    return Container(
      color: AppColors.surface(context),
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(title, style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: AppColors.text(context))),
          const SizedBox(height: 4),
          Text(hint, style: TextStyle(color: AppColors.subtext(context), fontSize: 13)),
          const SizedBox(height: 12),
          SizedBox(
            width: double.infinity,
            child: SegmentedButton<String>(
              segments: const [
                ButtonSegment(value: 'admins', label: Text('Only admins')),
                ButtonSegment(value: 'all', label: Text('All members')),
              ],
              selected: {selected},
              onSelectionChanged: (values) => _set(context, ref, current, key, values.first),
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final me = ref.watch(currentUidProvider) ?? '';
    final groupAsync = ref.watch(groupProvider(groupId));
    final group = groupAsync.valueOrNull;

    if (group == null || !group.isAdmin(me)) {
      return Scaffold(
        appBar: AppBar(title: const Text('Group permissions')),
        body: Center(
          child: groupAsync.isLoading
              ? const CircularProgressIndicator()
              : const Text('Only group admins can change permissions.'),
        ),
      );
    }

    final current = group.permissions;
    return Scaffold(
      appBar: AppBar(title: const Text('Group permissions')),
      body: ListView(
        padding: const EdgeInsets.only(top: 10, bottom: 30),
        children: [
          _section(
            context,
            ref,
            current,
            key: 'editInfo',
            title: 'Edit group info',
            hint: 'Who can change the group name and picture.',
            selected: group.editInfoPolicy,
          ),
          _section(
            context,
            ref,
            current,
            key: 'addMembers',
            title: 'Add members',
            hint: 'Who can add new people to the group.',
            selected: group.addMembersPolicy,
          ),
          _section(
            context,
            ref,
            current,
            key: 'sendMessages',
            title: 'Send messages',
            hint: '"Only admins" turns the group into an announcement channel.',
            selected: group.sendPolicy == 'admins' ? 'admins' : 'all',
          ),
          Padding(
            padding: const EdgeInsets.all(16),
            child: Text(
              'Admins can always do everything. Only admins can remove members, make other people admins and change these settings.',
              style: TextStyle(color: AppColors.subtext(context), fontSize: 13, height: 1.4),
            ),
          ),
        ],
      ),
    );
  }
}
