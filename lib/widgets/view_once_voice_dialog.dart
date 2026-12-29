import 'package:flutter/material.dart';

import '../services/secure_screen.dart';
import '../services/voice_player.dart';
import '../theme/app_theme.dart';
import '../utils/helpers.dart';

/// Plays a view-once voice message from memory (the link is already wiped from the database).
Future<void> showViewOnceVoice(BuildContext context, String url) {
  return showDialog<void>(
    context: context,
    barrierDismissible: false,
    builder: (_) => _ViewOnceVoiceDialog(url: url),
  );
}

class _ViewOnceVoiceDialog extends StatefulWidget {
  const _ViewOnceVoiceDialog({required this.url});

  final String url;

  @override
  State<_ViewOnceVoiceDialog> createState() => _ViewOnceVoiceDialogState();
}

class _ViewOnceVoiceDialogState extends State<_ViewOnceVoiceDialog> {
  static const String _playerId = 'view_once_voice';
  String? _error;

  @override
  void initState() {
    super.initState();
    VoicePlayer.instance.toggle(_playerId, widget.url).then((error) {
      if (mounted && error != null) setState(() => _error = error);
    });
  }

  @override
  void dispose() {
    VoicePlayer.instance.stop();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final player = VoicePlayer.instance;
    return SecureScope(
      child: AlertDialog(
      title: const Row(
        children: [
          Icon(Icons.filter_1, color: AppColors.accent),
          SizedBox(width: 10),
          Expanded(child: Text('Voice message (view once)')),
        ],
      ),
      content: _error != null
          ? Text(_error!)
          : AnimatedBuilder(
              animation: Listenable.merge([player.isPlaying, player.isLoading, player.position, player.total]),
              builder: (context, _) {
                final totalMs = player.total.value.inMilliseconds;
                final posMs = player.position.value.inMilliseconds;
                return Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    LinearProgressIndicator(value: totalMs > 0 ? (posMs / totalMs).clamp(0.0, 1.0) : null),
                    const SizedBox(height: 10),
                    Text('${formatDuration(player.position.value.inSeconds)} / ${formatDuration(player.total.value.inSeconds)}'),
                    const SizedBox(height: 6),
                    IconButton(
                      iconSize: 44,
                      icon: Icon(player.isPlaying.value ? Icons.pause_circle : Icons.play_circle),
                      onPressed: () => player.toggle(_playerId, widget.url),
                    ),
                    const Text(
                      'This message cannot be played again.',
                      style: TextStyle(fontSize: 12.5),
                      textAlign: TextAlign.center,
                    ),
                  ],
                );
              },
            ),
      actions: [TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Close'))],
    ),
    );
  }
}
