import 'package:flutter_test/flutter_test.dart';

import 'package:divine_passport/core/live_stream_settings.dart';

void main() {
  group('LiveStreamSettings', () {
    test('enables valid live YouTube links from the admin settings row', () {
      final settings = LiveStreamSettings.fromRow({
        'title': ' Sunday service ',
        'youtube_url': 'https://www.youtube.com/live/abcDEFGhijk?feature=share',
        'is_live': true,
      });

      expect(settings.title, 'Sunday service');
      expect(settings.videoId, 'abcDEFGhijk');
      expect(settings.canWatch, isTrue);
    });

    test('keeps hidden or invalid streams unavailable', () {
      final hidden = LiveStreamSettings.fromRow({
        'title': 'Church Live Stream',
        'youtube_url': 'https://youtu.be/abcDEFGhijk',
        'is_live': false,
      });
      final invalid = LiveStreamSettings.fromRow({
        'youtube_url': 'https://example.com/watch?v=abcDEFGhijk',
        'is_live': true,
      });

      expect(hidden.canWatch, isFalse);
      expect(invalid.canWatch, isFalse);
      expect(LiveStreamSettings.fromRow(null).canWatch, isFalse);
    });

    test('accepts supported YouTube link formats and rejects unsafe links', () {
      expect(youtubeVideoId('https://youtu.be/abcDEFGhijk'), 'abcDEFGhijk');
      expect(
        youtubeVideoId('https://www.youtube.com/watch?v=abcDEFGhijk'),
        'abcDEFGhijk',
      );
      expect(youtubeVideoId('http://youtu.be/abcDEFGhijk'), isNull);
      expect(youtubeVideoId('https://youtube.com/live/not-a-video-id'), isNull);
    });
  });
}
