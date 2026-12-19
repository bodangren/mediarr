/// One row of the server's `/api/media/wanted` list: a monitored movie with no file, or a missing
/// episode of a monitored series (API review item #1, 2026-12-19).
class WantedItem {
  const WantedItem({
    required this.type,
    required this.id,
    required this.title,
    this.seriesId,
    this.seriesTitle,
    this.seasonNumber,
    this.episodeNumber,
    this.monitored = true,
    this.airDateUtc,
    this.addedAt,
    this.tmdbId,
    this.year,
  });

  /// `movie` or `episode`.
  final String type;
  final int id;
  final String title;
  final int? seriesId;
  final String? seriesTitle;
  final int? seasonNumber;
  final int? episodeNumber;
  final bool monitored;
  final DateTime? airDateUtc;
  final DateTime? addedAt;
  final int? tmdbId;
  final int? year;

  bool get isEpisode => type == 'episode';
  bool get isMovie => type == 'movie';

  /// Season 0 = specials (S00Exx). The engine's wanted list puts them first; the TV lists them
  /// last because they are rarely downloadable and were 817 of 1186 rows on 2026-12-19.
  bool get isSpecial => isEpisode && (seasonNumber ?? 0) == 0;

  /// `S02E04` for an episode; empty for a movie.
  String get code {
    if (!isEpisode) return '';
    final s = (seasonNumber ?? 0).toString().padLeft(2, '0');
    final e = (episodeNumber ?? 0).toString().padLeft(2, '0');
    return 'S${s}E$e';
  }

  /// Main line of the TV row.
  String get heading {
    if (isEpisode) {
      final series = (seriesTitle ?? '').trim();
      final head = series.isEmpty ? code : '$series · $code';
      final epTitle = title.trim();
      return epTitle.isEmpty ? head : '$head · $epTitle';
    }
    return year != null ? '$title ($year)' : title;
  }

  /// Secondary line of the TV row.
  String get subline {
    if (isEpisode) {
      final air = airDateUtc;
      if (air == null) return 'Missing episode';
      return 'Missing episode · aired ${air.year}-${_two(air.month)}-${_two(air.day)}';
    }
    return 'Missing movie';
  }

  static String _two(int n) => n.toString().padLeft(2, '0');

  static DateTime? _parseDate(dynamic value) {
    if (value == null) return null;
    if (value is DateTime) return value;
    if (value is String) return DateTime.tryParse(value)?.toLocal();
    if (value is num) {
      // Unix seconds or milliseconds.
      final ms = value.abs() < 100000000000 ? value.toInt() * 1000 : value.toInt();
      return DateTime.fromMillisecondsSinceEpoch(ms);
    }
    return null;
  }

  factory WantedItem.fromJson(Map<String, dynamic> json) {
    return WantedItem(
      type: (json['type'] as String? ?? '').toLowerCase(),
      id: (json['id'] as num?)?.toInt() ?? 0,
      title: json['title'] as String? ?? 'Unknown',
      seriesId: (json['seriesId'] as num?)?.toInt(),
      seriesTitle: json['seriesTitle'] as String?,
      seasonNumber: (json['seasonNumber'] as num?)?.toInt(),
      episodeNumber: (json['episodeNumber'] as num?)?.toInt(),
      monitored: json['monitored'] as bool? ?? true,
      airDateUtc: _parseDate(json['airDateUtc']),
      addedAt: _parseDate(json['addedAt']),
      tmdbId: (json['tmdbId'] as num?)?.toInt(),
      year: (json['year'] as num?)?.toInt(),
    );
  }
}

/// `/api/media/wanted` page: the rows plus the server's total (the TV shows the first page).
class WantedList {
  const WantedList({required this.items, required this.totalCount});

  final List<WantedItem> items;
  final int totalCount;
}
