import 'dart:io';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../e2ee/e2ee_media.dart';
import '../e2ee/e2ee_widgets.dart';
import '../models/link_preview.dart';
import '../models/message_model.dart';
import '../utils/file_utils.dart';
import '../services/voice_player.dart';
import '../theme/app_theme.dart';
import '../utils/helpers.dart';

/// One chat bubble: green on the right for me, white on the left for others.
class MessageBubble extends StatelessWidget {
  const MessageBubble({
    super.key,
    required this.message,
    required this.isMe,
    this.onLongPress,
    this.onImageTap,
    this.onCallTap,
    this.showSenderName = false,
    this.groupMemberCount,
    this.showTail = true,
    this.groupStart = true,
    this.onSwipeReply,
    this.starred = false,
  });

  final MessageModel message;
  final bool isMe;
  final VoidCallback? onLongPress;
  final VoidCallback? onImageTap;

  /// Tap on a call entry = call again.
  final VoidCallback? onCallTap;

  /// Groups: show the sender's name above other people's messages.
  final bool showSenderName;

  /// The last bubble of a run of messages from the same person gets the little
  /// "tail" corner; the others are fully rounded and sit closer together.
  final bool showTail;

  /// The first bubble of such a run (more space above, and the sender name in groups).
  final bool groupStart;

  /// Swipe right = reply.
  final VoidCallback? onSwipeReply;

  /// A star next to the time.
  final bool starred;

  /// Groups: number of members (used for "Read by N" and the tick colour).
  final int? groupMemberCount;

  String get _tickStatus {
    final members = groupMemberCount;
    if (members == null) return message.status;
    final others = members - 1;
    final readCount = message.readBy.length;
    if (readCount >= others) return 'read';
    // Delivered to everybody (a member who read it has it too).
    final received = <String>{...message.deliveredTo, ...message.readBy}.length;
    return received >= others ? 'delivered' : 'sent';
  }

