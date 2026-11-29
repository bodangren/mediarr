/// One TMDB "similar" title with local availability (server: SimilarTitlesService).
class SimilarTitle {
  const SimilarTitle({
    required this.mediaType,
    required this.tmdbId,
    required this.title,
    required this.year,
    required this.posterUrl,
    required this.overview,
    required this.inLibrary,
    required this.libraryId,
  });

  factory SimilarTitle.fromJson(Map<String, dynamic> json) {
    return SimilarTitle(
      mediaType: json['mediaType'] as String? ?? 'MOVIE',
      tmdbId: (json['tmdbId'] as num?)?.toInt() ?? 0,
      title: json['title'] as String? ?? '',
      year: (json['year'] as num?)?.toInt(),
      posterUrl: json['posterUrl'] as String?,
      overview: json['overview'] as String?,
      inLibrary: json['inLibrary'] as bool? ?? false,
      libraryId: (json['libraryId'] as num?)?.toInt(),
    );
  }

  final String mediaType;
  final int tmdbId;
  final String title;
  final int? year;
  final String? posterUrl;
  final String? overview;
  final bool inLibrary;
  final int? libraryId;
}
