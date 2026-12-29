import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// Blocks screenshots and screen recording (Android FLAG_SECURE): the picture is black.
/// It cannot stop somebody filming the screen with another phone, and it does not work on a
/// phone that is rooted or modified. Counted, so several screens can ask at the same time.
class SecureScreen {
  static const MethodChannel _channel = MethodChannel('saadchat/secure');
  static int _holders = 0;
  static bool _global = false;

  static Future<void> _apply() async {
    try {
      await _channel.invokeMethod<bool>('setSecure', {'on': _global || _holders > 0});
    } catch (_) {
      // Not Android, or the channel is missing: nothing to do.
    }
  }

  static Future<void> acquire() async {
    _holders++;
    await _apply();
  }

  static Future<void> release() async {
    if (_holders > 0) _holders--;
    await _apply();
  }

  /// The "Block screenshots" switch in Settings (the whole app).
  static Future<void> setGlobal(bool on) async {
    _global = on;
    await _apply();
  }
}

/// While this widget is on screen, screenshots and screen recording are blocked.
class SecureScope extends StatefulWidget {
  const SecureScope({super.key, required this.child});

  final Widget child;

  @override
  State<SecureScope> createState() => _SecureScopeState();
}

class _SecureScopeState extends State<SecureScope> {
  @override
  void initState() {
    super.initState();
    SecureScreen.acquire();
  }

  @override
  void dispose() {
    SecureScreen.release();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
