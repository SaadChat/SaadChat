import 'dart:async';
import 'dart:io';

import 'package:emoji_picker_flutter/emoji_picker_flutter.dart';
import 'package:firebase_core/firebase_core.dart';
import 'dart:typed_data';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:geolocator/geolocator.dart';
import 'package:open_filex/open_filex.dart';
import 'package:video_player/video_player.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:image_picker/image_picker.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:record/record.dart';
import 'package:timeago/timeago.dart' as timeago;
import 'package:uuid/uuid.dart';

import '../models/app_user.dart';
import '../models/chat_model.dart';
import '../models/group_model.dart';
import '../models/message_model.dart';
import '../providers/providers.dart';
import '../services/call_launcher.dart';
import '../services/firestore_service.dart';
import '../services/image_upload_service.dart';
import '../services/voice_player.dart';
import '../theme/app_theme.dart';
import '../utils/app_state.dart';
import '../utils/helpers.dart';
import '../widgets/chat_wallpaper.dart';
import '../config/app_config.dart';
import '../e2ee/e2ee_media.dart';
import '../models/link_preview.dart';
import '../services/link_preview_service.dart';
import '../services/live_location_service.dart';
import '../utils/file_utils.dart';
import 'location_screen.dart';
import '../e2ee/e2ee_providers.dart';
import '../e2ee/e2ee_service.dart';
import '../e2ee/e2ee_widgets.dart';
import '../e2ee/safety_number_screen.dart';
import '../widgets/message_bubble.dart';
import 'video_player_screen.dart';
import '../widgets/report_dialog.dart';
import '../widgets/view_once_voice_dialog.dart';
import '../widgets/user_avatar.dart';

/// A photo that is being uploaded right now.
class _UploadItem {
  _UploadItem({
    required this.id,
    required this.file,
    this.isAudio = false,
    this.isVideo = false,
    this.isDocument = false,
    this.fileName = '',
    this.seconds = 0,
    this.viewOnce = false,
  });

  final String id;
  final File file;
  final bool isAudio;
  final bool isVideo;
  final bool isDocument;
  final String fileName;
  final int seconds;
  final bool viewOnce;
  double progress = 0;

  /// The upload failed after all tries: the bubble shows Retry / Delete.
  bool failed = false;
}

/// One screen for BOTH 1-to-1 chats and group chats.
class ChatScreen extends ConsumerStatefulWidget {
  const ChatScreen({super.key, required this.chatId, this.isGroup = false});

  /// chatId for 1-to-1, groupId for groups. This is also the Agora channel name.
  final String chatId;
  final bool isGroup;

  @override
  ConsumerState<ChatScreen> createState() => _ChatScreenState();
}

class _ChatScreenState extends ConsumerState<ChatScreen> with WidgetsBindingObserver {
  static const int _pageSize = 50;

  final _textController = TextEditingController();
  final _scrollController = ScrollController();
  final _focusNode = FocusNode();
  final _picker = ImagePicker();

  late final String _me;
  late final FirestoreService _fs;

  ChatModel? _chat;
  GroupModel? _group;
  Stream<List<MessageModel>>? _messageStream;
  DateTime? _clearedAt;

  /// Every message we have seen so far (newest 50 live + older pages).
  final Map<String, MessageModel> _seen = {};
  final Set<String> _hiddenIds = {};
  final Set<String> _readRequested = {};
  final List<_UploadItem> _uploads = [];

  bool _loadingMore = false;
  bool _hasMore = true;
  bool _showEmoji = false;

  Timer? _typingTimer;
  bool _typingSent = false;

  // View once (1-to-1): the NEXT photo / voice message can be opened only once
  bool _viewOnce = false;

  // Reply / edit
  MessageModel? _replyTo;
  MessageModel? _editing;

  bool _blockedByMe = false;

  // Disappearing messages
  int _disappearAfter = 0;
  Timer? _expiryTimer;

  // End-to-end encryption (1-to-1 text)
  final Map<String, String> _plain = {};
  final Set<String> _decrypting = {};
  E2eeStatus? _e2eeStatus;
  bool _e2eeLoading = false;
  GroupE2eeStatus? _groupE2ee;
  String _groupE2eeKey = '';
  bool _e2eeWarned = false;

  // Voice messages
  AudioRecorder? _recorder;
  bool _recording = false;
  bool _willCancel = false;
  int _recordSeconds = 0;
  String? _recordPath;
  Timer? _recordTimer;

  // "Jump to newest" button + info needed for call entries
  final ValueNotifier<bool> _showJump = ValueNotifier<bool>(false);
  String _headerTitle = '';
  String _headerPhoto = '';

  @override
  void initState() {
    super.initState();
    _me = ref.read(currentUidProvider) ?? '';
    _fs = ref.read(firestoreServiceProvider);
    AppState.activeChatId = widget.chatId;
    WidgetsBinding.instance.addObserver(this);
    _scrollController.addListener(_onScroll);
    _textController.addListener(_onTextChanged);
    _focusNode.addListener(() {
      if (_focusNode.hasFocus && _showEmoji) setState(() => _showEmoji = false);
    });
    _fs.clearUnread(widget.chatId, _me, isGroup: widget.isGroup).catchError((Object e) {
      debugPrint('clearUnread failed: $e');
    });
    // Disappearing messages: hide expired ones as time passes and delete MY expired messages.
    _fs.deleteExpiredOwn(widget.chatId, _me, isGroup: widget.isGroup).catchError((Object e) {
      debugPrint('deleteExpiredOwn failed: $e');
    });
    _expiryTimer = Timer.periodic(const Duration(seconds: 30), (_) => _onExpiryTick());
  }

