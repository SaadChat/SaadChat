import 'dart:typed_data';

import 'package:cloud_firestore/cloud_firestore.dart';

import '../utils/helpers.dart';
import 'link_preview.dart';

/// The message that is being answered (a reply / quote).
class ReplyInfo {
  const ReplyInfo({
    required this.id,
    required this.senderId,
    required this.senderName,
    required this.preview,
    required this.type,
  });

  final String id;
  final String senderId;
  final String senderName;
  final String preview;
  final String type;

  Map<String, Object?> toMap() => {
        'id': id,
        'senderId': senderId,
        'senderName': senderName,
        'preview': preview,
        'type': type,
      };

  static ReplyInfo? fromMap(dynamic v) {
    if (v is! Map) return null;
    return ReplyInfo(
      id: (v['id'] ?? '') as String,
      senderId: (v['senderId'] ?? '') as String,
      senderName: (v['senderName'] ?? '') as String,
      preview: (v['preview'] ?? '') as String,
      type: (v['type'] ?? 'text') as String,
    );
  }
}

class MessageModel {
  const MessageModel({
    required this.id,
    required this.senderId,
    required this.text,
    required this.type,
    required this.imageUrl,
    required this.timestamp,
    required this.status,
    required this.deletedForEveryone,
    required this.deletedFor,
    this.senderName = '',
    this.readBy = const <String>[],
    this.audioUrl = '',
    this.duration = 0,
    this.callType = '',
    this.callStatus = '',
    this.viewOnce = false,
    this.opened = false,
    this.videoUrl = '',
    this.ttl = 0,
    this.fileUrl = '',
    this.fileName = '',
    this.fileSize = 0,
    this.mime = '',
    this.lat,
    this.lng,
    this.live = false,
    this.liveUntil,
    this.liveEnded = false,
    this.locEnc = '',
    this.linkPreview,
    this.deliveredTo = const <String>[],
    this.mediaName = '',
    this.e2ee = false,
    this.enc,
    this.dist = '',
    this.mediaKey,
    this.replyTo,
    this.forwarded = false,
    this.edited = false,
    this.reactions = const <String, String>{},
    this.doc,
  });

  final String id;
  final String senderId;
  final String text;
  final String type; // "text" or "image"
  final String imageUrl;

  /// null means "still sending" (the server has not stamped it yet).
  final DateTime? timestamp;
  final String status; // "sent", "delivered", "read"
  final bool deletedForEveryone;

  /// Extra field: people who pressed "Delete for me".
  final List<String> deletedFor;
  final String senderName;

  /// Groups only: people (besides the sender) who opened the message.
  final List<String> readBy;

  /// Voice messages: link to the audio file and its length in seconds.
  final String audioUrl;
  final int duration;

  /// Call log entries (type "call"): "voice" / "video" and "answered" / "missed" / "declined".
  final String callType;
  final String callStatus;

  /// View once (1-to-1 photos and voice messages): after the receiver opened it, the link is
  /// wiped and only "Opened" is left.
  final bool viewOnce;
  final bool opened;
  final String videoUrl;

  /// Disappearing messages: the lifetime in seconds this message was sent with (0 = stays).
  final int ttl;

  /// Documents (any file type).
  final String fileUrl;
  final String fileName;
  final int fileSize;
  final String mime;

  /// Locations. Live location: the sender's phone updates lat / lng until [liveUntil] or [liveEnded].
  /// In an encrypted chat the coordinates are in [locEnc] (AES-GCM sealed with the message key).
  final double? lat;
  final double? lng;
  final bool live;
  final DateTime? liveUntil;
  final bool liveEnded;
  final String locEnc;

  /// The link preview card of the first link in the text.
  final LinkPreview? linkPreview;

  /// Groups: the members whose phone has received this message (two grey ticks when all have).
  final List<String> deliveredTo;

  /// The real file name of an encrypted document (set after decrypting, never stored).
  final String mediaName;

  /// End-to-end encrypted text: [text] is empty in Firestore and [enc] holds the ciphertext.
  final bool e2ee;
  final Object? enc;

  /// Group messages: which sender-key epoch (member list) this was encrypted for.
  final String dist;

  /// The key of an encrypted photo / voice / video (set by the chat screen after decrypting; never stored).
  final Uint8List? mediaKey;

  /// Reply / quote, "Forwarded" label, "edited" label.
  final ReplyInfo? replyTo;
  final bool forwarded;
  final bool edited;

  /// {uid: emoji}
  final Map<String, String> reactions;

  /// Needed for pagination (startAfterDocument).
  final DocumentSnapshot<Map<String, dynamic>>? doc;

  bool get isImage => type == 'image';
  bool get isAudio => type == 'audio';
  bool get isDocument => type == 'document';
  bool get isLocation => type == 'location';

  /// A live location that is still being shared.
  bool get isLiveActive {
    final until = liveUntil;
    return live && !liveEnded && until != null && DateTime.now().isBefore(until);
  }

