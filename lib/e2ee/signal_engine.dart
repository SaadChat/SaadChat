import 'dart:typed_data';

import 'envelope.dart';

/// The key of a person changed while a message arrived (new phone, or somebody in the middle).
class UntrustedIdentityException implements Exception {
  @override
  String toString() => 'UntrustedIdentityException';
}

/// The ONLY door to the Signal Protocol library. Everything else talks to this interface.
/// No cryptography is written by us: it all happens inside libsignal.
abstract class SignalEngine {
  Future<void> init();

  /// true if this phone already has its identity keys.
  Future<bool> hasLocalKeys();

  /// Makes this phone's keys, stores the PRIVATE parts in secure storage, returns the PUBLIC bundle.
  Future<PublicKeyBundle> generateAndStoreKeys();

  /// The bundle id used when the session with [peerUid] was built (null = no session yet).
  Future<String?> sessionBundleId(String peerUid);

  Future<void> startSession(String peerUid, PublicKeyBundle bundle);

  /// Remembers that the session with [peerUid] belongs to their bundle [bundleId].
  Future<void> setSessionBundleId(String peerUid, String bundleId);

  /// Throws the session AND the remembered key of [peerUid] away (they got new keys).
  Future<void> forgetPeer(String peerUid);

  Future<EncryptedPayload> encrypt(String peerUid, String plainText);

  /// Throws [UntrustedIdentityException] if the sender's key is not the one we know.
  Future<String> decrypt(String peerUid, EncryptedPayload payload);

  // ----------------------------------------------------------- groups (sender keys)

  /// My sender key for one group "epoch" ([distributionId]) and the message that gives it to the members.
  Future<Uint8List> createGroupDistribution(String distributionId);

  /// Stores the sender key that [senderUid] gave us.
  Future<void> processGroupDistribution(String senderUid, String distributionId, Uint8List message);

  Future<bool> hasGroupSenderKey(String senderUid, String distributionId);

  Future<EncryptedPayload> groupEncrypt(String distributionId, String plainText);

  Future<String> groupDecrypt(String senderUid, String distributionId, EncryptedPayload payload);

  /// The 60-digit safety number of me + [peerUid].
  Future<String> safetyNumber(String peerUid, List<int> peerIdentityKey);
}
