import 'dart:io';

import 'package:dio/dio.dart';
import 'package:uuid/uuid.dart';

import '../config/storage_config.dart';

class ImageUploadException implements Exception {
  ImageUploadException(this.message);
  final String message;

  @override
  String toString() => message;
}

/// Uploads a photo to Supabase Storage (free, no card) and returns its public link.
class ImageUploadService {
  /// Timeouts matter on a slow connection: without them one stuck connection can
  /// hang for minutes before it fails. With them a stuck try fails fast and we retry.
  final Dio _dio = Dio(BaseOptions(
    connectTimeout: const Duration(seconds: 15),
    receiveTimeout: const Duration(seconds: 30),
  ));

  static const int _maxAttempts = 3;

  /// Sends the file to Supabase. Same request as before (the body is the file stream),
  /// but with a send timeout and up to 3 tries with a short pause (2 s, 4 s).
  /// A network problem or a 5xx answer is tried again; a 4xx answer (wrong key,
  /// wrong file type...) is not, because trying again cannot fix it.
  Future<void> _put({
    required String url,
    required File file,
    required int length,
    required String mime,
    required String key,
    void Function(double progress)? onProgress,
    Duration sendTimeout = const Duration(seconds: 45),
  }) async {
    for (var attempt = 1;; attempt++) {
      try {
        await _dio.post<dynamic>(
          url,
          data: file.openRead(), // a stream can be read only once: open it again for every try
          options: Options(
            contentType: mime,
            sendTimeout: sendTimeout,
            headers: {
              'Authorization': 'Bearer $key',
              'apikey': key,
              'x-upsert': 'false',
              Headers.contentLengthHeader: length,
            },
          ),
          onSendProgress: (sent, total) {
            if (onProgress != null && total > 0) onProgress(sent / total);
          },
        );
        return;
      } on DioException catch (e) {
        final code = e.response?.statusCode;
        final canRetry = code == null || code >= 500 || code == 408 || code == 429;
        if (!canRetry || attempt >= _maxAttempts) rethrow;
        onProgress?.call(0);
        await Future<void>.delayed(Duration(seconds: attempt * 2));
      }
    }
  }

  static const int maxBytes = 5 * 1024 * 1024; // 5 MB

  bool get isConfigured => StorageConfig.isConfigured;

  Future<String> uploadImage({
    required File file,
    required String folder,
    void Function(double progress)? onProgress,
  }) async {
    if (!isConfigured) {
      throw ImageUploadException(
        'Photo upload is not set up yet. Open lib/config/storage_config.dart and paste your Supabase URL and key (see README).',
      );
    }
    final length = await file.length();
    if (length > maxBytes) {
      throw ImageUploadException('This photo is bigger than 5 MB.');
    }

    final lower = file.path.toLowerCase();
    var extension = 'jpg';
    var mime = 'image/jpeg';
    if (lower.endsWith('.png')) {
      extension = 'png';
      mime = 'image/png';
    } else if (lower.endsWith('.webp')) {
      extension = 'webp';
      mime = 'image/webp';
    }

    final base = StorageConfig.supabaseUrl.replaceAll(RegExp(r'/+$'), '');
    final path = '$folder/${const Uuid().v4()}.$extension';
    final uploadUrl = '$base/storage/v1/object/${StorageConfig.bucket}/$path';
    final key = StorageConfig.supabaseAnonKey;

    try {
      await _put(
        url: uploadUrl,
        file: file,
        length: length,
        mime: mime,
        key: key,
        onProgress: onProgress,
      );
    } on DioException catch (e) {
      final code = e.response?.statusCode;
      if (code == 400 || code == 401 || code == 403) {
        throw ImageUploadException(
          'Supabase refused the upload ($code). Check your key, the bucket name and the upload policy (README).',
        );
      }
      if (code == 404) {
        throw ImageUploadException('Supabase bucket "${StorageConfig.bucket}" was not found. Create it first (README).');
      }
      throw ImageUploadException('Upload failed. Check your internet and try again.');
    }

    return '$base/storage/v1/object/public/${StorageConfig.bucket}/$path';
  }

  static const int maxAudioBytes = 8 * 1024 * 1024; // 8 MB (about 25 minutes of voice)

  /// Uploads a voice message (AAC in an .m4a file) to the same Supabase bucket
  /// and returns its public link. The bucket must allow audio files (README).
  Future<String> uploadAudio({
    required File file,
    required String folder,
    void Function(double progress)? onProgress,
  }) async {
    if (!isConfigured) {
      throw ImageUploadException(
        'Voice upload is not set up yet. Open lib/config/storage_config.dart and paste your Supabase URL and key (see README).',
      );
    }
    final length = await file.length();
    if (length > maxAudioBytes) {
      throw ImageUploadException('This voice message is too long.');
    }

    const mime = 'audio/mp4';
    final base = StorageConfig.supabaseUrl.replaceAll(RegExp(r'/+$'), '');
    final path = '$folder/${const Uuid().v4()}.m4a';
    final uploadUrl = '$base/storage/v1/object/${StorageConfig.bucket}/$path';
    final key = StorageConfig.supabaseAnonKey;

    try {
      await _put(
        url: uploadUrl,
        file: file,
        length: length,
        mime: mime,
        key: key,
        onProgress: onProgress,
      );
    } on DioException catch (e) {
      final code = e.response?.statusCode;
      if (code == 400 || code == 413 || code == 415) {
        throw ImageUploadException(
          'Supabase refused the voice file ($code). In Supabase > Storage > chat-images, allow the type audio/mp4 (README).',
        );
      }
      if (code == 401 || code == 403) {
        throw ImageUploadException('Supabase refused the upload ($code). Check your key and the upload policy (README).');
      }
      if (code == 404) {
        throw ImageUploadException('Supabase bucket "${StorageConfig.bucket}" was not found. Create it first (README).');
      }
      throw ImageUploadException('Upload failed. Check your internet and try again.');
    }

    return '$base/storage/v1/object/public/${StorageConfig.bucket}/$path';
  }