  @override
  Widget build(BuildContext context) {
    if (message.isCall && !message.deletedForEveryone) {
      return CallLogEntry(message: message, isMe: isMe, onTap: onCallTap, onLongPress: onLongPress);
    }
    final maxWidth = MediaQuery.of(context).size.width * 0.78;
    final time = formatClock(message.timestamp ?? DateTime.now());
    final textColor = AppColors.text(context);
    final subColor = AppColors.subtext(context);
    final readCount = message.readBy.length;

    Widget content;
    if (message.deletedForEveryone) {
      content = Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.block, size: 16, color: subColor),
          const SizedBox(width: 6),
          Text(
            'This message was deleted',
            style: TextStyle(fontStyle: FontStyle.italic, color: subColor),
          ),
        ],
      );
    } else if (message.isDocument) {
      content = _DocumentContent(message: message, onTap: onImageTap);
    } else if (message.isLocation) {
      content = _LocationContent(message: message, onTap: onImageTap);
    } else if (message.viewOnce) {
      content = _ViewOnceContent(message: message, isMe: isMe, onTap: onImageTap);
    } else if (message.isVideo) {
      content = _VideoContent(message: message, onTap: onImageTap);
    } else if (message.isAudio) {
      content = VoiceMessageContent(message: message, isMe: isMe);
    } else if (message.isImage && message.e2ee) {
      content = E2eeImageContent(message: message, onTap: onImageTap);
    } else if (message.isImage) {
      content = GestureDetector(
        onTap: onImageTap,
        child: ClipRRect(
          borderRadius: BorderRadius.circular(10),
          child: CachedNetworkImage(
            imageUrl: message.imageUrl,
            width: 230,
            height: 230,
            fit: BoxFit.cover,
            placeholder: (context, url) => Container(
              width: 230,
              height: 230,
              color: AppColors.divider(context),
              child: const Center(child: CircularProgressIndicator(strokeWidth: 2)),
            ),
            errorWidget: (context, url, error) => Container(
              width: 230,
              height: 120,
              color: AppColors.divider(context),
              child: Center(child: Icon(Icons.broken_image, color: subColor)),
            ),
          ),
        ),
      );
    } else {
      final textWidget = Text(message.text, style: TextStyle(fontSize: 16, height: 1.25, color: textColor));
      final preview = message.linkPreview;
      content = preview == null
          ? textWidget
          : Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [_LinkPreviewCard(preview: preview), const SizedBox(height: 6), textWidget],
            );
    }

    return Align(
      alignment: isMe ? Alignment.centerRight : Alignment.centerLeft,
      child: GestureDetector(
        onLongPress: onLongPress,
        onHorizontalDragEnd: (details) {
          if ((details.primaryVelocity ?? 0) > 300) onSwipeReply?.call();
        },
        child: Column(
          crossAxisAlignment: isMe ? CrossAxisAlignment.end : CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
        Container(
          constraints: BoxConstraints(maxWidth: maxWidth),
          margin: EdgeInsets.only(top: groupStart ? 7 : 1.5, bottom: 1.5, left: 10, right: 10),
          padding: EdgeInsets.fromLTRB(10, 7, 10, message.isImage ? 5 : 4),
          decoration: BoxDecoration(
            color: isMe ? AppColors.ownBubbleOf(context) : AppColors.otherBubbleOf(context),
            borderRadius: BorderRadius.only(
              topLeft: const Radius.circular(14),
              topRight: const Radius.circular(14),
              bottomLeft: Radius.circular(isMe || !showTail ? 14 : 3),
              bottomRight: Radius.circular(isMe && showTail ? 3 : 14),
            ),
            boxShadow: const [
              BoxShadow(color: Color(0x14000000), blurRadius: 1.5, offset: Offset(0, 1)),
            ],
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              if (showSenderName && groupStart && !isMe && message.senderName.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(bottom: 3),
                  child: Text(
                    message.senderName,
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                      color: AppColors.forName(message.senderName),
                    ),
                  ),
                ),
              if (message.forwarded && !message.deletedForEveryone)
                Padding(
                  padding: const EdgeInsets.only(bottom: 3),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(Icons.forward, size: 13, color: subColor),
                      const SizedBox(width: 3),
                      Text('Forwarded', style: TextStyle(fontSize: 12, fontStyle: FontStyle.italic, color: subColor)),
                    ],
                  ),
                ),
              if (message.replyTo != null && !message.deletedForEveryone) _ReplyQuote(reply: message.replyTo!),
              content,
              const SizedBox(height: 3),
              Align(
                alignment: Alignment.centerRight,
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (isMe && groupMemberCount != null && readCount > 0 && !message.deletedForEveryone) ...[
                      Text('Read by $readCount', style: TextStyle(fontSize: 11, color: subColor)),
                      const SizedBox(width: 8),
                    ],
                    if (message.edited && !message.deletedForEveryone) ...[
                      Text('edited', style: TextStyle(fontSize: 11, fontStyle: FontStyle.italic, color: subColor)),
                      const SizedBox(width: 6),
                    ],
                    if (starred) ...[
                      const Icon(Icons.star, size: 12, color: Colors.amber),
                      const SizedBox(width: 4),
                    ],
                    Text(time, style: TextStyle(fontSize: 11, color: subColor)),
                    if (isMe && !message.deletedForEveryone) ...[
                      const SizedBox(width: 4),
                      MessageTicks(status: _tickStatus, pending: message.isPending),
                    ],
                  ],
                ),
              ),
            ],
          ),
        ),
            if (message.reactions.isNotEmpty && !message.deletedForEveryone) _buildReactions(context),
          ],
        ),
      ),
    );
  }

  Widget _buildReactions(BuildContext context) {
    final counts = <String, int>{};
    for (final emoji in message.reactions.values) {
      counts[emoji] = (counts[emoji] ?? 0) + 1;
    }
    return Transform.translate(
      offset: const Offset(0, -4),
      child: Container(
        margin: const EdgeInsets.symmetric(horizontal: 14),
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
        decoration: BoxDecoration(
          color: AppColors.surface(context),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: AppColors.divider(context)),
        ),
        child: Text(
          counts.entries.map((e) => e.value > 1 ? '${e.key} ${e.value}' : e.key).join('  '),
          style: const TextStyle(fontSize: 14),
        ),
      ),
    );
  }
}

/// 1 grey tick = sent, 2 grey ticks = delivered, 2 blue ticks = read.
class MessageTicks extends StatelessWidget {
  const MessageTicks({super.key, required this.status, this.pending = false, this.size = 16});

  final String status;
  final bool pending;
  final double size;

