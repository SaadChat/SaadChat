import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:math';
import 'dart:typed_data';

import 'package:cryptography/cryptography.dart';
import 'package:dio/dio.dart';
import 'package:path_provider/path_provider.dart';
import 'package:uuid/uuid.dart';

/// A file that was encrypted for upload.
class EncryptedFile {
  const EncryptedFile({required this.file, required this.key});

  /// The encrypted copy (same file extension as the original, so the upload gets the right type).
  final File file;

  /// The 32-byte key. It travels to the other phone INSIDE a Signal-encrypted message.
  final Uint8List key;
}

/// End-to-end encryption of photos, voice messages and videos (1-to-1 chats).
///
/// Every file gets a NEW random 256-bit key and is encrypted with AES-256-GCM (authenticated: a changed
/// file is refused). The server and Supabase only store the encrypted bytes. The key is sent to the other
/// person inside a Signal Protocol message, so only the two phones can open the file.
/// No cryptography is written here: the work is done by the `cryptography` package.
class E2eeMedia {
  /// Biggest file that is encrypted (the whole file is held in memory while it is encrypted / decrypted).
  static const int maxBytes = 25 * 1024 * 1024;

  static const int _nonceLength = 12;
  static const int _macLength = 16;

  static final Dio _dio = Dio(BaseOptions(
    connectTimeout: const Duration(seconds: 20),
    receiveTimeout: const Duration(minutes: 5),
  ));

  /// Decrypted photos kept in memory (message id -> bytes), at most 30.
  static final Map<String, Future<Uint8List>> _imageCache = {};

  // ------------------------------------------------------------------- key <-> text

  static String keyToJson(Uint8List key, {String? name}) =>
      jsonEncode({'k': base64Encode(key), if (name != null) 'n': name});

  /// The real file name of an encrypted document (kept inside the encrypted note, not on the server).
  static String? nameFromJson(String text) {
    try {
      final data = jsonDecode(text);
      return data is Map && data['n'] is String ? data['n'] as String : null;
    } catch (_) {
      return null;
    }
  }

  /// A new random 256-bit key.
  static Uint8List randomKey() {
    final random = Random.secure();
    return Uint8List.fromList(List<int>.generate(32, (_) => random.nextInt(256)));
  }

  /// Small JSON (a place) sealed with AES-256-GCM, as base64 text. Used for encrypted live locations.
  static Future<String> sealJson(Map<String, Object?> data, Uint8List key) async {
    final box = await AesGcm.with256bits().encrypt(utf8.encode(jsonEncode(data)), secretKey: SecretKey(key));
    return base64Encode(box.concatenation());
  }

  static Future<Map<String, Object?>?> openJson(String sealed, Uint8List key) async {
    try {
      final box = SecretBox.fromConcatenation(base64Decode(sealed), nonceLength: _nonceLength, macLength: _macLength);
      final clear = await AesGcm.with256bits().decrypt(box, secretKey: SecretKey(key));
      final data = jsonDecode(utf8.decode(clear));
      return data is Map ? Map<String, Object?>.from(data) : null;
    } catch (_) {
      return null;
    }
  }

  /// The text that goes into the Signal message: the text itself, or (when the message has a link
  /// preview card) a small JSON with the text AND the card, so the card is encrypted too.
  static String textEnvelope(String text, Map<String, Object?>? preview) =>
      preview == null ? text : jsonEncode({'__sc': 1, 't': text, 'p': preview});

  static ({String text, Map<String, Object?>? preview}) parseTextEnvelope(String plain) {
    if (plain.startsWith('{"__sc":1')) {
      try {
        final data = jsonDecode(plain);
        if (data is Map && data['t'] is String) {
          return (
            text: data['t'] as String,
            preview: data['p'] is Map ? Map<String, Object?>.from(data['p'] as Map) : null,
          );
        }
      } catch (_) {}
    }
    return (text: plain, preview: null);
  }

  static Uint8List? keyFromJson(String text) {
    try {
      final data = jsonDecode(text);
      if (data is! Map || data['k'] is! String) return null;
      final key = base64Decode(data['k'] as String);
      return key.length == 32 ? key : null;
    } catch (_) {
      return null;
    }
  }

  // ---------------------------------------------------------------------- encrypt

