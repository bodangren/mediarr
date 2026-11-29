import 'package:flutter_test/flutter_test.dart';
import 'package:mediarr_client/shared/services/subtitle_search_path.dart';

/// Owner request 2026-11-29: "Search subtitles" context menus on movies, collections, series,
/// seasons and episodes. The TV client must hit the matching automation endpoint for each surface.
void main() {
  test('maps every context-menu surface to its subtitle automation route', () {
    expect(subtitleSearchPath(movieId: 7), '/api/subtitles/movie/7/search');
    expect(subtitleSearchPath(collectionId: 3), '/api/subtitles/collection/3/search');
    expect(subtitleSearchPath(episodeId: 11), '/api/subtitles/episode/11/search');
    expect(
      subtitleSearchPath(seriesId: 2, seasonNumber: 4),
      '/api/subtitles/series/2/season/4/search',
    );
    expect(subtitleSearchPath(seriesId: 2), '/api/subtitles/series/2/search');
  });

  test('rejects an empty target instead of calling a random route', () {
    expect(() => subtitleSearchPath(), throwsArgumentError);
  });
}
