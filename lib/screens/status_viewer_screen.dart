import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:video_player/video_player.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:timeago/timeago.dart' as timeago;

import '../models/status_model.dart';
import '../providers/providers.dart';
import '../theme/app_theme.dart';
import '../utils/helpers.dart';
import '../widgets/user_avatar.dart';

class StatusViewArgs {
  const StatusViewArgs({required this.statuses, required this.isMine, this.startIndex = 0});

  final List<StatusModel> statuses;
  final bool isMine;
  final int startIndex;
}

/// Full-screen status viewer: tap right = next, tap left = back, hold = pause,
/// swipe down = close. Marks statuses as "seen".
class StatusViewerScreen extends ConsumerStatefulWidget {
  const StatusViewerScreen({super.key, required this.args});

  final StatusViewArgs args;

  @override
  ConsumerState<StatusViewerScreen> createState() => _StatusViewerScreenState();
}

class _StatusViewerScreenState extends ConsumerState<StatusViewerScreen> with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  late List<StatusModel> _items;
  int _index = 0;
  bool _closing = false;

  @override
  void initState() {
    super.initState();
    _items = List<StatusModel>.of(widget.args.statuses);
    _controller = AnimationController(vsync: this);
    _controller.addStatusListener((status) {
      if (status == AnimationStatus.completed) _next();
    });
    if (_items.isEmpty) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _close());
    } else {
      _index = _bounded(widget.args.startIndex, _items.length - 1);
      // Start after the first frame (the screen is not built yet).
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && !_closing) _show(_index);
      });
    }
  }

  VideoPlayerController? _video;
  bool _videoReady = false;

  Future<void> _disposeVideo() async {
    final old = _video;
    _video = null;
    _videoReady = false;
    await old?.dispose();
  }

  /// A video status lasts as long as the video (30 seconds at most): the progress bar starts when it plays.
  Future<void> _prepareVideo(StatusModel item) async {
    await _disposeVideo();
    final controller = VideoPlayerController.networkUrl(Uri.parse(item.videoUrl));
    _video = controller;
    _controller.stop();
    if (mounted) setState(() {});
    try {
      await controller.initialize();
      if (!mounted || _video != controller || _items[_index].id != item.id) {
        if (_video != controller) await controller.dispose();
        return;
      }
      final seconds = controller.value.duration.inSeconds.clamp(1, 30);
      _controller.duration = Duration(seconds: seconds);
      setState(() => _videoReady = true);
      await controller.play();
      _controller.forward(from: 0);
    } catch (e) {
      debugPrint('Video status could not be played: $e');
      if (mounted && _video == controller) _next();
    }
  }

  @override
  void dispose() {
    _video?.dispose();
    _controller.dispose();
    super.dispose();
  }

  int _bounded(int value, int max) => value < 0 ? 0 : (value > max ? max : value);

  void _close() {
    if (_closing || !mounted) return;
    _closing = true;
    if (context.canPop()) {
      context.pop();
    } else {
      context.go('/chats');
    }
  }

  void _show(int index) {
    _index = index;
    final item = _items[index];
    if (item.isVideo) {
      _prepareVideo(item);
    } else {
      _disposeVideo();
      _controller.duration = Duration(seconds: item.isImage ? 6 : 5);
      _controller.forward(from: 0);
    }
    if (mounted) setState(() {});

    final me = ref.read(currentUidProvider);
    if (!widget.args.isMine && me != null && !item.seenBy(me)) {
      ref.read(firestoreServiceProvider).markStatusViewed(item.id, me).catchError((Object e) {
        debugPrint('Could not mark the status as seen: $e');
      });
    }
  }

  void _next() {
    if (_index < _items.length - 1) {
      _show(_index + 1);
    } else {
      _close();
    }
  }

  void _previous() {
    if (_index > 0) {
      _show(_index - 1);
    } else {
      _show(0);
    }
  }

  void _pause() {
    _controller.stop();
    _video?.pause();
  }

  void _resume() {
    if (_closing) return;
    if (_video != null && !_videoReady) return; // still loading: it starts by itself
    _video?.play();
    _controller.forward();
  }

  Future<void> _delete() async {
    _pause();
    final yes = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Delete this status?'),
        content: const Text('It disappears for everybody.'),
        actions: [
          TextButton(onPressed: () => Navigator.of(dialogContext).pop(false), child: const Text('Cancel')),
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('Delete', style: TextStyle(color: Colors.red)),
          ),
        ],
      ),
    );
    if (yes != true) {
      _resume();
      return;
    }
    final item = _items[_index];
    try {
      await ref.read(firestoreServiceProvider).deleteStatus(item.id);
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(friendlyError(e))));
      _resume();
      return;
    }
    if (!mounted) return;
    setState(() => _items.removeAt(_index));
    if (_items.isEmpty) {
      _close();
    } else {
      _show(_bounded(_index, _items.length - 1));
    }
  }

  Future<void> _showViewers(StatusModel item) async {
    _pause();
    final me = ref.read(currentUidProvider);
    final viewers = item.viewedBy.where((uid) => uid != me).toList();
    await showModalBottomSheet<void>(
      context: context,
      builder: (sheetContext) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: const EdgeInsets.all(16),
              child: Text(
                viewers.isEmpty ? 'Nobody has seen this yet' : 'Seen by ${viewers.length}',
                style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
              ),
            ),
            for (final uid in viewers) _ViewerTile(uid: uid),
            const SizedBox(height: 12),
          ],
        ),
      ),
    );
    _resume();
  }

  @override
  Widget build(BuildContext context) {
    if (_items.isEmpty) return const Scaffold(backgroundColor: Colors.black);

    var item = _items[_index];
    // My own statuses: show the live "seen by" numbers.
    if (widget.args.isMine) {
      final live = ref.watch(statusGroupsProvider).mine;
      for (final s in live) {
        if (s.id == item.id) item = s;
      }
    }
    final width = MediaQuery.of(context).size.width;

    return Scaffold(
      backgroundColor: Colors.black,
      body: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTapUp: (details) {
          if (details.globalPosition.dx < width / 3) {
            _previous();
          } else {
            _next();
          }
        },
        onLongPressStart: (_) => _pause(),
        onLongPressEnd: (_) => _resume(),
        onVerticalDragEnd: (details) {
          if ((details.primaryVelocity ?? 0) > 300) _close();
        },
        child: Stack(
          children: [
            Positioned.fill(child: _buildContent(item)),
            _buildTop(item),
            if (widget.args.isMine) _buildSeenBar(item),
          ],
        ),
      ),
    );
  }

  Widget _buildContent(StatusModel item) {
    if (item.isVideo) {
      final video = _video;
      return Stack(
        fit: StackFit.expand,
        children: [
          Center(
            child: (video != null && _videoReady)
                ? AspectRatio(aspectRatio: video.value.aspectRatio, child: VideoPlayer(video))
                : const CircularProgressIndicator(color: Colors.white),
          ),
          if (item.text.isNotEmpty)
            Positioned(
              left: 0,
              right: 0,
              bottom: widget.args.isMine ? 74 : 28,
              child: Container(
                color: const Color(0x99000000),
                padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
                child: Text(
                  item.text,
                  textAlign: TextAlign.center,
                  style: const TextStyle(color: Colors.white, fontSize: 18, height: 1.3),
                ),
              ),
            ),
        ],
      );
    }
    if (item.isImage) {
      return Stack(
        fit: StackFit.expand,
        children: [
          Center(
            child: CachedNetworkImage(
              imageUrl: item.imageUrl,
              fit: BoxFit.contain,
              placeholder: (context, url) => const Center(child: CircularProgressIndicator(color: Colors.white)),
              errorWidget: (context, url, error) =>
                  const Center(child: Icon(Icons.broken_image, color: Colors.white54, size: 64)),
            ),
          ),
          if (item.text.isNotEmpty)
            Positioned(
              left: 0,
              right: 0,
              bottom: widget.args.isMine ? 74 : 28,
              child: Container(
                color: const Color(0x99000000),
                padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
                child: Text(
                  item.text,
                  textAlign: TextAlign.center,
                  style: const TextStyle(color: Colors.white, fontSize: 18, height: 1.3),
                ),
              ),
            ),
        ],
      );
    }
    return Container(
      color: Color(item.bgColor),
      alignment: Alignment.center,
      padding: const EdgeInsets.symmetric(horizontal: 28),
      child: Text(
        item.text,
        textAlign: TextAlign.center,
        style: const TextStyle(color: Colors.white, fontSize: 30, fontWeight: FontWeight.w700, height: 1.3),
      ),
    );
  }

  Widget _buildTop(StatusModel item) {
    return Positioned(
      top: 0,
      left: 0,
      right: 0,
      child: Container(
        decoration: const BoxDecoration(
          gradient: LinearGradient(
            colors: [Color(0xAA000000), Color(0x00000000)],
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
          ),
        ),
        child: SafeArea(
          bottom: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(10, 8, 6, 22),
            child: Column(
              children: [
                AnimatedBuilder(
                  animation: _controller,
                  builder: (context, _) => Row(
                    children: [
                      for (var i = 0; i < _items.length; i++)
                        Expanded(
                          child: Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 2),
                            child: ClipRRect(
                              borderRadius: BorderRadius.circular(3),
                              child: LinearProgressIndicator(
                                minHeight: 3,
                                value: i < _index ? 1 : (i == _index ? _controller.value : 0),
                                backgroundColor: Colors.white30,
                                valueColor: const AlwaysStoppedAnimation<Color>(Colors.white),
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    IconButton(
                      icon: const Icon(Icons.arrow_back, color: Colors.white),
                      onPressed: _close,
                    ),
                    UserAvatar(name: item.userName, photoUrl: item.userPhotoUrl, radius: 19),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            widget.args.isMine ? 'My status' : item.userName,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700, fontSize: 16),
                          ),
                          Text(
                            timeago.format(item.time),
                            style: const TextStyle(color: Colors.white70, fontSize: 12.5),
                          ),
                        ],
                      ),
                    ),
                    if (widget.args.isMine)
                      IconButton(
                        icon: const Icon(Icons.delete_outline, color: Colors.white),
                        tooltip: 'Delete',
                        onPressed: _delete,
                      ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildSeenBar(StatusModel item) {
    final me = ref.read(currentUidProvider);
    final count = item.viewedBy.where((uid) => uid != me).length;
    return Positioned(
      left: 0,
      right: 0,
      bottom: 0,
      child: SafeArea(
        top: false,
        child: InkWell(
          onTap: () => _showViewers(item),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 16),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                const Icon(Icons.remove_red_eye_outlined, color: Colors.white, size: 20),
                const SizedBox(width: 8),
                Text(
                  count == 0 ? 'No views yet' : '$count ${count == 1 ? 'view' : 'views'}',
                  style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w600),
                ),
                const SizedBox(width: 4),
                const Icon(Icons.keyboard_arrow_up, color: Colors.white),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _ViewerTile extends ConsumerWidget {
  const _ViewerTile({required this.uid});

  final String uid;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final user = ref.watch(userProvider(uid)).valueOrNull;
    final name = user?.name ?? '...';
    return ListTile(
      leading: UserAvatar(name: name, photoUrl: user?.photoUrl ?? ''),
      title: Text(name, style: TextStyle(fontWeight: FontWeight.w600, color: AppColors.text(context))),
      subtitle: Text(user == null || user.username.isEmpty ? '' : '@${user.username}'),
    );
  }
}