  static Future<EncryptedFile> encryptFile(File source) async {
    final clear = await source.readAsBytes();
    final result = await Isolate.run(() async {
      final algorithm = AesGcm.with256bits();
      final secretKey = await algorithm.newSecretKey();
      final box = await algorithm.encrypt(clear, secretKey: secretKey);
      return (
        key: Uint8List.fromList(await secretKey.extractBytes()),
        data: Uint8List.fromList(box.concatenation()),
      );
    });
    final out = File('${(await getTemporaryDirectory()).path}/e2ee_up_${const Uuid().v4()}.${extensionOf(source.path, 'bin')}');
    await out.writeAsBytes(result.data, flush: true);
    return EncryptedFile(file: out, key: result.key);
  }

  // ---------------------------------------------------------------------- decrypt

  static Future<Uint8List> _decryptBytes(Uint8List data, Uint8List key) {
    return Isolate.run(() async {
      final algorithm = AesGcm.with256bits();
      final box = SecretBox.fromConcatenation(data, nonceLength: _nonceLength, macLength: _macLength);
      final clear = await algorithm.decrypt(box, secretKey: SecretKey(key));
      return Uint8List.fromList(clear);
    });
  }

  static Future<Uint8List> _download(String url) async {
    final response = await _dio.get<List<int>>(url, options: Options(responseType: ResponseType.bytes));
    final data = response.data;
    if (data == null) throw StateError('Empty download.');
    return Uint8List.fromList(data);
  }

  /// Downloads and decrypts a file; keeps the result in memory (used for photos in the chat).
  static Future<Uint8List> cachedImage(String messageId, String url, Uint8List key) {
    final existing = _imageCache[messageId];
    if (existing != null) return existing;
    if (_imageCache.length >= 30) _imageCache.remove(_imageCache.keys.first);
    final future = downloadAndDecrypt(url, key);
    _imageCache[messageId] = future;
    future.catchError((Object _) {
      _imageCache.remove(messageId);
      return Uint8List(0);
    });
    return future;
  }

  static Future<Uint8List> downloadAndDecrypt(String url, Uint8List key) async {
    return _decryptBytes(await _download(url), key);
  }

  /// For audio and video players, which need a FILE: the decrypted copy is a temporary file. Delete it afterwards.
  static Future<File> downloadToFile(String url, Uint8List key, String extension) async {
    final clear = await downloadAndDecrypt(url, key);
    final file = File('${(await getTemporaryDirectory()).path}/e2ee_dl_${const Uuid().v4()}.$extension');
    await file.writeAsBytes(clear, flush: true);
    return file;
  }

  /// "…/abc.mp4?x=1" -> "mp4".
  static String extensionOf(String pathOrUrl, String fallback) {
    final clean = pathOrUrl.split('?').first;
    final dot = clean.lastIndexOf('.');
    if (dot < 0 || dot < clean.lastIndexOf('/')) return fallback;
    final ext = clean.substring(dot + 1).toLowerCase();
    return ext.isEmpty || ext.length > 5 ? fallback : ext;
  }

  /// Documents: downloads (and decrypts when [key] is given) into a temporary file that keeps the real name.
  static Future<File> downloadDocument(String url, String fileName, {Uint8List? key}) async {
    final bytes = key == null ? await _download(url) : await downloadAndDecrypt(url, key);
    final safeName = fileName.replaceAll(RegExp(r'[^A-Za-z0-9._ -]'), '_');
    final dir = Directory('${(await getTemporaryDirectory()).path}/e2ee_doc_${const Uuid().v4()}');
    await dir.create(recursive: true);
    final file = File('${dir.path}/${safeName.isEmpty ? 'file' : safeName}');
    await file.writeAsBytes(bytes, flush: true);
    return file;
  }

  /// Removes temporary encrypted / decrypted copies that a crash may have left behind.
  static Future<void> clearTemp() async {
    try {
      final dir = await getTemporaryDirectory();
      await for (final entity in dir.list()) {
        final name = entity.uri.pathSegments.where((s) => s.isNotEmpty).last;
        if (name.startsWith('e2ee_')) {
          try {
            await entity.delete(recursive: true);
          } catch (_) {}
        }
      }
    } catch (_) {}
  }
}
