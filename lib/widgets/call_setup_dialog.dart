import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// Explains what is missing before a call (App ID / token) and shows the
/// channel name, which you need when you generate a temp token.
Future<void> showCallSetupDialog(BuildContext context, String problem, String channelId) {
  return showDialog<void>(
    context: context,
    builder: (dialogContext) => AlertDialog(
      title: const Text('Calls need setup'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(problem),
            const SizedBox(height: 16),
            const Text('Channel name of this chat:', style: TextStyle(fontWeight: FontWeight.bold)),
            const SizedBox(height: 6),
            SelectableText(channelId),
            const SizedBox(height: 6),
            TextButton.icon(
              onPressed: () {
                Clipboard.setData(ClipboardData(text: channelId));
                ScaffoldMessenger.of(dialogContext).showSnackBar(
                  const SnackBar(content: Text('Channel name copied')),
                );
              },
              icon: const Icon(Icons.copy, size: 18),
              label: const Text('Copy channel name'),
            ),
            const SizedBox(height: 8),
            const Text(
              'Agora Console > your project > Project credentials > Generate Temp Token > '
              'paste this channel name > Generate. The token works for 24 hours.',
              style: TextStyle(fontSize: 12),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.of(dialogContext).pop(), child: const Text('OK')),
      ],
    ),
  );
}
