/// Represents a subtitle track for a media variant.
class SubtitleTrack {
  const SubtitleTrack({
    required this.source,
    this.languageCode,
    required this.isForced,
    required this.isHi,
    this.filePath,
    this.id,
  });

  final String source;
  final String? languageCode;
  final bool isForced;
  final bool isHi;
  final String? filePath;

  /// Subtitle track id from `/api/subtitles/*\/variants`; the DELETE endpoint needs it
  /// (owner console #6 subtitle maintenance). Null on the series inventory (no id in that payload).
  final int? id;

  factory SubtitleTrack.fromJson(Map<String, dynamic> json) {
    // The real variants payload uses `provider` and `path`; older callers send `source`/`filePath`.
    return SubtitleTrack(
      source: (json['source'] as String?) ?? (json['provider'] as String?) ?? 'unknown',
      languageCode: json['languageCode'] as String?,
      isForced: json['isForced'] as bool? ?? false,
      isHi: json['isHi'] as bool? ?? false,
      filePath: (json['filePath'] as String?) ?? (json['path'] as String?),
      id: (json['id'] as num?)?.toInt(),
    );
  }

  String get displayLanguage {
    if (languageCode == null || languageCode!.isEmpty) return 'Unknown';
    return _languageName(languageCode!);
  }

  String get displayLabel {
    final parts = <String>[displayLanguage];
    if (isForced) parts.add('Forced');
    if (isHi) parts.add('HI');
    return parts.join(' · ');
  }
}

/// Represents a subtitle search result from a provider.
class SubtitleSearchResult {
  const SubtitleSearchResult({
    required this.languageCode,
    required this.isForced,
    required this.isHi,
    required this.provider,
    required this.score,
    this.releaseName,
    this.extension,
  });

  final String languageCode;
  final bool isForced;
  final bool isHi;
  final String provider;
  final double score;
  final String? releaseName;
  final String? extension;

  factory SubtitleSearchResult.fromJson(Map<String, dynamic> json) {
    return SubtitleSearchResult(
      languageCode: json['languageCode'] as String? ?? 'unknown',
      isForced: json['isForced'] as bool? ?? false,
      isHi: json['isHi'] as bool? ?? false,
      provider: json['provider'] as String? ?? 'unknown',
      score: (json['score'] as num?)?.toDouble() ?? 0.0,
      releaseName: json['releaseName'] as String?,
      extension: json['extension'] as String?,
    );
  }

  String get displayLanguage => _languageName(languageCode);

  String get displayLabel {
    final parts = <String>[displayLanguage];
    if (isForced) parts.add('Forced');
    if (isHi) parts.add('HI');
    return parts.join(' · ');
  }
}

/// Represents a media variant's subtitle inventory.
class VariantInventory {
  const VariantInventory({
    required this.variantId,
    required this.path,
    required this.subtitleTracks,
    required this.missingSubtitles,
  });

  final int variantId;
  final String path;
  final List<SubtitleTrack> subtitleTracks;
  final List<MissingSubtitle> missingSubtitles;

  factory VariantInventory.fromJson(Map<String, dynamic> json) {
    return VariantInventory(
      variantId: json['variantId'] as int? ?? 0,
      path: json['path'] as String? ?? '',
      subtitleTracks: (json['subtitleTracks'] as List<dynamic>? ?? [])
          .map((e) => SubtitleTrack.fromJson(e as Map<String, dynamic>))
          .toList(),
      missingSubtitles: (json['missingSubtitles'] as List<dynamic>? ?? [])
          .map((e) => MissingSubtitle.fromJson(e as Map<String, dynamic>))
          .toList(),
    );
  }
}

/// Represents a missing subtitle preference.
class MissingSubtitle {
  const MissingSubtitle({
    required this.languageCode,
    required this.isForced,
    required this.isHi,
  });

  final String languageCode;
  final bool isForced;
  final bool isHi;

  factory MissingSubtitle.fromJson(Map<String, dynamic> json) {
    return MissingSubtitle(
      languageCode: json['languageCode'] as String? ?? 'unknown',
      isForced: json['isForced'] as bool? ?? false,
      isHi: json['isHi'] as bool? ?? false,
    );
  }

  String get displayLabel {
    final parts = <String>[_languageName(languageCode)];
    if (isForced) parts.add('Forced');
    if (isHi) parts.add('HI');
    return parts.join(' · ');
  }
}

