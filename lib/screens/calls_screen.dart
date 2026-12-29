import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:timeago/timeago.dart' as timeago;

import '../models/call_model.dart';
import '../providers/providers.dart';
import '../services/call_launcher.dart';
import '../theme/app_theme.dart';
import '../utils/helpers.dart';
import '../widgets/empty_state.dart';
import '../widgets/user_avatar.dart';

/// The Calls tab: call history. Swipe left (or long-press) to delete an entry.
/// Tap the phone / camera icon to call back.
class CallsTab extends ConsumerStatefulWidget {
  const CallsTab({super.key});

  @override
  ConsumerState<CallsTab> createState() => _CallsTabState();
}

class _CallsTabState extends ConsumerState<CallsTab> {
  /// Entries I deleted a moment ago (hidden at once, before the database answers).
  final Set<String> _removed = {};

  void _snack(String text) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
  }

  Future<bool> _confirm(String title, String body, String action) async {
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
    return yes == true;
  }

  /// Asks first, then deletes ONE call log entry (only for me).
  Future<bool> _deleteOne(CallModel call, String me) async {
    final yes = await _confirm('Delete this call?', 'It is removed from your call history. The other person keeps theirs.', 'Delete');
    if (!yes) return false;
    try {
      await ref.read(firestoreServiceProvider).hideCall(call.id, me);
      if (mounted) setState(() => _removed.add(call.id));
      return true;
    } catch (e) {
      _snack(friendlyError(e));
      return false;
    }
  }

  Future<void> _deleteAll(List<CallModel> calls, String me) async {
    final yes = await _confirm('Clear call history?', 'All calls are removed from your history. Other people keep theirs.', 'Clear all');
    if (!yes) return;
    try {
      await ref.read(firestoreServiceProvider).hideCalls(calls.map((c) => c.id).toList(), me);
      if (mounted) setState(() => _removed.addAll(calls.map((c) => c.id)));
    } catch (e) {
      _snack(friendlyError(e));
    }
  }

  void _showMenu(CallModel call, String me) {
    showModalBottomSheet<void>(
      context: context,
      builder: (sheetContext) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const SizedBox(height: 8),
            ListTile(
              leading: const Icon(Icons.delete_outline, color: Colors.red),
              title: const Text('Delete call', style: TextStyle(color: Colors.red)),
              onTap: () {
                Navigator.of(sheetContext).pop();
                _deleteOne(call, me);
              },
            ),
            const SizedBox(height: 8),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final me = ref.watch(currentUidProvider);
    final callsAsync = ref.watch(callsProvider);

    final calls = <CallModel>[];
    if (me != null) {
      for (final call in callsAsync.valueOrNull ?? <CallModel>[]) {
        if (!call.hiddenFor.contains(me) && !_removed.contains(call.id)) calls.add(call);
      }
    }
    final now = DateTime.now();
    calls.sort((a, b) => (b.createdAt ?? now).compareTo(a.createdAt ?? now));
    final shown = calls.take(60).toList();

    if (me == null) return const SizedBox.shrink();
    if (callsAsync.isLoading && !callsAsync.hasValue) {
      return const Center(child: CircularProgressIndicator());
    }
    if (callsAsync.hasError && !callsAsync.hasValue) {
      return Center(child: Text('Could not load calls.\n${callsAsync.error}', textAlign: TextAlign.center));
    }
    if (shown.isEmpty) return _buildEmpty();

    return ListView.builder(
      padding: const EdgeInsets.only(bottom: 96),
      itemCount: shown.length + 1,
      itemBuilder: (context, index) {
        if (index == 0) {
          // A small header with "Clear all" (the list can also be cleaned one by one).
          return Container(
            color: AppColors.surface(context),
            padding: const EdgeInsets.fromLTRB(16, 6, 6, 6),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    'Recent calls',
                    style: TextStyle(
                      fontWeight: FontWeight.w800,
                      color: AppColors.isDark(context) ? AppColors.accent : AppColors.primary,
                    ),
                  ),
                ),
                TextButton.icon(
                  onPressed: () => _deleteAll(shown, me),
                  icon: const Icon(Icons.delete_sweep_outlined, size: 18),
                  label: const Text('Clear all'),
                ),
              ],
            ),
          );
        }
        final call = shown[index - 1];
        return Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Dismissible(
              key: ValueKey(call.id),
              direction: DismissDirection.endToStart,
              confirmDismiss: (_) => _deleteOne(call, me),
              background: Container(
                color: Colors.red,
                alignment: Alignment.centerRight,
                padding: const EdgeInsets.only(right: 24),
                child: const Icon(Icons.delete, color: Colors.white),
              ),
              child: _CallTile(call: call, me: me, onLongPress: () => _showMenu(call, me)),
            ),
            Divider(height: 1, indent: 82, color: AppColors.divider(context)),
          ],
        );
      },
    );
  }

  Widget _buildEmpty() {
    return const EmptyState(
      icon: Icons.call_rounded,
      title: 'No calls yet',
      message: 'Open a chat and tap the phone or camera icon at the top to start a voice or video call.',
    );
  }
}

