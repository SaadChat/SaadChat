import 'package:flutter/material.dart';
import 'package:permission_handler/permission_handler.dart';

import '../services/notification_service.dart';
import '../theme/app_theme.dart';

/// "Notifications not arriving?" Checks the permission and explains the Android settings that
/// block pushes (battery saver, full-screen call notifications).
class NotificationHelpScreen extends StatefulWidget {
  const NotificationHelpScreen({super.key});

  @override
  State<NotificationHelpScreen> createState() => _NotificationHelpScreenState();
}

class _NotificationHelpScreenState extends State<NotificationHelpScreen> with WidgetsBindingObserver {
  PermissionStatus? _status;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _refresh();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _refresh();
  }

  Future<void> _refresh() async {
    final status = await Permission.notification.status;
    if (mounted) setState(() => _status = status);
  }

  Future<void> _allow() async {
    await Permission.notification.request();
    await _refresh();
  }

  Future<void> _test() async {
    await NotificationService.instance.showInfo(
      id: 7003,
      title: 'SaadChat test',
      body: 'If you can read this, notifications work on this phone.',
    );
  }

  @override
  Widget build(BuildContext context) {
    final granted = _status?.isGranted ?? false;
    final subtext = AppColors.subtext(context);
    final accent = AppColors.isDark(context) ? AppColors.accent : AppColors.primary;

    Widget tip(IconData icon, String title, String text) {
      return ListTile(
        leading: Icon(icon, color: accent),
        title: Text(title, style: const TextStyle(fontWeight: FontWeight.w600)),
        subtitle: Text(text, style: TextStyle(color: subtext, height: 1.35)),
      );
    }

    return Scaffold(
      appBar: AppBar(title: const Text('Notification help')),
      body: ListView(
        padding: const EdgeInsets.only(bottom: 30),
        children: [
          Container(
            color: AppColors.surface(context),
            margin: const EdgeInsets.only(top: 10),
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Icon(granted ? Icons.check_circle : Icons.error_outline,
                        color: granted ? AppColors.accent : Colors.orange),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        _status == null
                            ? 'Checking...'
                            : (granted ? 'Notifications are allowed' : 'Notifications are NOT allowed'),
                        style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                Wrap(
                  spacing: 10,
                  runSpacing: 8,
                  children: [
                    if (!granted) ElevatedButton(onPressed: _allow, child: const Text('Allow')),
                    OutlinedButton(onPressed: openAppSettings, child: const Text('Open phone settings')),
                    OutlinedButton(onPressed: _test, child: const Text('Send a test')),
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
                tip(Icons.battery_saver, 'Battery saver',
                    'Phone settings > Battery > SaadChat: choose "Unrestricted" (or "Not optimized"). Battery savers can delay or block pushes.'),
                tip(Icons.fullscreen, 'Calls when the phone is locked',
                    'Phone settings > Apps > SaadChat > Notifications: allow "Full-screen notifications" so an incoming call can open over the lock screen.'),
                tip(Icons.cancel_presentation, 'Do not force-stop the app',
                    'If you swipe the app away with "Force stop", Android blocks all pushes until you open SaadChat again.'),
                tip(Icons.volume_up_outlined, 'Sound and Do Not Disturb',
                    'Check that the SaadChat channels (Messages, Calls) are not silenced and that Do Not Disturb is off.'),
                tip(Icons.devices, 'One phone only',
                    'Your account is open on ONE phone. Notifications go to the phone that logged in last.'),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
