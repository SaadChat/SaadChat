import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';

import '../models/link_preview.dart';

/// Finds the first link in a text and reads its Open Graph tags (title, description, picture).
class LinkPreviewService {
  static final RegExp _urlRegex = RegExp(r'https?://[^\s<>"]+', caseSensitive: false);
  static const int _maxBytes = 250 * 1024;

  static final Dio _dio = Dio(BaseOptions(
    connectTimeout: const Duration(seconds: 4),
    receiveTimeout: const Duration(seconds: 4),
    followRedirects: true,
    maxRedirects: 4,
    headers: {'User-Agent': 'Mozilla/5.0 (compatible; SaadChatLinkPreview/1.0)', 'Accept': 'text/html'},
  ));

  /// The first link of [text] (without trailing punctuation), or null.
  static String? firstUrl(String text) {
    final match = _urlRegex.firstMatch(text);
    if (match == null) return null;
    var url = match.group(0)!;
    while (url.isNotEmpty && '.,;:!?)]}'.contains(url[url.length - 1])) {
      url = url.substring(0, url.length - 1);
    }
    return Uri.tryParse(url)?.host.isNotEmpty == true ? url : null;
  }

  static String _decode(String value) => value
      .replaceAll('&amp;', '&')
      .replaceAll('&quot;', '"')
      .replaceAll('&#39;', "'")
      .replaceAll('&#x27;', "'")
      .replaceAll('&lt;', '<')
      .replaceAll('&gt;', '>')
      .trim();

  static String? _meta(String html, List<String> names) {
    for (final name in names) {
      final first = RegExp(
        '<meta[^>]+(?:property|name)=["\']$name["\'][^>]*content=["\']([^"\']*)["\']',
        caseSensitive: false,
      ).firstMatch(html);
      if (first != null && first.group(1)!.trim().isNotEmpty) return _decode(first.group(1)!);
      final second = RegExp(
        '<meta[^>]+content=["\']([^"\']*)["\'][^>]*(?:property|name)=["\']$name["\']',
        caseSensitive: false,
      ).firstMatch(html);
      if (second != null && second.group(1)!.trim().isNotEmpty) return _decode(second.group(1)!);
    }
    return null;
  }

  static String _cut(String value, int max) => value.length <= max ? value : '${value.substring(0, max - 1)}…';

  /// null if the page has no usable information or cannot be read in a few seconds.
  static Future<LinkPreview?> fetch(String url) async {
    try {
      final response = await _dio.get<ResponseBody>(
        url,
        options: Options(responseType: ResponseType.stream, validateStatus: (code) => code != null && code < 400),
      );
      final contentType = response.headers.value('content-type') ?? '';
      if (!contentType.toLowerCase().contains('html')) return null;
      final builder = BytesBuilder(copy: false);
      await for (final chunk in response.data!.stream) {
        builder.add(chunk);
        if (builder.length >= _maxBytes) break;
      }
      final html = utf8.decode(builder.takeBytes(), allowMalformed: true);

      var title = _meta(html, ['og:title', 'twitter:title']) ?? '';
      if (title.isEmpty) {
        final t = RegExp('<title[^>]*>([^<]*)</title>', caseSensitive: false).firstMatch(html);
        title = t == null ? '' : _decode(t.group(1)!);
      }
      final description = _meta(html, ['og:description', 'twitter:description', 'description']) ?? '';
      var image = _meta(html, ['og:image', 'twitter:image']) ?? '';
      if (image.isNotEmpty) image = Uri.parse(url).resolve(image).toString();
      final site = _meta(html, ['og:site_name']) ?? Uri.parse(url).host;
      if (title.isEmpty && description.isEmpty) return null;
      return LinkPreview(
        url: url,
        title: _cut(title, 120),
        description: _cut(description, 200),
        imageUrl: image,
        siteName: _cut(site, 60),
      );
    } catch (_) {
      return null;
    }
  }
}
