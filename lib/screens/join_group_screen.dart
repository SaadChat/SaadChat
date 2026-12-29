import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../services/group_invite_api.dart';
import '../theme/app_theme.dart';

/// "Join a group with a code": type the code an admin shared (or open an invite link).
class JoinGroupScreen extends ConsumerStatefulWidget {
  const JoinGroupScreen({super.key, this.code = ''});

  final String code;

  @override
  ConsumerState<JoinGroupScreen> createState() => _JoinGroupScreenState();
}

class _JoinGroupScreenState extends ConsumerState<JoinGroupScreen> {
  late final TextEditingController _code = TextEditingController(text: widget.code.toUpperCase());
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _code.dispose();
    super.dispose();
  }

  Future<void> _join() async {
    final code = _code.text.trim();
    if (code.length < 8) {
      setState(() => _error = 'Type the full code.');
      return;
    }
    FocusScope.of(context).unfocus();
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final result = await GroupInviteApi().join(code);
      if (!mounted) return;
      if (result.groupId.isEmpty) throw 'Could not join the group.';
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(result.already ? 'You are already in ${result.groupName}.' : 'You joined ${result.groupName}.')),
      );
      context.go('/chats');
      context.push('/group/${result.groupId}');
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = '$e';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Join a group')),
      body: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Icon(Icons.link, size: 56, color: AppColors.accent),
            const SizedBox(height: 16),
            Text(
              'Type the invite code that a group admin shared with you.',
              textAlign: TextAlign.center,
              style: TextStyle(color: AppColors.subtext(context), height: 1.4),
            ),
            const SizedBox(height: 22),
            TextField(
              controller: _code,
              autocorrect: false,
              textCapitalization: TextCapitalization.characters,
              textAlign: TextAlign.center,
              maxLength: 16,
              style: const TextStyle(fontSize: 24, letterSpacing: 3, fontWeight: FontWeight.w800),
              decoration: InputDecoration(hintText: 'ABCDEFGH23', counterText: '', errorText: _error),
              onSubmitted: (_) => _join(),
            ),
            const SizedBox(height: 18),
            ElevatedButton(
              onPressed: _busy ? null : _join,
              child: _busy
                  ? const SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                  : const Text('Join group'),
            ),
          ],
        ),
      ),
    );
  }
}
