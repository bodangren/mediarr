import 'subtitle_availability.dart';

/// Unified model for library grid items (movies or series).
class LibraryItem {
  const LibraryItem({
    required this.id,
    required this.title,
    required this.type,
    this.year,
    this.posterUrl,
    this.backdropUrl,
    this.status,
    this.monitored = false,
    this.added,
    this.overview,
    this.subtitleAvailability,
    this.seriesId,
    this.seriesTitle,
    this.seasonNumber,
    this.episodeNumber,
  });

  final int id;
  final String title;
  final String type;
  final int? year;
  final String? posterUrl;

  /// Landscape art (`backdropUrl` on the media-library response).
  final String? backdropUrl;
  final String? status;
  final bool monitored;
  final DateTime? added;
  final String? overview;

  /// Subtitle availability when the payload carries it; null when the endpoint
  /// omits it (`/api/media/library` does today). A null value means "unknown",
  /// so a badge must be hidden rather than rendered as missing.
  final SubtitleAvailability? subtitleAvailability;

  /// Episode-only context from the `type=episode` library feed (owner home rows 2026-12-05).
  /// The feed already sends the series id; playback needs it to build the next-episode queue
  /// when an episode is started straight from Home (2026-12-19).
  final int? seriesId;
  final String? seriesTitle;
  final int? seasonNumber;
  final int? episodeNumber;

  factory LibraryItem.fromJson(Map<String, dynamic> json) {
    return LibraryItem(
      id: json['id'] as int,
      title: json['title'] as String,
      type: json['type'] as String,
      year: json['year'] as int?,
      posterUrl: json['posterUrl'] as String?,
      backdropUrl: json['backdropUrl'] as String?,
      status: json['status'] as String?,
      monitored: json['monitored'] as bool? ?? false,
      added: DateTime.tryParse(json['added'] as String? ?? ''),
      overview: json['overview'] as String?,
      subtitleAvailability: json['subtitleAvailability'] == null
          ? null
          : SubtitleAvailability.fromJson(json['subtitleAvailability']),
      seriesId: (json['seriesId'] as num?)?.toInt(),
      seriesTitle: json['seriesTitle'] as String?,
      seasonNumber: (json['seasonNumber'] as num?)?.toInt(),
      episodeNumber: (json['episodeNumber'] as num?)?.toInt(),
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'title': title,
      'type': type,
      'year': year,
      'posterUrl': posterUrl,
      'backdropUrl': backdropUrl,
      'status': status,
      'monitored': monitored,
      'added': added?.toIso8601String(),
      'overview': overview,
      'subtitleAvailability': subtitleAvailability?.toJson(),
      if (seriesId != null) 'seriesId': seriesId,
      if (seriesTitle != null) 'seriesTitle': seriesTitle,
      if (seasonNumber != null) 'seasonNumber': seasonNumber,
      if (episodeNumber != null) 'episodeNumber': episodeNumber,
    };
  }
}