String _languageName(String code) {
  // Track rows carry ISO 639-2/B codes (`zho`, `eng`) from `.zho.srt` sidecars
  // and embedded tracks; the old two-letter-only map printed the raw code, so
  // the movie detail list read "English / English · HI / ZHO" (UI review round
  // 2, 2026-12-18). Accept two-letter, three-letter and region tags; Chinese
  // reads 中文 to match the 中英 / 中文 subtitle badges. Unknown codes still
  // fall back to the uppercased code rather than a guess.
  final normalized = code.trim().toLowerCase();
  final base = normalized.split(RegExp(r'[-_]')).first;
  const map = {
    'en': 'English',
    'eng': 'English',
    'es': 'Spanish',
    'spa': 'Spanish',
    'fr': 'French',
    'fra': 'French',
    'fre': 'French',
    'de': 'German',
    'deu': 'German',
    'ger': 'German',
    'it': 'Italian',
    'ita': 'Italian',
    'pt': 'Portuguese',
    'por': 'Portuguese',
    'ru': 'Russian',
    'rus': 'Russian',
    'ja': 'Japanese',
    'jpn': 'Japanese',
    'zh': '中文',
    'zho': '中文',
    'chi': '中文',
    'ko': 'Korean',
    'kor': 'Korean',
    'ar': 'Arabic',
    'ara': 'Arabic',
    'hi': 'Hindi',
    'hin': 'Hindi',
    'th': 'Thai',
    'tha': 'Thai',
    'pl': 'Polish',
    'pol': 'Polish',
    'tr': 'Turkish',
    'tur': 'Turkish',
    'nl': 'Dutch',
    'nld': 'Dutch',
    'dut': 'Dutch',
    'sv': 'Swedish',
    'swe': 'Swedish',
    'da': 'Danish',
    'dan': 'Danish',
    'no': 'Norwegian',
    'nor': 'Norwegian',
    'fi': 'Finnish',
    'fin': 'Finnish',
    'cs': 'Czech',
    'ces': 'Czech',
    'cze': 'Czech',
    'hu': 'Hungarian',
    'hun': 'Hungarian',
    'el': 'Greek',
    'ell': 'Greek',
    'gre': 'Greek',
    'he': 'Hebrew',
    'heb': 'Hebrew',
    'id': 'Indonesian',
    'ind': 'Indonesian',
    'vi': 'Vietnamese',
    'vie': 'Vietnamese',
    'uk': 'Ukrainian',
    'ukr': 'Ukrainian',
    'ro': 'Romanian',
    'ron': 'Romanian',
    'rum': 'Romanian',
  };
  return map[base] ?? code.toUpperCase();
}

/// One episode's subtitle state from `GET /api/subtitles/series/:id/variants`.
class SeriesSubtitleEpisode {
  const SeriesSubtitleEpisode({
    required this.episodeId,
    required this.seasonNumber,
    required this.episodeNumber,
    required this.subtitleTracks,
    required this.missingSubtitles,
  });

  final int episodeId;
  final int seasonNumber;
  final int episodeNumber;
  final List<SubtitleTrack> subtitleTracks;
  final List<MissingSubtitle> missingSubtitles;

  factory SeriesSubtitleEpisode.fromJson(Map<String, dynamic> json) {
    return SeriesSubtitleEpisode(
      episodeId: (json['episodeId'] as num?)?.toInt() ?? 0,
      seasonNumber: (json['seasonNumber'] as num?)?.toInt() ?? 0,
      episodeNumber: (json['episodeNumber'] as num?)?.toInt() ?? 0,
      subtitleTracks: (json['subtitleTracks'] as List<dynamic>? ?? [])
          .whereType<Map<String, dynamic>>()
          .map(SubtitleTrack.fromJson)
          .toList(),
      missingSubtitles: (json['missingSubtitles'] as List<dynamic>? ?? [])
          .whereType<Map<String, dynamic>>()
          .map(MissingSubtitle.fromJson)
          .toList(),
    );
  }
}

/// Flattens the series variants payload
/// (`[{seriesId, seasonNumber, episodes: [...]}]`) into an ordered episode list.
List<SeriesSubtitleEpisode> parseSeriesSubtitleInventory(dynamic data) {
  final episodes = <SeriesSubtitleEpisode>[];
  if (data is! List) return episodes;
  for (final season in data) {
    if (season is! Map<String, dynamic>) continue;
    final raw = season['episodes'];
    if (raw is! List) continue;
    for (final episode in raw) {
      if (episode is Map<String, dynamic>) {
        episodes.add(SeriesSubtitleEpisode.fromJson(episode));
      }
    }
  }
  episodes.sort((a, b) {
    final season = a.seasonNumber.compareTo(b.seasonNumber);
    return season != 0 ? season : a.episodeNumber.compareTo(b.episodeNumber);
  });
  return episodes;
}
