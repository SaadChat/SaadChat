import 'dart:async';

import 'package:agora_rtc_engine/agora_rtc_engine.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../config/app_keys.dart';
import '../config/call_config.dart';
import '../models/call_model.dart';
import '../providers/providers.dart';
import '../services/call_token_service.dart';
import '../services/firestore_service.dart';
import '../services/push_sender.dart';
import '../services/ringtone_service.dart';
import '../utils/app_state.dart';
import '../widgets/user_avatar.dart';

/// Voice / video call screen (1-to-1 and group) using Agora.
/// Agora in this project needs "App ID + Token", so we ALWAYS join with a token.
class CallScreen extends ConsumerStatefulWidget {
  const CallScreen({super.key, required this.args});

  final CallArgs args;

  @override
  ConsumerState<CallScreen> createState() => _CallScreenState();
}

class _CallScreenState extends ConsumerState<CallScreen> {
  late final FirestoreService _fs;
  late final String _me;
  late final String _myName;

  RtcEngine? _engine;
  VideoViewController? _localController;
  final Map<int, VideoViewController> _remoteControllers = {};
  final List<int> _remoteUids = [];

  bool _videoReady = false;
  bool _muted = false;
  late bool _speakerOn;
  bool _ending = false;
  bool _everConnected = false;
  bool _joinedChannel = false;
  bool _declined = false;
  bool _logWritten = false;

  // Weak network handling (low-bandwidth mode)
  bool _weakNetwork = false;
  bool _videoPausedForNetwork = false;
  int _badCount = 0;
  int _goodCount = 0;
  late final PushSender _push;
  String? _error;
  String _step = 'create';
  String _status = 'Connecting...';
  int _seconds = 0;

  Timer? _ticker;
  Timer? _ringTimer;
  StreamSubscription<CallModel?>? _callSub;

  @override
  void initState() {
    super.initState();
    _fs = ref.read(firestoreServiceProvider);
    _me = ref.read(currentUidProvider) ?? '';
    _myName = ref.read(myUserProvider).valueOrNull?.name ?? 'Someone';
    _push = ref.read(pushSenderProvider);
    _speakerOn = widget.args.isVideo;
    AppState.inCall = true;
    WidgetsBinding.instance.addPostFrameCallback((_) => _start());
  }

  @override
  void dispose() {
    AppState.inCall = false;
    RingtoneService.instance.stop();
    _ticker?.cancel();
    _ringTimer?.cancel();
    _callSub?.cancel();
    _teardownEngine();
    super.dispose();
  }

  // ---------------------------------------------------------------- start

  Future<void> _start() async {
    final args = widget.args;
    try {
      // 1) Get the token AND the UID it was made for. No token = no call
      // (Agora is in token-required mode).
      final creds = await ref.read(callTokenServiceProvider).getCredentials(args.channelId, isCaller: args.isCaller);

      // 2) Start the Agora engine. Initialization can fail on some phones
      // (Agora error -3, "SDK not ready"), so retry it before giving up —
      // Agora's own guidance for -3 is to re-initialize the SDK.
      var started = false;
      AgoraRtcException? lastError;
      for (var attempt = 0; attempt < 3 && !started; attempt++) {
        if (attempt > 0) {
          await Future<void>.delayed(const Duration(seconds: 1));
        }
        try {
          await _startEngine(creds);
          started = true;
        } on AgoraRtcException catch (e) {
          // Only retry the "not ready" (-3) failure; a bad token or bad
          // argument will fail the same way every time.
          if (e.code != -3) rethrow;
          lastError = e;
          await _teardownEngine();
        }
      }
      if (!started) throw lastError!;

      if (!mounted) return;
      setState(() => _videoReady = args.isVideo);
      _listenToCallDocument();
      if (args.isCaller) {
        _ringTimer = Timer(const Duration(seconds: CallConfig.ringSeconds), () {
          if (!_everConnected) _endCall(message: 'No answer', status: 'missed');
        });
      }
    } on CallSetupException catch (e) {
      _fail(e.message);
    } on AgoraRtcException catch (e) {
      final text = '${e.code} ${e.message ?? ''}'.toLowerCase();
      if (text.contains('token') || e.code == -109 || e.code == -110) {
        _fail(CallTokenService.tokenProblemMessage(args.channelId));
      } else {
        _fail('Could not start the call (Agora error ${e.code} at $_step).');
      }
    } catch (e) {
      _fail('Could not start the call: $e');
    }
  }

