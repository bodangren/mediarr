import 'package:flutter_test/flutter_test.dart';
import 'package:mediarr_client/shared/models/youtube_video.dart';

/// UI review round 2 (2026-12-18): the header counted "7 new" but the All
/// videos grid marks nothing because the list endpoint carries `publishedAt`
/// but not `isNew`/`ageLabel` (only `/api/youtube/latest` does). The client
/// derives the badge with the server's 24 h NEW window.
void main() {
  final now = DateTime.utc(2026, 12, 18, 12);

  YoutubeVideo video({DateTime? publishedAt}) => YoutubeVideo(
        id: 1,
        videoId: 'a',
        title: 'Episode',
        streamUrl: '/s/1',
        thumbUrl: '',
        publishedAt: publishedAt,
      );

  group('YoutubeVideo.withLocalFreshness', () {
    test('an episode published inside 24 h becomes NEW · today', () {
      final fresh = video(publishedAt: now.subtract(const Duration(hours: 1)))
          .withLocalFreshness(now);
      expect(fresh.isNew, isTrue);
      expect(fresh.ageLabel, 'today');
    });

    test('an episode 22–24 h old is NEW · yesterday (server contract)', () {
      final fresh = video(publishedAt: now.subtract(const Duration(hours: 23)))
          .withLocalFreshness(now);
      expect(fresh.isNew, isTrue);
      expect(fresh.ageLabel, 'yesterday');
    });

    test('an older episode stays unmarked', () {
      final old = video(publishedAt: now.subtract(const Duration(days: 5)))
          .withLocalFreshness(now);
      expect(old.isNew, isFalse);
      expect(old.ageLabel, isNull,
          reason: 'Older All-videos cards stay clean; only the 24 h window is flagged.');
    });

    test('an undated archive import stays unmarked', () {
      final undated = video().withLocalFreshness(now);
      expect(undated.isNew, isFalse);
      expect(undated.ageLabel, isNull);
    });

    test('a future-dated episode is not NEW', () {
      final future = video(publishedAt: now.add(const Duration(hours: 1)))
          .withLocalFreshness(now);
      expect(future.isNew, isFalse);
    });
  });

  test('fromJson parses publishedAt', () {
    final parsed = YoutubeVideo.fromJson({
      'id': 5,
      'videoId': 'v',
      'title': 'T',
      'streamUrl': '/s/5',
      'thumbUrl': '',
      'publishedAt': '2026-12-18T04:15:33.000Z',
      'isNew': false,
    });
    expect(parsed.publishedAt, DateTime.utc(2026, 12, 18, 4, 15, 33));
  });
}
