import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../models/call_model.dart';
import '../providers/providers.dart';
import '../services/call_launcher.dart';
import '../services/call_token_service.dart';
import '../services/ringtone_service.dart';
import '../utils/app_state.dart';
import '../widgets/call_setup_dialog.dart';
import '../widgets/user_avatar.dart';

/// Full-screen "Incoming call" with Accept (green) and Decline (red).
class IncomingCallScreen extends ConsumerStatefulWidget {
  const IncomingCallScreen({super.key, required this.call});

  final CallModel call;

  @override
  ConsumerState<IncomingCallScreen> createState() => _IncomingCallScreenState();
}

class _IncomingCallScreenState extends ConsumerState<IncomingCallScreen> {
  Timer? _vibrateTimer;
  Timer? _timeout;
  StreamSubscription<CallModel?>? _sub;
  bool _handled = false;
  bool _busy = false;
  late final String _me;

  @override
  void initState() {
    super.initState();
    _me = ref.read(currentUidProvider) ?? '';
    AppState.incomingCallShowing = true;

    // The phone RINGS (looping) until you answer, decline, or the call ends.
    RingtoneService.instance.playIncoming();
    HapticFeedback.vibrate();
    _vibrateTimer = Timer.periodic(const Duration(milliseconds: 1500), (_) => HapticFeedback.vibrate());
    _timeout = Timer(const Duration(seconds: 50), _close);

    // If the caller hangs up (or somebody else answers on another phone), close this screen.
    _sub = ref.read(firestoreServiceProvider).callStream(widget.call.id).listen((call) {
      if (_handled) return;
      if (call == null || call.status != 'ringing' || call.responses[_me] != null) {
        _close();
      }
    });
  }

  @override
  void dispose() {
    AppState.incomingCallShowing = false;
    RingtoneService.instance.stop();
    _vibrateTimer?.cancel();
    _timeout?.cancel();
    _sub?.cancel();
    super.dispose();
  }

  void _close() {
    if (_handled || !mounted) return;
    _handled = true;
    RingtoneService.instance.stop();
    if (context.canPop()) {
      context.pop();
    } else {
      context.go('/chats');
    }
  }

  void _snack(String text) {
    if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
  }

  Future<void> _accept() async {
    if (_busy || _handled) return;
    final call = widget.call;
    setState(() => _busy = true);

    final problem = CallTokenService.setupProblem();
    if (problem != null) {
      await showCallSetupDialog(context, problem, call.channelId);
      if (mounted) setState(() => _busy = false);
      return;
    }
    final granted = await requestCallPermissions(video: call.isVideo);
    if (!granted) {
      _snack('Calls need microphone${call.isVideo ? ' and camera' : ''} permission.');
      if (mounted) setState(() => _busy = false);
      return;
    }

    _handled = true;
    await RingtoneService.instance.stop();
    try {
      await ref.read(firestoreServiceProvider).respondToCall(call.id, _me, 'accepted');
    } catch (e) {
      debugPrint('respondToCall failed: $e');
    }
    if (!mounted) return;
    context.pushReplacement(
      '/call',
      extra: CallArgs(
        callId: call.id,
        channelId: call.channelId,
        isVideo: call.isVideo,
        isGroup: call.isGroup,
        isCaller: false,
        title: call.isGroup && call.groupName.isNotEmpty ? call.groupName : call.callerName,
        photoUrl: call.callerPhotoUrl,
        receiverIds: call.receiverIds,
      ),
    );
  }

  Future<void> _decline() async {
    if (_handled) return;
    _handled = true;
    await RingtoneService.instance.stop();
    try {
      await ref.read(firestoreServiceProvider).respondToCall(widget.call.id, _me, 'declined');
    } catch (e) {
      debugPrint('respondToCall failed: $e');
    }
    if (!mounted) return;
    if (context.canPop()) {
      context.pop();
    } else {
      context.go('/chats');
    }
  }

  @override
  Widget build(BuildContext context) {
    final call = widget.call;
    final kind = call.isVideo ? 'Incoming video call' : 'Incoming voice call';
    final title = call.isGroup && call.groupName.isNotEmpty ? call.groupName : call.callerName;

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, result) {
        if (!didPop) _decline();
      },
      child: Scaffold(
        body: Container(
          width: double.infinity,
          decoration: const BoxDecoration(
            gradient: LinearGradient(
              colors: [Color(0xFF0B7A5F), Color(0xFF0B141A)],
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
            ),
          ),
          child: SafeArea(
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 48, horizontal: 24),
              child: Column(
                children: [
                  Text(kind, style: const TextStyle(color: Colors.white70, fontSize: 16)),
                  const Spacer(),
                  UserAvatar(name: call.callerName, photoUrl: call.callerPhotoUrl, radius: 70),
                  const SizedBox(height: 24),
                  Text(
                    title,
                    textAlign: TextAlign.center,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(color: Colors.white, fontSize: 30, fontWeight: FontWeight.bold),
                  ),
                  if (call.isGroup)
                    Padding(
                      padding: const EdgeInsets.only(top: 8),
                      child: Text(
                        '${call.callerName} is calling the group',
                        style: const TextStyle(color: Colors.white70, fontSize: 15),
                      ),
                    ),
                  const Spacer(),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                    children: [
                      _answerButton(
                        color: const Color(0xFFE53935),
                        icon: Icons.call_end,
                        label: 'Decline',
                        onTap: _decline,
                      ),
                      _answerButton(
                        color: const Color(0xFF25D366),
                        icon: call.isVideo ? Icons.videocam : Icons.call,
                        label: 'Accept',
                        onTap: _accept,
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _answerButton({
    required Color color,
    required IconData icon,
    required String label,
    required VoidCallback onTap,
  }) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        InkWell(
          onTap: _busy ? null : onTap,
          customBorder: const CircleBorder(),
          child: Container(
            width: 76,
            height: 76,
            decoration: BoxDecoration(color: color, shape: BoxShape.circle),
            child: Icon(icon, color: Colors.white, size: 34),
          ),
        ),
        const SizedBox(height: 8),
        Text(label, style: const TextStyle(color: Colors.white, fontSize: 15)),
      ],
    );
  }
}
