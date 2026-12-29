import 'dart:async';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';

/// A small key-value store on top of the Android Keystore (flutter_secure_storage).
/// ALL private keys, sessions and decrypted-message copies of the encryption live here and nowhere else.
///
/// Two rules of libsignal that this class helps with:
///  1. DURABLE: every write is awaited before a message is sent or shown.
///  2. SERIALIZED PER PEER: two encrypt / decrypt calls for the SAME peer never run at the same time
///     (use [synchronized] with the peer id).
class SecureKv {
  /// [namespace] = the account (uid): two accounts on one phone never share keys, sessions or messages.
  SecureKv({this.namespace = '', FlutterSecureStorage? storage})
      : _storage = storage ??
            const FlutterSecureStorage(
              aOptions: AndroidOptions(encryptedSharedPreferences: true),
            );

  final String namespace;
  final FlutterSecureStorage _storage;
  final Map<String, Future<void>> _locks = {};

  String _k(String key) => namespace.isEmpty ? key : '$namespace/$key';

  Future<String?> read(String key) => _storage.read(key: _k(key));

  Future<void> write(String key, String value) => _storage.write(key: _k(key), value: value);

  Future<void> delete(String key) => _storage.delete(key: _k(key));

  /// Deletes every key that starts with [prefix].
  Future<void> deleteWithPrefix(String prefix) async {
    final all = await _storage.readAll();
    final full = _k(prefix);
    for (final key in all.keys.where((k) => k.startsWith(full))) {
      await _storage.delete(key: key);
    }
  }

  /// Runs [action] after every earlier action with the same [lockKey] has finished.
  Future<T> synchronized<T>(String lockKey, Future<T> Function() action) {
    final previous = _locks[lockKey] ?? Future<void>.value();
    final completer = Completer<T>();
    final next = previous.catchError((Object _) {}).then((_) async {
      try {
        completer.complete(await action());
      } catch (e, st) {
        completer.completeError(e, st);
      }
    });
    _locks[lockKey] = next;
    next.whenComplete(() {
      if (identical(_locks[lockKey], next)) _locks.remove(lockKey);
    });
    return completer.future;
  }
}