  /// Creates the engine, initializes it and joins the channel. Split out of
  /// _start() so a failed start (Agora -3) can be retried cleanly.
  Future<void> _startEngine(AgoraCredentials creds) async {
    final args = widget.args;
    final engine = createAgoraRtcEngine();
    _engine = engine;
    _step = 'initialize';
    await engine.initialize(const RtcEngineContext(
      appId: AppKeys.agoraAppId,
      channelProfile: ChannelProfileType.channelProfileCommunication,
    ));

    engine.registerEventHandler(RtcEngineEventHandler(
      onJoinChannelSuccess: (RtcConnection connection, int elapsed) {
        if (!mounted || _ending) return;
        _joinedChannel = true;
        setState(() => _status = args.isCaller ? 'Ringing...' : 'Connecting...');
        // The caller hears the telephone ringing tone until the other side answers.
        if (args.isCaller && !_everConnected) {
          unawaited(RingtoneService.instance.playRingback());
        }
        // setEnableSpeakerphone is a channel-only route switch in Agora SDK 6.x.
        // Apply the user's latest choice only after joinChannel succeeds.
        unawaited(engine.setEnableSpeakerphone(_speakerOn).catchError((Object e) {
          debugPrint('Agora speaker route error after join: $e');
        }));
      },
      onUserJoined: (RtcConnection connection, int remoteUid, int elapsed) {
        if (!mounted || _ending) return;
        _everConnected = true;
        _ringTimer?.cancel();
        unawaited(RingtoneService.instance.stop());
        final activeEngine = _engine;
        setState(() {
          if (!_remoteUids.contains(remoteUid)) _remoteUids.add(remoteUid);
          if (args.isVideo && activeEngine != null) {
            _remoteControllers[remoteUid] = VideoViewController.remote(
              rtcEngine: activeEngine,
              canvas: VideoCanvas(uid: remoteUid),
              connection: RtcConnection(channelId: args.channelId),
            );
          }
          _status = 'Connected';
        });
        _ticker ??= Timer.periodic(const Duration(seconds: 1), (_) {
          if (mounted) setState(() => _seconds++);
        });
      },
      onUserOffline: (RtcConnection connection, int remoteUid, UserOfflineReasonType reason) {
        if (!mounted || _ending) return;
        setState(() {
          _remoteUids.remove(remoteUid);
          _remoteControllers.remove(remoteUid);
        });
        if (_remoteUids.isEmpty && _everConnected) {
          _endCall(message: 'Call ended');
        }
      },
      onNetworkQuality: (RtcConnection connection, int remoteUid, QualityType txQuality, QualityType rxQuality) {
        // remoteUid 0 = my own network (the other people's networks are not needed here).
        if (remoteUid == 0) _onLocalNetworkQuality(txQuality.index, rxQuality.index, engine);
      },
      onTokenPrivilegeWillExpire: (RtcConnection connection, String expiringToken) {
        _renewToken(engine);
      },
      onError: (ErrorCodeType err, String msg) {
        debugPrint('Agora RTC onError: $err - $msg');
        if (err == ErrorCodeType.errTokenExpired || err == ErrorCodeType.errInvalidToken) {
          _fail(CallTokenService.tokenProblemMessage(args.channelId));
        }
      },
      onConnectionStateChanged: (RtcConnection connection, ConnectionStateType state,
          ConnectionChangedReasonType reason) {
        if (reason == ConnectionChangedReasonType.connectionChangedInvalidToken ||
            reason == ConnectionChangedReasonType.connectionChangedTokenExpired) {
          _fail(CallTokenService.tokenProblemMessage(args.channelId));
        } else if (state == ConnectionStateType.connectionStateFailed) {
          _fail('Could not connect the call. Check your internet and try again.');
        }
      },
    ));

    if (args.isVideo) {
      _step = 'enableVideo';
      await engine.enableVideo();
      // The LOCAL preview must use uid 0 (always "me, the camera"). With the
      // real join UID (1 / 2 / hashed) the renderer waits for frames that are
      // delivered under uid 0, so the small box stayed blank. The REMOTE views
      // still use the remote user's real UID.
      _localController = VideoViewController(
        rtcEngine: engine,
        canvas: const VideoCanvas(uid: 0),
      );
      _step = 'startPreview';
      await engine.startPreview();
    } else {
      _step = 'enableAudio';
      await engine.enableAudio();
    }
    // Slow-network tuning. It is optional: any problem in here is only logged,
    // it can never stop the call from starting.
    await _tuneForSlowNetworks(engine);

    // This is the correct pre-join API for the default audio route.
    // setEnableSpeakerphone() must only be used after joining the channel.
    _step = 'setDefaultAudioRouteToSpeakerphone';
    await engine.setDefaultAudioRouteToSpeakerphone(_speakerOn);

    // Join the channel WITH the token. Channel name = chatId / groupId.
    _step = 'joinChannel';
    await engine.joinChannel(
      token: creds.token,
      channelId: args.channelId,
      uid: creds.uid,
      options: ChannelMediaOptions(
        channelProfile: ChannelProfileType.channelProfileCommunication,
        clientRoleType: ClientRoleType.clientRoleBroadcaster,
        publishMicrophoneTrack: true,
        publishCameraTrack: args.isVideo,
        autoSubscribeAudio: true,
        autoSubscribeVideo: args.isVideo,
      ),
    );
  }

