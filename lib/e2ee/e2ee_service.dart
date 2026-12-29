import 'dart:convert';
import 'dart:typed_data';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:crypto/crypto.dart';
import 'package:uuid/uuid.dart';

import 'envelope.dart';
import 'secure_kv.dart';
import 'signal_engine.dart';

/// What the chat screen shows about the encryption of one chat.
enum E2eeStatus {
  /// Both people have keys: messages are end-to-end encrypted.
  encrypted,

  /// The other person has no keys yet (old app version, or never opened the new one).
  peerHasNoKeys,
}

/// Encryption state of a group: it is encrypted only when EVERY member has keys.
class GroupE2eeStatus {
  const GroupE2eeStatus({required this.total, required this.missing});

  final int total;
  final int missing;

  bool get ready => missing == 0;
}

/// An encrypted group message: the payload and the sender-key epoch it belongs to.
class GroupPayload {
  const GroupPayload({required this.payload, required this.dist});

  final EncryptedPayload payload;
  final String dist;
}

/// Glue between SaadChat (Firestore) and the Signal engine.
///
/// 1-to-1 chats: Signal sessions (Double Ratchet). Groups: Signal "sender keys" - every member has one
/// sender key per group epoch and gives it to every other member inside a normal 1-to-1 encrypted message.
/// The epoch (distribution id) comes from the member list, so when somebody joins or leaves, everybody
/// makes new sender keys and a removed person cannot read new messages.
///
/// Public keys live in  users/{uid}/e2ee/bundle  (readable by logged-in users, writable only by the owner).
/// Private keys never leave the phone.
class E2eeService {
  E2eeService({required this.engine, required this.db, required this.myUid, required this.kv});

  final SignalEngine engine;
  final FirebaseFirestore db;
  final String myUid;
  final SecureKv kv;

  Future<void>? _readyFuture;

  DocumentReference<Map<String, dynamic>> _bundleDoc(String uid) =>
      db.collection('users').doc(uid).collection('e2ee').doc('bundle');

  /// Call after login. Makes and publishes this phone's keys if it has none.
  /// A NEW phone (one-device login) always gets NEW keys: old messages cannot be read there
  /// (the keys never left the old phone) and contacts rebuild their session automatically.
  Future<void> ensureReady() {
    return _readyFuture ??= _prepare().catchError((Object e) {
      _readyFuture = null;
      throw e;
    });
  }

  Future<void> _prepare() async {
    await engine.init();
    if (!await engine.hasLocalKeys()) {
      final bundle = await engine.generateAndStoreKeys();
      await kv.write('e2ee/my_bundle', jsonEncode(bundle.toMap()));
      await _bundleDoc(myUid).set(bundle.toMap());
      return;
    }
    final stored = await kv.read('e2ee/my_bundle');
    final mine = stored == null ? null : Map<String, Object?>.from(jsonDecode(stored) as Map);
    final snap = await _bundleDoc(myUid).get();
    if (!snap.exists) {
      // Repair: the public keys were never published (for example the first try had no internet).
      if (mine != null) await _bundleDoc(myUid).set(mine);
    } else if (mine != null && snap.data()?['bundleId'] != mine['bundleId']) {
      // The account logged in on ANOTHER phone in the meantime, and that phone published its keys.
      // One device per account: this phone is the active one again, so it makes NEW keys and publishes them.
      // All sessions are dropped; the other people rebuild theirs when they see the new bundle id.
      await kv.deleteWithPrefix('e2ee/session/');
      await kv.deleteWithPrefix('e2ee/idkey/');
      await kv.deleteWithPrefix('e2ee/peerbundle/');
      await kv.deleteWithPrefix('e2ee/sk/');
      await kv.deleteWithPrefix('e2ee/skdist/');
      final bundle = await engine.generateAndStoreKeys();
      await kv.write('e2ee/my_bundle', jsonEncode(bundle.toMap()));
      await _bundleDoc(myUid).set(bundle.toMap());
    }
  }

  final Map<String, ({DateTime at, PublicKeyBundle bundle})> _bundleCache = {};

  /// Like [fetchBundle], but a found bundle is remembered for 90 seconds. Groups look at every member for every
  /// message; without this a group of 50 would use 50 Firestore reads per message (the free plan has a daily limit).
  Future<PublicKeyBundle?> fetchBundleCached(String uid) async {
    final cached = _bundleCache[uid];
    if (cached != null && DateTime.now().difference(cached.at) < const Duration(seconds: 90)) return cached.bundle;
    final bundle = await fetchBundle(uid);
    if (bundle != null) _bundleCache[uid] = (at: DateTime.now(), bundle: bundle);
    return bundle;
  }

