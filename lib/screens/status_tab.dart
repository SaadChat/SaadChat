import 'dart:io';

import 'package:flutter/material.dart';
import 'package:video_player/video_player.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:image_picker/image_picker.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:timeago/timeago.dart' as timeago;

import '../models/status_model.dart';
import '../providers/providers.dart';
import '../theme/app_theme.dart';
import '../widgets/empty_state.dart';
import '../services/image_upload_service.dart';
import '../widgets/status_ring.dart';
import 'status_compose_screen.dart';
import 'status_viewer_screen.dart';

/// Pick a photo or a video (gallery or camera) and open the status composer.
Future<void> startPhotoStatus(BuildContext context) async {
  final choice = await showModalBottomSheet<String>(
    context: context,
    builder: (sheetContext) => SafeArea(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const SizedBox(height: 8),
          ListTile(
            leading: const CircleAvatar(backgroundColor: AppColors.accent, child: Icon(Icons.photo_library, color: Colors.white)),
            title: const Text('Photo from gallery'),
            onTap: () => Navigator.of(sheetContext).pop('photo-gallery'),
          ),
          ListTile(
            leading: const CircleAvatar(backgroundColor: AppColors.primary, child: Icon(Icons.photo_camera, color: Colors.white)),
            title: const Text('Take a photo'),
            onTap: () => Navigator.of(sheetContext).pop('photo-camera'),
          ),
          ListTile(
            leading: const CircleAvatar(backgroundColor: Color(0xFF3D7BD9), child: Icon(Icons.video_library, color: Colors.white)),
            title: const Text('Video from gallery'),
            subtitle: const Text('Up to 30 seconds'),
            onTap: () => Navigator.of(sheetContext).pop('video-gallery'),
          ),
          ListTile(
            leading: const CircleAvatar(backgroundColor: Color(0xFF7E57C2), child: Icon(Icons.videocam, color: Colors.white)),
            title: const Text('Record a video'),
            subtitle: const Text('Up to 30 seconds'),
            onTap: () => Navigator.of(sheetContext).pop('video-camera'),
          ),
          const SizedBox(height: 8),
        ],
      ),
    ),
  );
  if (choice == null || !context.mounted) return;

  void snack(String text) {
    if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
  }

  final isVideo = choice.startsWith('video');
  final source = choice.endsWith('camera') ? ImageSource.camera : ImageSource.gallery;
  try {
    if (source == ImageSource.camera) {
      final camera = await Permission.camera.request();
      final mic = isVideo ? await Permission.microphone.request() : PermissionStatus.granted;
      if (!camera.isGranted || !mic.isGranted) {
        snack(isVideo ? 'Camera and microphone permission are needed to record a video.' : 'Camera permission is needed to take a photo.');
        return;
      }
    }
    if (isVideo) {
      final picked = await ImagePicker().pickVideo(source: source, maxDuration: const Duration(seconds: 30));
      if (picked == null || !context.mounted) return;
      final file = File(picked.path);
      if (await file.length() > ImageUploadService.maxVideoBytes) {
        snack('This video is too big (the limit is 40 MB). Choose a shorter one.');
        return;
      }
      final controller = VideoPlayerController.file(file);
      try {
        await controller.initialize();
        if (controller.value.duration.inSeconds > 31) {
          snack('A video status can be 30 seconds at most.');
          return;
        }
      } finally {
        await controller.dispose();
      }
      if (!context.mounted) return;
      context.push('/status-compose', extra: StatusComposeArgs(file: file, isVideo: true));
    } else {
      final picked = await ImagePicker().pickImage(source: source, imageQuality: 75, maxWidth: 1600);
      if (picked == null || !context.mounted) return;
      context.push('/status-compose', extra: File(picked.path));
    }
  } catch (e) {
    snack(isVideo ? 'Could not get the video.' : 'Could not get the photo.');
  }
}

/// The Status tab: my status on top, then updates from my people.
class StatusTab extends ConsumerStatefulWidget {
  const StatusTab({super.key});