  @override
  void dispose() {
    _expiryTimer?.cancel();
    AppState.activeChatId = null;
    WidgetsBinding.instance.removeObserver(this);
    _typingTimer?.cancel();
    if (_typingSent && !widget.isGroup) {
      _fs.setTyping(widget.chatId, _me, false).catchError((Object e) {
        debugPrint('setTyping failed: $e');
      });
    }
    _recordTimer?.cancel();
    final recorder = _recorder;
    if (recorder != null) {
      recorder.cancel().catchError((Object e) {
        debugPrint('recorder cancel: $e');
      });
      recorder.dispose();
    }
    VoicePlayer.instance.stop();
    _showJump.dispose();
    _textController.dispose();
    _scrollController.dispose();
    _focusNode.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      // Came back to the app: check again for unread messages.
      _readRequested.clear();
      if (mounted) setState(() {});
    }
  }

  // ------------------------------------------------------------ helpers

  void _snack(String text) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
  }

  String get _myName => ref.read(myUserProvider).valueOrNull?.name ?? 'Someone';

  void _onScroll() {
    if (!_scrollController.hasClients) return;
    final position = _scrollController.position;
    final shouldShow = position.pixels > 500;
    if (_showJump.value != shouldShow) _showJump.value = shouldShow;
    if (position.pixels >= position.maxScrollExtent - 300) {
      _loadMore();
    }
  }

  void _scrollToBottom() {
    if (!_scrollController.hasClients) return;
    // The list is reversed, so "bottom" is offset 0.
    _scrollController.animateTo(0, duration: const Duration(milliseconds: 250), curve: Curves.easeOut);
  }

  Future<void> _loadMore() async {
    if (_loadingMore || !_hasMore || _seen.isEmpty) return;
    MessageModel? oldest;
    for (final m in _seen.values) {
      if (m.timestamp == null || m.doc == null) continue;
      if (oldest == null || m.timestamp!.isBefore(oldest.timestamp!)) oldest = m;
    }
    if (oldest == null) return;

    setState(() => _loadingMore = true);
    try {
      final older = await _fs.olderMessages(
        widget.chatId,
        oldest,
        clearedAt: _clearedAt,
        limit: _pageSize,
        isGroup: widget.isGroup,
      );
      for (final m in older) {
        _seen[m.id] = m;
      }
      if (older.length < _pageSize) _hasMore = false;
    } catch (e) {
      _snack(friendlyError(e));
    }
    if (mounted) setState(() => _loadingMore = false);
  }

  void _maybeMarkRead(List<MessageModel> messages) {
    if (!AppState.isForeground) return;
    final unread = messages.where((m) {
      if (m.senderId == _me || _readRequested.contains(m.id)) return false;
      return widget.isGroup ? !m.readBy.contains(_me) : m.status != 'read';
    }).toList();
    if (unread.isEmpty) return;
    _readRequested.addAll(unread.map((m) => m.id));
    // Privacy: with "Read receipts" switched off nobody gets blue ticks from me. The chat still counts as
    // read for ME (the unread number goes to 0).
    final receipts = ref.read(myUserProvider).valueOrNull?.sendReadReceipts ?? true;
    final Future<void> future;
    if (!receipts) {
      future = _fs.clearUnread(widget.chatId, _me, isGroup: widget.isGroup);
    } else if (widget.isGroup) {
      future = _fs.markGroupMessagesRead(widget.chatId, _me, unread);
    } else {
      future = _fs.markMessagesRead(widget.chatId, _me, unread);
    }
    future.catchError((Object e) {
      debugPrint('mark read failed: $e');
    });
  }

  // ------------------------------------------------------------- typing

  void _onTextChanged() {
    if (widget.isGroup) return;
    final hasText = _textController.text.trim().isNotEmpty;
    if (hasText) {
      if (!_typingSent) {
        _typingSent = true;
        _fs.setTyping(widget.chatId, _me, true).catchError((Object e) {
          debugPrint('setTyping failed: $e');
        });
      }
      _typingTimer?.cancel();
      _typingTimer = Timer(const Duration(seconds: 3), _stopTyping);
    } else {
      _stopTyping();
    }
  }

  void _stopTyping() {
    _typingTimer?.cancel();
    if (_typingSent) {
      _typingSent = false;
      _fs.setTyping(widget.chatId, _me, false).catchError((Object e) {
        debugPrint('setTyping failed: $e');
      });
    }
  }

  // ------------------------------------------------------------ sending

  Future<void> _sendMessageToServer({
    required String type,
    required String preview,
    String text = '',
    String imageUrl = '',
    bool viewOnce = false,
    bool encrypted = false,
    String? messageId,
    Map<String, Object?> extra = const <String, Object?>{},
  }) {
    final push = ref.read(pushSenderProvider);
    final reply = _replyTo;
    final merged = <String, Object?>{
      ...extra,
      if (viewOnce) 'viewOnce': true,
      if (viewOnce) 'opened': false,
      if (reply != null)
        'replyTo': ReplyInfo(
          id: reply.id,
          senderId: reply.senderId,
          senderName: reply.senderId == _me ? 'You' : (reply.senderName.isNotEmpty ? reply.senderName : _headerTitle),
          preview: encrypted ? '🔒 Message' : reply.previewText,
          type: reply.type,
        ).toMap(),
    };
    if (reply != null && mounted) setState(() => _replyTo = null);
    final Future<void> future;
    if (widget.isGroup) {
      final group = _group;
      if (group == null) return Future<void>.value();
      future = _fs.sendGroupMessage(
        groupId: widget.chatId,
        me: _me,
        myName: _myName,
        memberIds: group.members,
        type: type,
        preview: preview,
        text: text,
        imageUrl: imageUrl,
        ttl: _disappearAfter,
        messageId: messageId,
        extra: merged,
      );
    } else {
      final chat = _chat;
      if (chat == null) return Future<void>.value();
      future = _fs.sendMessage(
        chatId: widget.chatId,
        me: _me,
        otherUid: chat.otherUid(_me),
        type: type,
        preview: preview,
        text: text,
        imageUrl: imageUrl,
        ttl: _disappearAfter,
        messageId: messageId,
        extra: merged,
      );
    }
    // Then tell the other phones (push notification). Best effort, never blocks chatting.
    return future.then((_) {
      push.notifyMessage(chatId: widget.chatId, isGroup: widget.isGroup, preview: preview);
    });
  }

  void _sendText() {
    final text = _textController.text.trim();
    if (text.isEmpty) return;
    if (_editing != null) {
      _saveEdit(text);
      return;
    }
    _textController.clear();
    _stopTyping();
    _sendTextSmart(text).catchError(_sendErrorSnack);
    _scrollToBottom();
  }

  Future<void> _pickAndSendImage(ImageSource source) async {
    try {
      if (source == ImageSource.camera) {
        final permission = await Permission.camera.request();
        if (!permission.isGranted) {
          _snack('Camera permission is needed to take a photo.');
          return;
        }
      }
      final picked = await _picker.pickImage(source: source, imageQuality: 75, maxWidth: 1600);
      if (picked == null) return;

      final item = _UploadItem(
        id: const Uuid().v4(),
        file: File(picked.path),
        viewOnce: _viewOnce && !widget.isGroup,
      );
      setState(() {
        _showEmoji = false;
        _uploads.insert(0, item);
        _viewOnce = false; // view once is for ONE message
      });
      _scrollToBottom();

      try {
        final prepared = await _prepareMedia(item.file);
        final String url;
        try {
          url = await ref.read(imageUploadServiceProvider).uploadImage(
            file: prepared.file,
            folder: widget.isGroup ? 'groups/${widget.chatId}' : 'chats/${widget.chatId}',
            onProgress: (p) {
              if (mounted) setState(() => item.progress = p);
            },
          );
        } finally {
          if (prepared.key != null) await _deleteQuietly(prepared.file);
        }
        final e2eeExtra = prepared.key == null ? const <String, Object?>{} : await _mediaE2eeExtra(prepared.key!);
        _sendMessageToServer(
          type: 'image',
          preview: item.viewOnce ? '🔒 Photo (view once)' : '📷 Photo',
          imageUrl: url,
          viewOnce: item.viewOnce,
          encrypted: prepared.key != null,
          extra: e2eeExtra,
        ).catchError((Object e) {
          _snack(friendlyError(e));
        });
      } on ImageUploadException catch (e) {
        _snack(e.message);
      } finally {
        if (mounted) setState(() => _uploads.remove(item));
      }
    } catch (e) {
      _snack('Could not get the photo. Check camera / gallery permission.');
    }
  }

  void _showPhotoSourceSheet() {
    Widget option(IconData icon, Color color, String title, VoidCallback onTap) {
      return ListTile(
        leading: CircleAvatar(backgroundColor: color, child: Icon(icon, color: Colors.white)),
        title: Text(title),
        onTap: onTap,
      );
    }

    showModalBottomSheet<void>(
      context: context,
      builder: (sheetContext) => SafeArea(
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const SizedBox(height: 8),
              option(Icons.photo_library, AppColors.accent, 'Photo from gallery', () {
                Navigator.of(sheetContext).pop();
                _pickAndSendImage(ImageSource.gallery);
              }),
              option(Icons.photo_camera, AppColors.primary, 'Take a photo', () {
                Navigator.of(sheetContext).pop();
                _pickAndSendImage(ImageSource.camera);
              }),
              option(Icons.video_library, const Color(0xFF3D7BD9), 'Video from gallery', () {
                Navigator.of(sheetContext).pop();
                _pickAndSendVideo(ImageSource.gallery);
              }),
              option(Icons.videocam, const Color(0xFF7E57C2), 'Record a video', () {
                Navigator.of(sheetContext).pop();
                _pickAndSendVideo(ImageSource.camera);
              }),
              option(Icons.insert_drive_file, const Color(0xFF5E6AD2), 'Document (any file)', () {
                Navigator.of(sheetContext).pop();
                _pickAndSendDocument();
              }),
              option(Icons.location_on, const Color(0xFFE5483B), 'Location', () {
                Navigator.of(sheetContext).pop();
                _showLocationSheet();
              }),
              if (!widget.isGroup)
                SwitchListTile(
                  secondary: const Icon(Icons.filter_1),
                  title: const Text('View once'),
                  subtitle: const Text('Photo, video or voice can be opened only one time'),
                  value: _viewOnce,
                  onChanged: (value) {
                    setState(() => _viewOnce = value);
                    Navigator.of(sheetContext).pop();
                  },
                ),
              const SizedBox(height: 8),
            ],
          ),
        ),
      ),
    );
  }

  // ------------------------------------------------------ voice messages

  bool _releaseRequested = false;

  Future<void> _startRecording() async {
    if (_recording) return;
    if (AppState.inCall) {
      _snack('You cannot record a voice message during a call.');
      return;
    }
    try {
      final recorder = _recorder ??= AudioRecorder();
      if (!await recorder.hasPermission()) {
        _snack('Microphone permission is needed to record a voice message.');
        return;
      }
      await VoicePlayer.instance.stop();
      final path = '${Directory.systemTemp.path}/voice_${const Uuid().v4()}.m4a';
      await recorder.start(
        const RecordConfig(encoder: AudioEncoder.aacLc, bitRate: 24000, sampleRate: 16000, numChannels: 1),
        path: path,
      );
      HapticFeedback.mediumImpact();
      if (!mounted) {
        await recorder.cancel();
        return;
      }
      setState(() {
        _recording = true;
        _willCancel = false;
        _recordSeconds = 0;
        _recordPath = path;
      });
      _recordTimer?.cancel();
      _recordTimer = Timer.periodic(const Duration(seconds: 1), (_) {
        if (!mounted) return;
        setState(() => _recordSeconds++);
        if (_recordSeconds >= 300) _finishRecording(send: true); // 5 minutes max
      });
      // The finger was already lifted while the recorder was starting.
      if (_releaseRequested) _finishRecording(send: false);
    } catch (e) {
      debugPrint('Recording could not start: $e');
      _snack('Could not start recording.');
    }
  }

  Future<void> _finishRecording({required bool send}) async {
    if (!_recording) return;
    _recordTimer?.cancel();
    final seconds = _recordSeconds;
    if (mounted) setState(() => _recording = false);
    String? path;
    try {
      path = await _recorder?.stop();
    } catch (e) {
      debugPrint('Recording stop: $e');
    }
    path ??= _recordPath;
    if (path == null) return;
    final file = File(path);
    if (!send || seconds < 1) {
      if (send) _snack('Voice message too short. Hold the mic while you speak.');
      try {
        if (await file.exists()) await file.delete();
      } catch (_) {}
      return;
    }
    await _sendVoice(file, seconds);
  }

  Future<void> _sendVoice(File file, int seconds) async {
    final item = _UploadItem(
      id: const Uuid().v4(),
      file: file,
      isAudio: true,
      seconds: seconds,
      viewOnce: _viewOnce && !widget.isGroup,
    );
    if (item.viewOnce && mounted) setState(() => _viewOnce = false);
    if (mounted) {
      setState(() => _uploads.insert(0, item));
      _scrollToBottom();
    }
    await _uploadVoice(item);
  }

  /// Uploads the voice file (3 tries inside). If it still fails, the bubble stays
  /// with "Retry" so nothing the person recorded is lost.
  Future<void> _uploadVoice(_UploadItem item) async {
    if (mounted) {
      setState(() {
        item.failed = false;
        item.progress = 0;
      });
    }
    try {
      final prepared = await _prepareMedia(item.file);
      final String url;
      try {
        url = await ref.read(imageUploadServiceProvider).uploadAudio(
          file: prepared.file,
          folder: widget.isGroup ? 'groups/${widget.chatId}/voice' : 'chats/${widget.chatId}/voice',
          onProgress: (p) {
            if (mounted) setState(() => item.progress = p);
          },
        );
      } finally {
        if (prepared.key != null) await _deleteQuietly(prepared.file);
      }
      final e2eeExtra = prepared.key == null ? const <String, Object?>{} : await _mediaE2eeExtra(prepared.key!);
      _sendMessageToServer(
        type: 'audio',
        preview: item.viewOnce ? '🔒 Voice message (view once)' : '🎤 Voice message (${formatDuration(item.seconds)})',
        extra: {'audioUrl': url, 'duration': item.seconds, ...e2eeExtra},
        viewOnce: item.viewOnce,
        encrypted: prepared.key != null,
      ).catchError((Object e) {
        _snack(friendlyError(e));
      });
      if (mounted) setState(() => _uploads.remove(item));
      try {
        if (await item.file.exists()) await item.file.delete();
      } catch (_) {}
    } on ImageUploadException catch (e) {
      _snack(e.message);
      if (mounted) setState(() => item.failed = true);
    } catch (e) {
      _snack('The voice message could not be sent.');
      if (mounted) setState(() => item.failed = true);
    }
  }

  Future<void> _discardVoice(_UploadItem item) async {
    if (mounted) setState(() => _uploads.remove(item));
    try {
      if (await item.file.exists()) await item.file.delete();
    } catch (_) {}
  }

  // ------------------------------------------------------- disappearing messages

  /// Every 30 seconds: redraw (expired messages vanish), clean up my expired messages and the saved readable copies.
  void _onExpiryTick() {
    if (!mounted || _disappearAfter <= 0) return;
    final service = ref.read(e2eeServiceProvider);
    for (final m in _seen.values) {
      if (m.isDisappeared && m.e2ee && service != null) {
        service.forgetMessage(messageId: m.id, senderId: m.senderId, enc: m.enc).catchError((Object e) {
          debugPrint('forgetMessage failed: $e');
        });
      }
    }
    _fs.deleteExpiredOwn(widget.chatId, _me, isGroup: widget.isGroup).catchError((Object e) {
      debugPrint('deleteExpiredOwn failed: $e');
    });
    setState(() {});
  }

  String _disappearLabel(int seconds) {
    if (seconds >= 7776000) return '90 days';
    if (seconds >= 604800) return '7 days';
    if (seconds >= 86400) return '24 hours';
    return '$seconds seconds';
  }

  Widget _buildDisappearBanner() {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
      color: AppColors.surface(context),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(Icons.timer_outlined, size: 14, color: AppColors.subtext(context)),
          const SizedBox(width: 6),
          Text(
            'New messages disappear after ${_disappearLabel(_disappearAfter)}',
            style: TextStyle(fontSize: 12, color: AppColors.subtext(context)),
          ),
        ],
      ),
    );
  }

  void _showDisappearingSheet() {
    if (widget.isGroup && !(_group?.isAdmin(_me) ?? false)) {
      _snack('Only group admins can change this.');
      return;
    }
    const options = <(String, int)>[
      ('Off', 0),
      ('24 hours', 86400),
      ('7 days', 604800),
      ('90 days', 7776000),
    ];
    showModalBottomSheet<void>(
      context: context,
      builder: (sheetContext) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Padding(
              padding: EdgeInsets.fromLTRB(20, 18, 20, 4),
              child: Text('Disappearing messages', style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
            ),
            const Padding(
              padding: EdgeInsets.fromLTRB(20, 0, 20, 8),
              child: Text('New messages disappear for everybody after this time. Old messages stay. Photos and videos on the server cannot be deleted by the app.'),
            ),
            for (final option in options)
              ListTile(
                title: Text(option.$1),
                trailing: _disappearAfter == option.$2 ? const Icon(Icons.check_circle, color: AppColors.accent) : null,
                onTap: () {
                  Navigator.of(sheetContext).pop();
                  _fs.setDisappearing(widget.chatId, option.$2, isGroup: widget.isGroup).catchError((Object e) {
                    _snack(friendlyError(e));
                  });
                },
              ),
            const SizedBox(height: 8),
          ],
        ),
      ),
    );
  }

  // ------------------------------------------- end-to-end encryption (1-to-1 text)

  Future<void> _loadE2eeStatus(String peerUid) async {
    if (_e2eeStatus != null || _e2eeLoading) return;
    final service = ref.read(e2eeServiceProvider);
    if (service == null) return;
    _e2eeLoading = true;
    try {
      final status = await service.statusWith(peerUid);
      if (mounted) setState(() => _e2eeStatus = status);
    } catch (e) {
      debugPrint('E2EE status failed: $e');
    } finally {
      _e2eeLoading = false;
    }
  }

  /// Groups: every member must have keys. Checked again whenever the member list changes.
  Future<void> _loadGroupE2eeStatus(List<String> members) async {
    final service = ref.read(e2eeServiceProvider);
    if (service == null) return;
    final key = ([...members]..sort()).join(',');
    if (key == _groupE2eeKey) return;
    _groupE2eeKey = key;
    try {
      final status = await service.groupStatus(members);
      if (mounted) setState(() => _groupE2ee = status);
    } catch (e) {
      debugPrint('Group E2EE status failed: $e');
      _groupE2eeKey = '';
    }
  }

  MessageModel _withPlain(MessageModel m) {
    if (!m.e2ee || m.deletedForEveryone) return m;
    final plain = _plain[m.id];
    if (m.type == 'text') {
      if (plain == null) return m.copyWith(text: m.senderId == _me ? '🔒 ...' : '🔒 Decrypting...');
      final envelope = E2eeMedia.parseTextEnvelope(plain);
      return m.copyWith(text: envelope.text, linkPreview: LinkPreview.fromMap(envelope.preview));
    }
    // A photo / voice / video / document / location: the decrypted note carries the key of the file.
    final key = plain == null ? null : E2eeMedia.keyFromJson(plain);
    return key == null ? m : m.copyWith(mediaKey: key, mediaName: E2eeMedia.nameFromJson(plain!) ?? '');
  }

  /// Decrypts the new encrypted messages one by one, oldest first (the order matters for the ratchet).
  void _scheduleDecrypt(List<MessageModel> messages) {
    final service = ref.read(e2eeServiceProvider);
    final chat = _chat;
    if (service == null || (widget.isGroup ? _group == null : chat == null)) return;
    final peer = widget.isGroup ? '' : chat!.otherUid(_me);
    final now = DateTime.now();
    final todo = messages
        .where((m) => m.e2ee && !m.deletedForEveryone && m.enc != null)
        .where((m) => !_plain.containsKey(m.id) && !_decrypting.contains(m.id))
        .toList()
      ..sort((a, b) => (a.timestamp ?? now).compareTo(b.timestamp ?? now));
    if (todo.isEmpty) return;
    _decrypting.addAll(todo.map((m) => m.id));
    () async {
      for (final m in todo) {
        final text = widget.isGroup
            ? await service.plainTextForGroup(
                messageId: m.id,
                senderId: m.senderId,
                groupId: widget.chatId,
                dist: m.dist,
                enc: m.enc,
              )
            : await service.plainTextFor(messageId: m.id, senderId: m.senderId, peerUid: peer, enc: m.enc);
        _decrypting.remove(m.id);
        if (!mounted) return;
        setState(() {
          _plain[m.id] = text ??
              (m.senderId == _me ? '🔒 Message (not available on this phone)' : '🔒 This message could not be decrypted');
        });
      }
    }();
  }

  /// 1-to-1 chat with encryption: encrypts [source] (a new random AES-256-GCM key) and returns the copy to
  /// upload plus its key. Otherwise the file is returned as it is, with no key.
  Future<({File file, Uint8List? key})> _prepareMedia(File source) async {
    final service = ref.read(e2eeServiceProvider);
    final chat = _chat;
    final group = _group;
    if (service == null || (widget.isGroup ? group == null : chat == null)) return (file: source, key: null);
    final bool ready = widget.isGroup
        ? (_groupE2ee ?? await service.groupStatus(group!.members)).ready
        : (_e2eeStatus ?? await service.statusWith(chat!.otherUid(_me))) == E2eeStatus.encrypted;
    if (!ready) {
      if (AppConfig.e2eeRequired) {
        throw ImageUploadException('This person has not turned on encryption yet, so the file was not sent.');
      }
      return (file: source, key: null);
    }
    if (await source.length() > E2eeMedia.maxBytes) {
      throw ImageUploadException('This file is too big for an encrypted chat (the limit is 25 MB).');
    }
    final encrypted = await E2eeMedia.encryptFile(source);
    return (file: encrypted.file, key: encrypted.key);
  }

  /// The Signal-encrypted note that carries the key of an encrypted file to the other phone.
  Future<Map<String, Object?>> _mediaE2eeExtra(Uint8List key, {String? name}) async {
    final service = ref.read(e2eeServiceProvider);
    final chat = _chat;
    final group = _group;
    if (service == null || (widget.isGroup ? group == null : chat == null)) {
      throw ImageUploadException('Encryption is not ready. Try again.');
    }
    final json = E2eeMedia.keyToJson(key, name: name);
    if (widget.isGroup) {
      final sent = await service.encryptGroupText(widget.chatId, group!.members, json);
      if (sent == null) throw ImageUploadException('Encryption is not ready. Try again.');
      await service.rememberSent(sent.payload, json);
      return {'e2ee': true, 'enc': sent.payload.toMap(), 'dist': sent.dist};
    }
    final payload = await service.encryptTextFor(chat!.otherUid(_me), json);
    if (payload == null) throw ImageUploadException('Encryption is not ready. Try again.');
    await service.rememberSent(payload, json);
    return {'e2ee': true, 'enc': payload.toMap()};
  }

  Future<void> _deleteQuietly(File file) async {
    try {
      if (await file.exists()) await file.delete();
    } catch (_) {}
  }

  /// Opens an encrypted photo or video (not view once).
  Future<void> _openEncryptedMedia(MessageModel message) async {
    final key = message.mediaKey;
    if (key == null) {
      _snack('This file is still being decrypted. Try again in a moment.');
      return;
    }
    try {
      if (message.isImage) {
        await context.push<void>('/e2ee-image', extra: E2eeImageArgs(messageId: message.id, url: message.imageUrl, key: key));
      } else if (message.isVideo) {
        _snack('Decrypting the video...');
        final file = await E2eeMedia.downloadToFile(message.videoUrl, key, E2eeMedia.extensionOf(message.videoUrl, 'mp4'));
        if (!mounted) return;
        await context.push<void>('/video', extra: VideoPlayerArgs(url: '', filePath: file.path));
        await _deleteQuietly(file);
      }
    } catch (e) {
      _snack('Could not open this file.');
    }
  }

  /// View once + encryption: the file is decrypted in memory (photo) or in a temporary file that is deleted at once.
  Future<void> _showEncryptedViewOnce(MessageModel message, String url, Uint8List key) async {
    File? temp;
    try {
      if (message.isImage) {
        final bytes = await E2eeMedia.downloadAndDecrypt(url, key);
        if (!mounted) return;
        await context.push<void>('/view-once', extra: bytes);
      } else {
        temp = await E2eeMedia.downloadToFile(url, key, E2eeMedia.extensionOf(url, message.isAudio ? 'm4a' : 'mp4'));
        if (!mounted) return;
        if (message.isAudio) {
          await showViewOnceVoice(context, temp.path);
        } else {
          await context.push<void>('/video', extra: VideoPlayerArgs(url: '', filePath: temp.path, secure: true));
        }
      }
    } catch (e) {
      _snack('Could not open it. The message is already marked as opened.');
    } finally {
      if (temp != null) await _deleteQuietly(temp);
    }
  }

  /// Sends a text: end-to-end encrypted when the other person has keys, otherwise as before
  /// (the chat then shows "Not end-to-end encrypted"). With AppConfig.e2eeRequired nothing is sent unencrypted.
  Future<void> _sendTextSmart(String text) async {
    final service = ref.read(e2eeServiceProvider);
    final chat = _chat;
    final group = _group;

    // A link preview card for the first link. It is made HERE, on the sender's phone, so the people who
    // receive the message never contact the website. In an encrypted chat the card is encrypted with the text.
    final url = LinkPreviewService.firstUrl(text);
    final preview = url == null ? null : await LinkPreviewService.fetch(url);
    final body = E2eeMedia.textEnvelope(text, preview?.toMap());
    final plainExtra = preview == null ? const <String, Object?>{} : <String, Object?>{'linkPreview': preview.toMap()};

    if (widget.isGroup && service != null && group != null) {
      try {
        final sent = await service.encryptGroupText(widget.chatId, group.members, body);
        if (sent != null) {
          await service.rememberSent(sent.payload, body);
          await _sendMessageToServer(
            type: 'text',
            preview: '🔒 Message',
            text: '',
            encrypted: true,
            extra: {'e2ee': true, 'enc': sent.payload.toMap(), 'dist': sent.dist},
          );
          return;
        }
        if (AppConfig.e2eeRequired) {
          _snack('Some members have not turned on encryption yet, so the message was not sent.');
          return;
        }
      } catch (e) {
        debugPrint('Group encryption failed: $e');
        if (AppConfig.e2eeRequired) {
          _snack('Encryption is not working, so the message was not sent.');
          return;
        }
        if (!_e2eeWarned) {
          _e2eeWarned = true;
          _snack('Could not encrypt: this message was sent without encryption.');
        }
      }
      await _sendMessageToServer(type: 'text', preview: text, text: text, extra: plainExtra);
      return;
    }
    if (!widget.isGroup && service != null && chat != null) {
      try {
        final payload = await service.encryptTextFor(chat.otherUid(_me), body);
        if (payload != null) {
          await service.rememberSent(payload, body);
          await _sendMessageToServer(
            type: 'text',
            preview: '🔒 Message',
            text: '',
            encrypted: true,
            extra: {'e2ee': true, 'enc': payload.toMap()},
          );
          return;
        }
        if (AppConfig.e2eeRequired) {
          _snack('This person has not turned on encryption yet, so the message was not sent.');
          return;
        }
      } catch (e) {
        debugPrint('Encryption failed: $e');
        if (AppConfig.e2eeRequired) {
          _snack('Encryption is not working, so the message was not sent.');
          return;
        }
        if (!_e2eeWarned) {
          _e2eeWarned = true;
          _snack('Could not encrypt: this message was sent without encryption.');
        }
      }
    }
    await _sendMessageToServer(type: 'text', preview: text, text: text, extra: plainExtra);
  }

  Widget _buildE2eeBanner() {
    final status = _e2eeStatus;
    final groupStatus = _groupE2ee;
    if (widget.isGroup ? groupStatus == null : status == null) return const SizedBox.shrink();
    final on = widget.isGroup ? groupStatus!.ready : status == E2eeStatus.encrypted;
    return GestureDetector(
      onTap: on && !widget.isGroup ? _openSafetyNumber : null,
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
        color: on ? AppColors.accent.withAlpha(30) : const Color(0x26FFA000),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(on ? Icons.lock : Icons.lock_open, size: 14, color: on ? AppColors.accent : const Color(0xFFB26A00)),
            const SizedBox(width: 6),
            Flexible(
              child: Text(
                on
                    ? (widget.isGroup
                        ? 'Messages in this group are end-to-end encrypted.'
                        : 'Messages are end-to-end encrypted. Tap to verify.')
                    : (widget.isGroup
                        ? 'Not end-to-end encrypted: ${groupStatus!.missing} member(s) have not opened the new version.'
                        : 'Not end-to-end encrypted yet (the other person has not opened the new version).'),
                style: TextStyle(fontSize: 12, color: AppColors.subtext(context)),
              ),
            ),
          ],
        ),
      ),
    );
  }

  void _openSafetyNumber() {
    final chat = _chat;
    if (chat == null) return;
    context.push('/safety', extra: SafetyArgs(peerUid: chat.otherUid(_me), peerName: _headerTitle));
  }

  // ------------------------------------------------------- block / report

  /// A refused send (for example the other person blocked me) must not show scary rule texts.
  void _sendErrorSnack(Object e) {
    if (e is FirebaseException && e.code == 'permission-denied') {
      _snack('This message could not be sent.');
    } else {
      _snack(friendlyError(e));
    }
  }

  Future<void> _toggleBlock() async {
    final chat = _chat;
    if (chat == null) return;
    final other = chat.otherUid(_me);
    try {
      if (_blockedByMe) {
        await _fs.unblockUser(_me, other);
        _snack('Unblocked');
      } else {
        final yes = await _confirm(
          title: 'Block this contact?',
          body: 'They can no longer send you messages, call you or see your status. They are not told.',
          action: 'Block',
        );
        if (!yes) return;
        await _fs.blockUser(_me, other);
        _snack('Blocked');
      }
    } catch (e) {
      _snack(friendlyError(e));
    }
  }

  void _report() {
    final chat = _chat;
    if (chat == null) return;
    showReportDialog(context, ref, reportedUid: chat.otherUid(_me), chatId: widget.chatId);
  }

  // ------------------------------------------- reply / edit / react / forward

  void _startReply(MessageModel message) {
    if (message.deletedForEveryone || message.isCall) return;
    setState(() {
      _editing = null;
      _replyTo = message;
    });
    _focusNode.requestFocus();
  }

  void _startEdit(MessageModel message) {
    setState(() {
      _replyTo = null;
      _editing = message;
      _textController.text = message.text;
      _textController.selection = TextSelection.collapsed(offset: message.text.length);
    });
    _focusNode.requestFocus();
  }

  void _cancelComposerExtras() {
    setState(() {
      _replyTo = null;
      if (_editing != null) {
        _editing = null;
        _textController.clear();
      }
    });
  }

  Future<void> _saveEdit(String newText) async {
    final message = _editing;
    if (message == null) return;
    if (newText == message.text) {
      _cancelComposerExtras();
      return;
    }
    final lastTime = widget.isGroup ? _group?.lastMessageTime : _chat?.lastMessageTime;
    setState(() => _editing = null);
    _textController.clear();
    try {
      await _fs.editMessage(
        widget.chatId,
        message,
        newText,
        lastTime,
        isGroup: widget.isGroup,
        senderName: widget.isGroup ? _myName : '',
      );
      if (mounted) setState(() => _seen[message.id] = message.copyWith(text: newText, edited: true));
    } catch (e) {
      _snack(friendlyError(e));
    }
  }

  Future<void> _react(MessageModel message, String emoji) async {
    final next = message.reactions[_me] == emoji ? null : emoji;
    final updated = {...message.reactions};
    if (next == null) {
      updated.remove(_me);
    } else {
      updated[_me] = next;
    }
    setState(() => _seen[message.id] = message.copyWith(reactions: updated));
    try {
      await _fs.setReaction(widget.chatId, message.id, _me, next, isGroup: widget.isGroup);
    } catch (e) {
      _snack(friendlyError(e));
    }
  }

  Future<void> _toggleStar(MessageModel message, bool starred) async {
    try {
      if (starred) {
        await _fs.unstarMessage(_me, message.id);
      } else {
        await _fs.starMessage(
          me: _me,
          chatId: widget.chatId,
          isGroup: widget.isGroup,
          chatTitle: _headerTitle,
          message: message,
        );
      }
      _snack(starred ? 'Removed from starred messages' : 'Starred');
    } catch (e) {
      _snack(friendlyError(e));
    }
  }

  Future<void> _forward(MessageModel message) async {
    final sent = await context.push<int>('/forward', extra: message);
    if (sent != null && sent > 0) _snack('Forwarded to $sent ${sent == 1 ? 'chat' : 'chats'}');
  }

  // ------------------------------------------------------ documents (any file)

  Future<void> _pickAndSendDocument() async {
    try {
      final result = await FilePicker.platform.pickFiles(type: FileType.any, allowMultiple: false);
      if (result == null || result.files.isEmpty) return;
      final picked = result.files.single;
      final path = picked.path;
      if (path == null) {
        _snack('Could not read this file.');
        return;
      }
      final file = File(path);
      if (await file.length() > ImageUploadService.maxFileBytes) {
        _snack('This file is too big (the limit is 50 MB).');
        return;
      }
      final item = _UploadItem(id: const Uuid().v4(), file: file, isDocument: true, fileName: picked.name);
      if (!mounted) return;
      setState(() {
        _showEmoji = false;
        _uploads.insert(0, item);
      });
      _scrollToBottom();
      await _uploadDocument(item);
    } catch (e) {
      _snack('Could not get the file.');
    }
  }

  Future<void> _uploadDocument(_UploadItem item) async {
    if (mounted) {
      setState(() {
        item.failed = false;
        item.progress = 0;
      });
    }
    try {
      final size = await item.file.length();
      final mime = mimeForFileName(item.fileName);
      final prepared = await _prepareMedia(item.file);
      final String url;
      try {
        url = await ref.read(imageUploadServiceProvider).uploadFile(
          file: prepared.file,
          folder: widget.isGroup ? 'groups/${widget.chatId}/files' : 'chats/${widget.chatId}/files',
          mime: prepared.key == null ? mime : mimeForFileName(prepared.file.path),
          onProgress: (p) {
            if (mounted) setState(() => item.progress = p);
          },
        );
      } finally {
        if (prepared.key != null) await _deleteQuietly(prepared.file);
      }
      final encrypted = prepared.key != null;
      // Encrypted chat: the real name stays inside the encrypted note, the server only sees "Document".
      final e2eeExtra = encrypted ? await _mediaE2eeExtra(prepared.key!, name: item.fileName) : const <String, Object?>{};
      _sendMessageToServer(
        type: 'document',
        preview: encrypted ? '📄 Document' : '📄 ${item.fileName}',
        encrypted: encrypted,
        extra: {
          'fileUrl': url,
          'fileName': encrypted ? 'Document' : item.fileName,
          'fileSize': size,
          'mime': encrypted ? 'application/octet-stream' : mime,
          ...e2eeExtra,
        },
      ).catchError((Object e) {
        _snack(friendlyError(e));
      });
      if (mounted) setState(() => _uploads.remove(item));
    } on ImageUploadException catch (e) {
      _snack(e.message);
      if (mounted) setState(() => item.failed = true);
    } catch (e) {
      _snack('The file upload did not work. Tap Retry.');
      if (mounted) setState(() => item.failed = true);
    }
  }

  /// Download (and decrypt) a document, then open it with an app on the phone.
  Future<void> _openDocument(MessageModel message) async {
    final key = message.mediaKey;
    if (message.e2ee && key == null) {
      _snack('This file is still being decrypted. Try again in a moment.');
      return;
    }
    if (message.fileUrl.isEmpty) return;
    final name = message.e2ee ? (message.mediaName.isEmpty ? 'file' : message.mediaName) : message.fileName;
    _snack('Opening ${name.isEmpty ? 'the file' : name}...');
    try {
      final file = await E2eeMedia.downloadDocument(message.fileUrl, name.isEmpty ? 'file' : name, key: message.e2ee ? key : null);
      final result = await OpenFilex.open(file.path);
      if (result.type != ResultType.done) {
        _snack('No app on this phone can open this type of file.');
      }
    } catch (e) {
      _snack('Could not open this file.');
    }
  }

  // ----------------------------------------------------------- location, live location

  /// true if this chat is end-to-end encrypted and the other side can read it (used for files and places).
  Future<bool> _canEncryptMedia() async {
    final service = ref.read(e2eeServiceProvider);
    final chat = _chat;
    final group = _group;
    if (service == null || (widget.isGroup ? group == null : chat == null)) return false;
    final bool ready = widget.isGroup
        ? (_groupE2ee ?? await service.groupStatus(group!.members)).ready
        : (_e2eeStatus ?? await service.statusWith(chat!.otherUid(_me))) == E2eeStatus.encrypted;
    if (!ready && AppConfig.e2eeRequired) {
      throw ImageUploadException('Some people have not turned on encryption yet, so this was not sent.');
    }
    return ready;
  }

  void _openLocation(MessageModel message) {
    context.push(
      '/location',
      extra: LocationArgs(
        chatId: widget.chatId,
        isGroup: widget.isGroup,
        messageId: message.id,
        title: message.live ? 'Live location' : 'Location',
        key: message.e2ee ? message.mediaKey : null,
      ),
    );
  }

  void _showLocationSheet() {
    showModalBottomSheet<void>(
      context: context,
      builder: (sheetContext) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Padding(
              padding: EdgeInsets.fromLTRB(20, 18, 20, 4),
              child: Text('Share location', style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
            ),
            ListTile(
              leading: const Icon(Icons.location_on, color: Colors.red),
              title: const Text('Send my current location'),
              onTap: () {
                Navigator.of(sheetContext).pop();
                _sendLocation();
              },
            ),
            const Padding(
              padding: EdgeInsets.fromLTRB(20, 10, 20, 0),
              child: Text('Share live location (it moves while you walk or drive)', style: TextStyle(fontWeight: FontWeight.w600)),
            ),
            for (final option in const <(String, int)>[('For 15 minutes', 15), ('For 1 hour', 60), ('For 8 hours', 480)])
              ListTile(
                leading: const Icon(Icons.my_location),
                title: Text(option.$1),
                onTap: () {
                  Navigator.of(sheetContext).pop();
                  _sendLocation(liveMinutes: option.$2);
                },
              ),
            const SizedBox(height: 8),
          ],
        ),
      ),
    );
  }

  Future<Position?> _getPosition() async {
    if (!await Geolocator.isLocationServiceEnabled()) {
      _snack('Switch on the location (GPS) of your phone.');
      return null;
    }
    var permission = await Geolocator.checkPermission();
    if (permission == LocationPermission.denied) permission = await Geolocator.requestPermission();
    if (permission == LocationPermission.denied || permission == LocationPermission.deniedForever) {
      _snack('Location permission is needed. Allow it in the phone settings.');
      return null;
    }
    return Geolocator.getCurrentPosition(
      locationSettings: const LocationSettings(accuracy: LocationAccuracy.high, timeLimit: Duration(seconds: 20)),
    );
  }

  /// Sends my place. [liveMinutes] > 0 = live location: the message keeps moving until the time is over.
  Future<void> _sendLocation({int liveMinutes = 0}) async {
    try {
      final position = await _getPosition();
      if (position == null || !mounted) return;
      final live = liveMinutes > 0;
      final id = _fs.newMessageId(widget.chatId, isGroup: widget.isGroup);
      final until = DateTime.now().add(Duration(minutes: liveMinutes));
      final coords = <String, Object?>{'lat': position.latitude, 'lng': position.longitude};

      // Encrypted chat: the place is sealed with a new key, and the key travels in an encrypted note.
      final encrypt = await _canEncryptMedia();
      final key = encrypt ? E2eeMedia.randomKey() : null;
      final e2eeExtra = key == null ? const <String, Object?>{} : await _mediaE2eeExtra(key);
      final extra = <String, Object?>{
        if (key == null) ...coords else 'locEnc': await E2eeMedia.sealJson(coords, key),
        if (live) 'live': true,
        if (live) 'liveUntil': Timestamp.fromDate(until),
        if (live) 'liveEnded': false,
        ...e2eeExtra,
      };
      await _sendMessageToServer(
        type: 'location',
        preview: live ? '📍 Live location' : '📍 Location',
        messageId: id,
        encrypted: key != null,
        extra: extra,
      );
      if (live) {
        await LiveLocationService.instance.start(
          _fs,
          LiveShare(chatId: widget.chatId, isGroup: widget.isGroup, messageId: id, until: until, key: key),
        );
        _snack('Sharing your live location. Stop it any time from the location screen.');
      }
    } on ImageUploadException catch (e) {
      _snack(e.message);
    } catch (e) {
      _snack('Could not get your location. Check that the GPS is on and try again.');
    }
  }

  // ----------------------------------------------------------------- video

  Future<int> _videoSeconds(File file) async {
    try {
      final controller = VideoPlayerController.file(file);
      await controller.initialize();
      final seconds = controller.value.duration.inSeconds;
      await controller.dispose();
      return seconds;
    } catch (_) {
      return 0;
    }
  }

  Future<void> _pickAndSendVideo(ImageSource source) async {
    try {
      if (source == ImageSource.camera) {
        final camera = await Permission.camera.request();
        final mic = await Permission.microphone.request();
        if (!camera.isGranted || !mic.isGranted) {
          _snack('Camera and microphone permission are needed to record a video.');
          return;
        }
      }
      final picked = await _picker.pickVideo(source: source, maxDuration: const Duration(seconds: 60));
      if (picked == null) return;
      final file = File(picked.path);
      if (await file.length() > ImageUploadService.maxVideoBytes) {
        _snack('This video is too big (the limit is 40 MB). Choose a shorter one.');
        return;
      }
      final item = _UploadItem(
        id: const Uuid().v4(),
        file: file,
        isVideo: true,
        seconds: await _videoSeconds(file),
        viewOnce: _viewOnce && !widget.isGroup,
      );
      if (!mounted) return;
      setState(() {
        _showEmoji = false;
        _uploads.insert(0, item);
        _viewOnce = false; // view once is for ONE message
      });
      _scrollToBottom();
      await _uploadVideo(item);
    } catch (e) {
      _snack('Could not get the video.');
    }
  }

  Future<void> _uploadVideo(_UploadItem item) async {
    if (mounted) {
      setState(() {
        item.failed = false;
        item.progress = 0;
      });
    }
    try {
      final prepared = await _prepareMedia(item.file);
      final String url;
      try {
        url = await ref.read(imageUploadServiceProvider).uploadVideo(
          file: prepared.file,
          folder: widget.isGroup ? 'groups/${widget.chatId}/video' : 'chats/${widget.chatId}/video',
          onProgress: (p) {
            if (mounted) setState(() => item.progress = p);
          },
        );
      } finally {
        if (prepared.key != null) await _deleteQuietly(prepared.file);
      }
      final e2eeExtra = prepared.key == null ? const <String, Object?>{} : await _mediaE2eeExtra(prepared.key!);
      _sendMessageToServer(
        type: 'video',
        preview: item.viewOnce ? '🔒 Video (view once)' : '🎥 Video (${formatDuration(item.seconds)})',
        extra: {'videoUrl': url, 'duration': item.seconds, ...e2eeExtra},
        viewOnce: item.viewOnce,
        encrypted: prepared.key != null,
      ).catchError((Object e) {
        _snack(friendlyError(e));
      });
      if (mounted) setState(() => _uploads.remove(item));
    } on ImageUploadException catch (e) {
      _snack(e.message);
      if (mounted) setState(() => item.failed = true);
    } catch (e) {
      _snack('The video upload did not work. Tap Retry.');
      if (mounted) setState(() => item.failed = true);
    }
  }

  // ---------------------------------------------------------- view once

  Future<void> _openMedia(MessageModel message) async {
    if (message.viewOnce) {
      await _openViewOnce(message);
    } else if (message.isLocation) {
      _openLocation(message);
    } else if (message.isDocument) {
      await _openDocument(message);
    } else if (message.e2ee) {
      await _openEncryptedMedia(message);
    } else if (message.isVideo) {
      if (message.videoUrl.isNotEmpty) context.push('/video', extra: VideoPlayerArgs(url: message.videoUrl));
    } else if (message.imageUrl.isNotEmpty) {
      context.push('/image', extra: message.imageUrl);
    }
  }

  /// View once: the link is wiped from the database FIRST, then the photo / voice is shown
  /// from memory. A second try finds nothing.
  Future<void> _openViewOnce(MessageModel message) async {
    if (message.senderId == _me) {
      _snack('You cannot open a view-once message that you sent.');
      return;
    }
    final url = message.isAudio ? message.audioUrl : (message.isVideo ? message.videoUrl : message.imageUrl);
    if (message.opened || url.isEmpty) {
      _snack('This message was already opened.');
      return;
    }
    final mediaKey = message.mediaKey;
    if (message.e2ee && mediaKey == null) {
      _snack('This file is still being decrypted. Try again in a moment.');
      return;
    }
    try {
      await _fs.markViewOnceOpened(widget.chatId, message.id);
    } catch (e) {
      _snack('Could not open it. Try again.');
      return;
    }
    if (!mounted) return;
    setState(() => _seen[message.id] = message.copyWith(opened: true));
    if (message.e2ee && mediaKey != null) {
      await _showEncryptedViewOnce(message, url, mediaKey);
      return;
    }
    if (message.isAudio) {
      await showViewOnceVoice(context, url);
    } else if (message.isVideo) {
      await context.push<void>('/video', extra: VideoPlayerArgs(url: url, secure: true));
    } else {
      await context.push<void>('/view-once', extra: url);
    }
  }

  // ------------------------------------------------- clear / delete chat

  Future<bool> _confirm({required String title, required String body, required String action}) async {
    final yes = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(title),
        content: Text(body),
        actions: [
          TextButton(onPressed: () => Navigator.of(dialogContext).pop(false), child: const Text('Cancel')),
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: Text(action, style: const TextStyle(color: Colors.red)),
          ),
        ],
      ),
    );
    return yes == true;
  }

  /// "Clear chat": deletes all messages but keeps the chat in the list.
  Future<void> _confirmClear() async {
    final yes = await _confirm(
      title: 'Clear this chat?',
      body: 'All messages are deleted for you. The chat stays in your list. Other people keep their copy.',
      action: 'Clear',
    );
    if (!yes) return;
    try {
      await _fs.clearChat(widget.chatId, _me, isGroup: widget.isGroup);
      if (mounted) {
        setState(() {
          _seen.clear();
          _hiddenIds.clear();
          _readRequested.clear();
          _hasMore = false;
        });
      }
      _snack('Chat cleared');
    } catch (e) {
      _snack(friendlyError(e));
    }
  }

  /// "Delete chat": removes the whole chat from the list.
  Future<void> _confirmDeleteChat() async {
    final yes = await _confirm(
      title: 'Delete this chat?',
      body: 'The whole chat is removed from your list. Other people keep their copy.',
      action: 'Delete',
    );
    if (!yes) return;
    try {
      await _fs.deleteChat(widget.chatId, _me, isGroup: widget.isGroup);
      if (!mounted) return;
      if (context.canPop()) {
        context.pop();
      } else {
        context.go('/chats');
      }
    } catch (e) {
      _snack(friendlyError(e));
    }
  }

  // ------------------------------------------------------------- calls

  void _call({required bool video, required String title, required String photoUrl}) {
    if (widget.isGroup) {
      final group = _group;
      if (group == null) return;
      startCall(
        context: context,
        ref: ref,
        channelId: widget.chatId,
        isVideo: video,
        isGroup: true,
        title: title,
        photoUrl: photoUrl,
        receiverIds: group.members.where((m) => m != _me).toList(),
      );
    } else {
      final chat = _chat;
      if (chat == null) return;
      startCall(
        context: context,
        ref: ref,
        channelId: widget.chatId,
        isVideo: video,
        isGroup: false,
        title: title,
        photoUrl: photoUrl,
        receiverIds: [chat.otherUid(_me)],
      );
    }
  }

  // ------------------------------------------------------ message menu

  void _showMessageMenu(MessageModel message) {
    final isMine = message.senderId == _me;
    final lastTime = widget.isGroup ? _group?.lastMessageTime : _chat?.lastMessageTime;
    final alive = !message.deletedForEveryone;
    final canReact = alive && !message.isCall;
    final canReply = alive && !message.isCall;
    final canCopy = message.type == 'text' && alive;
    final shareable = alive && !message.viewOnce && !message.isCall && !message.e2ee && !message.isLocation;
    final canEdit = isMine &&
        !message.e2ee &&
        message.type == 'text' &&
        alive &&
        message.timestamp != null &&
        DateTime.now().difference(message.timestamp!) < const Duration(minutes: 15);
    final starred = (ref.read(starredProvider).valueOrNull ?? const []).any((s) => s.id == message.id);
    const emojis = ['👍', '❤️', '😂', '😮', '😢', '🙏'];

    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (sheetContext) => SafeArea(
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const SizedBox(height: 8),
              if (canReact)
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                    children: [
                      for (final emoji in emojis)
                        InkWell(
                          customBorder: const CircleBorder(),
                          onTap: () {
                            Navigator.of(sheetContext).pop();
                            _react(message, emoji);
                          },
                          child: Container(
                            padding: const EdgeInsets.all(8),
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              color: message.reactions[_me] == emoji ? AppColors.accent.withAlpha(60) : null,
                            ),
                            child: Text(emoji, style: const TextStyle(fontSize: 28)),
                          ),
                        ),
                    ],
                  ),
                ),
              if (canReply)
                ListTile(
                  leading: const Icon(Icons.reply),
                  title: const Text('Reply'),
                  onTap: () {
                    Navigator.of(sheetContext).pop();
                    _startReply(message);
                  },
                ),
              if (canCopy)
                ListTile(
                  leading: const Icon(Icons.copy),
                  title: const Text('Copy'),
                  onTap: () {
                    Navigator.of(sheetContext).pop();
                    Clipboard.setData(ClipboardData(text: message.text));
                    _snack('Copied');
                  },
                ),
              if (canEdit)
                ListTile(
                  leading: const Icon(Icons.edit_outlined),
                  title: const Text('Edit'),
                  subtitle: const Text('You can edit for 15 minutes'),
                  onTap: () {
                    Navigator.of(sheetContext).pop();
                    _startEdit(message);
                  },
                ),
              if (shareable)
                ListTile(
                  leading: const Icon(Icons.forward),
                  title: const Text('Forward'),
                  onTap: () {
                    Navigator.of(sheetContext).pop();
                    _forward(message);
                  },
                ),
              if (shareable)
                ListTile(
                  leading: Icon(starred ? Icons.star : Icons.star_border, color: starred ? Colors.amber : null),
                  title: Text(starred ? 'Unstar' : 'Star'),
                  onTap: () {
                    Navigator.of(sheetContext).pop();
                    _toggleStar(message, starred);
                  },
                ),
              ListTile(
                leading: const Icon(Icons.delete_outline),
                title: const Text('Delete for me'),
                onTap: () {
                  Navigator.of(sheetContext).pop();
                  setState(() => _hiddenIds.add(message.id));
                  _fs.deleteForMe(widget.chatId, message.id, _me, isGroup: widget.isGroup).catchError((Object e) {
                    _snack(friendlyError(e));
                  });
                },
              ),
              if (isMine && alive)
                ListTile(
                  leading: const Icon(Icons.delete_forever_outlined, color: Colors.red),
                  title: const Text('Delete for everyone', style: TextStyle(color: Colors.red)),
                  onTap: () {
                    Navigator.of(sheetContext).pop();
                    setState(() => _seen[message.id] = message.copyWith(deletedForEveryone: true));
                    _fs
                        .deleteForEveryone(widget.chatId, message, lastTime, isGroup: widget.isGroup)
                        .catchError((Object e) {
                      _snack(friendlyError(e));
                    });
                  },
                ),
              const SizedBox(height: 8),
            ],
          ),
        ),
      ),
    );
  }

  // ------------------------------------------------------------- build

  String _statusText(AppUser? other, bool typing) {
    if (typing) return 'typing...';
    if (other == null) return '';
    if (other.isReallyOnline) return 'online';
    final seen = other.lastSeen;
    if (seen != null) return 'last seen ${timeago.format(seen)}';
    return 'offline';
  }

  void _toggleEmoji() {
    if (_showEmoji) {
      setState(() => _showEmoji = false);
      _focusNode.requestFocus();
    } else {
      _focusNode.unfocus();
      setState(() => _showEmoji = true);
    }
  }

  Widget _messageScaffold(String text, {bool loading = false}) {
    return Scaffold(
      appBar: AppBar(),
      body: Center(
        child: loading
            ? const CircularProgressIndicator()
            : Padding(
                padding: const EdgeInsets.all(24),
                child: Text(text, textAlign: TextAlign.center),
              ),
      ),
    );
  }

  /// Keeps the message stream in line with "Clear chat" (also done on another phone of mine).
  void _syncClearedAt(DateTime? cleared) {
    if (_messageStream != null && cleared != null && (_clearedAt == null || cleared.isAfter(_clearedAt!))) {
      _clearedAt = cleared;
      _seen.clear();
      _hiddenIds.clear();
      _readRequested.clear();
      _hasMore = true;
      _messageStream = null;
    }
    _clearedAt ??= cleared;
    _messageStream ??= _fs.messagesStream(
      widget.chatId,
      clearedAt: _clearedAt,
      limit: _pageSize,
      isGroup: widget.isGroup,
    );
  }

  @override
  Widget build(BuildContext context) {
    ref.watch(starredProvider); // redraw the star on bubbles when I star / un-star
    if (widget.isGroup) {
      return ref.watch(groupProvider(widget.chatId)).when(
            loading: () => _messageScaffold('', loading: true),
            error: (error, stack) => _messageScaffold(friendlyError(error)),
            data: (group) {
              if (group == null || !group.members.contains(_me)) {
                return _messageScaffold('You are not a member of this group any more.');
              }
              _group = group;
              _loadGroupE2eeStatus(group.members);
              _disappearAfter = group.disappearAfter;
              _syncClearedAt(group.clearedAt[_me]);
              return _buildScaffold(
                title: group.name,
                photoUrl: group.photoUrl,
                subtitle: '${group.members.length} members',
                emptyHint: 'No messages yet.\nSay hi to the group! 👋',
                onHeaderTap: () => context.push('/group/${widget.chatId}/info'),
              );
            },
          );
    }

    return ref.watch(chatProvider(widget.chatId)).when(
          loading: () => _messageScaffold('', loading: true),
          error: (error, stack) => _messageScaffold(friendlyError(error)),
          data: (chat) {
            if (chat == null) return _messageScaffold('This chat was not found.');
            _chat = chat;
            _disappearAfter = chat.disappearAfter;
            _syncClearedAt(chat.clearedAt[_me]);

            final otherUid = chat.otherUid(_me);
            _blockedByMe = (ref.watch(blockedProvider).valueOrNull ?? const <String>{}).contains(otherUid);
            _loadE2eeStatus(otherUid);
            final other = ref.watch(userProvider(otherUid)).valueOrNull;
            final name = (other != null && other.name.isNotEmpty)
                ? other.name
                : (chat.participantNames[otherUid] ?? 'Chat');
            final typing = chat.typing[otherUid] == true && (other?.isReallyOnline ?? false);
            return _buildScaffold(
              title: name,
              photoUrl: other?.photoUrl ?? '',
              subtitle: _statusText(other, typing),
              emptyHint: 'No messages yet.\nSay hi to $name! 👋',
              onHeaderTap: () => context.push('/profile/$otherUid'),
            );
          },
        );
  }

  Widget _buildScaffold({
    required String title,
    required String photoUrl,
    required String subtitle,
    required String emptyHint,
    required VoidCallback onHeaderTap,
  }) {
    _headerTitle = title;
    _headerPhoto = photoUrl;
    return PopScope(
      canPop: !_showEmoji,
      onPopInvokedWithResult: (didPop, result) {
        if (!didPop && _showEmoji) setState(() => _showEmoji = false);
      },
      child: Scaffold(
        appBar: AppBar(
          titleSpacing: 0,
          leading: IconButton(
            icon: const Icon(Icons.arrow_back),
            onPressed: () {
              if (context.canPop()) {
                context.pop();
              } else {
                context.go('/chats');
              }
            },
          ),
          title: InkWell(
            onTap: onHeaderTap,
            child: Row(
              children: [
                UserAvatar(name: title, photoUrl: photoUrl, radius: 20),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w600),
                      ),
                      if (subtitle.isNotEmpty)
                        Text(
                          subtitle,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontSize: 12, color: Colors.white70),
                        ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          actions: [
            IconButton(
              icon: const Icon(Icons.videocam),
              tooltip: 'Video call',
              onPressed: () => _call(video: true, title: title, photoUrl: photoUrl),
            ),
            IconButton(
              icon: const Icon(Icons.call),
              tooltip: 'Voice call',
              onPressed: () => _call(video: false, title: title, photoUrl: photoUrl),
            ),
            PopupMenuButton<String>(
              tooltip: 'More',
              onSelected: (value) {
                if (value == 'clear') _confirmClear();
                if (value == 'delete') _confirmDeleteChat();
                if (value == 'info') onHeaderTap();
                if (value == 'block') _toggleBlock();
                if (value == 'report') _report();
                if (value == 'security') _openSafetyNumber();
                if (value == 'disappear') _showDisappearingSheet();
              },
              itemBuilder: (context) => [
                PopupMenuItem<String>(value: 'info', child: Text(widget.isGroup ? 'Group info' : 'View profile')),
                PopupMenuItem<String>(
                  value: 'disappear',
                  child: Text(_disappearAfter > 0 ? 'Disappearing messages (on)' : 'Disappearing messages'),
                ),
                if (!widget.isGroup)
                  PopupMenuItem<String>(value: 'block', child: Text(_blockedByMe ? 'Unblock' : 'Block')),
                if (!widget.isGroup) const PopupMenuItem<String>(value: 'security', child: Text('Verify security code')),
                if (!widget.isGroup) const PopupMenuItem<String>(value: 'report', child: Text('Report')),
                const PopupMenuItem<String>(value: 'clear', child: Text('Clear chat')),
                const PopupMenuItem<String>(value: 'delete', child: Text('Delete chat')),
              ],
            ),
          ],
        ),
        body: ChatWallpaper(
          child: Column(
            children: [
              _buildE2eeBanner(),
              if (_disappearAfter > 0) _buildDisappearBanner(),
              Expanded(child: _buildMessages(emptyHint)),
              _buildInputBar(),
              if (_showEmoji)
                SizedBox(
                  height: 260,
                  child: EmojiPicker(textEditingController: _textController),
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildMessages(String emptyHint) {
    return StreamBuilder<List<MessageModel>>(
      stream: _messageStream,
      builder: (context, snapshot) {
        if (snapshot.hasError) {
          return Center(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Text(friendlyError(snapshot.error!), textAlign: TextAlign.center),
            ),
          );
        }
        if (!snapshot.hasData && _seen.isEmpty) {
          return const Center(child: CircularProgressIndicator());
        }
        final live = snapshot.data;
        if (live != null) {
          for (final m in live) {
            _seen[m.id] = m;
          }
        }

        final messages = _seen.values
            .where((m) => !_hiddenIds.contains(m.id) && !m.deletedFor.contains(_me) && !m.isDisappeared)
            .map(_withPlain)
            .toList();
        // Newest first. Messages still sending (no timestamp yet) count as newest.
        final now = DateTime.now();
        messages.sort((a, b) => (b.timestamp ?? now).compareTo(a.timestamp ?? now));

        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) {
            _maybeMarkRead(messages);
            _scheduleDecrypt(messages);
          }
        });

        if (messages.isEmpty && _uploads.isEmpty) {
          return Center(
            child: Container(
              margin: const EdgeInsets.all(28),
              padding: const EdgeInsets.fromLTRB(28, 26, 28, 24),
              decoration: BoxDecoration(
                color: AppColors.surface(context).withAlpha(235),
                borderRadius: BorderRadius.circular(22),
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    padding: const EdgeInsets.all(20),
                    decoration: BoxDecoration(
                      color: AppColors.accent.withAlpha(35),
                      shape: BoxShape.circle,
                    ),
                    child: const Icon(Icons.waving_hand_rounded, size: 40, color: AppColors.accent),
                  ),
                  const SizedBox(height: 16),
                  Text(
                    emptyHint,
                    textAlign: TextAlign.center,
                    style: TextStyle(color: AppColors.subtext(context), fontSize: 16, height: 1.4),
                  ),
                ],
              ),
            ),
          );
        }

        final extra = _loadingMore ? 1 : 0;
        final memberCount = widget.isGroup ? _group?.members.length : null;
        final list = ListView.builder(
          controller: _scrollController,
          reverse: true,
          padding: const EdgeInsets.symmetric(vertical: 8),
          itemCount: _uploads.length + messages.length + extra,
          itemBuilder: (context, index) {
            if (index < _uploads.length) {
              final upload = _uploads[index];
              if (upload.isDocument) {
                return UploadingVoiceBubble(
                  seconds: 0,
                  progress: upload.progress,
                  failed: upload.failed,
                  label: 'document',
                  onRetry: () => _uploadDocument(upload),
                  onDiscard: () => setState(() => _uploads.remove(upload)),
                );
              }
              if (upload.isVideo) {
                return UploadingVoiceBubble(
                  seconds: upload.seconds,
                  progress: upload.progress,
                  failed: upload.failed,
                  label: 'video',
                  onRetry: () => _uploadVideo(upload),
                  onDiscard: () => setState(() => _uploads.remove(upload)),
                );
              }
              if (upload.isAudio) {
                return UploadingVoiceBubble(
                  seconds: upload.seconds,
                  progress: upload.progress,
                  failed: upload.failed,
                  onRetry: () => _uploadVoice(upload),
                  onDiscard: () => _discardVoice(upload),
                );
              }
              return UploadingBubble(file: upload.file, progress: upload.progress);
            }
            final msgIndex = index - _uploads.length;
            if (msgIndex >= messages.length) {
              return const Padding(
                padding: EdgeInsets.all(12),
                child: Center(child: SizedBox(width: 24, height: 24, child: CircularProgressIndicator(strokeWidth: 2))),
              );
            }
            final message = messages[msgIndex];
            final olderMessage = msgIndex + 1 < messages.length ? messages[msgIndex + 1] : null;
            final newerMessage = msgIndex > 0 ? messages[msgIndex - 1] : null;
            final thisDay = message.timestamp ?? now;
            final showDate = olderMessage == null || !isSameDay(thisDay, olderMessage.timestamp ?? now);
            // Bubbles from the same person in a row are grouped (tight spacing, one tail).
            final groupStart = showDate ||
                olderMessage == null ||
                olderMessage.senderId != message.senderId ||
                olderMessage.isCall ||
                message.isCall;
            final showTail = newerMessage == null ||
                newerMessage.senderId != message.senderId ||
                newerMessage.isCall ||
                message.isCall ||
                !isSameDay(thisDay, newerMessage.timestamp ?? now);

            return Column(
              key: ValueKey(message.id),
              mainAxisSize: MainAxisSize.min,
              children: [
                if (showDate) DateSeparator(date: thisDay),
                MessageBubble(
                  message: message,
                  isMe: message.senderId == _me,
                  showSenderName: widget.isGroup,
                  groupMemberCount: memberCount,
                  showTail: showTail,
                  groupStart: groupStart,
                  onLongPress: () => _showMessageMenu(message),
                  onImageTap: () => _openMedia(message),
                  onSwipeReply: () => _startReply(message),
                  starred: (ref.read(starredProvider).valueOrNull ?? const []).any((x) => x.id == message.id),
                  onCallTap: () => _call(
                    video: message.callType == 'video',
                    title: _headerTitle,
                    photoUrl: _headerPhoto,
                  ),
                ),
              ],
            );
          },
        );
        return Stack(
          children: [
            Positioned.fill(child: list),
            Positioned(
              right: 12,
              bottom: 10,
              child: ValueListenableBuilder<bool>(
                valueListenable: _showJump,
                builder: (context, show, _) {
                  if (!show) return const SizedBox.shrink();
                  return FloatingActionButton.small(
                    heroTag: null,
                    onPressed: _scrollToBottom,
                    backgroundColor: AppColors.surface(context),
                    foregroundColor: AppColors.subtext(context),
                    child: const Icon(Icons.keyboard_arrow_down_rounded, size: 28),
                  );
                },
              ),
            ),
          ],
        );
      },
    );
  }

  Widget _buildRecordingBar() {
    final subColor = AppColors.subtext(context);
    return Container(
      height: 50,
      padding: const EdgeInsets.symmetric(horizontal: 14),
      decoration: BoxDecoration(
        color: AppColors.surface(context),
        borderRadius: BorderRadius.circular(28),
        boxShadow: const [BoxShadow(color: Color(0x14000000), blurRadius: 2, offset: Offset(0, 1))],
      ),
      child: Row(
        children: [
          const Icon(Icons.fiber_manual_record, color: Colors.red, size: 16),
          const SizedBox(width: 8),
          Text(
            formatDuration(_recordSeconds),
            style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600, color: AppColors.text(context)),
          ),
          const Spacer(),
          Icon(_willCancel ? Icons.delete_outline : Icons.chevron_left, color: _willCancel ? Colors.red : subColor, size: 20),
          const SizedBox(width: 4),
          Text(
            _willCancel ? 'Release to cancel' : 'Slide left to cancel',
            style: TextStyle(color: _willCancel ? Colors.red : subColor, fontSize: 13),
          ),
        ],
      ),
    );
  }

  Widget _buildMicButton() {
    return GestureDetector(
      onTap: () => _snack('Hold the mic button to record, release to send.'),
      onLongPressStart: (_) {
        _releaseRequested = false;
        _startRecording();
      },
      onLongPressMoveUpdate: (details) {
        final cancel = details.offsetFromOrigin.dx < -90;
        if (_recording && cancel != _willCancel) setState(() => _willCancel = cancel);
      },
      onLongPressEnd: (_) {
        if (_recording) {
          _finishRecording(send: !_willCancel);
        } else {
          _releaseRequested = true;
        }
      },
      onLongPressCancel: () {
        if (_recording) {
          _finishRecording(send: false);
        } else {
          _releaseRequested = true;
        }
      },
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 150),
        width: _recording ? 62 : 50,
        height: _recording ? 62 : 50,
        decoration: BoxDecoration(
          color: _willCancel ? Colors.red : AppColors.primary,
          shape: BoxShape.circle,
        ),
        child: Icon(_willCancel ? Icons.delete : Icons.mic, color: Colors.white, size: _recording ? 30 : 24),
      ),
    );
  }

  Widget _buildSendButton() {
    return Material(
      color: AppColors.primary,
      shape: const CircleBorder(),
      child: InkWell(
        customBorder: const CircleBorder(),
        onTap: _sendText,
        child: const SizedBox(
          width: 50,
          height: 50,
          child: Icon(Icons.send_rounded, color: Colors.white),
        ),
      ),
    );
  }

  Widget _buildInputRow() {
    return Container(
      color: Colors.transparent,
      padding: const EdgeInsets.fromLTRB(8, 6, 8, 8),
      child: SafeArea(
        top: false,
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            Expanded(
              child: _recording
                  ? _buildRecordingBar()
                  : Container(
                      decoration: BoxDecoration(
                        color: AppColors.surface(context),
                        borderRadius: BorderRadius.circular(28),
                        boxShadow: const [BoxShadow(color: Color(0x14000000), blurRadius: 2, offset: Offset(0, 1))],
                      ),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: [
                          IconButton(
                            icon: Icon(
                              _showEmoji ? Icons.keyboard : Icons.emoji_emotions_outlined,
                              color: AppColors.subtext(context),
                            ),
                            onPressed: _toggleEmoji,
                          ),
                          Expanded(
                            child: TextField(
                              controller: _textController,
                              focusNode: _focusNode,
                              minLines: 1,
                              maxLines: 5,
                              textCapitalization: TextCapitalization.sentences,
                              decoration: const InputDecoration(
                                hintText: 'Message',
                                filled: false,
                                border: InputBorder.none,
                                enabledBorder: InputBorder.none,
                                focusedBorder: InputBorder.none,
                                contentPadding: EdgeInsets.symmetric(vertical: 12),
                              ),
                            ),
                          ),
                          if (!widget.isGroup)
                            IconButton(
                              tooltip: _viewOnce ? 'View once is ON' : 'View once',
                              icon: Icon(
                                Icons.filter_1,
                                color: _viewOnce ? AppColors.accent : AppColors.subtext(context),
                              ),
                              onPressed: () {
                                setState(() => _viewOnce = !_viewOnce);
                                _snack(_viewOnce
                                    ? 'The next photo or voice message can be opened only once.'
                                    : 'View once is off.');
                              },
                            ),
                          IconButton(
                            icon: Icon(Icons.photo_camera_outlined, color: AppColors.subtext(context)),
                            onPressed: _showPhotoSourceSheet,
                          ),
                        ],
                      ),
                    ),
            ),
            const SizedBox(width: 6),
            // Text typed = send button. Empty = hold-to-record microphone.
            ValueListenableBuilder<TextEditingValue>(
              valueListenable: _textController,
              builder: (context, value, _) {
                final hasText = value.text.trim().isNotEmpty;
                if (hasText && !_recording) return _buildSendButton();
                return _buildMicButton();
              },
            ),
          ],
        ),
      ),
    );
  }

  /// In a group set to "only admins can send", members see a notice instead of the text box.
  Widget _buildInputBar() {
    if (!widget.isGroup && _blockedByMe) {
      return Container(
        width: double.infinity,
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
        color: AppColors.surface(context),
        child: SafeArea(
          top: false,
          child: Row(
            children: [
              Expanded(child: Text('You blocked this contact.', style: TextStyle(color: AppColors.subtext(context)))),
              TextButton(onPressed: _toggleBlock, child: const Text('Unblock')),
            ],
          ),
        ),
      );
    }
    final group = _group;
    if (widget.isGroup && group != null && !group.canSend(_me)) {
      return Container(
        width: double.infinity,
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
        color: AppColors.surface(context),
        child: SafeArea(
          top: false,
          child: Text(
            'Only admins can send messages in this group.',
            style: TextStyle(color: AppColors.subtext(context)),
          ),
        ),
      );
    }
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        _buildComposerExtras(),
        _buildInputRow(),
      ],
    );
  }

  /// The reply / edit bar above the text box.
  Widget _buildComposerExtras() {
    final reply = _replyTo;
    final editing = _editing;
    if (reply == null && editing == null) return const SizedBox.shrink();
    final isEdit = editing != null;
    final target = editing ?? reply!;
    final who = isEdit
        ? 'Edit message'
        : (target.senderId == _me
            ? 'Replying to yourself'
            : 'Replying to ${target.senderName.isNotEmpty ? target.senderName : _headerTitle}');
    return Container(
      margin: const EdgeInsets.fromLTRB(8, 0, 8, 0),
      padding: const EdgeInsets.fromLTRB(12, 8, 4, 8),
      decoration: BoxDecoration(
        color: AppColors.surface(context),
        borderRadius: const BorderRadius.vertical(top: Radius.circular(16)),
        border: const Border(left: BorderSide(color: AppColors.accent, width: 4)),
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(who, style: const TextStyle(color: AppColors.accent, fontWeight: FontWeight.w700, fontSize: 13)),
                const SizedBox(height: 2),
                Text(
                  target.previewText,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(color: AppColors.subtext(context)),
                ),
              ],
            ),
          ),
          IconButton(icon: const Icon(Icons.close), onPressed: _cancelComposerExtras),
        ],
      ),
    );
  }
}