  /// Low-bandwidth settings, so calls stay usable on slow connections:
///  - speech audio profile: 16 kHz mono, about 18 kbps (Agora also adapts it by itself)
///  - video: 480x360, 15 frames per second, capped bitrate
  Future<void> _tuneForSlowNetworks(RtcEngine engine) async {
    if (!CallConfig.lowBandwidthMode) return;
    try {
      _step = 'setAudioProfile';
      await engine.setAudioProfile(
        profile: AudioProfileType.audioProfileSpeechStandard,
        scenario: AudioScenarioType.audioScenarioDefault,
      );
    } catch (e) {
      debugPrint('Low-bandwidth audio profile not applied: $e');
    }
    if (widget.args.isVideo) {
      try {
        _step = 'setVideoEncoderConfiguration';
        await engine.setVideoEncoderConfiguration(
          VideoEncoderConfiguration(
            dimensions: VideoDimensions(width: 480, height: 360),
            frameRate: 15,
            bitrate: 350,
          ),
        );
      } catch (e) {
        debugPrint('Low-bandwidth video settings not applied: $e');
      }
    }
  }

  /// Shows "Weak connection", and on a video call pauses MY video while the
  /// network is bad so the voice stays clear. It resumes by itself.
  void _onLocalNetworkQuality(int tx, int rx, RtcEngine engine) {
    if (!mounted || _ending) return;
    final bad = (tx >= 4 && tx <= 6) || (rx >= 4 && rx <= 6);
    final known = tx > 0 || rx > 0;
    if (bad) {
      _badCount++;
      _goodCount = 0;
    } else if (known) {
      _goodCount++;
      _badCount = 0;
    }
    final weak = _badCount >= 2;
    if (weak != _weakNetwork) setState(() => _weakNetwork = weak);

    if (widget.args.isVideo && CallConfig.lowBandwidthMode) {
      if (_badCount >= 3 && !_videoPausedForNetwork) {
        setState(() => _videoPausedForNetwork = true);
        engine.muteLocalVideoStream(true).catchError((Object e) {
          debugPrint('Could not pause video: $e');
        });
      } else if (_goodCount >= 4 && _videoPausedForNetwork) {
        setState(() => _videoPausedForNetwork = false);
        engine.muteLocalVideoStream(false).catchError((Object e) {
          debugPrint('Could not resume video: $e');
        });
      }
    }
  }