  @override
  Widget build(BuildContext context) {
    if (pending) {
      return Icon(Icons.access_time, size: size - 2, color: AppColors.tickGrey);
    }
    switch (status) {
      case 'read':
        return Icon(Icons.done_all, size: size, color: AppColors.tickBlue);
      case 'delivered':
        return Icon(Icons.done_all, size: size, color: AppColors.tickGrey);
      default:
        return Icon(Icons.done, size: size, color: AppColors.tickGrey);
    }
  }
}

/// The small date line between days ("Today", "Yesterday", "12 March 2026").
class DateSeparator extends StatelessWidget {
  const DateSeparator({super.key, required this.date});

  final DateTime date;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 10),
      child: Center(
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
          decoration: BoxDecoration(
            color: AppColors.isDark(context) ? const Color(0xFF182229) : const Color(0xFFE1EAF0),
            borderRadius: BorderRadius.circular(10),
          ),
          child: Text(
            dayLabel(date),
            style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: AppColors.subtext(context)),
          ),
        ),
      ),
    );
  }
}

/// A voice message inside a bubble: play / pause, progress bar and length.
class VoiceMessageContent extends StatelessWidget {
  const VoiceMessageContent({super.key, required this.message, required this.isMe});

  final MessageModel message;
  final bool isMe;

