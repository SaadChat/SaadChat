import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:share_plus/share_plus.dart';

import '../models/app_user.dart';
import '../providers/providers.dart';
import '../services/user_lookup.dart';
import '../theme/app_theme.dart';
import '../utils/helpers.dart';
import '../widgets/user_avatar.dart';

enum _SearchState { idle, searching, found, notFound, itsMe }

/// Find a person by @username and start chatting. Nobody is saved in your
/// phone contacts, and there is no search by phone number.
class AddContactScreen extends ConsumerStatefulWidget {
  const AddContactScreen({super.key});

  @override
  ConsumerState<AddContactScreen> createState() => _AddContactScreenState();
}

class _AddContactScreenState extends ConsumerState<AddContactScreen> {
  final _controller = TextEditingController();
  _SearchState _state = _SearchState.idle;
  AppUser? _found;
  String _searched = '';

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _search() async {
    final text = _controller.text.trim();
    if (text.isEmpty) return;
    FocusScope.of(context).unfocus();
    setState(() {
      _state = _SearchState.searching;
      _found = null;
      _searched = text;
    });
    try {
      final user = await lookupUser(ref.read(firestoreServiceProvider), text);
      if (!mounted) return;
      if (user == null) {
        setState(() => _state = _SearchState.notFound);
      } else if (user.uid == ref.read(currentUidProvider)) {
        setState(() => _state = _SearchState.itsMe);
      } else {
        setState(() {
          _found = user;
          _state = _SearchState.found;
        });
      }
    } catch (e) {
      if (!mounted) return;
      setState(() => _state = _SearchState.idle);
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(friendlyError(e))));
    }
  }

  Future<void> _openChat(AppUser user) async {
    final me = ref.read(currentUidProvider);
    if (me == null) return;
    final myName = ref.read(myUserProvider).valueOrNull?.name ?? '';
    try {
      final chatId = await ref.read(firestoreServiceProvider).getOrCreateChat(
            myUid: me,
            myName: myName,
            otherUid: user.uid,
            otherName: user.name,
          );
      if (!mounted) return;
      context.pushReplacement('/chat/$chatId');
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(friendlyError(e))));
    }
  }

  void _invite() {
    final username = ref.read(myUserProvider).valueOrNull?.username ?? '';
    final hint = username.isEmpty ? '' : ' Find me as @$username.';
    Share.share('Hi! I am using SaadChat. Join me and let us chat there.$hint');
  }

  @override
  Widget build(BuildContext context) {
    final subtext = AppColors.subtext(context);
    return Scaffold(
      appBar: AppBar(title: const Text('Add contact')),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(20),
          children: [
            Text(
              'Type the @username of your friend. Usernames are permanent, so you always find the right person.',
              style: TextStyle(color: subtext, height: 1.4),
            ),
            const SizedBox(height: 16),
            TextField(
              controller: _controller,
              autocorrect: false,
              textInputAction: TextInputAction.search,
              onSubmitted: (_) => _search(),
              decoration: InputDecoration(
                hintText: '@username',
                prefixIcon: const Icon(Icons.search),
                suffixIcon: IconButton(
                  icon: const Icon(Icons.arrow_forward_rounded, color: AppColors.primary),
                  onPressed: _search,
                ),
              ),
            ),
            const SizedBox(height: 24),
            _buildResult(subtext),
          ],
        ),
      ),
    );
  }

  Widget _buildResult(Color subtext) {
    switch (_state) {
      case _SearchState.idle:
        return const SizedBox.shrink();
      case _SearchState.searching:
        return const Padding(padding: EdgeInsets.all(32), child: Center(child: CircularProgressIndicator()));
      case _SearchState.itsMe:
        return _messageCard(
          icon: Icons.sentiment_satisfied_alt,
          title: 'That is you!',
          text: 'Search for someone else to start a chat.',
        );
      case _SearchState.notFound:
        return Column(
          children: [
            _messageCard(
              icon: Icons.person_search,
              title: 'Not on SaadChat',
              text: '"$_searched" was not found. Check the spelling, or invite your friend to join SaadChat!',
            ),
            const SizedBox(height: 16),
            ElevatedButton.icon(
              onPressed: _invite,
              icon: const Icon(Icons.share),
              label: const Text('Invite', style: TextStyle(fontSize: 16)),
            ),
          ],
        );
      case _SearchState.found:
        final user = _found!;
        return Container(
          padding: const EdgeInsets.all(20),
          decoration: BoxDecoration(
            color: AppColors.surface(context),
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: AppColors.divider(context)),
          ),
          child: Column(
            children: [
              UserAvatar(name: user.name, photoUrl: user.photoUrl, radius: 44),
              const SizedBox(height: 12),
              Text(
                user.name,
                style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold, color: AppColors.text(context)),
              ),
              if (user.username.isNotEmpty)
                Text('@${user.username}', style: TextStyle(color: subtext, fontSize: 15)),
              if (user.about.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Text(user.about, textAlign: TextAlign.center, style: TextStyle(color: subtext)),
                ),
              const SizedBox(height: 18),
              ElevatedButton.icon(
                onPressed: () => _openChat(user),
                icon: const Icon(Icons.chat_bubble),
                label: const Text('Send message', style: TextStyle(fontSize: 16)),
              ),
            ],
          ),
        );
    }
  }

  Widget _messageCard({required IconData icon, required String title, required String text}) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(24),
      decoration: BoxDecoration(
        color: AppColors.surface(context),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: AppColors.divider(context)),
      ),
      child: Column(
        children: [
          Icon(icon, size: 48, color: AppColors.subtext(context)),
          const SizedBox(height: 12),
          Text(title, style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold, color: AppColors.text(context))),
          const SizedBox(height: 6),
          Text(text, textAlign: TextAlign.center, style: TextStyle(color: AppColors.subtext(context))),
        ],
      ),
    );
  }
}
