import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../providers/providers.dart';
import '../theme/app_theme.dart';
import '../utils/helpers.dart';

/// "Report this person": pick a reason, add a short note, send. Only the SaadChat team can read reports.
Future<void> showReportDialog(
  BuildContext context,
  WidgetRef ref, {
  required String reportedUid,
  String chatId = '',
}) async {
  const reasons = <String>[
    'Spam',
    'Harassment or bullying',
    'Fake account or scam',
    'Inappropriate content',
    'Other',
  ];
  var selected = reasons.first;
  final note = TextEditingController();
  final send = await showDialog<bool>(
    context: context,
    builder: (dialogContext) => StatefulBuilder(
      builder: (context, setDialogState) => AlertDialog(
        title: const Text('Report this person'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              for (final reason in reasons)
                ListTile(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  title: Text(reason),
                  trailing: selected == reason ? const Icon(Icons.check_circle, color: AppColors.accent) : null,
                  onTap: () => setDialogState(() => selected = reason),
                ),
              const SizedBox(height: 8),
              TextField(
                controller: note,
                maxLines: 3,
                maxLength: 500,
                decoration: const InputDecoration(hintText: 'Tell us more (optional)'),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.of(dialogContext).pop(false), child: const Text('Cancel')),
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('Report', style: TextStyle(color: Colors.red)),
          ),
        ],
      ),
    ),
  );
  final text = note.text;
  note.dispose();
  if (send != true) return;

  final me = ref.read(currentUidProvider);
  if (me == null) return;
  try {
    await ref.read(firestoreServiceProvider).reportUser(
          reporterId: me,
          reportedId: reportedUid,
          reason: selected,
          note: text,
          chatId: chatId,
        );
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Thank you. Your report was sent.')));
    }
  } catch (e) {
    if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(friendlyError(e))));
  }
}
