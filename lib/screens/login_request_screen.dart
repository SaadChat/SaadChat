import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../models/login_request.dart';
import '../providers/providers.dart';
import '../theme/app_theme.dart';
import '../utils/app_state.dart';
import '../utils/helpers.dart';

/// Shown on the phone that is ALREADY logged in (WhatsApp style):
/// "Someone is trying to log in to your account. Your code is 123 456".
class LoginRequestScreen extends ConsumerStatefulWidget {
  const LoginRequestScreen({super.key, required this.request});

  final LoginRequest request;

  @override
  ConsumerState<LoginRequestScreen> createState() => _LoginRequestScreenState();
}

class _LoginRequestScreenState extends ConsumerState<LoginRequestScreen> {
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    AppState.loginRequestShowing = true;
  }

  @override
  void dispose() {
    AppState.loginRequestShowing = false;
    super.dispose();
  }

  void _leave() {
    if (!mounted) return;
    if (context.canPop()) {
      context.pop();
    } else {
      context.go('/chats');
    }
  }

  Future<void> _done() async {
    final me = ref.read(currentUidProvider);
    if (me != null) {
      try {
        await ref.read(firestoreServiceProvider).setLoginRequestStatus(me, widget.request.id, 'seen');
      } catch (_) {}
    }
    _leave();
  }

  Future<void> _deny() async {
    setState(() => _busy = true);
    final me = ref.read(currentUidProvider);
    try {
      // The server destroys the code, so nobody can use it.
      await ref.read(authServiceProvider).denyLoginRequest();
      if (me != null) {
        await ref.read(firestoreServiceProvider).setLoginRequestStatus(me, widget.request.id, 'denied');
      }
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Login denied. The code no longer works.')));
      }
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(friendlyError(e))));
    }
    _leave();
  }

  @override
  Widget build(BuildContext context) {
    final code = widget.request.code;
    final spaced = code.length == 6 ? '${code.substring(0, 3)} ${code.substring(3)}' : code;
    return Scaffold(
      appBar: AppBar(title: const Text('Login request')),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const SizedBox(height: 12),
              const Icon(Icons.security, size: 64, color: AppColors.accent),
              const SizedBox(height: 16),
              Text(
                'Someone is trying to log in to your SaadChat account',
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 21, fontWeight: FontWeight.w800, color: AppColors.text(context)),
              ),
              const SizedBox(height: 10),
              Text(
                'If this is you, type this code on the new phone. It works for 10 minutes.',
                textAlign: TextAlign.center,
                style: TextStyle(color: AppColors.subtext(context), height: 1.4),
              ),
              const SizedBox(height: 26),
              Container(
                padding: const EdgeInsets.symmetric(vertical: 22),
                decoration: BoxDecoration(
                  color: AppColors.surface(context),
                  borderRadius: BorderRadius.circular(18),
                  border: Border.all(color: AppColors.divider(context)),
                ),
                child: SelectableText(
                  spaced,
                  textAlign: TextAlign.center,
                  style: const TextStyle(fontSize: 44, letterSpacing: 6, fontWeight: FontWeight.w900),
                ),
              ),
              const SizedBox(height: 14),
              const Text(
                'Never tell this code to anybody. SaadChat will never ask for it.',
                textAlign: TextAlign.center,
                style: TextStyle(color: Color(0xFFB26A00), fontWeight: FontWeight.w600),
              ),
              const SizedBox(height: 28),
              ElevatedButton(onPressed: _busy ? null : _done, child: const Text('Done')),
              const SizedBox(height: 10),
              OutlinedButton(
                onPressed: _busy ? null : _deny,
                style: OutlinedButton.styleFrom(foregroundColor: Colors.red, side: const BorderSide(color: Colors.red)),
                child: const Text('It was not me - deny'),
              ),
              const SizedBox(height: 10),
              Text(
                'When the new phone logs in, this phone is logged out automatically (one device per account).',
                textAlign: TextAlign.center,
                style: TextStyle(color: AppColors.subtext(context), fontSize: 12.5),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
