import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:libsignal/libsignal.dart';

import 'envelope.dart';
import 'secure_kv.dart';
import 'signal_engine.dart';

/// Signal Protocol through the `libsignal` package (Signal's own Rust code).
/// This file only connects libsignal to our secure storage; it contains NO cryptography.
///
/// Storage layout (all in the Android Keystore through SecureKv, values are base64):
///   e2ee/identity            my identity key pair
///   e2ee/regid               my registration id
///   e2ee/spk/<id>            signed pre-key record
///   e2ee/kpk/<id>            Kyber (post-quantum) pre-key record
///   e2ee/session/<uid>       the Double Ratchet session with <uid>
///   e2ee/idkey/<uid>         the identity key I saw for <uid> (trust on first use)
///   e2ee/peerbundle/<uid>    the bundle id my session with <uid> was built from
class LibsignalEngine implements SignalEngine {
  LibsignalEngine({required this.myUid, SecureKv? kv}) : _kv = kv ?? SecureKv();

  final String myUid;
  final SecureKv _kv;

  /// One device per account (one-device login), so the device id is always 1.
  static const int _device = 1;

  static const String _identityKey = 'e2ee/identity';
  static const String _regIdKey = 'e2ee/regid';
  static const String _myBundleIdKey = 'e2ee/my_bundle_id';
  static String _spk(int id) => 'e2ee/spk/$id';
  static String _kpk(int id) => 'e2ee/kpk/$id';
  static String _session(String uid) => 'e2ee/session/$uid';
  static String _idKey(String uid) => 'e2ee/idkey/$uid';
  static String _peerBundle(String uid) => 'e2ee/peerbundle/$uid';
  static String _senderKey(String name, String distributionId) => 'e2ee/sk/$name/$distributionId';

  bool _initialised = false;

  @override
  Future<void> init() async {
    if (_initialised) return;
    await LibSignal.init();
    _initialised = true;
  }

  // ----------------------------------------------------------------- storage callbacks

  Future<Uint8List?> _readBytes(String key) async {
    final value = await _kv.read(key);
    return value == null ? null : base64Decode(value);
  }

  Future<Uint8List?> _loadSession(String name, int deviceId) => _readBytes(_session(name));

  Future<void> _storeSession(String name, int deviceId, Uint8List record) =>
      _kv.write(_session(name), base64Encode(record));

  Future<Uint8List> _identityPair() async {
    final bytes = await _readBytes(_identityKey);
    if (bytes == null) throw StateError('No identity key on this phone.');
    return bytes;
  }

  Future<int> _registrationId() async => int.parse(await _kv.read(_regIdKey) ?? '1');

  Future<void> _saveIdentity(String name, int deviceId, Uint8List key) => _kv.write(_idKey(name), base64Encode(key));

  Future<Uint8List?> _getIdentity(String name, int deviceId) => _readBytes(_idKey(name));

  // ----------------------------------------------------------------------------- keys

  @override
  Future<bool> hasLocalKeys() async => (await _kv.read(_myBundleIdKey)) != null;

  @override
  Future<PublicKeyBundle> generateAndStoreKeys() async {
    await init();
    // 1) identity key pair + registration id
    final identity = IdentityKeyPair.generate();
    final registrationId = Random.secure().nextInt(16380) + 1;
    await _kv.write(_identityKey, base64Encode(identity.serialize()));
    await _kv.write(_regIdKey, '$registrationId');

    // 2) signed pre-key (signed by the identity key)
    final signedPrivate = PrivateKey.generate();
    final signedPublic = signedPrivate.getPublicKey();
    final signedSignature = identity.sign(message: signedPublic.serialize().toList());
    final signedRecord = SignedPreKeyRecord(
      id: 1,
      timestamp: BigInt.from(DateTime.now().millisecondsSinceEpoch),
      publicKey: signedPublic,
      privateKey: signedPrivate,
      signature: signedSignature.toList(),
    );
    await _kv.write(_spk(1), base64Encode(signedRecord.serialize()));

    // 3) post-quantum (Kyber) pre-key, also signed
    final kyberPair = KyberKeyPair.generate();
    final kyberPublic = kyberPair.getPublicKey().serialize();
    final kyberSignature = identity.sign(message: kyberPublic.toList());
    final kyberRecord = KyberPreKeyRecord.create(
      id: 1,
      timestamp: BigInt.from(DateTime.now().millisecondsSinceEpoch),
      keyPair: kyberPair,
      signature: kyberSignature.toList(),
    );
    await _kv.write(_kpk(1), base64Encode(kyberRecord.serialize()));

    // One-time pre-keys are NOT used in this version (handing them out safely needs a server that deletes
    // them atomically). Signed + Kyber pre-keys are enough to start a session.
    final bundleId = base64UrlEncode(List<int>.generate(12, (_) => Random.secure().nextInt(256)));
    await _kv.write(_myBundleIdKey, bundleId);

    return PublicKeyBundle(
      bundleId: bundleId,
      registrationId: registrationId,
      identityKey: identity.publicKey,
      signedPreKeyId: 1,
      signedPreKey: signedRecord.publicKey(),
      signedPreKeySignature: signedRecord.signature(),
      kyberPreKeyId: 1,
      kyberPreKey: kyberPublic,
      kyberPreKeySignature: kyberRecord.signature(),
    );
  }