  void _listenToCallDocument() {
    final args = widget.args;
    _callSub = _fs.callStream(args.callId).listen((call) {
      if (call == null || _ending) return;
      if (args.isCaller) {
        final declined = call.responses.values.where((v) => v == 'declined').length;
        if (!_everConnected && call.receiverIds.isNotEmpty && declined >= call.receiverIds.length) {
          _declined = true;
          _endCall(message: args.isGroup ? 'No answer' : 'Call declined');
        }
      } else if (!args.isGroup && call.status != 'ringing') {
        // 1-to-1: the caller hung up.
        _endCall(message: 'Call ended');
      }
    }, onError: (Object e) => debugPrint('Call document error: $e'));
  }

  // ----------------------------------------------------------- ending

  /// Shows an error on the call screen (for example "Token expired").
  void _fail(String message) {
    if (_error != null || _ending || !mounted) return;
    unawaited(RingtoneService.instance.stop());
    _ticker?.cancel();
    _ticker = null;
    _ringTimer?.cancel();
    setState(() {
      _error = message;
      _videoReady = false;
    });
    _teardownEngine();
    if (widget.args.isCaller) {
      _fs.endCall(widget.args.callId, 'ended').catchError((Object e) {
        debugPrint('endCall failed: $e');
      });
      _push.notifyCallEnded(widget.args.callId);
    }
  }

  Future<void> _endCall({String? message, String status = 'ended'}) async {
    if (_ending) return;
    _ending = true;
    unawaited(RingtoneService.instance.stop());
    _writeCallLog();
    _ticker?.cancel();
    _ticker = null;
    _ringTimer?.cancel();
    await _callSub?.cancel();
    _callSub = null;
    if (mounted) {
      setState(() {
        _videoReady = false;
        if (message != null) _status = message;
      });
    }
    final args = widget.args;
    if (args.isCaller || !args.isGroup) {
      _fs.endCall(args.callId, status).catchError((Object e) {
        debugPrint('endCall failed: $e');
      });
    }
    if (args.isCaller && !_everConnected) {
      // Stop the ringing notification on phones that were rung by push.
      _push.notifyCallEnded(args.callId);
    }
    await _teardownEngine();
    if (message != null) {
      await Future<void>.delayed(const Duration(milliseconds: 1300));
    }
    _leaveScreen();
  }

  /// The caller writes the call into the chat, like WhatsApp:
  /// "Voice call • 1:01" or "Video call • No answer".
  void _writeCallLog() {
    final args = widget.args;
    if (!args.isCaller || _logWritten || args.receiverIds.isEmpty) return;
    _logWritten = true;
    final status = _everConnected ? 'answered' : (_declined ? 'declined' : 'missed');
    final preview = args.isVideo ? '🎥 Video call' : '📞 Voice call';
    final extra = <String, Object?>{
      'callType': args.isVideo ? 'video' : 'voice',
      'callStatus': status,
      'duration': _everConnected ? _seconds : 0,
    };
    final Future<void> future = args.isGroup
        ? _fs.sendGroupMessage(
            groupId: args.channelId,
            me: _me,
            myName: _myName,
            memberIds: [_me, ...args.receiverIds],
            type: 'call',
            preview: preview,
            extra: extra,
          )
        : _fs.sendMessage(
            chatId: args.channelId,
            me: _me,
            otherUid: args.receiverIds.first,
            type: 'call',
            preview: preview,
            extra: extra,
          );
    future.catchError((Object e) {
      debugPrint('Could not write the call log into the chat: $e');
    });
  }

  /// Server tokens last 1 hour: ask for a fresh one shortly before it ends.
  Future<void> _renewToken(RtcEngine engine) async {
    if (!CallTokenService.usesServer || _ending || !mounted) return;
    try {
      final creds = await ref
          .read(callTokenServiceProvider)
          .getCredentials(widget.args.channelId, isCaller: widget.args.isCaller);
      await engine.renewToken(creds.token);
    } catch (e) {
      debugPrint('Could not renew the call token: $e');
    }
  }

  void _leaveScreen() {
    if (!mounted) return;
    if (context.canPop()) {
      context.pop();
    } else {
      context.go('/chats');
    }
  }

  Future<void> _teardownEngine() async {
    final engine = _engine;
    if (engine == null) return;
    _engine = null;
    _joinedChannel = false;
    _localController = null;
    _remoteControllers.clear();
    // Give the video views one moment to leave the screen first.
    await Future<void>.delayed(const Duration(milliseconds: 200));
    try {
      await engine.leaveChannel();
    } catch (e) {
      debugPrint('leaveChannel: $e');
    }
    try {
      await engine.release();
    } catch (e) {
      debugPrint('release: $e');
    }
  }

