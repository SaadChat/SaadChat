import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../providers/providers.dart';
import '../theme/app_theme.dart';
import '../utils/helpers.dart';
import '../widgets/saadchat_logo.dart';
import 'email_code_screen.dart';

/// Login: enter your Gmail address, get a 6-digit code by email (no password,
/// no magic link). Or continue with Google.
class LoginScreen extends ConsumerStatefulWidget {
  const LoginScreen({super.key});

  @override
  ConsumerState<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends ConsumerState<LoginScreen> {
  final _email = TextEditingController();
  bool _busy = false;
  bool _googleBusy = false;
  String? _notice;

  @override
  void initState() {
    super.initState();
    // Shown after you were signed out because the account was opened on another device.
    _notice = ref.read(authServiceProvider).takeSessionNotice();
    if (_notice != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _showNoticeDialog());
    }
  }

  void _showNoticeDialog() {
    final text = _notice;
    if (!mounted || text == null) return;
    showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        icon: const Icon(Icons.devices_other, color: Color(0xFFB26A00), size: 36),
        title: const Text('You were logged out'),
        content: Text(text),
        actions: [TextButton(onPressed: () => Navigator.of(dialogContext).pop(), child: const Text('OK'))],
      ),
    );
  }

  @override
  void dispose() {
    _email.dispose();
    super.dispose();
  }

  void _snack(String text) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
  }

  Future<void> _sendCode() async {
    final email = _email.text.trim();
    if (!email.contains('@')) {
      _snack('Please enter your email address.');
      return;
    }
    if (!isAllowedEmailDomain(email)) {
      _snack('Only @gmail.com addresses can be used.');
      return;
    }
    FocusScope.of(context).unfocus();
    setState(() => _busy = true);
    try {
      final via = await ref.read(authServiceProvider).requestLoginCode(email);
      if (!mounted) return;
      setState(() => _busy = false);
      context.push('/email-code', extra: EmailCodeArgs(email: email, via: via));
    } catch (e) {
      if (!mounted) return;
      setState(() => _busy = false);
      _snack(friendlyError(e));
    }
  }

  /// "Try another way": send the code to the Gmail (not to the other phone).
  Future<void> _sendByEmail() async {
    final email = _email.text.trim();
    if (!email.contains('@') || !isAllowedEmailDomain(email)) {
      _snack('Type your Gmail address first.');
      return;
    }
    FocusScope.of(context).unfocus();
    setState(() => _busy = true);
    try {
      await ref.read(authServiceProvider).requestEmailCode(email);
      if (!mounted) return;
      setState(() => _busy = false);
      context.push('/email-code', extra: EmailCodeArgs(email: email, via: 'email'));
    } catch (e) {
      if (!mounted) return;
      setState(() => _busy = false);
      _snack(friendlyError(e));
    }
  }

  Future<void> _google() async {
    setState(() => _googleBusy = true);
    try {
      await ref.read(authServiceProvider).signInWithGoogle();
      // On success the app moves on by itself (profile setup or chats).
    } catch (e) {
      _snack(friendlyError(e));
    }
    if (mounted) setState(() => _googleBusy = false);
  }

  @override
  Widget build(BuildContext context) {
    final subtext = AppColors.subtext(context);
    return Scaffold(
      body: SingleChildScrollView(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Container(
              padding: const EdgeInsets.fromLTRB(24, 70, 24, 38),
              decoration: const BoxDecoration(
                gradient: LinearGradient(
                  colors: [AppColors.primary, AppColors.dark],
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                ),
                borderRadius: BorderRadius.vertical(bottom: Radius.circular(36)),
              ),
              child: const Column(
                children: [
                  SaadChatLogo(size: 92),
                  SizedBox(height: 18),
                  Text(
                    'SaadChat',
                    style: TextStyle(color: Colors.white, fontSize: 32, fontWeight: FontWeight.w800),
                  ),
                  SizedBox(height: 6),
                  Text('Chat, call and share with your people', style: TextStyle(color: Colors.white70)),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.all(24),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
              if (_notice != null)
                Container(
                  margin: const EdgeInsets.only(bottom: 18),
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: const Color(0x22B26A00),
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: const Color(0x66B26A00)),
                  ),
                  child: Row(
                    children: [
                      const Icon(Icons.devices_other, color: Color(0xFFB26A00)),
                      const SizedBox(width: 12),
                      Expanded(child: Text(_notice!, style: TextStyle(color: AppColors.text(context), height: 1.35))),
                    ],
                  ),
                ),
              Text(
                'Log in with your Gmail',
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 22, fontWeight: FontWeight.bold, color: AppColors.text(context)),
              ),
              const SizedBox(height: 8),
              Text(
                'Enter your Gmail address. If your account is open on another phone, the code appears in the SaadChat app there. Otherwise we email it to you.',
                textAlign: TextAlign.center,
                style: TextStyle(color: subtext, height: 1.4),
              ),
              const SizedBox(height: 26),
              TextField(
                controller: _email,
                keyboardType: TextInputType.emailAddress,
                autocorrect: false,
                autofillHints: const [AutofillHints.email],
                textInputAction: TextInputAction.done,
                onSubmitted: (_) => _sendCode(),
                decoration: const InputDecoration(
                  labelText: 'Gmail address',
                  hintText: 'name@gmail.com',
                  prefixIcon: Icon(Icons.email_outlined),
                ),
              ),
              const SizedBox(height: 18),
              ElevatedButton(
                onPressed: (_busy || _googleBusy) ? null : _sendCode,
                child: _busy
                    ? const SizedBox(
                        width: 22,
                        height: 22,
                        child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                      )
                    : const Text('Send code', style: TextStyle(fontSize: 16)),
              ),
              TextButton(
                onPressed: (_busy || _googleBusy) ? null : _sendByEmail,
                child: const Text('Try another way: send the code to my Gmail'),
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(child: Divider(color: AppColors.divider(context))),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    child: Text('or', style: TextStyle(color: subtext)),
                  ),
                  Expanded(child: Divider(color: AppColors.divider(context))),
                ],
              ),
              const SizedBox(height: 22),
              OutlinedButton.icon(
                onPressed: (_busy || _googleBusy) ? null : _google,
                icon: _googleBusy
                    ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                    : const Text('G', style: TextStyle(fontSize: 20, fontWeight: FontWeight.w900)),
                label: const Text('Continue with Google', style: TextStyle(fontSize: 16)),
              ),
              const SizedBox(height: 28),
              Text(
                'Only @gmail.com addresses are allowed. Your @username and verified email are your identity.',
                textAlign: TextAlign.center,
                style: TextStyle(color: subtext, fontSize: 12.5, height: 1.4),
              ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