class _CallTile extends ConsumerWidget {
  const _CallTile({required this.call, required this.me, required this.onLongPress});

  final CallModel call;
  final String me;
  final VoidCallback onLongPress;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final outgoing = call.callerId == me;
    final accepted = call.responses[me] == 'accepted';
    final missed = !outgoing && !accepted;

    // Who is shown? The group, or the other person.
    String name;
    String photo;
    String otherUid = '';
    if (call.isGroup) {
      name = call.groupName.isEmpty ? 'Group call' : call.groupName;
      photo = '';
    } else {
      otherUid = outgoing ? (call.receiverIds.isNotEmpty ? call.receiverIds.first : '') : call.callerId;
      final other = otherUid.isEmpty ? null : ref.watch(userProvider(otherUid)).valueOrNull;
      name = other?.name ?? (outgoing ? 'Unknown' : call.callerName);
      photo = other?.photoUrl ?? (outgoing ? '' : call.callerPhotoUrl);
    }

    final IconData arrow = outgoing ? Icons.call_made : (missed ? Icons.call_missed : Icons.call_received);
    final Color arrowColor = missed ? Colors.red : AppColors.accent;
    final time = call.createdAt == null ? 'just now' : timeago.format(call.createdAt!);
    final kind = call.isVideo ? 'Video' : 'Voice';
    final label = outgoing ? 'Outgoing' : (missed ? 'Missed' : 'Incoming');

    return Material(
      color: AppColors.surface(context),
      child: ListTile(
        onLongPress: onLongPress,
        contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
        leading: UserAvatar(name: name, photoUrl: photo, radius: 26),
        title: Row(
          children: [
            if (call.isGroup) ...[
              Icon(Icons.group, size: 16, color: AppColors.subtext(context)),
              const SizedBox(width: 5),
            ],
            Expanded(
              child: Text(
                name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontWeight: FontWeight.w600, color: missed ? Colors.red : AppColors.text(context)),
              ),
            ),
          ],
        ),
        subtitle: Row(
          children: [
            Icon(arrow, size: 15, color: arrowColor),
            const SizedBox(width: 4),
            Flexible(
              child: Text(
                '$label $kind · $time',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(color: AppColors.subtext(context)),
              ),
            ),
          ],
        ),
        trailing: IconButton(
          icon: Icon(
            call.isVideo ? Icons.videocam : Icons.call,
            color: AppColors.isDark(context) ? AppColors.accent : AppColors.primary,
          ),
          tooltip: 'Call again',
          onPressed: () {
            final receivers = call.participants.where((p) => p != me).toList();
            startCall(
              context: context,
              ref: ref,
              channelId: call.channelId,
              isVideo: call.isVideo,
              isGroup: call.isGroup,
              title: name,
              photoUrl: photo,
              receiverIds: receivers,
            );
          },
        ),
      ),
    );
  }
}