  // --------------------------------------------------------- buttons

  void _toggleMute() {
    final next = !_muted;
    setState(() => _muted = next);
    _engine?.muteLocalAudioStream(next);
  }

  void _toggleSpeaker() {
    final next = !_speakerOn;
    setState(() => _speakerOn = next);
    // The button can be tapped while the call is still connecting. Defer the
    // transient route change until Agora confirms that this client has joined.
    if (_joinedChannel) {
      final engine = _engine;
      if (engine != null) {
        unawaited(engine.setEnableSpeakerphone(next).catchError((Object e) {
          debugPrint('Agora speaker route toggle error: $e');
        }));
      }
    }
  }

  void _switchCamera() {
    _engine?.switchCamera();
  }

  String _timeText() {
    final m = (_seconds ~/ 60).toString().padLeft(2, '0');
    final s = (_seconds % 60).toString().padLeft(2, '0');
    return '$m:$s';
  }

  // ----------------------------------------------------------- build

  @override
  Widget build(BuildContext context) {
    final args = widget.args;
    final hasRemoteVideo = args.isVideo && _videoReady && _engine != null && _remoteControllers.isNotEmpty;

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, result) {
        if (didPop) return;
        if (_error != null) {
          _leaveScreen();
        } else {
          _endCall();
        }
      },
      child: Scaffold(
        backgroundColor: const Color(0xFF0B141A),
        body: Stack(
          children: [
            Positioned.fill(child: hasRemoteVideo ? _buildRemoteVideos() : _buildAudioBackground()),
            if (args.isVideo && _videoReady && _engine != null && _localController != null) _buildLocalPreview(),
            if (hasRemoteVideo) _buildTopBar(),
            if (_weakNetwork && _error == null) _buildWeakNetworkChip(),
            if (_error == null) _buildControls(),
            if (_error != null) _buildErrorCard(),
          ],
        ),
      ),
    );
  }

  Widget _buildRemoteVideos() {
    final engine = _engine;
    if (engine == null) return const SizedBox.shrink();
    final controllers = _remoteControllers.entries.toList();
    if (controllers.length == 1) {
      return AgoraVideoView(key: ValueKey(controllers.first.key), controller: controllers.first.value);
    }
    // Up to 4 people: 2 columns. More people: 3 smaller columns.
    final crowded = controllers.length > 4;
    return GridView.count(
      crossAxisCount: crowded ? 3 : 2,
      childAspectRatio: crowded ? 0.7 : 0.62,
      padding: EdgeInsets.zero,
      children: [
        for (final entry in controllers)
          AgoraVideoView(key: ValueKey(entry.key), controller: entry.value),
      ],
    );
  }

  Widget _buildAudioBackground() {
    final args = widget.args;
    final info = _error != null
        ? ''
        : (_everConnected ? _timeText() : _status);
    return Container(
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          colors: [Color(0xFF084F3F), Color(0xFF0B141A)],
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
        ),
      ),
      child: SafeArea(
        child: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              UserAvatar(name: args.title, photoUrl: args.photoUrl, radius: 64),
              const SizedBox(height: 24),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 24),
                child: Text(
                  args.title,
                  textAlign: TextAlign.center,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(color: Colors.white, fontSize: 28, fontWeight: FontWeight.bold),
                ),
              ),
              const SizedBox(height: 10),
              Text(
                args.isVideo && !_everConnected ? '$info (video)' : info,
                style: const TextStyle(color: Colors.white70, fontSize: 17),
              ),
              if (args.isGroup && _remoteUids.isNotEmpty) ...[
                const SizedBox(height: 8),
                Text(
                  '${_remoteUids.length + 1} people in the call',
                  style: const TextStyle(color: Colors.white54),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildWeakNetworkChip() {
    final top = MediaQuery.of(context).padding.top + 10;
    return Positioned(
      top: top,
      left: 0,
      right: 0,
      child: Center(
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
          decoration: BoxDecoration(
            color: const Color(0xCCB26A00),
            borderRadius: BorderRadius.circular(20),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.signal_cellular_connected_no_internet_0_bar, color: Colors.white, size: 16),
              const SizedBox(width: 6),
              Text(
                _videoPausedForNetwork ? 'Weak connection • video paused' : 'Weak connection',
                style: const TextStyle(color: Colors.white, fontSize: 13, fontWeight: FontWeight.w600),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildTopBar() {
    final args = widget.args;
    return Positioned(
      top: 0,
      left: 0,
      right: 0,
      child: Container(
        decoration: const BoxDecoration(
          gradient: LinearGradient(
            colors: [Color(0x99000000), Color(0x00000000)],
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
          ),
        ),
        child: SafeArea(
          bottom: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 140, 24),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  args.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(color: Colors.white, fontSize: 20, fontWeight: FontWeight.bold),
                ),
                Text(_timeText(), style: const TextStyle(color: Colors.white70)),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildLocalPreview() {
    final top = MediaQuery.of(context).padding.top + 12;
    return Positioned(
      top: top,
      right: 12,
      width: 104,
      height: 148,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(14),
        child: Container(
          decoration: BoxDecoration(border: Border.all(color: Colors.white24, width: 1.5)),
          child: AgoraVideoView(controller: _localController!),
        ),
      ),
    );
  }

  Widget _buildControls() {
    final args = widget.args;
    return Positioned(
      left: 0,
      right: 0,
      bottom: 0,
      child: Container(
        decoration: const BoxDecoration(
          gradient: LinearGradient(
            colors: [Color(0x00000000), Color(0xAA000000)],
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
          ),
        ),
        child: SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 28, 16, 24),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceEvenly,
              children: [
                _roundButton(
                  icon: _muted ? Icons.mic_off : Icons.mic,
                  label: _muted ? 'Unmute' : 'Mute',
                  active: _muted,
                  onTap: _toggleMute,
                ),
                _roundButton(
                  icon: _speakerOn ? Icons.volume_up : Icons.volume_down,
                  label: 'Speaker',
                  active: _speakerOn,
                  onTap: _toggleSpeaker,
                ),
                if (args.isVideo)
                  _roundButton(
                    icon: Icons.cameraswitch,
                    label: 'Flip',
                    active: false,
                    onTap: _switchCamera,
                  ),
                _roundButton(
                  icon: Icons.call_end,
                  label: 'End',
                  active: false,
                  color: const Color(0xFFE53935),
                  onTap: () => _endCall(),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _roundButton({
    required IconData icon,
    required String label,
    required bool active,
    required VoidCallback onTap,
    Color? color,
  }) {
    final background = color ?? (active ? Colors.white : const Color(0x33FFFFFF));
    final iconColor = color != null ? Colors.white : (active ? Colors.black87 : Colors.white);
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        InkWell(
          onTap: onTap,
          customBorder: const CircleBorder(),
          child: Container(
            width: 62,
            height: 62,
            decoration: BoxDecoration(color: background, shape: BoxShape.circle),
            child: Icon(icon, color: iconColor, size: 28),
          ),
        ),
        const SizedBox(height: 6),
        Text(label, style: const TextStyle(color: Colors.white70, fontSize: 12)),
      ],
    );
  }

  Widget _buildErrorCard() {
    return Positioned.fill(
      child: Container(
        color: const Color(0xEE0B141A),
        child: SafeArea(
          child: Center(
            child: Padding(
              padding: const EdgeInsets.all(28),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(Icons.error_outline, color: Color(0xFFFFB300), size: 56),
                  const SizedBox(height: 16),
                  const Text(
                    'Call problem',
                    style: TextStyle(color: Colors.white, fontSize: 22, fontWeight: FontWeight.bold),
                  ),
                  const SizedBox(height: 12),
                  SelectableText(
                    _error ?? '',
                    textAlign: TextAlign.center,
                    style: const TextStyle(color: Colors.white70, fontSize: 15, height: 1.4),
                  ),
                  const SizedBox(height: 24),
                  ElevatedButton(
                    onPressed: _leaveScreen,
                    child: const Text('Close'),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
