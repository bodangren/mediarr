import 'package:flutter_test/flutter_test.dart';
import 'package:mediarr_client/shared/models/library_item.dart';

void main() {
  test('parses a movie library item', () {
    final item = LibraryItem.fromJson(const {
      'id': 1,
      'title': 'Inception',
      'type': 'movie',
      'year': 2010,
      'posterUrl': '/p.jpg',
      'backdropUrl': '/b.jpg',
      'added': '2026-12-01T10:00:00.000Z',
    });

    expect(item.type, 'movie');
    expect(item.year, 2010);
    expect(item.added, isNotNull);
    expect(item.seriesTitle, isNull);
  });

  test('parses the series context of a type=episode feed item', () {
    final item = LibraryItem.fromJson(const {
      'id': 5032,
      'title': 'Fortress of Solitude',
      'type': 'episode',
      'seriesId': 7,
      'seriesTitle': 'Shrinking',
      'seasonNumber': 1,
      'episodeNumber': 2,
      'posterUrl': '/shrinking-poster.jpg',
      'backdropUrl': '/shrinking-backdrop.jpg',
    });

    expect(item.type, 'episode');
    expect(item.seriesId, 7, reason: 'Home needs the series id to build the next-episode queue');
    expect(item.seriesTitle, 'Shrinking');
    expect(item.seasonNumber, 1);
    expect(item.episodeNumber, 2);
    expect(item.toJson()['seriesId'], 7);
    expect(item.toJson()['seriesTitle'], 'Shrinking');
  });
}