  @override
  ConsumerState<StatusTab> createState() => _StatusTabState();
}

class _StatusTabState extends ConsumerState<StatusTab> {
  @override
  void initState() {
    super.initState();
    // Tidy up: delete my statuses that are older than 24 hours.
    final me = ref.read(currentUidProvider);
    if (me != null) {
      ref.read(firestoreServiceProvider).deleteMyExpiredStatuses(me).catchError((Object e) {
        debugPrint('Could not tidy old statuses: $e');
      });
      // Repair: make sure every friend I chat with can see my live statuses.
      () async {
        try {
          final fs = ref.read(firestoreServiceProvider);
          await fs.syncMyStatusAudience(me, await fs.chatPartnerIds(me));
        } catch (e) {
          debugPrint('Status audience repair failed: $e');
        }
      }();
    }
  }

  Widget _sectionTitle(BuildContext context, String text) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 6),
      child: Text(
        text,
        style: TextStyle(
          fontWeight: FontWeight.w800,
          letterSpacing: 0.2,
          color: AppColors.isDark(context) ? AppColors.accent : AppColors.primary,
        ),
      ),
    );
  }

  Widget _personTile(BuildContext context, UserStatuses person, String me) {
    final unseen = person.statuses.where((s) => !s.seenBy(me)).length;
    return Material(
      color: AppColors.surface(context),
      child: ListTile(
        contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
        leading: StatusRingAvatar(
          name: person.name,
          photoUrl: person.photoUrl,
          total: person.statuses.length,
          unseen: unseen,
          radius: 26,
        ),
        title: Text(person.name, style: const TextStyle(fontWeight: FontWeight.w700)),
        subtitle: Text(timeago.format(person.latest)),
        onTap: () => context.push(
          '/status-view',
          extra: StatusViewArgs(
            statuses: person.statuses,
            isMine: false,
            startIndex: person.firstUnseenIndex(me),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final me = ref.watch(currentUidProvider);
    final myUser = ref.watch(myUserProvider).valueOrNull;
    final groups = ref.watch(statusGroupsProvider);
    if (me == null) return const SizedBox.shrink();

    final mine = groups.mine;
    final fresh = groups.others.where((p) => !p.allSeenBy(me)).toList();
    final seen = groups.others.where((p) => p.allSeenBy(me)).toList();

    return ListView(
      padding: const EdgeInsets.only(bottom: 110),
      children: [
        Material(
          color: AppColors.surface(context),
          child: ListTile(
            contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
            leading: StatusRingAvatar(
              name: myUser?.name ?? '',
              photoUrl: myUser?.photoUrl ?? '',
              total: mine.length,
              unseen: 0,
              radius: 28,
              showAdd: true,
            ),
            title: const Text('My status', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 16.5)),
            subtitle: Text(
              mine.isEmpty
                  ? 'Tap to add a status update'
                  : '${mine.length} ${mine.length == 1 ? 'update' : 'updates'} • ${timeago.format(mine.last.time)}',
            ),
            onTap: () {
              if (mine.isEmpty) {
                context.push('/status-compose');
              } else {
                context.push('/status-view', extra: StatusViewArgs(statuses: mine, isMine: true));
              }
            },
          ),
        ),
        if (fresh.isNotEmpty) ...[
          _sectionTitle(context, 'Recent updates'),
          for (final person in fresh) _personTile(context, person, me),
        ],
        if (seen.isNotEmpty) ...[
          _sectionTitle(context, 'Viewed updates'),
          for (final person in seen) _personTile(context, person, me),
        ],
        if (groups.others.isEmpty)
          SizedBox(
            height: 380,
            child: EmptyState(
              icon: Icons.auto_awesome,
              title: 'No updates from friends yet',
              message: 'When the people you chat with post a status, it shows up here for 24 hours.\n'
                  'Post your own with the buttons below!',
            ),
          ),
      ],
    );
  }
}
