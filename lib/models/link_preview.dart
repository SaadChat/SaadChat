/// A link preview card (title, description, picture) of the first link in a message.
/// It is made on the SENDER's phone, so the people who receive the message never contact the website.
class LinkPreview {
  const LinkPreview({
    required this.url,
    this.title = '',
    this.description = '',
    this.imageUrl = '',
    this.siteName = '',
  });

  final String url;
  final String title;
  final String description;
  final String imageUrl;
  final String siteName;

  Map<String, Object?> toMap() => {
        'url': url,
        'title': title,
        'description': description,
        'imageUrl': imageUrl,
        'siteName': siteName,
      };

  static LinkPreview? fromMap(dynamic value) {
    if (value is! Map) return null;
    final url = (value['url'] ?? '') as String;
    if (url.isEmpty) return null;
    return LinkPreview(
      url: url,
      title: (value['title'] ?? '') as String,
      description: (value['description'] ?? '') as String,
      imageUrl: (value['imageUrl'] ?? '') as String,
      siteName: (value['siteName'] ?? '') as String,
    );
  }
}