  Future<PublicKeyBundle?> fetchBundle(String uid) async {
    final snap = await _bundleDoc(uid).get();
    return PublicKeyBundle.fromMap(snap.data());
  }

  Future<E2eeStatus> statusWith(String peerUid) async {
    final bundle = await fetchBundle(peerUid);
    return bundle == null ? E2eeStatus.peerHasNoKeys : E2eeStatus.encrypted;
  }

  // ------------------------------------------------------------------------ 1-to-1

  /// Encrypts a text for [peerUid]. Returns null if the peer has no keys (the caller decides what to do).
  Future<EncryptedPayload?> encryptTextFor(String peerUid, String text) async {
    await ensureReady();
    final bundle = await fetchBundle(peerUid);
    if (bundle == null) return null;

    // The peer got new keys (new phone): forget the old session and build a new one.
    final used = await engine.sessionBundleId(peerUid);
    if (used != bundle.bundleId) {
      if (used != null) await engine.forgetPeer(peerUid);
      await engine.startSession(peerUid, bundle);
    }
    return engine.encrypt(peerUid, text);
  }

  String _hash(EncryptedPayload payload) =>
      sha256.convert(utf8.encode(payload.ciphertextBase64)).toString().substring(0, 32);

  /// The sender cannot decrypt their own message, so the text is kept (encrypted by the Keystore) on this phone.
  Future<void> rememberSent(EncryptedPayload payload, String text) => kv.write('e2ee/sent/${_hash(payload)}', text);

  /// Decrypts a 1-to-1 message of [peerUid]. Handles "the peer has new keys" once, automatically.
  Future<String> _decryptDirect(String peerUid, EncryptedPayload payload) async {
    String text;
    try {
      text = await engine.decrypt(peerUid, payload);
    } on UntrustedIdentityException {
      // The peer's key is not the one we remembered. If the peer published NEW keys themselves
      // (only they can write their bundle), they logged in on a new phone: accept the new key and try again.
      final bundle = await fetchBundle(peerUid);
      if (bundle == null) rethrow;
      await engine.forgetPeer(peerUid);
      text = await engine.decrypt(peerUid, payload);
    }
    if (payload.messageType == 3) {
      final bundle = await fetchBundle(peerUid);
      if (bundle != null) await engine.setSessionBundleId(peerUid, bundle.bundleId);
    }
    return text;
  }

  /// The readable text of an encrypted 1-to-1 message, or null if it cannot be read.
  /// A received message can be decrypted only ONCE (the ratchet moves on), so the text is saved on this phone.
  Future<String?> plainTextFor({
    required String messageId,
    required String senderId,
    required String peerUid,
    required dynamic enc,
  }) async {
    final payload = EncryptedPayload.fromMap(enc);
    if (payload == null) return null;
    if (senderId == myUid) return kv.read('e2ee/sent/${_hash(payload)}');

    final cached = await kv.read('e2ee/plain/$messageId');
    if (cached != null) return cached;

    try {
      await ensureReady();
      final text = await _decryptDirect(peerUid, payload);
      await kv.write('e2ee/plain/$messageId', text);
      return text;
    } catch (_) {
      return null;
    }
  }

  // ------------------------------------------------------------------------- groups

  /// The sender-key epoch of a group: it changes whenever the member list changes.
  static String distributionIdFor(String groupId, List<String> members) {
    final sorted = [...members]..sort();
    final digest = sha256.convert(utf8.encode('$groupId|${sorted.join(',')}')).toString();
    return const Uuid().v5(Namespace.url.value, 'saadchat-group:$digest');
  }

  String _keyDocId(String sender, String recipient, String dist) =>
      '${sender}_${recipient}_${dist.replaceAll('-', '').substring(0, 12)}';

  CollectionReference<Map<String, dynamic>> _senderKeys(String groupId) =>
      db.collection('groups').doc(groupId).collection('senderKeys');

  /// A group is encrypted only if EVERY other member has published keys.
  Future<GroupE2eeStatus> groupStatus(List<String> members) async {
    final others = members.where((m) => m != myUid).toList();
    var missing = 0;
    for (final uid in others) {
      if (await fetchBundleCached(uid) == null) missing++;
    }
    return GroupE2eeStatus(total: others.length, missing: missing);
  }