  @override
  Widget build(BuildContext context) {
    final player = VoicePlayer.instance;
    final subColor = AppColors.subtext(context);
    final accent = AppColors.isDark(context) ? AppColors.accent : AppColors.primary;

    return AnimatedBuilder(
      animation: Listenable.merge([
        player.currentId,
        player.isPlaying,
        player.isLoading,
        player.position,
        player.total,
      ]),
      builder: (context, _) {
        final active = player.currentId.value == message.id;
        final playing = active && player.isPlaying.value;
        final loading = active && player.isLoading.value;

        final fileMs = message.duration * 1000;
        final totalMs = active && player.total.value.inMilliseconds > 0 ? player.total.value.inMilliseconds : fileMs;
        final maxMs = totalMs > 0 ? totalMs.toDouble() : 1.0;
        final posMs = active ? player.position.value.inMilliseconds.toDouble().clamp(0.0, maxMs).toDouble() : 0.0;
        final shownSeconds = active && player.position.value.inSeconds > 0
            ? player.position.value.inSeconds
            : message.duration;

        return SizedBox(
          width: 230,
          child: Row(
            children: [
              InkWell(
                customBorder: const CircleBorder(),
                onTap: message.audioUrl.isEmpty
                    ? null
                    : () async {
                        final error = await _toggleVoice(player, message);
                        if (error != null && context.mounted) {
                          ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(error)));
                        }
                      },
                child: Container(
                  width: 40,
                  height: 40,
                  decoration: BoxDecoration(color: accent, shape: BoxShape.circle),
                  child: loading
                      ? const Padding(
                          padding: EdgeInsets.all(10),
                          child: CircularProgressIndicator(strokeWidth: 2.5, color: Colors.white),
                        )
                      : Icon(playing ? Icons.pause_rounded : Icons.play_arrow_rounded, color: Colors.white, size: 26),
                ),
              ),
              Expanded(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    SliderTheme(
                      data: SliderTheme.of(context).copyWith(
                        trackHeight: 3,
                        thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 6),
                        overlayShape: const RoundSliderOverlayShape(overlayRadius: 12),
                        activeTrackColor: accent,
                        inactiveTrackColor: subColor.withAlpha(90),
                        thumbColor: accent,
                      ),
                      child: Slider(
                        min: 0,
                        max: maxMs,
                        value: posMs,
                        onChanged: active
                            ? (value) => player.seek(Duration(milliseconds: value.round()))
                            : null,
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.only(left: 14),
                      child: Row(
                        children: [
                          Icon(Icons.mic, size: 13, color: subColor),
                          const SizedBox(width: 2),
                          Text(formatDuration(shownSeconds), style: TextStyle(fontSize: 12, color: subColor)),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

/// A call inside the chat: "Voice call • 1:01" / "Video call • Missed".
class CallLogEntry extends StatelessWidget {
  const CallLogEntry({
    super.key,
    required this.message,
    required this.isMe,
    this.onTap,
    this.onLongPress,
  });

  final MessageModel message;
  final bool isMe;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;

  @override
  Widget build(BuildContext context) {
    final label = callLogLabel(
      callType: message.callType,
      callStatus: message.callStatus,
      duration: message.duration,
      sentByMe: isMe,
    );
    final answered = message.callStatus == 'answered';
    final bad = !answered && !isMe; // I missed it
    final color = bad ? Colors.red : (answered ? AppColors.accent : AppColors.subtext(context));
    final time = formatClock(message.timestamp ?? DateTime.now());

    return Center(
      child: GestureDetector(
        onTap: onTap,
        onLongPress: onLongPress,
        child: Container(
          margin: const EdgeInsets.symmetric(vertical: 4, horizontal: 16),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
          decoration: BoxDecoration(
            color: AppColors.surface(context),
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: AppColors.divider(context)),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 34,
                height: 34,
                decoration: BoxDecoration(color: color.withAlpha(35), shape: BoxShape.circle),
                child: Icon(message.callType == 'video' ? Icons.videocam : Icons.call, size: 19, color: color),
              ),
              const SizedBox(width: 10),
              Flexible(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      label,
                      style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w600, color: bad ? Colors.red : AppColors.text(context)),
                    ),
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(isMe ? Icons.call_made : Icons.call_received, size: 12, color: color),
                        const SizedBox(width: 3),
                        Text(time, style: TextStyle(fontSize: 11.5, color: AppColors.subtext(context))),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// A voice message that is still uploading (or failed: Retry / Delete).
class UploadingVoiceBubble extends StatelessWidget {
  const UploadingVoiceBubble({
    super.key,
    required this.seconds,
    required this.progress,
    this.failed = false,
    this.label = 'voice message',
    this.onRetry,
    this.onDiscard,
  });

  /// "voice message" or "video".
  final String label;
  final int seconds;
  final double progress;
  final bool failed;
  final VoidCallback? onRetry;
  final VoidCallback? onDiscard;

  @override
  Widget build(BuildContext context) {
    final percent = (progress * 100).clamp(0, 100).round();
    return Align(
      alignment: Alignment.centerRight,
      child: Container(
        width: 260,
        margin: const EdgeInsets.symmetric(vertical: 2, horizontal: 10),
        padding: const EdgeInsets.fromLTRB(10, 10, 12, 10),
        decoration: BoxDecoration(
          color: AppColors.ownBubbleOf(context),
          borderRadius: BorderRadius.circular(14),
        ),
        child: failed
            ? Row(
                children: [
                  const Icon(Icons.error_outline, color: Colors.red, size: 28),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      'Your $label was not sent (${formatDuration(seconds)})',
                      style: TextStyle(fontSize: 13.5, color: AppColors.text(context)),
                    ),
                  ),
                  TextButton(onPressed: onRetry, child: const Text('Retry')),
                  IconButton(
                    icon: const Icon(Icons.delete_outline, size: 20),
                    tooltip: 'Delete',
                    onPressed: onDiscard,
                  ),
                ],
              )
            : Row(
                children: [
                  SizedBox(
                    width: 36,
                    height: 36,
                    child: CircularProgressIndicator(value: progress > 0 ? progress : null, strokeWidth: 3),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      progress > 0
                          ? 'Sending $label • $percent%'
                          : 'Sending $label • ${formatDuration(seconds)}',
                      style: TextStyle(fontSize: 13.5, color: AppColors.text(context)),
                    ),
                  ),
                ],
              ),
      ),
    );
  }
}

/// A photo that is still uploading (shows a progress circle).
class UploadingBubble extends StatelessWidget {
  const UploadingBubble({super.key, required this.file, required this.progress});

  final File file;
  final double progress;

  @override
  Widget build(BuildContext context) {
    return Align(
      alignment: Alignment.centerRight,
      child: Container(
        margin: const EdgeInsets.symmetric(vertical: 2, horizontal: 10),
        padding: const EdgeInsets.all(5),
        decoration: BoxDecoration(
          color: AppColors.ownBubbleOf(context),
          borderRadius: BorderRadius.circular(14),
        ),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(10),
          child: SizedBox(
            width: 230,
            height: 230,
            child: Stack(
              fit: StackFit.expand,
              children: [
                Image.file(file, fit: BoxFit.cover),
                Container(color: const Color(0x66000000)),
                Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      SizedBox(
                        width: 48,
                        height: 48,
                        child: CircularProgressIndicator(
                          value: progress > 0 ? progress : null,
                          color: Colors.white,
                          strokeWidth: 4,
                        ),
                      ),
                      const SizedBox(height: 8),
                      Text(
                        '${(progress * 100).round()}%',
                        style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// A view-once photo or voice message: "tap to view once" until it is opened, then "Opened".
class _ViewOnceContent extends StatelessWidget {
  const _ViewOnceContent({required this.message, required this.isMe, this.onTap});

  final MessageModel message;
  final bool isMe;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final kind = message.isAudio ? 'Voice message' : (message.isVideo ? 'Video' : 'Photo');
    final canOpen = !isMe && !message.opened;
    final subColor = AppColors.subtext(context);
    final accent = AppColors.isDark(context) ? AppColors.accent : AppColors.primary;
    final String title;
    if (message.opened) {
      title = 'Opened';
    } else if (isMe) {
      title = '$kind • view once';
    } else {
      title = message.isAudio
          ? '$kind • tap to play once'
          : (message.isVideo ? '$kind • tap to watch once' : '$kind • tap to view once');
    }
    return GestureDetector(
      onTap: canOpen ? onTap : null,
      child: Container(
        width: 210,
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: Row(
          children: [
            Container(
              width: 38,
              height: 38,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                border: Border.all(color: message.opened ? subColor : accent, width: 2),
              ),
              child: Icon(
                message.opened ? Icons.check : Icons.filter_1,
                color: message.opened ? subColor : accent,
                size: 20,
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                title,
                style: TextStyle(
                  fontSize: 15,
                  fontStyle: message.opened ? FontStyle.italic : FontStyle.normal,
                  color: message.opened ? subColor : AppColors.text(context),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// The quoted message inside a reply.
class _ReplyQuote extends StatelessWidget {
  const _ReplyQuote({required this.reply});

  final ReplyInfo reply;

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(bottom: 6),
      padding: const EdgeInsets.fromLTRB(8, 5, 8, 5),
      decoration: BoxDecoration(
        color: AppColors.isDark(context) ? const Color(0x22FFFFFF) : const Color(0x0F000000),
        borderRadius: BorderRadius.circular(8),
        border: const Border(left: BorderSide(color: AppColors.accent, width: 3)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            reply.senderName.isEmpty ? 'Message' : reply.senderName,
            style: const TextStyle(color: AppColors.accent, fontWeight: FontWeight.w700, fontSize: 12.5),
          ),
          Text(
            reply.preview,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(fontSize: 13, color: AppColors.subtext(context)),
          ),
        ],
      ),
    );
  }
}

/// A video message: a dark card with a play button (tap = full-screen player).
class _VideoContent extends StatelessWidget {
  const _VideoContent({required this.message, this.onTap});

  final MessageModel message;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(10),
        child: Container(
          width: 230,
          height: 150,
          decoration: const BoxDecoration(
            gradient: LinearGradient(
              colors: [Color(0xFF263238), Color(0xFF0B141A)],
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
            ),
          ),
          child: Stack(
            alignment: Alignment.center,
            children: [
              Container(
                width: 56,
                height: 56,
                decoration: const BoxDecoration(color: Color(0x99000000), shape: BoxShape.circle),
                child: const Icon(Icons.play_arrow_rounded, color: Colors.white, size: 38),
              ),
              Positioned(
                left: 10,
                bottom: 8,
                child: Row(
                  children: [
                    const Icon(Icons.videocam, color: Colors.white70, size: 16),
                    const SizedBox(width: 4),
                    Text(
                      message.duration > 0 ? formatDuration(message.duration) : 'Video',
                      style: const TextStyle(color: Colors.white70, fontSize: 12.5),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Play / pause a voice message. An end-to-end encrypted one is first decrypted into a temporary file.
Future<String?> _toggleVoice(VoicePlayer player, MessageModel message) async {
  if (!message.e2ee || player.currentId.value == message.id) {
    return player.toggle(message.id, message.audioUrl);
  }
  final key = message.mediaKey;
  if (key == null) return 'This voice message is still being decrypted. Try again in a moment.';
  try {
    final file = await E2eeMedia.downloadToFile(message.audioUrl, key, E2eeMedia.extensionOf(message.audioUrl, 'm4a'));
    return player.toggle(message.id, file.path);
  } catch (_) {
    return 'Could not decrypt this voice message.';
  }
}

/// A document (any file type): icon, name, size. Tap = download (and decrypt) and open it.
class _DocumentContent extends StatelessWidget {
  const _DocumentContent({required this.message, this.onTap});

  final MessageModel message;
  final VoidCallback? onTap;

  IconData _icon(String ext) {
    switch (ext) {
      case 'pdf':
        return Icons.picture_as_pdf;
      case 'zip':
      case 'rar':
      case '7z':
        return Icons.folder_zip;
      case 'doc':
      case 'docx':
      case 'txt':
        return Icons.description;
      case 'xls':
      case 'xlsx':
      case 'csv':
        return Icons.table_chart;
      case 'ppt':
      case 'pptx':
        return Icons.slideshow;
      case 'apk':
        return Icons.android;
      default:
        return Icons.insert_drive_file;
    }
  }

  @override
  Widget build(BuildContext context) {
    final name = message.e2ee ? (message.mediaName.isEmpty ? 'Document' : message.mediaName) : message.fileName;
    final waiting = message.e2ee && message.mediaKey == null;
    final ext = fileExtension(name);
    final sub = AppColors.subtext(context);
    return GestureDetector(
      onTap: onTap,
      child: Container(
        width: 240,
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Row(
          children: [
            Container(
              width: 44,
              height: 44,
              decoration: BoxDecoration(color: AppColors.accent.withAlpha(40), borderRadius: BorderRadius.circular(10)),
              child: Icon(_icon(ext), color: AppColors.accent),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(name.isEmpty ? 'Document' : name, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w600)),
                  const SizedBox(height: 2),
                  Text(
                    waiting
                        ? '🔒 Decrypting...'
                        : '${ext.isEmpty ? 'File' : ext.toUpperCase()}${message.fileSize > 0 ? ' • ${formatFileSize(message.fileSize)}' : ''}',
                    style: TextStyle(fontSize: 12, color: sub),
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

/// A shared place (or a live location). Tap = the map.
class _LocationContent extends StatelessWidget {
  const _LocationContent({required this.message, this.onTap});

  final MessageModel message;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final sub = AppColors.subtext(context);
    final String title;
    final String line;
    if (message.live) {
      title = 'Live location';
      line = message.isLiveActive ? 'Sharing until ${formatClock(message.liveUntil!)}' : 'Live location ended';
    } else {
      title = 'Location';
      line = message.e2ee
          ? '🔒 Tap to open the map'
          : (message.lat == null ? 'Tap to open the map' : '${message.lat!.toStringAsFixed(4)}, ${message.lng!.toStringAsFixed(4)}');
    }
    return GestureDetector(
      onTap: onTap,
      child: Container(
        width: 230,
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              height: 90,
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(10),
                gradient: const LinearGradient(
                  colors: [Color(0xFFCFE8D5), Color(0xFFA8D5B5)],
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                ),
              ),
              child: Center(
                child: Icon(message.isLiveActive ? Icons.my_location : Icons.location_on, color: Colors.red, size: 42),
              ),
            ),
            const SizedBox(height: 6),
            Text(title, style: const TextStyle(fontWeight: FontWeight.w700)),
            Text(line, style: TextStyle(fontSize: 12.5, color: sub)),
          ],
        ),
      ),
    );
  }
}

/// A link preview card (made on the sender's phone).
class _LinkPreviewCard extends StatelessWidget {
  const _LinkPreviewCard({required this.preview});

  final LinkPreview preview;

  @override
  Widget build(BuildContext context) {
    final sub = AppColors.subtext(context);
    return GestureDetector(
      onTap: () async {
        try {
          await launchUrl(Uri.parse(preview.url), mode: LaunchMode.externalApplication);
        } catch (_) {}
      },
      child: Container(
        width: 250,
        decoration: BoxDecoration(
          color: AppColors.isDark(context) ? const Color(0x22FFFFFF) : const Color(0x0F000000),
          borderRadius: BorderRadius.circular(10),
        ),
        clipBehavior: Clip.antiAlias,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            if (preview.imageUrl.isNotEmpty)
              CachedNetworkImage(
                imageUrl: preview.imageUrl,
                height: 130,
                width: 250,
                fit: BoxFit.cover,
                errorWidget: (context, url, error) => const SizedBox.shrink(),
              ),
            Padding(
              padding: const EdgeInsets.all(8),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (preview.title.isNotEmpty)
                    Text(preview.title, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w700)),
                  if (preview.description.isNotEmpty)
                    Text(preview.description, maxLines: 3, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12.5, color: sub)),
                  const SizedBox(height: 2),
                  Text(preview.siteName.isEmpty ? Uri.parse(preview.url).host : preview.siteName, style: TextStyle(fontSize: 11.5, color: sub)),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
