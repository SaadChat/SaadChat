import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:video_player/video_player.dart';

import '../providers/providers.dart';
import '../services/image_upload_service.dart';
import '../theme/app_theme.dart';
import '../utils/helpers.dart';

/// A picked photo or video for a status.
class StatusComposeArgs {
  const StatusComposeArgs({required this.file, required this.isVideo});

  final File file;
  final bool isVideo;
}

/// Write a status: a coloured TEXT status, or a PHOTO / VIDEO status with a caption.
class StatusComposeScreen extends ConsumerStatefulWidget {
  const StatusComposeScreen({super.key, this.photo, this.video});

  /// null = text status (or a video status).
  final File? photo;
  final File? video;

  @override
  ConsumerState<StatusComposeScreen> createState() => _StatusComposeScreenState();
}

class _StatusComposeScreenState extends ConsumerState<StatusComposeScreen> {
  static const List<int> _colors = [
    0xFF0B7A5F,
    0xFF3D7BD9,
    0xFFC2547B,
    0xFFE08A1E,
    0xFF7E57C2,
    0xFF00897B,
    0xFFD1495B,
    0xFF37474F,
  ];

  final _text = TextEditingController();
  int _colorIndex = 0;
  bool _busy = false;
  double _progress = 0;

  bool get _isVideo => widget.video != null;

