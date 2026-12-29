import 'dart:typed_data';

import 'package:flutter/material.dart';

import '../models/message_model.dart';
import '../theme/app_theme.dart';
import 'e2ee_media.dart';

/// What the full-screen viewer of an encrypted photo needs.
class E2eeImageArgs {
  const E2eeImageArgs({required this.messageId, required this.url, required this.key});

  final String messageId;
  final String url;
  final Uint8List key;
}

/// An encrypted photo inside a chat bubble: it is downloaded, decrypted on this phone and shown.
class E2eeImageContent extends StatelessWidget {
  const E2eeImageContent({super.key, required this.message, this.onTap});

  final MessageModel message;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final key = message.mediaKey;
    Widget box(Widget child, {double height = 230}) => Container(
          width: 230,
          height: height,
          color: AppColors.divider(context),
          child: Center(child: child),
        );

    final Widget body;
    if (key == null || message.imageUrl.isEmpty) {
      body = box(
        Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.lock, color: AppColors.subtext(context)),
            const SizedBox(height: 6),
            Text('Decrypting...', style: TextStyle(color: AppColors.subtext(context), fontSize: 12.5)),
          ],
        ),
      );
    } else {
      body = FutureBuilder<Uint8List>(
        future: E2eeMedia.cachedImage(message.id, message.imageUrl, key),
        builder: (context, snapshot) {
          if (snapshot.hasError) {
            return box(Icon(Icons.broken_image, color: AppColors.subtext(context)), height: 120);
          }
          final bytes = snapshot.data;
          if (bytes == null || bytes.isEmpty) return box(const CircularProgressIndicator(strokeWidth: 2));
          return Image.memory(bytes, width: 230, height: 230, fit: BoxFit.cover, gaplessPlayback: true);
        },
      );
    }
    return GestureDetector(
      onTap: onTap,
      child: ClipRRect(borderRadius: BorderRadius.circular(10), child: body),
    );
  }
}

/// Full-screen encrypted photo. Pinch to zoom.
class E2eeImageScreen extends StatelessWidget {
  const E2eeImageScreen({super.key, required this.args});

  final E2eeImageArgs args;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(backgroundColor: Colors.black, foregroundColor: Colors.white),
      body: Center(
        child: FutureBuilder<Uint8List>(
          future: E2eeMedia.cachedImage(args.messageId, args.url, args.key),
          builder: (context, snapshot) {
            if (snapshot.hasError) return const Icon(Icons.broken_image, color: Colors.white54, size: 64);
            final bytes = snapshot.data;
            if (bytes == null || bytes.isEmpty) return const CircularProgressIndicator(color: Colors.white);
            return InteractiveViewer(minScale: 0.8, maxScale: 5, child: Image.memory(bytes, fit: BoxFit.contain));
          },
        ),
      ),
    );
  }
}
