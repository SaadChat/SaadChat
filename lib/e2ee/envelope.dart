import 'dart:convert';

/// What a person PUBLISHES so others can start an encrypted chat with them.
/// Everything here is public by design (public keys and signatures). The PRIVATE keys never leave
/// the phone (they live in the Android Keystore).
class PublicKeyBundle {
  const PublicKeyBundle({
    required this.bundleId,
    required this.registrationId,
    required this.identityKey,
    required this.signedPreKeyId,
    required this.signedPreKey,
    required this.signedPreKeySignature,
    required this.kyberPreKeyId,
    required this.kyberPreKey,
    required this.kyberPreKeySignature,
  });

  /// A random id made every time keys are (re)generated. A sender compares it with the one it used
  /// for its session: different = the person has new keys (new phone), so the old session is
  /// thrown away and a new one is built.
  final String bundleId;
  final int registrationId;
  final List<int> identityKey;
  final int signedPreKeyId;
  final List<int> signedPreKey;
  final List<int> signedPreKeySignature;
  final int kyberPreKeyId;
  final List<int> kyberPreKey;
  final List<int> kyberPreKeySignature;

  Map<String, Object?> toMap() => {
        'bundleId': bundleId,
        'registrationId': registrationId,
        'identityKey': base64Encode(identityKey),
        'signedPreKeyId': signedPreKeyId,
        'signedPreKey': base64Encode(signedPreKey),
        'signedPreKeySignature': base64Encode(signedPreKeySignature),
        'kyberPreKeyId': kyberPreKeyId,
        'kyberPreKey': base64Encode(kyberPreKey),
        'kyberPreKeySignature': base64Encode(kyberPreKeySignature),
      };

  static PublicKeyBundle? fromMap(Map<String, dynamic>? data) {
    if (data == null || data['bundleId'] == null) return null;
    try {
      List<int> bytes(String key) => base64Decode((data[key] ?? '') as String);
      return PublicKeyBundle(
        bundleId: data['bundleId'] as String,
        registrationId: (data['registrationId'] as num).toInt(),
        identityKey: bytes('identityKey'),
        signedPreKeyId: (data['signedPreKeyId'] as num).toInt(),
        signedPreKey: bytes('signedPreKey'),
        signedPreKeySignature: bytes('signedPreKeySignature'),
        kyberPreKeyId: (data['kyberPreKeyId'] as num).toInt(),
        kyberPreKey: bytes('kyberPreKey'),
        kyberPreKeySignature: bytes('kyberPreKeySignature'),
      );
    } catch (_) {
      return null;
    }
  }
}

/// The encrypted body of ONE message as it is stored in Firestore. The server only ever sees this.
class EncryptedPayload {
  const EncryptedPayload({required this.version, required this.messageType, required this.ciphertext});

  final int version;

  /// libsignal message type: 3 = first message of a session ("pre-key message"), 1 = normal.
  final int messageType;
  final List<int> ciphertext;

  Map<String, Object?> toMap() => {'v': version, 't': messageType, 'c': base64Encode(ciphertext)};

  /// A short id of this ciphertext (used to find my own plaintext copy again).
  String get ciphertextBase64 => base64Encode(ciphertext);

  static EncryptedPayload? fromMap(dynamic value) {
    if (value is! Map) return null;
    try {
      return EncryptedPayload(
        version: (value['v'] as num).toInt(),
        messageType: (value['t'] as num).toInt(),
        ciphertext: base64Decode(value['c'] as String),
      );
    } catch (_) {
      return null;
    }
  }
}
