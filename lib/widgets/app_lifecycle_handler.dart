import 'dart:async';

import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../models/app_user.dart';
import '../models/call_model.dart';
import '../models/login_request.dart';
import '../providers/providers.dart';
import '../router/app_router.dart';
import '../services/call_watcher.dart';
import '../services/message_watcher.dart';
import '../e2ee/e2ee_media.dart';
import '../e2ee/e2ee_providers.dart';
import '../services/notification_service.dart';
import '../services/secure_screen.dart';
import '../services/push_service.dart';
import '../utils/app_state.dart';
import '../utils/helpers.dart';

/// Sits around the whole app. When the user is logged in and has a profile it:
///  - sets isOnline / lastSeen (foreground = online, background = offline)
///  - saves the FCM token
///  - watches chats for "delivered" ticks and local notifications
///  - watches for incoming calls
class AppLifecycleHandler extends ConsumerStatefulWidget {
  const AppLifecycleHandler({super.key, required this.child});

  final Widget child;

  @override
  ConsumerState<AppLifecycleHandler> createState() => _AppLifecycleHandlerState();
}

class _AppLifecycleHandlerState extends ConsumerState<AppLifecycleHandler> with WidgetsBindingObserver {
  String? _uid;
  Timer? _heartbeat;
  MessageWatcher? _watcher;
  CallWatcher? _callWatcher;
  PushService? _push;
  CallModel? _pendingCall;
  bool _signingOutOtherDevice = false;
  Timer? _audienceTimer;
  final Set<String> _shownLoginRequests = {};
  LoginRequest? _pendingLoginRequest;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    final current = WidgetsBinding.instance.lifecycleState;
    AppState.isForeground = current == null || current == AppLifecycleState.resumed;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _onSession(ref.read(sessionProvider));
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _heartbeat?.cancel();
    _audienceTimer?.cancel();
    _watcher?.stop();
    _callWatcher?.stop();
    _push?.stop();
    super.dispose();
  }

  void _onSession(SessionState state) {
    final uid = ref.read(currentUidProvider);
    if (state == SessionState.ready && uid != null) {
      if (_uid != uid) _start(uid);
      _openPendingChat();
    } else if (_uid != null) {
      _stop();
    }
  }

  void _start(String uid) {
    _uid = uid;
    AppState.presenceSuspended = false;
    final fs = ref.read(firestoreServiceProvider);
    _swallow(fs.setOnline(uid, true));
    _startHeartbeat();

    _push = PushService(fs);
    _push!.start(uid);

    _watcher = MessageWatcher(
      fs: fs,
      prefs: ref.read(sharedPrefsProvider),
      blockedIds: () => ref.read(blockedProvider).valueOrNull ?? <String>{},
    )..start(uid);
    _callWatcher = CallWatcher(fs: fs, onIncoming: _onIncomingCall)..start(uid);

    _shownLoginRequests.clear();
    SecureScreen.setGlobal(ref.read(blockScreenshotsProvider));
    _startE2ee();
    _scheduleAudienceSync();

    // One-device-only login: check right away (the user document may already be loaded).
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _checkSession(ref.read(myUserProvider).valueOrNull);
    });
  }

  /// Keeps the audience of my statuses in line with the people I chat with (new friends see
  /// my live statuses, old wrong audiences are repaired). Waits 3 s so a burst of changes runs once.
  void _scheduleAudienceSync() {
    _audienceTimer?.cancel();
    _audienceTimer = Timer(const Duration(seconds: 3), () async {
      final uid = _uid;
      if (uid == null) return;
      try {
        final fs = ref.read(firestoreServiceProvider);
        final changed = await fs.syncMyStatusAudience(
          uid,
          await fs.chatPartnerIds(uid),
          ref.read(blockedProvider).valueOrNull ?? <String>{},
        );
        if (changed > 0) debugPrint('Status audience updated on $changed status(es).');
      } catch (e) {
        debugPrint('Status audience sync failed: $e');
      }
    });
  }

  /// Makes this phone's encryption keys (first time only) and publishes the PUBLIC part.
  void _startE2ee() {
    final service = ref.read(e2eeServiceProvider);
    if (service == null) return;
    E2eeMedia.clearTemp();
    service.ensureReady().catchError((Object e) {
      debugPrint('Encryption could not start: $e');
    });
  }

  void _stop() {
    _audienceTimer?.cancel();
    _heartbeat?.cancel();
    _heartbeat = null;
    _watcher?.stop();
    _watcher = null;
    _callWatcher?.stop();
    _callWatcher = null;
    _push?.stop();
    _push = null;
    _pendingCall = null;
    _uid = null;
  }

  void _startHeartbeat() {
    _heartbeat?.cancel();
    _heartbeat = Timer.periodic(const Duration(seconds: 90), (_) {
      final uid = _uid;
      if (uid == null || AppState.presenceSuspended || !AppState.isForeground) return;
      _swallow(ref.read(firestoreServiceProvider).setOnline(uid, true));
    });
  }

  void _openPendingChat() {
    final pending = NotificationService.instance.pendingPayload;
    if (pending == null) return;
    NotificationService.instance.pendingPayload = null;
    final route = routeForPayload(pending);
    if (route == null) return;
    // Wait one frame so the router is ready.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      ref.read(routerProvider).push(route);
    });
  }

  // ------------------------------------------- login code for another device

  /// Someone asked for a login code for MY account: show the code here (WhatsApp style).
  void _onLoginRequests(List<LoginRequest> requests) {
    for (final request in requests) {
      if (!request.isFresh || _shownLoginRequests.contains(request.id)) continue;
      if (AppState.isForeground && !AppState.loginRequestShowing) {
        _shownLoginRequests.add(request.id);
        ref.read(routerProvider).push('/login-request', extra: request);
      } else {
        _pendingLoginRequest = request; // shown when the app comes back to the front
      }
      return;
    }
  }

  void _showPendingLoginRequest() {
    final pending = _pendingLoginRequest;
    if (pending == null || AppState.loginRequestShowing || _shownLoginRequests.contains(pending.id)) return;
    _pendingLoginRequest = null;
    if (!pending.isFresh) return;
    _shownLoginRequests.add(pending.id);
    ref.read(routerProvider).push('/login-request', extra: pending);
  }

  // ------------------------------------------------- one-device-only login

  /// WhatsApp-style: an account is open on ONE device. When the same account
  /// logs in on a new device, that device writes a new session id; every other
  /// device sees the difference here and signs itself out.
  void _checkSession(AppUser? me) {
    final uid = _uid;
    if (me == null || uid == null || AppState.claimingSession || _signingOutOtherDevice) return;
    // During a normal logout (or a forced one) nothing may be claimed again.
    if (AppState.presenceSuspended) return;

    final auth = ref.read(authServiceProvider);
    final mine = auth.sessionId;

    if (me.activeSessionId.isEmpty) {
      // Nobody owns the account yet (older account, or it was freed): take it.
      auth.claimCurrentSession();
      return;
    }
    // Somebody owns it. If it is not this login, this device must go.
    if (mine != me.activeSessionId) _signOutBecauseOfOtherDevice();
  }

  Future<void> _signOutBecauseOfOtherDevice() async {
    if (_signingOutOtherDevice) return;
    _signingOutOtherDevice = true;
    // Do NOT write anything to the account: the new device owns it now
    // (writing here would, for example, wipe the new device's push token).
    AppState.presenceSuspended = true;
    try {
      await FirebaseMessaging.instance.deleteToken();
    } catch (e) {
      debugPrint('deleteToken: $e');
    }
    if (!AppState.isForeground) {
      // In the background: also tell the person with a notification.
      NotificationService.instance.showInfo(id: 7002, title: 'You were logged out', body: kOtherDeviceLogoutText);
    }
    try {
      await ref.read(authServiceProvider).signOutBecauseOfOtherDevice();
    } catch (e) {
      debugPrint('Could not sign out: $e');
    }
    _signingOutOtherDevice = false;
  }

  // ------------------------------------------------------------ calls

  void _onIncomingCall(CallModel call) {
    final me = _uid;
    if (me == null) return;
    final fs = ref.read(firestoreServiceProvider);

    // A person I blocked: do not ring, just decline quietly.
    if (ref.read(blockedProvider).valueOrNull?.contains(call.callerId) ?? false) {
      _swallow(fs.respondToCall(call.id, me, 'declined'));
      return;
    }

    // Already busy: say "declined" so the caller is not left waiting.
    if (AppState.inCall || AppState.incomingCallShowing) {
      _swallow(fs.respondToCall(call.id, me, 'declined'));
      return;
    }

    if (AppState.isForeground) {
      _showIncomingScreen(call);
    } else {
      _pendingCall = call;
      NotificationService.instance.showIncomingCall(
        callerName: call.isGroup && call.groupName.isNotEmpty ? call.groupName : call.callerName,
        isVideo: call.isVideo,
      );
    }
  }

  void _showIncomingScreen(CallModel call) {
    AppState.incomingCallShowing = true;
    ref.read(routerProvider).push('/incoming-call', extra: call);
  }

  Future<void> _checkPendingCall() async {
    await NotificationService.instance.cancelCallNotification();
    final pending = _pendingCall;
    final me = _uid;
    if (pending == null || me == null) return;
    _pendingCall = null;
    try {
      final fresh = await ref.read(firestoreServiceProvider).getCall(pending.id);
      if (fresh != null && fresh.isRingingFor(me) && !AppState.inCall && !AppState.incomingCallShowing) {
        _showIncomingScreen(fresh);
      }
    } catch (e) {
      debugPrint('Could not check the pending call: $e');
    }
  }

  void _swallow(Future<void> future) {
    future.catchError((Object e) {
      debugPrint('Background update failed: $e');
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    AppState.isForeground = state == AppLifecycleState.resumed || state == AppLifecycleState.inactive;
    final uid = _uid;
    if (uid == null || AppState.presenceSuspended) return;
    final fs = ref.read(firestoreServiceProvider);
    if (state == AppLifecycleState.resumed) {
      _swallow(fs.setOnline(uid, true));
      _startHeartbeat();
      _checkPendingCall();
      _showPendingLoginRequest();
    } else if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.detached ||
        state == AppLifecycleState.hidden) {
      // During a call the app can go to the background: stay "online".
      if (AppState.inCall) return;
      _heartbeat?.cancel();
      _swallow(fs.setOnline(uid, false));
    }
  }

  @override
  Widget build(BuildContext context) {
    ref.listen<SessionState>(sessionProvider, (previous, next) => _onSession(next));
    ref.listen<AsyncValue<AppUser?>>(myUserProvider, (previous, next) => _checkSession(next.valueOrNull));
    ref.listen(myChatsProvider, (previous, next) {
      if (_uid != null) _scheduleAudienceSync();
    });
    ref.listen(blockedProvider, (previous, next) {
      if (_uid != null) _scheduleAudienceSync();
    });
    ref.listen<AsyncValue<List<LoginRequest>>>(loginRequestsProvider, (previous, next) {
      if (_uid != null) _onLoginRequests(next.valueOrNull ?? const <LoginRequest>[]);
    });
    return widget.child;
  }
}
