import 'package:flutter_test/flutter_test.dart';

import 'package:saadchat/e2ee/e2ee_media.dart';
import 'package:saadchat/e2ee/e2ee_service.dart';
import 'package:saadchat/services/link_preview_service.dart';
import 'package:saadchat/utils/file_utils.dart';
import 'package:saadchat/models/app_user.dart';
import 'package:saadchat/models/call_model.dart';
import 'package:saadchat/models/group_model.dart';
import 'package:saadchat/models/login_request.dart';
import 'package:saadchat/models/message_model.dart';
import 'package:saadchat/models/status_model.dart';
import 'package:saadchat/utils/helpers.dart';

void main() {
  test('chatIdFor is the same for both people', () {
    expect(chatIdFor('a', 'b'), chatIdFor('b', 'a'));
  });

  test('username rules', () {
    expect(validateUsername('saad_01'), isNull);
    expect(validateUsername('ab'), isNotNull);
    expect(validateUsername('Saad'), isNotNull);
    expect(validateUsername('a' * 21), isNotNull);
    expect(validateUsername('has space'), isNotNull);
  });

  test('only gmail addresses pass the quick check', () {
    expect(isAllowedEmailDomain('name@gmail.com'), isTrue);
    expect(isAllowedEmailDomain(' Name@GMAIL.com '), isTrue);
    expect(isAllowedEmailDomain('name@googlemail.com'), isTrue);
    expect(isAllowedEmailDomain('name@yahoo.com'), isFalse);
    expect(isAllowedEmailDomain('name@mailinator.com'), isFalse);
    expect(isAllowedEmailDomain('gmail.com'), isFalse);
    expect(isAllowedEmailDomain('@gmail.com'), isFalse);
  });

  test('durations', () {
    expect(formatDuration(0), '0:00');
    expect(formatDuration(61), '1:01');
    expect(formatDuration(3725), '1:02:05');
  });

  test('call entries inside a chat', () {
    expect(
      callLogLabel(callType: 'voice', callStatus: 'answered', duration: 61, sentByMe: true),
      'Voice call • 1:01',
    );
    expect(
      callLogLabel(callType: 'video', callStatus: 'missed', duration: 0, sentByMe: false),
      'Video call • Missed',
    );
    expect(
      callLogLabel(callType: 'video', callStatus: 'missed', duration: 0, sentByMe: true),
      'Video call • No answer',
    );
    expect(
      callLogLabel(callType: 'voice', callStatus: 'declined', duration: 0, sentByMe: true),
      'Voice call • Declined',
    );
  });

  test('notification payloads open the right screen', () {
    expect(routeForPayload('abc_def'), '/chat/abc_def');
    expect(routeForPayload('group:g1'), '/group/g1');
    expect(routeForPayload('call:incoming'), isNull);
  });

  test('a new call rings for the receiver only', () {
    const call = CallModel(
      id: 'c1',
      callerId: 'a',
      callerName: 'A',
      callerPhotoUrl: '',
      channelId: 'a_b',
      isVideo: false,
      isGroup: false,
      groupName: '',
      receiverIds: ['b'],
      participants: ['a', 'b'],
      status: 'ringing',
      responses: {},
      createdAt: null,
    );
    expect(call.isRingingFor('b'), isTrue);
    expect(call.isRingingFor('a'), isFalse);
  });

  group('status', () {
    StatusModel make(String id, DateTime? time, List<String> viewedBy) => StatusModel(
          id: id,
          userId: 'u',
          userName: 'U',
          userPhotoUrl: '',
          type: 'text',
          text: 'hi',
          imageUrl: '',
          bgColor: 0xFF0B7A5F,
          createdAt: time,
          audience: const ['u', 'me'],
          viewedBy: viewedBy,
        );

    test('a status expires after 24 hours', () {
      expect(make('a', DateTime.now().subtract(const Duration(hours: 23)), const []).isExpired, isFalse);
      expect(make('b', DateTime.now().subtract(const Duration(hours: 25)), const []).isExpired, isTrue);
      // still being written (no server time yet) = new
      expect(make('c', null, const []).isExpired, isFalse);
    });

    test('seen indicator and the first unseen status', () {
      final old = DateTime.now().subtract(const Duration(hours: 2));
      final person = UserStatuses(
        userId: 'u',
        name: 'U',
        photoUrl: '',
        statuses: [
          make('1', old, const ['me']),
          make('2', old.add(const Duration(minutes: 5)), const []),
        ],
      );
      expect(person.allSeenBy('me'), isFalse);
      expect(person.allSeenBy('other'), isFalse);
      expect(person.firstUnseenIndex('me'), 1);
      expect(person.statuses.first.seenBy('me'), isTrue);
    });
  });

  group('group permissions', () {
    GroupModel make(Map<String, String> permissions) => GroupModel(
          id: 'g',
          name: 'G',
          photoUrl: '',
          members: const ['a', 'b', 'c'],
          admins: const ['a'],
          createdBy: 'a',
          createdAt: null,
          lastMessage: '',
          lastMessageTime: null,
          lastMessageSenderId: '',
          unreadCount: const {},
          clearedAt: const {},
          deletedAt: const {},
          permissions: permissions,
        );

    test('by default only admins add members and edit info, everybody can send', () {
      final g = make(const {});
      expect(g.canAddMembers('a'), isTrue);
      expect(g.canAddMembers('b'), isFalse);
      expect(g.canEditInfo('b'), isFalse);
      expect(g.canSend('b'), isTrue);
    });

    test('admins can open each permission for all members, or close sending', () {
      final g = make(const {'addMembers': 'all', 'editInfo': 'all', 'sendMessages': 'admins'});
      expect(g.canAddMembers('b'), isTrue);
      expect(g.canEditInfo('b'), isTrue);
      expect(g.canSend('b'), isFalse);
      expect(g.canSend('a'), isTrue);
    });
  });

  test('a login request is valid for 10 minutes', () {
    final fresh = LoginRequest(id: '1', code: '123456', createdAt: DateTime.now(), status: 'pending');
    final old = LoginRequest(
      id: '2',
      code: '123456',
      createdAt: DateTime.now().subtract(const Duration(minutes: 11)),
      status: 'pending',
    );
    expect(fresh.isFresh, isTrue);
    expect(old.isFresh, isFalse);
  });

  test('the logout text is exactly the one the product needs', () {
    expect(kOtherDeviceLogoutText, 'You were logged out because your account was signed in on another device.');
  });

  test('a reply keeps who and what it answers', () {
    const reply = ReplyInfo(id: 'm1', senderId: 'u1', senderName: 'Ali', preview: 'Hello', type: 'text');
    final back = ReplyInfo.fromMap(reply.toMap());
    expect(back, isNotNull);
    expect(back!.senderName, 'Ali');
    expect(back.preview, 'Hello');
    expect(ReplyInfo.fromMap('nonsense'), isNull);
  });

  test('message previews for photo, voice and video (also view once)', () {
    expect(messagePreviewText(type: 'text', text: 'Hi'), 'Hi');
    expect(messagePreviewText(type: 'video'), '🎥 Video');
    expect(messagePreviewText(type: 'video', viewOnce: true), '🔒 Video (view once)');
    expect(messagePreviewText(type: 'image', viewOnce: true), '🔒 Photo (view once)');
  });

  test('privacy: hidden photo and last seen are removed for other people', () {
    const user = AppUser(
      uid: 'u1',
      name: 'Ali',
      photoUrl: 'https://example.com/a.jpg',
      isOnline: true,
      privacy: {'lastSeen': 'nobody', 'photo': 'nobody'},
    );
    final seen = user.asSeenByOthers();
    expect(seen.photoUrl, '');
    expect(seen.isOnline, isFalse);
    expect(seen.lastSeen, isNull);
    expect(user.photoUrl, isNotEmpty);
    expect(user.sendReadReceipts, isTrue);
    const quiet = AppUser(uid: 'u2', name: 'Sara', privacy: {'readReceipts': false});
    expect(quiet.sendReadReceipts, isFalse);
  });

  test('disappearing messages: a message is gone when its time is over', () {
    final sent = DateTime.now().subtract(const Duration(hours: 25));
    final expired = MessageModel(
      id: 'm1',
      senderId: 'u1',
      text: 'old',
      type: 'text',
      imageUrl: '',
      timestamp: sent,
      status: 'sent',
      deletedForEveryone: false,
      deletedFor: const [],
      ttl: 86400,
    );
    final fresh = MessageModel(
      id: 'm2',
      senderId: 'u1',
      text: 'new',
      type: 'text',
      imageUrl: '',
      timestamp: DateTime.now(),
      status: 'sent',
      deletedForEveryone: false,
      deletedFor: const [],
      ttl: 86400,
    );
    final forever = expired.copyWith(text: 'x');
    expect(expired.isDisappeared, isTrue);
    expect(fresh.isDisappeared, isFalse);
    expect(forever.ttl, 86400);
  });

  test('group encryption epoch: same members give the same id, a change gives a new one', () {
    final a = E2eeService.distributionIdFor('g1', ['u1', 'u2', 'u3']);
    final b = E2eeService.distributionIdFor('g1', ['u3', 'u1', 'u2']);
    final c = E2eeService.distributionIdFor('g1', ['u1', 'u2']);
    final d = E2eeService.distributionIdFor('g2', ['u1', 'u2', 'u3']);
    expect(a, b);
    expect(a, isNot(c));
    expect(a, isNot(d));
    expect(RegExp(r'^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$').hasMatch(a), isTrue);
  });

  test('link preview: the first link is found, trailing punctuation is removed', () {
    expect(LinkPreviewService.firstUrl('look at https://example.com/page?x=1, nice'), 'https://example.com/page?x=1');
    expect(LinkPreviewService.firstUrl('no link here'), isNull);
    expect(LinkPreviewService.firstUrl('(see http://a.org/b).'), 'http://a.org/b');
  });

  test('files: sizes and types', () {
    expect(formatFileSize(500), '500 B');
    expect(formatFileSize(2048), '2 KB');
    expect(formatFileSize(5 * 1024 * 1024), '5.0 MB');
    expect(mimeForFileName('report.PDF'), 'application/pdf');
    expect(mimeForFileName('backup.zip'), 'application/zip');
    expect(mimeForFileName('mystery.xyz'), 'application/octet-stream');
    expect(fileExtension('a.b.tar.gz'), 'gz');
  });

  test('encrypted notes: key and file name, text with a link card', () {
    final key = E2eeMedia.randomKey();
    final note = E2eeMedia.keyToJson(key, name: 'plan.pdf');
    expect(E2eeMedia.keyFromJson(note), key);
    expect(E2eeMedia.nameFromJson(note), 'plan.pdf');
    expect(E2eeMedia.keyFromJson('not json'), isNull);

    final plain = E2eeMedia.textEnvelope('hello', null);
    expect(plain, 'hello');
    expect(E2eeMedia.parseTextEnvelope(plain).text, 'hello');
    final card = E2eeMedia.textEnvelope('see https://a.org', {'url': 'https://a.org', 'title': 'A'});
    final parsed = E2eeMedia.parseTextEnvelope(card);
    expect(parsed.text, 'see https://a.org');
    expect(parsed.preview?['title'], 'A');
    // a normal message that merely looks like JSON stays a normal message
    expect(E2eeMedia.parseTextEnvelope('{"hello": 1}').text, '{"hello": 1}');
  });
}