  /// Gives my sender key to every member that does not have it yet (inside a 1-to-1 encrypted message).
  Future<void> _distribute(String groupId, String dist, List<String> others) async {
    Uint8List? message;
    final batch = db.batch();
    final markers = <String, String>{};
    for (final uid in others) {
      final bundle = await fetchBundleCached(uid);
      if (bundle == null) throw StateError('A member has no encryption keys.');
      final marker = 'e2ee/skdist/$dist/$uid';
      // Done before for this person AND this phone of theirs: nothing to do.
      if (await kv.read(marker) == bundle.bundleId) continue;
      message ??= await engine.createGroupDistribution(dist);
      final payload = await encryptTextFor(uid, base64Encode(message));
      if (payload == null) throw StateError('A member has no encryption keys.');
      batch.set(_senderKeys(groupId).doc(_keyDocId(myUid, uid, dist)), {
        'senderId': myUid,
        'recipientId': uid,
        'dist': dist,
        'enc': payload.toMap(),
        'createdAt': FieldValue.serverTimestamp(),
      });
      markers[marker] = bundle.bundleId;
    }
    if (markers.isEmpty) return;
    await batch.commit();
    for (final entry in markers.entries) {
      await kv.write(entry.key, entry.value);
    }
  }

  /// Encrypts a text for a whole group. Returns null if some member has no keys yet.
  Future<GroupPayload?> encryptGroupText(String groupId, List<String> members, String text) async {
    await ensureReady();
    final others = members.where((m) => m != myUid).toList();
    for (final uid in others) {
      if (await fetchBundleCached(uid) == null) return null;
    }
    final dist = distributionIdFor(groupId, members);
    await _distribute(groupId, dist, others);
    final payload = await engine.groupEncrypt(dist, text);
    return GroupPayload(payload: payload, dist: dist);
  }

  /// Fetches and processes the sender key that [senderId] gave ME for this epoch.
  Future<bool> _fetchSenderKey(String groupId, String senderId, String dist) async {
    final docId = _keyDocId(senderId, myUid, dist);
    final snap = await _senderKeys(groupId).doc(docId).get();
    if (!snap.exists) return false;
    // The note can be decrypted only ONCE: keep the result, so a failed step can be repeated.
    var skdmText = await kv.read('e2ee/skdm/$docId');
    if (skdmText == null) {
      final payload = EncryptedPayload.fromMap(snap.data()?['enc']);
      if (payload == null) return false;
      skdmText = await _decryptDirect(senderId, payload);
      await kv.write('e2ee/skdm/$docId', skdmText);
    }
    await engine.processGroupDistribution(senderId, dist, base64Decode(skdmText));
    return true;
  }

  /// The readable text of an encrypted GROUP message, or null if it cannot be read.
  Future<String?> plainTextForGroup({
    required String messageId,
    required String senderId,
    required String groupId,
    required String dist,
    required dynamic enc,
  }) async {
    final payload = EncryptedPayload.fromMap(enc);
    if (payload == null) return null;
    if (senderId == myUid) return kv.read('e2ee/sent/${_hash(payload)}');

    final cached = await kv.read('e2ee/plain/$messageId');
    if (cached != null) return cached;
    if (dist.isEmpty) return null;

    try {
      await ensureReady();
      if (!await engine.hasGroupSenderKey(senderId, dist)) {
        if (!await _fetchSenderKey(groupId, senderId, dist)) return null;
      }
      final text = await engine.groupDecrypt(senderId, dist, payload);
      await kv.write('e2ee/plain/$messageId', text);
      return text;
    } catch (_) {
      return null;
    }
  }

  // ----------------------------------------------------------------------- shared

  /// A disappeared message must not stay readable on this phone either: delete the saved copy.
  Future<void> forgetMessage({required String messageId, required String senderId, required dynamic enc}) async {
    if (senderId == myUid) {
      final payload = EncryptedPayload.fromMap(enc);
      if (payload != null) await kv.delete('e2ee/sent/${_hash(payload)}');
    } else {
      await kv.delete('e2ee/plain/$messageId');
    }
  }

  Future<String?> safetyNumberWith(String peerUid) async {
    await ensureReady();
    final bundle = await fetchBundle(peerUid);
    if (bundle == null) return null;
    return engine.safetyNumber(peerUid, bundle.identityKey);
  }
}
