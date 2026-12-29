import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../providers/providers.dart';
import '../theme/app_theme.dart';
import '../utils/helpers.dart';

/// What the code screen needs: the Gmail, and WHERE the code was sent.
class EmailCodeArgs {
  const EmailCodeArgs({required this.email, required this.via});

  final String email;

  /// "device" = shown in the SaadChat app on the phone that is already logged in.
  /// "email" = sent to the Gmail.
  final String via;
}

/// Step 2 of the login: type the 6-digit code (from the other phone, or from your email).
class EmailCodeScreen extends ConsumerStatefulWidget {
  const EmailCodeScreen({super.key, required this.args});

  final EmailCodeArgs args;

  @override
  ConsumerState<EmailCodeScreen> createState() => _EmailCodeScreenState();
}

class _EmailCodeScreenState extends ConsumerState<EmailCodeScreen> {
  final _code = TextEditingController();
  int _secondsLeft = 45;
  Timer? _timer;
  bool _busy = false;
  late String _via;

  String get _email => widget.args.email;

  @override
  void initState() {
    super.initState();
    _via = widget.args.via;
    _startTimer();
  }

  @override
  void dispose() {
    _timer?.cancel();
    _code.dispose();
    super.dispose();
  }

  void _startTimer() {
    _timer?.cancel();
    _secondsLeft = 45;
    _timer = Timer.periodic(const Duration(seconds: 1), (t) {
      if (!mounted) return;
      if (_secondsLeft <= 1) t.cancel();
      setState(() => _secondsLeft = _secondsLeft - 1 < 0 ? 0 : _secondsLeft - 1);
    });
  }

  void _snack(String text) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
  }

  Future<void> _verify() async {
    final code = _code.text.trim();
    if (code.length != 6) {
      _snack('Please enter all 6 digits.');
      return;
    }
    FocusScope.of(context).unfocus();
    setState(() => _busy = true);
    try {
      await ref.read(authServiceProvider).verifyEmailCode(_email, code);
      // On success the app moves on by itself (profile setup or chats).
    } catch (e) {
      if (!mounted) return;
      setState(() => _busy = false);
      _snack(friendlyError(e));
    }
  }

  Future<void> _resend() async {
    setState(() => _busy = true);
    try {
      // "Send a new code" asks the same way as before (phone first, else Gmail).
      final via = await ref.read(authServiceProvider).requestLoginCode(_email);
      if (!mounted) return;
      setState(() {
        _busy = false;
        _via = via;
      });
      _startTimer();
      _snack(via == 'device' ? 'A new code was sent to your other phone.' : 'A new code was sent to your Gmail.');
    } catch (e) {
      if (!mounted) return;
      setState(() => _busy = false);
      _snack(friendlyError(e));
    }
  }

  /// "Try another way": the phone is not nearby, so send the code to the Gmail.
  Future<void> _tryAnotherWay() async {
    setState(() => _busy = true);
    try {
      await ref.read(authServiceProvider).requestEmailCode(_email, skipCooldown: true);
      if (!mounted) return;
      setState(() {
        _busy = false;
        _via = 'email';
      });
      _startTimer();
      _snack('We sent the code to your Gmail.');
    } catch (e) {
      if (!mounted) return;
      setState(() => _busy = false);
      _snack(friendlyError(e));
    }
  }

  @override
  Widget build(BuildContext context) {
    final fromDevice = _via == 'device';
    return Scaffold(
      appBar: AppBar(title: const Text('Enter the code')),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const SizedBox(height: 16),
              Icon(fromDevice ? Icons.phonelink_lock : Icons.mark_email_read_outlined,
                  size: 56, color: AppColors.isDark(context) ? AppColors.accent : AppColors.primary),
              const SizedBox(height: 16),
              Text(
                fromDevice
                    ? 'Your account is open on another phone.\nOpen the SaadChat app there: it shows your 6-digit code.'
                    : 'We sent a 6-digit code to\n$_email',
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 18, color: AppColors.text(context), height: 1.4),
              ),
              const SizedBox(height: 6),
              Text(
                fromDevice
                    ? 'The code works for 10 minutes. Phone not with you? Use "Try another way" to get it by email.'
                    : 'The code works for 10 minutes. Check your spam folder if it does not arrive.',
                textAlign: TextAlign.center,
                style: TextStyle(color: AppColors.subtext(context), fontSize: 13),
              ),
              const SizedBox(height: 26),
              TextField(
                controller: _code,
                autofocus: true,
                textAlign: TextAlign.center,
                keyboardType: TextInputType.number,
                maxLength: 6,
                inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                style: const TextStyle(fontSize: 30, letterSpacing: 12, fontWeight: FontWeight.bold),
                decoration: const InputDecoration(counterText: '', hintText: '------'),
                onChanged: (value) {
                  if (value.length == 6 && !_busy) _verify();
                },
              ),
              const SizedBox(height: 22),
              ElevatedButton(
                onPressed: _busy ? null : _verify,
                child: _busy
                    ? const SizedBox(
                        width: 22,
                        height: 22,
                        child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                      )
                    : const Text('Verify', style: TextStyle(fontSize: 16)),
              ),
              const SizedBox(height: 14),
              Center(
                child: _secondsLeft > 0
                    ? Text('Send a new code in $_secondsLeft s', style: TextStyle(color: AppColors.subtext(context)))
                    : TextButton(onPressed: _busy ? null : _resend, child: const Text('Send a new code')),
              ),
              if (fromDevice)
                OutlinedButton.icon(
                  onPressed: _busy ? null : _tryAnotherWay,
                  icon: const Icon(Icons.email_outlined),
                  label: const Text('Try another way: send the code to Gmail'),
                ),
              TextButton(
                onPressed: () => context.pop(),
                child: const Text('Wrong email? Go back'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
