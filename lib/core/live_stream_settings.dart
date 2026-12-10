class LiveStreamSettings {
  const LiveStreamSettings({
    required this.title,
    required this.youtubeUrl,
    required this.isLive,
  });

  static const hidden = LiveStreamSettings(
    title: 'Church Live Stream',
    youtubeUrl: '',
    isLive: false,
  );

  final String title;
  final String youtubeUrl;
  final bool isLive;

  factory LiveStreamSettings.fromRow(Map<String, dynamic>? row) {
    final title = row?['title'];
    final youtubeUrl = row?['youtube_url'];

    return LiveStreamSettings(
      title: title is String && title.trim().isNotEmpty
          ? title.trim()
          : hidden.title,
      youtubeUrl: youtubeUrl is String ? youtubeUrl.trim() : '',
      isLive: row?['is_live'] == true,
    );
  }

  String? get videoId => youtubeVideoId(youtubeUrl);

  bool get canWatch => isLive && videoId != null;
}

String? youtubeVideoId(String value) {
  final uri = Uri.tryParse(value.trim());
  if (uri == null || uri.scheme != 'https') return null;

  final host = uri.host.toLowerCase();
  if (!const {
    'youtube.com',
    'www.youtube.com',
    'm.youtube.com',
    'youtu.be',
  }.contains(host)) {
    return null;
  }

  final segments = uri.pathSegments;
  final id = switch (host) {
    'youtu.be' => segments.firstOrNull,
    _ when uri.path == '/watch' => uri.queryParameters['v'],
    _
        when segments.length > 1 &&
            const {'live', 'embed', 'shorts'}.contains(segments.first) =>
      segments[1],
    _ => null,
  };

  return id != null && RegExp(r'^[A-Za-z0-9_-]{11}$').hasMatch(id) ? id : null;
}
