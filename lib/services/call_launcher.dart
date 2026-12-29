import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:permission_handler/permission_handler.dart';

import '../config/call_config.dart';
import '../models/call_model.dart';
import '../providers/providers.dart';
import '../utils/app_state.dart';
import '../utils/helpers.dart';
import '../widgets/call_setup_dialog.dart';
import 'call_token_service.dart';
import 'voice_player.dart';

/// Microphone (and camera for video) permission.
Future<bool> requestCallPermissions({required bool video}) async {
  final result = await [Permission.microphone, if (video) Permission.camera].request();
  return result.values.every((status) => status.isGranted);
}

/// Starts an outgoing call: checks the setup, asks permissions, writes the
/// call to Firestore (this makes the other phone ring) and opens the call screen.
Future<void> startCall({
  required BuildContext context,
  required WidgetRef ref,
  required String channelId,
  required bool isVideo,
  required bool isGroup,
  required String title,
  required List<String> receiverIds,
  String photoUrl = '',
}) async {
  void snack(String text) {
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
    }
  }

  if (AppState.inCall) {
    snack('You are already in a call.');
    return;
  }
  final problem = CallTokenService.setupProblem();
  if (problem != null) {
    await showCallSetupDialog(context, problem, channelId);
    return;
  }
  if (isGroup && !CallTokenService.usesServer) {
    // A temp token only covers UID 1 and 2. Every person in a group call needs
    // their own UID, so group calls need the token server.
    snack('Group calls need the token server (CallConfig.useTokenServer = true).');
    return;
  }
  if (isGroup && receiverIds.length + 1 > CallConfig.maxGroupCallPeople) {
    snack('Group calls work for up to ${CallConfig.maxGroupCallPeople} people.');
    return;
  }
  if (receiverIds.isEmpty) {
    snack('There is nobody to call.');
    return;
  }

  final granted = await requestCallPermissions(video: isVideo);
  if (!granted) {
    snack(isVideo
        ? 'Calls need microphone and camera permission.'
        : 'Calls need microphone permission.');
    return;
  }

  final me = ref.read(currentUidProvider);
  final myUser = ref.read(myUserProvider).valueOrNull;
  if (me == null || myUser == null) return;

  // A playing voice message must not talk over the call.
  await VoicePlayer.instance.stop();

  try {
    final callId = await ref.read(firestoreServiceProvider).createCall(
          callerId: me,
          callerName: myUser.name,
          callerPhotoUrl: myUser.photoUrl,
          channelId: channelId,
          isVideo: isVideo,
          isGroup: isGroup,
          groupName: isGroup ? title : '',
          receiverIds: receiverIds,
        );
    // Make the other phones ring even if their app is closed (best effort).
    ref.read(pushSenderProvider).notifyCall(callId);
    if (!context.mounted) return;
    context.push(
      '/call',
      extra: CallArgs(
        callId: callId,
        channelId: channelId,
        isVideo: isVideo,
        isGroup: isGroup,
        isCaller: true,
        title: title,
        photoUrl: photoUrl,
        receiverIds: receiverIds,
      ),
    );
  } catch (e) {
    snack(friendlyError(e));
  }
}
