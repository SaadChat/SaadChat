import 'dart:typed_data';

import 'package:flutter/material.dart';

import '../services/secure_screen.dart';

/// A view-once photo. It is loaded straight from the network (no disk cache) and the link
/// has already been removed from the database, so it cannot be opened a second time.
class ViewOnceImageScreen extends StatelessWidget {
  const ViewOnceImageScreen({super.key, this.url = '', this.bytes});

  final String url;

  /// An end-to-end encrypted photo that was decrypted in memory.
  final Uint8List? bytes;

  @override
  Widget build(BuildContext context) {
    return SecureScope(
      child: Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: Colors.black,
        foregroundColor: Colors.white,
        title: const Text('View once'),
      ),
      body: Stack(
        children: [
          Center(
            child: InteractiveViewer(
              minScale: 0.8,
              maxScale: 5,
              child: bytes != null
                  ? Image.memory(bytes!, fit: BoxFit.contain)
                  : Image.network(
                url,
                fit: BoxFit.contain,
                loadingBuilder: (context, child, progress) {
                  if (progress == null) return child;
                  return const Center(child: CircularProgressIndicator(color: Colors.white));
                },
                errorBuilder: (context, error, stack) =>
                    const Icon(Icons.broken_image, color: Colors.white54, size: 64),
              ),
            ),
          ),
          const Positioned(
            left: 0,
            right: 0,
            bottom: 24,
            child: Text(
              'This photo can be viewed only once.',
              textAlign: TextAlign.center,
              style: TextStyle(color: Colors.white70),
            ),
          ),
        ],
      ),
    ),
    );
  }
}
