import '../utils/helpers.dart';

class CallModel {
  const CallModel({
    required this.id,
    required this.callerId,
    required this.callerName,
    required this.callerPhotoUrl,
    required this.channelId,
    required this.isVideo,
    required this.isGroup,
    required this.groupName,
    required this.receiverIds,
    required this.participants,
    required this.status,
    required this.responses,
    required this.createdAt,
    this.hiddenFor = const <String>[],
  });

  final String id;
  final String callerId;
  final String callerName;
  final String callerPhotoUrl;

  /// Agora channel name = chatId (1-to-1) or groupId (group).
  final String channelId;
  final bool isVideo;
  final bool isGroup;
  final String groupName;
  final List<String> receiverIds;
  final List<String> participants;

  /// "ringing", "ended" or "missed".
  final String status;

  /// {uid: "accepted" | "declined"}
  final Map<String, String> responses;
  final DateTime? createdAt;

  /// People who deleted this entry from their call history (it stays for the others).
  final List<String> hiddenFor;

  factory CallModel.fromMap(String id, Map<String, dynamic> data) {
    final responses = <String, String>{};
    final raw = data['responses'];
    if (raw is Map) {
      raw.forEach((key, value) => responses[key.toString()] = value.toString());
    }
    return CallModel(
      id: id,
      callerId: (data['callerId'] ?? '') as String,
      callerName: (data['callerName'] ?? '') as String,
      callerPhotoUrl: (data['callerPhotoUrl'] ?? '') as String,
      channelId: (data['channelId'] ?? '') as String,
      isVideo: (data['isVideo'] ?? false) as bool,
      isGroup: (data['isGroup'] ?? false) as bool,
      groupName: (data['groupName'] ?? '') as String,
      receiverIds: parseStringList(data['receiverIds']),
      participants: parseStringList(data['participants']),
      status: (data['status'] ?? 'ringing') as String,
      responses: responses,
      createdAt: timestampToDate(data['createdAt']),
      hiddenFor: parseStringList(data['hiddenFor']),
    );
  }

  /// How old is this call? A call that is still being written counts as new.
  Duration get age => DateTime.now().difference(createdAt ?? DateTime.now());

  /// Is this a call that should ring on [me]'s phone right now?
  bool isRingingFor(String me) {
    return callerId != me &&
        receiverIds.contains(me) &&
        status == 'ringing' &&
        responses[me] == null &&
        age < const Duration(seconds: 60);
  }
}

/// Everything the call screen needs. Passed through go_router "extra".
class CallArgs {
  const CallArgs({
    required this.callId,
    required this.channelId,
    required this.isVideo,
    required this.isGroup,
    required this.isCaller,
    required this.title,
    this.photoUrl = '',
    this.receiverIds = const <String>[],
  });

  final String callId;
  final String channelId;
  final bool isVideo;
  final bool isGroup;
  final bool isCaller;

  /// Name of the person or group shown on screen.
  final String title;
  final String photoUrl;

  /// Everybody the caller is calling (used to write the call log into the chat).
  final List<String> receiverIds;
}