  /// Its time is over (it is hidden; its sender's app deletes it).
  bool get isDisappeared {
    final sent = timestamp;
    return ttl > 0 && sent != null && DateTime.now().isAfter(sent.add(Duration(seconds: ttl)));
  }
  bool get isVideo => type == 'video';
  bool get isCall => type == 'call';

  String get previewText => messagePreviewText(type: type, text: text, viewOnce: viewOnce);
  bool get isPending => timestamp == null;

  factory MessageModel.fromDoc(DocumentSnapshot<Map<String, dynamic>> d) {
    final data = d.data() ?? <String, dynamic>{};
    return MessageModel(
      id: d.id,
      senderId: (data['senderId'] ?? '') as String,
      text: (data['text'] ?? '') as String,
      type: (data['type'] ?? 'text') as String,
      imageUrl: (data['imageUrl'] ?? '') as String,
      timestamp: timestampToDate(data['timestamp']),
      status: (data['status'] ?? 'sent') as String,
      deletedForEveryone: (data['deletedForEveryone'] ?? false) as bool,
      deletedFor: ((data['deletedFor'] ?? <dynamic>[]) as List).map((e) => e.toString()).toList(),
      senderName: (data['senderName'] ?? '') as String,
      readBy: parseStringList(data['readBy']),
      audioUrl: (data['audioUrl'] ?? '') as String,
      duration: (data['duration'] is num) ? (data['duration'] as num).toInt() : 0,
      callType: (data['callType'] ?? '') as String,
      callStatus: (data['callStatus'] ?? '') as String,
      viewOnce: (data['viewOnce'] ?? false) as bool,
      opened: (data['opened'] ?? false) as bool,
      videoUrl: (data['videoUrl'] ?? '') as String,
      ttl: (data['ttl'] as num?)?.toInt() ?? 0,
      fileUrl: (data['fileUrl'] ?? '') as String,
      fileName: (data['fileName'] ?? '') as String,
      fileSize: (data['fileSize'] as num?)?.toInt() ?? 0,
      mime: (data['mime'] ?? '') as String,
      lat: (data['lat'] as num?)?.toDouble(),
      lng: (data['lng'] as num?)?.toDouble(),
      live: (data['live'] ?? false) as bool,
      liveUntil: timestampToDate(data['liveUntil']),
      liveEnded: (data['liveEnded'] ?? false) as bool,
      locEnc: (data['locEnc'] ?? '') as String,
      linkPreview: LinkPreview.fromMap(data['linkPreview']),
      deliveredTo: parseStringList(data['deliveredTo']),
      e2ee: (data['e2ee'] ?? false) as bool,
      enc: data['enc'],
      dist: (data['dist'] ?? '') as String,
      replyTo: ReplyInfo.fromMap(data['replyTo']),
      forwarded: (data['forwarded'] ?? false) as bool,
      edited: (data['edited'] ?? false) as bool,
      reactions: _stringMap(data['reactions']),
      doc: d,
    );
  }

  MessageModel copyWith({
    bool? deletedForEveryone,
    String? status,
    bool? opened,
    String? text,
    bool? edited,
    Map<String, String>? reactions,
    Uint8List? mediaKey,
    String? mediaName,
    LinkPreview? linkPreview,
  }) {
    final deleted = deletedForEveryone ?? this.deletedForEveryone;
    final isOpened = opened ?? this.opened;
    // Deleted or already-opened view-once messages lose their links.
    final wipeMedia = deleted || (viewOnce && isOpened);
    return MessageModel(
      id: id,
      senderId: senderId,
      text: deleted ? '' : (text ?? this.text),
      type: type,
      imageUrl: wipeMedia ? '' : imageUrl,
      timestamp: timestamp,
      status: status ?? this.status,
      deletedForEveryone: deleted,
      deletedFor: deletedFor,
      senderName: senderName,
      readBy: readBy,
      audioUrl: wipeMedia ? '' : audioUrl,
      duration: duration,
      callType: callType,
      callStatus: callStatus,
      viewOnce: viewOnce,
      opened: isOpened,
      videoUrl: wipeMedia ? '' : videoUrl,
      ttl: ttl,
      fileUrl: deleted ? '' : fileUrl,
      fileName: fileName,
      fileSize: fileSize,
      mime: mime,
      lat: deleted ? null : lat,
      lng: deleted ? null : lng,
      live: live,
      liveUntil: liveUntil,
      liveEnded: liveEnded,
      locEnc: deleted ? '' : locEnc,
      linkPreview: deleted ? null : (linkPreview ?? this.linkPreview),
      deliveredTo: deliveredTo,
      mediaName: mediaName ?? this.mediaName,
      e2ee: e2ee,
      enc: enc,
      dist: dist,
      mediaKey: mediaKey ?? this.mediaKey,
      replyTo: replyTo,
      forwarded: forwarded,
      edited: edited ?? this.edited,
      reactions: reactions ?? this.reactions,
      doc: doc,
    );
  }


  static Map<String, String> _stringMap(dynamic v) {
    final out = <String, String>{};
    if (v is Map) {
      v.forEach((key, value) => out[key.toString()] = value.toString());
    }
    return out;
  }
}