  static const int maxVideoBytes = 40 * 1024 * 1024; // 40 MB (Supabase free plan: 50 MB per file)

  /// Uploads a video (mp4 / mov) to the same Supabase bucket and returns its public link.
  /// The bucket must allow video files: run supabase/migrations/20261202000000_allow_video.sql.
  Future<String> uploadVideo({
    required File file,
    required String folder,
    void Function(double progress)? onProgress,
  }) async {
    if (!isConfigured) {
      throw ImageUploadException(
        'Video upload is not set up yet. Open lib/config/storage_config.dart and paste your Supabase URL and key (see README).',
      );
    }
    final length = await file.length();
    if (length > maxVideoBytes) {
      throw ImageUploadException('This video is too big (the limit is 40 MB). Choose a shorter one.');
    }
    final isMov = file.path.toLowerCase().endsWith('.mov');
    final mime = isMov ? 'video/quicktime' : 'video/mp4';
    final extension = isMov ? 'mov' : 'mp4';

    final base = StorageConfig.supabaseUrl.replaceAll(RegExp(r'/+$'), '');
    final path = '$folder/${const Uuid().v4()}.$extension';
    final uploadUrl = '$base/storage/v1/object/${StorageConfig.bucket}/$path';
    final key = StorageConfig.supabaseAnonKey;

    try {
      await _put(
        url: uploadUrl,
        file: file,
        length: length,
        mime: mime,
        key: key,
        onProgress: onProgress,
        sendTimeout: const Duration(minutes: 10),
      );
    } on DioException catch (e) {
      final code = e.response?.statusCode;
      if (code == 400 || code == 413 || code == 415) {
        throw ImageUploadException(
          'Supabase refused the video ($code). Run supabase/migrations/20261202000000_allow_video.sql in the Supabase SQL Editor (it allows video files up to 50 MB).',
        );
      }
      if (code == 401 || code == 403) {
        throw ImageUploadException('Supabase refused the upload ($code). Check your key and the upload policy (README).');
      }
      throw ImageUploadException('Video upload failed. Check your internet and try again.');
    }
    return '$base/storage/v1/object/public/${StorageConfig.bucket}/$path';
  }

  static const int maxFileBytes = 50 * 1024 * 1024; // 50 MB (Supabase free plan limit)

  /// Uploads any file (document) and returns its public link. [mime] is the file type, for example "application/pdf".
  Future<String> uploadFile({
    required File file,
    required String folder,
    required String mime,
    void Function(double progress)? onProgress,
  }) async {
    if (!isConfigured) {
      throw ImageUploadException(
        'File upload is not set up yet. Open lib/config/storage_config.dart and paste your Supabase URL and key (see README).',
      );
    }
    final length = await file.length();
    if (length > maxFileBytes) {
      throw ImageUploadException('This file is too big (the limit is 50 MB).');
    }
    final dot = file.path.lastIndexOf('.');
    final rawExtension = dot < 0 ? 'bin' : file.path.substring(dot + 1).toLowerCase();
    final extension = RegExp(r'^[a-z0-9]{1,8}$').hasMatch(rawExtension) ? rawExtension : 'bin';

    final base = StorageConfig.supabaseUrl.replaceAll(RegExp(r'/+$'), '');
    final path = '$folder/${const Uuid().v4()}.$extension';
    final uploadUrl = '$base/storage/v1/object/${StorageConfig.bucket}/$path';
    try {
      await _put(
        url: uploadUrl,
        file: file,
        length: length,
        mime: mime,
        key: StorageConfig.supabaseAnonKey,
        onProgress: onProgress,
        sendTimeout: const Duration(minutes: 10),
      );
    } on DioException catch (e) {
      final code = e.response?.statusCode;
      if (code == 400 || code == 413 || code == 415) {
        throw ImageUploadException(
          'Supabase refused the file ($code). Run supabase/migrations/20261203000000_any_file_type.sql in the Supabase SQL Editor (it allows every file type up to 50 MB).',
        );
      }
      if (code == 401 || code == 403) {
        throw ImageUploadException('Supabase refused the upload ($code). Check your key and the upload policy (README).');
      }
      throw ImageUploadException('File upload failed. Check your internet and try again.');
    }
    return '$base/storage/v1/object/public/${StorageConfig.bucket}/$path';
  }
}
