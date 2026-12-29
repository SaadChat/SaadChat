import '../utils/helpers.dart';

/// One status (story): a photo or a coloured text, visible for 24 hours.
class StatusModel {
  const StatusModel({
    required this.id,
    required this.userId,
    required this.userName,
    required this.userPhotoUrl,
    required this.type,
    required this.text,
    required this.imageUrl,
    this.videoUrl = '',
    required this.bgColor,
    required this.createdAt,
    required this.audience,
    required this.viewedBy,
  });

  final String id;
  final String userId;
  final String userName;
  final String userPhotoUrl;
  final String type; // "text", "image" or "video"
  final String text; // the text, or the caption of a photo
  final String imageUrl;
  final String videoUrl;
  final int bgColor;
  final DateTime? createdAt;

  /// Who can see it (the owner and the people they chat with, fixed when posting).
  final List<String> audience;

  /// Who already looked at it ("seen").
  final List<String> viewedBy;

  bool get isImage => type == 'image';
  bool get isVideo => type == 'video';

  /// A status that is still being written has no server time yet: count it as "now".
  DateTime get time => createdAt ?? DateTime.now();

  bool get isExpired => DateTime.now().difference(time) > const Duration(hours: 24);

  bool seenBy(String uid) => viewedBy.contains(uid);

  factory StatusModel.fromMap(String id, Map<String, dynamic> data) {
    final color = data['bgColor'];
    return StatusModel(
      id: id,
      userId: (data['userId'] ?? '') as String,
      userName: (data['userName'] ?? '') as String,
      userPhotoUrl: (data['userPhotoUrl'] ?? '') as String,
      type: (data['type'] ?? 'text') as String,
      text: (data['text'] ?? '') as String,
      imageUrl: (data['imageUrl'] ?? '') as String,
      videoUrl: (data['videoUrl'] ?? '') as String,
      bgColor: color is num ? color.toInt() : 0xFF0B7A5F,
      createdAt: timestampToDate(data['createdAt']),
      audience: parseStringList(data['audience']),
      viewedBy: parseStringList(data['viewedBy']),
    );
  }
}

/// All the current statuses of one person (oldest first).
class UserStatuses {
  const UserStatuses({
    required this.userId,
    required this.name,
    required this.photoUrl,
    required this.statuses,
  });

  final String userId;
  final String name;
  final String photoUrl;
  final List<StatusModel> statuses;

  DateTime get latest => statuses.isEmpty ? DateTime.now() : statuses.last.time;

  bool allSeenBy(String uid) => statuses.every((s) => s.seenBy(uid));

  /// The first status I have not seen yet (or the first one).
  int firstUnseenIndex(String uid) {
    final index = statuses.indexWhere((s) => !s.seenBy(uid));
    return index < 0 ? 0 : index;
  }
}