  // --------------------------------------------------------------------------- sessions

  @override
  Future<String?> sessionBundleId(String peerUid) async {
    if (await _kv.read(_session(peerUid)) == null) return null;
    return _kv.read(_peerBundle(peerUid));
  }

  @override
  Future<void> startSession(String peerUid, PublicKeyBundle bundle) {
    return _kv.synchronized(peerUid, () async {
      await init();
      await processPrekeyBundleWithCallbacks(
        remoteName: peerUid,
        remoteDeviceId: _device,
        localName: myUid,
        localDeviceId: _device,
        bundle: PreKeyBundle(
          registrationId: bundle.registrationId,
          deviceId: _device,
          signedPreKeyId: bundle.signedPreKeyId,
          signedPreKeyPublic: bundle.signedPreKey,
          signedPreKeySignature: bundle.signedPreKeySignature,
          identityKey: bundle.identityKey,
          kyberPreKeyId: bundle.kyberPreKeyId,
          kyberPreKeyPublic: bundle.kyberPreKey,
          kyberPreKeySignature: bundle.kyberPreKeySignature,
        ),
        loadSession: _loadSession,
        storeSession: _storeSession,
        getIdentityKeyPair: _identityPair,
        getLocalRegistrationId: _registrationId,
        saveIdentity: _saveIdentity,
        getIdentity: _getIdentity,
      );
      await _kv.write(_peerBundle(peerUid), bundle.bundleId);
    });
  }

  @override
  Future<void> setSessionBundleId(String peerUid, String bundleId) => _kv.write(_peerBundle(peerUid), bundleId);

  @override
  Future<void> forgetPeer(String peerUid) {
    return _kv.synchronized(peerUid, () async {
      await _kv.delete(_session(peerUid));
      await _kv.delete(_idKey(peerUid));
      await _kv.delete(_peerBundle(peerUid));
    });
  }

  // ------------------------------------------------------------------ encrypt / decrypt

  @override
  Future<EncryptedPayload> encrypt(String peerUid, String plainText) {
    return _kv.synchronized(peerUid, () async {
      await init();
      final result = await messageEncryptWithCallbacks(
        remoteName: peerUid,
        remoteDeviceId: _device,
        localName: myUid,
        localDeviceId: _device,
        plaintext: utf8.encode(plainText),
        loadSession: _loadSession,
        storeSession: _storeSession,
        getIdentityKeyPair: _identityPair,
        getLocalRegistrationId: _registrationId,
        saveIdentity: _saveIdentity,
        getIdentity: _getIdentity,
      );
      return EncryptedPayload(version: 1, messageType: result.messageType, ciphertext: result.ciphertext);
    });
  }

  @override
  Future<String> decrypt(String peerUid, EncryptedPayload payload) {
    return _kv.synchronized(peerUid, () async {
      await init();
      try {
        final Uint8List plain;
        if (payload.messageType == 3) {
          // The first message of a session ("pre-key message").
          plain = await messageDecryptPrekeyWithCallbacks(
            remoteName: peerUid,
            remoteDeviceId: _device,
            localName: myUid,
            localDeviceId: _device,
            ciphertext: payload.ciphertext,
            loadSession: _loadSession,
            storeSession: _storeSession,
            getIdentityKeyPair: _identityPair,
            getLocalRegistrationId: _registrationId,
            saveIdentity: _saveIdentity,
            loadSignedPreKey: (int id) => _readBytes(_spk(id)),
            loadPreKey: (int id) async => null, // no one-time pre-keys are published
            removePreKey: (int id) async {},
            loadKyberPreKey: (int id) => _readBytes(_kpk(id)),
            // The Kyber pre-key is a "last resort" key: it stays, so it can start many sessions.
            markKyberPreKeyUsed: (int kyberId, int signedId, Uint8List baseKey) async => true,
            getIdentity: _getIdentity,
          );
        } else {
          plain = await messageDecryptSignalWithCallbacks(
            remoteName: peerUid,
            remoteDeviceId: _device,
            localName: myUid,
            localDeviceId: _device,
            ciphertext: payload.ciphertext,
            loadSession: _loadSession,
            storeSession: _storeSession,
            getIdentityKeyPair: _identityPair,
            getLocalRegistrationId: _registrationId,
            saveIdentity: _saveIdentity,
            getIdentity: _getIdentity,
          );
        }
        return utf8.decode(plain);
      } on LibSignalException catch (e) {
        if (e.code == LibSignalErrorCode.untrustedIdentity) throw UntrustedIdentityException();
        rethrow;
      }
    });
  }

