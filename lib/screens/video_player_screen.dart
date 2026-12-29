import 'dart:io';

import 'package:flutter/material.dart';
import 'package:video_player/video_player.dart';

import '../services/secure_screen.dart';

/// What the player needs. [secure] = view-once video: screenshots / screen recording are blocked.
class VideoPlayerArgs {
  const VideoPlayerArgs({required this.url, this.filePath = '', this.secure = false});

  final String url;

  /// A decrypted local file (end-to-end encrypted video). When set, [url] is not used.
  final String filePath;
  final bool secure;
}

/// Full-screen video player (play / pause, scrubbing).
class VideoPlayerScreen extends StatefulWidget {
  const VideoPlayerScreen({super.key, required this.args});

  final VideoPlayerArgs args;

  @override
  State<VideoPlayerScreen> createState() => _VideoPlayerScreenState();
}

class _VideoPlayerScreenState extends State<VideoPlayerScreen> {
  late final VideoPlayerController _controller;
  bool _ready = false;
  bool _failed = false;

  @override
  void initState() {
    super.initState();
    _controller = widget.args.filePath.isNotEmpty
        ? VideoPlayerController.file(File(widget.args.filePath))
        : VideoPlayerController.networkUrl(Uri.parse(widget.args.url));
    _controller.addListener(() {
      if (mounted) setState(() {});
    });
    _controller.initialize().then((_) {
      if (!mounted) return;
      setState(() => _ready = true);
      _controller.play();
    }).catchError((Object e) {
      if (mounted) setState(() => _failed = true);
    });
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final body = Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: Colors.black,
        foregroundColor: Colors.white,
        title: widget.args.secure ? const Text('View once') : null,
      ),
      body: Center(
        child: _failed
            ? const Text('This video could not be played.', style: TextStyle(color: Colors.white70))
            : !_ready
                ? const CircularProgressIndicator(color: Colors.white)
                : Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      AspectRatio(
                        aspectRatio: _controller.value.aspectRatio == 0 ? 16 / 9 : _controller.value.aspectRatio,
                        child: VideoPlayer(_controller),
                      ),
                      const SizedBox(height: 8),
                      VideoProgressIndicator(_controller, allowScrubbing: true, padding: const EdgeInsets.all(12)),
                      IconButton(
                        iconSize: 48,
                        color: Colors.white,
                        icon: Icon(_controller.value.isPlaying ? Icons.pause_circle : Icons.play_circle),
                        onPressed: () {
                          if (_controller.value.isPlaying) {
                            _controller.pause();
                          } else {
                            _controller.play();
                          }
                        },
                      ),
                      if (widget.args.secure)
                        const Padding(
                          padding: EdgeInsets.only(top: 8),
                          child: Text('This video can be watched only once.', style: TextStyle(color: Colors.white70)),
                        ),
                    ],
                  ),
      ),
    );
    return widget.args.secure ? SecureScope(child: body) : body;
  }
}
