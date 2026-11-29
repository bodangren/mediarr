/// Which subtitle-automation endpoint a TV context-menu action targets (owner request 2026-11-29:
/// "Search subtitles" on movies, collections, series, seasons and episodes).
///
/// Pure so the five surface → route mapping is unit-testable without a network device.
String subtitleSearchPath({
  int? movieId,
  int? seriesId,
  int? seasonNumber,
  int? episodeId,
  int? collectionId,
}) {
  if (movieId != null) return '/api/subtitles/movie/$movieId/search';
  if (collectionId != null) return '/api/subtitles/collection/$collectionId/search';
  if (episodeId != null) return '/api/subtitles/episode/$episodeId/search';
  if (seriesId != null && seasonNumber != null) {
    return '/api/subtitles/series/$seriesId/season/$seasonNumber/search';
  }
  if (seriesId != null) return '/api/subtitles/series/$seriesId/search';
  throw ArgumentError('one subtitle-search target is required');
}