  // ------------------------------------------------------------- groups (sender keys)

  Future<Uint8List?> _loadSenderKey(String name, int deviceId, String distributionId) =>
      _readBytes(_senderKey(name, distributionId));

  Future<void> _storeSenderKey(String name, int deviceId, String distributionId, Uint8List record) =>
      _kv.write(_senderKey(name, distributionId), base64Encode(record));

  /// Reads the distribution message out of the result (tries the likely field names).
  Uint8List _distributionBytes(Object result) {
    final dynamic r = result;
    for (final read in <Object? Function()>[() => r.distributionMessage, () => r.message, () => r.skdm]) {
      try {
        final value = read();
        if (value is Uint8List) return value;
      } catch (_) {}
    }
    throw StateError('Could not read the sender key distribution message.');
  }

  @override
  Future<Uint8List> createGroupDistribution(String distributionId) {
    return _kv.synchronized('group:$distributionId:$myUid', () async {
      await init();
      final result = await createSenderKeyDistributionMessageWithCallbacks(
        senderName: myUid,
        senderDeviceId: _device,
        distributionId: distributionId,
        loadSenderKey: _loadSenderKey,
        storeSenderKey: _storeSenderKey,
        getIdentityKeyPair: _identityPair,
      );
      return _distributionBytes(result);
    });
  }

  @override
  Future<void> processGroupDistribution(String senderUid, String distributionId, Uint8List message) {
    return _kv.synchronized('group:$distributionId:$senderUid', () async {
      await init();
      await processSenderKeyDistributionMessageWithCallbacks(
        senderName: senderUid,
        senderDeviceId: _device,
        distributionId: distributionId,
        distributionMessage: message,
        loadSenderKey: _loadSenderKey,
        storeSenderKey: _storeSenderKey,
      );
    });
  }

  @override
  Future<bool> hasGroupSenderKey(String senderUid, String distributionId) async =>
      (await _kv.read(_senderKey(senderUid, distributionId))) != null;

  @override
  Future<EncryptedPayload> groupEncrypt(String distributionId, String plainText) {
    return _kv.synchronized('group:$distributionId:$myUid', () async {
      await init();
      final result = await groupEncryptWithCallbacks(
        senderName: myUid,
        senderDeviceId: _device,
        distributionId: distributionId,
        plaintext: utf8.encode(plainText),
        loadSenderKey: _loadSenderKey,
        storeSenderKey: _storeSenderKey,
        getIdentityKeyPair: _identityPair,
      );
      // The chain moved on: keep the updated record (it is the same one the callback stored).
      await _kv.write(_senderKey(myUid, distributionId), base64Encode(result.senderKeyRecord));
      return EncryptedPayload(version: 2, messageType: 0, ciphertext: result.ciphertext);
    });
  }

  @override
  Future<String> groupDecrypt(String senderUid, String distributionId, EncryptedPayload payload) {
    return _kv.synchronized('group:$distributionId:$senderUid', () async {
      await init();
      final result = await groupDecryptWithCallbacks(
        senderName: senderUid,
        senderDeviceId: _device,
        distributionId: distributionId,
        ciphertext: payload.ciphertext,
        loadSenderKey: _loadSenderKey,
        storeSenderKey: _storeSenderKey,
      );
      await _kv.write(_senderKey(senderUid, distributionId), base64Encode(result.senderKeyRecord));
      return utf8.decode(result.plaintext);
    });
  }

  // ---------------------------------------------------------------------- safety number

  @override
  Future<String> safetyNumber(String peerUid, List<int> peerIdentityKey) async {
    await init();
    final mine = IdentityKeyPair.deserialize(bytes: await _identityPair());
    // Signal's numeric fingerprints: 5200 hash rounds. Try the current version first.
    Object? lastError;
    for (final version in const [2, 1, 0]) {
      try {
        final fingerprint = Fingerprint(
          iterations: 5200,
          version: version,
          localIdentifier: utf8.encode(myUid),
          localPublicKey: mine.publicKey,
          remoteIdentifier: utf8.encode(peerUid),
          remotePublicKey: peerIdentityKey,
        );
        return fingerprint.displayString();
      } catch (e) {
        lastError = e;
      }
    }
    throw StateError('Could not make the safety number: $lastError');
  }
}
