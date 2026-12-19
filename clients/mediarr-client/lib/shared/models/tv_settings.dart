// TV-safe settings models (owner console #3, 2026-12-19). They mirror the redacted projections of
// `GET/PATCH /api/settings/client` and `GET/PUT /api/settings/subtitles`; provider keys are
// write-only there and never appear in these models.

class TvTorrentLimits {
  const TvTorrentLimits({
    this.maxActiveDownloads = 3,
    this.maxActiveSeeds = 3,
    this.globalDownloadLimitKbps,
    this.globalUploadLimitKbps,
    this.seedRatioLimit = 0,
    this.seedTimeLimitMinutes = 0,
    this.seedLimitAction = 'pause',
  });

  final int maxActiveDownloads;
  final int maxActiveSeeds;
  final int? globalDownloadLimitKbps;
  final int? globalUploadLimitKbps;
  final double seedRatioLimit;
  final int seedTimeLimitMinutes;

  /// `pause` or `remove`.
  final String seedLimitAction;

  factory TvTorrentLimits.fromJson(Map<String, dynamic> json) {
    return TvTorrentLimits(
      maxActiveDownloads: (json['maxActiveDownloads'] as num?)?.toInt() ?? 3,
      maxActiveSeeds: (json['maxActiveSeeds'] as num?)?.toInt() ?? 3,
      globalDownloadLimitKbps: (json['globalDownloadLimitKbps'] as num?)?.toInt(),
      globalUploadLimitKbps: (json['globalUploadLimitKbps'] as num?)?.toInt(),
      seedRatioLimit: (json['seedRatioLimit'] as num?)?.toDouble() ?? 0,
      seedTimeLimitMinutes: (json['seedTimeLimitMinutes'] as num?)?.toInt() ?? 0,
      seedLimitAction: json['seedLimitAction'] as String? ?? 'pause',
    );
  }
}

class TvStreaming {
  const TvStreaming({this.watchedThreshold = 0.9, this.discoveryEnabled = true});

  /// Fraction of the runtime after which an item is considered watched (0 < x <= 1).
  final double watchedThreshold;
  final bool discoveryEnabled;

  factory TvStreaming.fromJson(Map<String, dynamic> json) {
    return TvStreaming(
      watchedThreshold: (json['watchedThreshold'] as num?)?.toDouble() ?? 0.9,
      discoveryEnabled: json['discoveryEnabled'] as bool? ?? true,
    );
  }
}

/// The redacted TV projection of `GET /api/settings/client`.
class TvSettings {
  const TvSettings({
    this.wantedLanguages = const [],
    this.torrentLimits = const TvTorrentLimits(),
    this.streaming = const TvStreaming(),
  });

  final List<String> wantedLanguages;
  final TvTorrentLimits torrentLimits;
  final TvStreaming streaming;

  factory TvSettings.fromJson(Map<String, dynamic> json) {
    final languages = json['wantedLanguages'];
    return TvSettings(
      wantedLanguages: languages is List
          ? languages.whereType<String>().toList()
          : const [],
      torrentLimits: json['torrentLimits'] is Map
          ? TvTorrentLimits.fromJson(
              Map<String, dynamic>.from(json['torrentLimits'] as Map))
          : const TvTorrentLimits(),
      streaming: json['streaming'] is Map
          ? TvStreaming.fromJson(
              Map<String, dynamic>.from(json['streaming'] as Map))
          : const TvStreaming(),
    );
  }
}

/// One subtitle provider's status from `GET /api/settings/subtitles` — no key is ever included.
class SubtitleProviderStatus {
  const SubtitleProviderStatus({
    required this.id,
    required this.name,
    required this.available,
    required this.configured,
    required this.status,
    this.unavailableReason,
  });

  final String id;
  final String name;
  final bool available;
  final bool configured;

  /// `active`, `disabled` or `unavailable`.
  final String status;
  final String? unavailableReason;