  /// A photo OR a video (has a picture area and a caption).
  bool get _isPhoto => widget.photo != null || widget.video != null;

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  void _snack(String text) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
  }

  /// Everybody I chat with can see it (and me).
  ///
  /// The partners are read straight from the server list and awaited. (Before, this used the
  /// chat-list provider: if it was still loading, the audience was ONLY the poster and no
  /// friend ever saw the status.)
  Future<List<String>> _audience(String me) async {
    final partners = await ref.read(firestoreServiceProvider).chatPartnerIds(me);
    final blocked = ref.read(blockedProvider).valueOrNull ?? <String>{};
    return partners.difference(blocked).toList();
  }

  Future<void> _send() async {
    final text = _text.text.trim();
    if (!_isPhoto && text.isEmpty) {
      _snack('Type something first.');
      return;
    }
    final me = ref.read(currentUidProvider);
    final myUser = ref.read(myUserProvider).valueOrNull;
    if (me == null || myUser == null) return;

    setState(() {
      _busy = true;
      _progress = 0;
    });
    try {
      // Never post a status that only YOU can see.
      final audience = await _audience(me);
      if (audience.isEmpty) {
        if (!mounted) return;
        setState(() => _busy = false);
        await showDialog<void>(
          context: context,
          builder: (dialogContext) => AlertDialog(
            icon: const Icon(Icons.group_off, size: 36),
            title: const Text('Nobody to share with yet'),
            content: const Text(
              'A status is shown to the people you chat with. Start a chat with a friend first, then post your status. '
              'Friends you start chatting with later will also see it.',
            ),
            actions: [TextButton(onPressed: () => Navigator.of(dialogContext).pop(), child: const Text('OK'))],
          ),
        );
        return;
      }
      var imageUrl = '';
      var videoUrl = '';
      final photo = widget.photo;
      final video = widget.video;
      if (photo != null) {
        imageUrl = await ref.read(imageUploadServiceProvider).uploadImage(
          file: photo,
          folder: 'status/$me',
          onProgress: (p) {
            if (mounted) setState(() => _progress = p);
          },
        );
      } else if (video != null) {
        videoUrl = await ref.read(imageUploadServiceProvider).uploadVideo(
          file: video,
          folder: 'status/$me/video',
          onProgress: (p) {
            if (mounted) setState(() => _progress = p);
          },
        );
      }
      await ref.read(firestoreServiceProvider).postStatus(
            userId: me,
            userName: myUser.name,
            userPhotoUrl: myUser.photoUrl,
            type: _isVideo ? 'video' : (_isPhoto ? 'image' : 'text'),
            text: text,
            imageUrl: imageUrl,
            videoUrl: videoUrl,
            bgColor: _colors[_colorIndex],
            audience: audience,
          );
      if (!mounted) return;
      _snack('Status posted for ${audience.length} ${audience.length == 1 ? 'person' : 'people'}. It stays for 24 hours.');
      if (context.canPop()) {
        context.pop();
      } else {
        context.go('/chats');
      }
    } on ImageUploadException catch (e) {
      if (!mounted) return;
      setState(() => _busy = false);
      _snack(e.message);
    } catch (e) {
      if (!mounted) return;
      setState(() => _busy = false);
      _snack(friendlyError(e));
    }
  }

  @override
  Widget build(BuildContext context) {
    final photo = widget.photo;
    return Scaffold(
      backgroundColor: _isPhoto ? Colors.black : Color(_colors[_colorIndex]),
      body: SafeArea(
        child: Stack(
          children: [
            if (photo != null)
              Positioned.fill(child: Image.file(photo, fit: BoxFit.contain))
            else if (widget.video != null)
              Positioned.fill(child: _VideoPreview(file: widget.video!))
            else
              Positioned.fill(
                child: Center(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 28),
                    child: TextField(
                      controller: _text,
                      autofocus: true,
                      maxLines: null,
                      maxLength: 250,
                      textAlign: TextAlign.center,
                      textCapitalization: TextCapitalization.sentences,
                      style: const TextStyle(color: Colors.white, fontSize: 30, fontWeight: FontWeight.w700),
                      cursorColor: Colors.white,
                      decoration: const InputDecoration(
                        hintText: 'Type a status',
                        hintStyle: TextStyle(color: Colors.white54, fontSize: 30, fontWeight: FontWeight.w700),
                        counterText: '',
                        filled: false,
                        border: InputBorder.none,
                        enabledBorder: InputBorder.none,
                        focusedBorder: InputBorder.none,
                      ),
                    ),
                  ),
                ),
              ),
            Positioned(
              top: 4,
              left: 4,
              child: IconButton(
                icon: const Icon(Icons.close, color: Colors.white),
                onPressed: _busy ? null : () => context.pop(),
              ),
            ),
            if (!_isPhoto)
              Positioned(
                top: 4,
                right: 4,
                child: IconButton(
                  icon: const Icon(Icons.palette_outlined, color: Colors.white),
                  tooltip: 'Change colour',
                  onPressed: _busy ? null : () => setState(() => _colorIndex = (_colorIndex + 1) % _colors.length),
                ),
              ),
            Positioned(
              left: 12,
              right: 12,
              bottom: 12,
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Expanded(
                    child: _isPhoto
                        ? Container(
                            decoration: BoxDecoration(
                              color: const Color(0xAA000000),
                              borderRadius: BorderRadius.circular(26),
                            ),
                            padding: const EdgeInsets.symmetric(horizontal: 16),
                            child: TextField(
                              controller: _text,
                              maxLines: 3,
                              minLines: 1,
                              maxLength: 250,
                              style: const TextStyle(color: Colors.white),
                              cursorColor: Colors.white,
                              decoration: const InputDecoration(
                                hintText: 'Add a caption...',
                                hintStyle: TextStyle(color: Colors.white60),
                                counterText: '',
                                filled: false,
                                border: InputBorder.none,
                                enabledBorder: InputBorder.none,
                                focusedBorder: InputBorder.none,
                              ),
                            ),
                          )
                        : const SizedBox.shrink(),
                  ),
                  const SizedBox(width: 8),
                  FloatingActionButton(
                    heroTag: null,
                    onPressed: _busy ? null : _send,
                    backgroundColor: AppColors.accent,
                    child: _busy
                        ? SizedBox(
                            width: 24,
                            height: 24,
                            child: CircularProgressIndicator(
                              strokeWidth: 3,
                              color: Colors.white,
                              value: _progress > 0 ? _progress : null,
                            ),
                          )
                        : const Icon(Icons.send_rounded, color: Colors.white),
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

/// A looping preview of the video that will be posted.
class _VideoPreview extends StatefulWidget {
  const _VideoPreview({required this.file});

  final File file;

  @override
  State<_VideoPreview> createState() => _VideoPreviewState();
}

class _VideoPreviewState extends State<_VideoPreview> {
  late final VideoPlayerController _controller;
  bool _ready = false;

  @override
  void initState() {
    super.initState();
    _controller = VideoPlayerController.file(widget.file);
    _controller.initialize().then((_) {
      if (!mounted) return;
      _controller.setLooping(true);
      _controller.play();
      setState(() => _ready = true);
    });
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!_ready) return const Center(child: CircularProgressIndicator(color: Colors.white));
    return GestureDetector(
      onTap: () => setState(() => _controller.value.isPlaying ? _controller.pause() : _controller.play()),
      child: Center(
        child: AspectRatio(aspectRatio: _controller.value.aspectRatio, child: VideoPlayer(_controller)),
      ),
    );
  }
}