  bool get isEmbedded => id == 'embedded';
  bool get isActive => status == 'active';

  String get statusLabel {
    if (status == 'active') return 'Active';
    if (status == 'unavailable') {
      return unavailableReason != null && unavailableReason!.isNotEmpty
          ? 'Unavailable — $unavailableReason'
          : 'Unavailable';
    }
    return configured ? 'Disabled' : 'Disabled — no key configured';
  }

  factory SubtitleProviderStatus.fromJson(Map<String, dynamic> json) {
    return SubtitleProviderStatus(
      id: json['id'] as String? ?? '',
      name: json['name'] as String? ?? '',
      available: json['available'] as bool? ?? false,
      configured: json['configured'] as bool? ?? false,
      status: json['status'] as String? ?? 'unavailable',
      unavailableReason: json['unavailableReason'] as String?,
    );
  }
}

/// `GET /api/settings/subtitles` view: wanted-language priority + provider statuses.
class SubtitleSettings {
  const SubtitleSettings({this.wantedLanguages = const [], this.providers = const []});

  final List<String> wantedLanguages;
  final List<SubtitleProviderStatus> providers;

  factory SubtitleSettings.fromJson(Map<String, dynamic> json) {
    final languages = json['wantedLanguages'];
    final providers = json['providers'];
    return SubtitleSettings(
      wantedLanguages: languages is List
          ? languages.whereType<String>().toList()
          : const [],
      providers: providers is List
          ? providers
              .whereType<Map>()
              .map((p) => SubtitleProviderStatus.fromJson(
                  Map<String, dynamic>.from(p)))
              .toList()
          : const [],
    );
  }
}

/// Common subtitle languages, matching the SPA's `COMMON_LANGUAGES` list (order = picker order).
const List<({String code, String name})> kCommonSubtitleLanguages = [
  (code: 'en', name: 'English'),
  (code: 'zh', name: 'Chinese'),
  (code: 'th', name: 'Thai'),
  (code: 'es', name: 'Spanish'),
  (code: 'fr', name: 'French'),
  (code: 'de', name: 'German'),
  (code: 'it', name: 'Italian'),
  (code: 'pt', name: 'Portuguese'),
  (code: 'ru', name: 'Russian'),
  (code: 'ja', name: 'Japanese'),
  (code: 'ko', name: 'Korean'),
  (code: 'ar', name: 'Arabic'),
  (code: 'hi', name: 'Hindi'),
  (code: 'nl', name: 'Dutch'),
  (code: 'pl', name: 'Polish'),
  (code: 'sv', name: 'Swedish'),
  (code: 'da', name: 'Danish'),
  (code: 'no', name: 'Norwegian'),
  (code: 'fi', name: 'Finnish'),
  (code: 'el', name: 'Greek'),
  (code: 'tr', name: 'Turkish'),
  (code: 'cs', name: 'Czech'),
  (code: 'hu', name: 'Hungarian'),
  (code: 'ro', name: 'Romanian'),
  (code: 'uk', name: 'Ukrainian'),
  (code: 'he', name: 'Hebrew'),
  (code: 'vi', name: 'Vietnamese'),
  (code: 'id', name: 'Indonesian'),
  (code: 'ms', name: 'Malay'),
  (code: 'bg', name: 'Bulgarian'),
  (code: 'sr', name: 'Serbian'),
  (code: 'hr', name: 'Croatian'),
  (code: 'sk', name: 'Slovak'),
  (code: 'sl', name: 'Slovenian'),
  (code: 'et', name: 'Estonian'),
  (code: 'lv', name: 'Latvian'),
  (code: 'lt', name: 'Lithuanian'),
];

/// Human name for a wanted-language code; unknown codes are shown as-is.
String subtitleLanguageName(String code) {
  for (final language in kCommonSubtitleLanguages) {
    if (language.code == code) return language.name;
  }
  return code;
}
