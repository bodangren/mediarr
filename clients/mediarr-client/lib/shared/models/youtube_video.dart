/// One downloaded YouTube video (track feature_youtube_library_20261107).
///
/// Its own model, not a Movie/Episode: the library has its own retention and playback state and must
/// never appear in movie/TV Continue Watching.
class YoutubeVideo {
  const YoutubeVideo({
    required this.id,
    required this.videoId,
    required this.title,
    required this.streamUrl,
    required this.thumbUrl,
    this.channel,
    this.durationSeconds,
    this.isWatched = false,
    this.position = 0,
    this.ageLabel,
    this.isNew = false,
    this.publishedAt,
  });

  final int id;
  final String videoId;
  final String title;
  final String streamUrl;
  final String thumbUrl;
  final String? channel;
  final int? durationSeconds;
  final bool isWatched;
  final int position;

  /// Relative age from `/api/youtube/latest` ("today", "2h", "yesterday", "3d", "archive").
  /// Null on the plain library endpoint, which has no freshness contract; the
  /// All videos grid derives the NEW badge from [publishedAt] via
  /// [withLocalFreshness] (UI review round 2, 2026-12-18).
  final String? ageLabel;

  /// True when the episode was published inside the 24-hour NEW window.
  final bool isNew;

  /// Publish instant from the list endpoint (`publishedAt`). Null for archive
  /// imports without a date.
  final DateTime? publishedAt;

  /// Fills [ageLabel]/[isNew] for a row from the plain library endpoint.
  ///
  /// `/api/youtube/videos` sends `publishedAt` but not the freshness fields
  /// (only `/api/youtube/latest` does), so the All videos grid showed the
  /// header's "7 new" with nothing marked. Mirrors the server's
  /// `YoutubeFreshness` contract: NEW = published inside 24 h, "today" under
  /// 22 h else "yesterday". Older rows are left untouched (no age badge).
  YoutubeVideo withLocalFreshness(DateTime now) {
    final published = publishedAt;
    if (published == null) return this;
    final age = now.difference(published);
    if (age.isNegative || age >= const Duration(hours: 24)) return this;
    final label = age < const Duration(hours: 22) ? 'today' : 'yesterday';
    return YoutubeVideo(
      id: id,
      videoId: videoId,
      title: title,
      streamUrl: streamUrl,
      thumbUrl: thumbUrl,
      channel: channel,
      durationSeconds: durationSeconds,
      isWatched: isWatched,
      position: position,
      ageLabel: label,
      isNew: true,
      publishedAt: publishedAt,
    );
  }

  String get channelName {
    final value = channel?.trim();
    return value == null || value.isEmpty ? 'Uncategorized' : value;
  }

  String get durationLabel {
    final total = durationSeconds ?? 0;
    if (total <= 0) return '';
    final minutes = total ~/ 60;
    final seconds = (total % 60).toString().padLeft(2, '0');
    return '$minutes:$seconds';
  }

  factory YoutubeVideo.fromJson(Map<String, dynamic> json) {
    return YoutubeVideo(
      id: json['id'] as int,
      videoId: json['videoId'] as String? ?? '',
      title: json['title'] as String? ?? '',
      streamUrl: json['streamUrl'] as String? ?? '',
      thumbUrl: json['thumbUrl'] as String? ?? '',
      channel: json['channel'] as String?,
      durationSeconds: (json['durationSeconds'] as num?)?.toInt(),
      isWatched: json['isWatched'] as bool? ?? false,
      position: (json['position'] as num?)?.toInt() ?? 0,
      ageLabel: json['ageLabel'] as String?,
      isNew: json['isNew'] as bool? ?? false,
      publishedAt: json['publishedAt'] is String
          ? DateTime.tryParse(json['publishedAt'] as String)
          : null,
    );
  }
}

/// YouTube download queue health (`/api/youtube/queue`), shown alongside the library so the owner can
/// see why new videos are not appearing without opening the SPA.
class YoutubeQueueSummary {
  const YoutubeQueueSummary({
    required this.available,
    required this.pending,
    required this.downloading,
    required this.failed,
    required this.retrying,
    required this.exhausted,
    required this.quarantined,
    required this.total,
  });

  factory YoutubeQueueSummary.fromJson(Map<String, dynamic> json) {
    int asInt(String key) => (json[key] as num?)?.toInt() ?? 0;
    return YoutubeQueueSummary(
      available: asInt('available'),
      pending: asInt('pending'),
      downloading: asInt('downloading'),
      failed: asInt('failed'),
      retrying: asInt('retrying'),
      exhausted: asInt('exhausted'),
      quarantined: asInt('quarantined'),
      total: asInt('total'),
    );
  }

  final int available;
  final int pending;
  final int downloading;
  final int failed;
  final int retrying;
  final int exhausted;
  final int quarantined;
  final int total;

  String get summaryLine {
    final parts = <String>[
      '$available available',
      if (pending > 0) '$pending pending',
      if (downloading > 0) '$downloading downloading',
      if (retrying > 0) '$retrying retrying',
      if (exhausted > 0) '$exhausted on weekly retry',
      if (quarantined > 0) '$quarantined quarantined',
    ];
    return parts.join(' · ');
  }
}

/// The podcast surface (`/api/youtube/latest`): newest episodes across sources plus
/// how many landed inside the 24-hour NEW window.
class YoutubeLatestPage {
  const YoutubeLatestPage({required this.items, required this.newCount});

  factory YoutubeLatestPage.fromJson(Map<String, dynamic> json) {
    final items = (json['items'] as List<dynamic>? ?? const [])
        .map((entry) => YoutubeVideo.fromJson(entry as Map<String, dynamic>))
        .toList();
    return YoutubeLatestPage(items: items, newCount: (json['newCount'] as num?)?.toInt() ?? 0);
  }

  final List<YoutubeVideo> items;
  final int newCount;
}

/// One page of the YouTube library query (`total` powers "play all"/counts).
class YoutubeVideoPage {
  const YoutubeVideoPage({required this.items, required this.total, required this.offset});

  final List<YoutubeVideo> items;
  final int total;
  final int offset;

  factory YoutubeVideoPage.fromJson(Map<String, dynamic> json) => YoutubeVideoPage(
        items: (json['items'] as List<dynamic>? ?? const [])
            .map((item) => YoutubeVideo.fromJson(item as Map<String, dynamic>))
            .toList(),
        total: (json['total'] as num?)?.toInt() ?? 0,
        offset: (json['offset'] as num?)?.toInt() ?? 0,
      );
}

/// One YouTube source (`GET /api/youtube/subscriptions`), managed from the TV manage screen
/// (owner console #6, 2026-12-20).
class YoutubeSubscription {
  const YoutubeSubscription({
    required this.id,
    required this.kind,
    required this.url,
    this.title,
    this.enabled = true,
    this.lastPolledAt,
    this.lastError,
    this.added,
  });

  final int id;
  final String kind;
  final String url;
  final String? title;
  final bool enabled;
  final String? lastPolledAt;
  final String? lastError;
  final String? added;

  String get displayName {
    final value = title?.trim();
    return value == null || value.isEmpty ? url : value;
  }

  factory YoutubeSubscription.fromJson(Map<String, dynamic> json) {
    return YoutubeSubscription(
      id: (json['id'] as num?)?.toInt() ?? 0,
      kind: json['kind'] as String? ?? 'CHANNEL',
      url: json['url'] as String? ?? '',
      title: json['title'] as String?,
      enabled: json['enabled'] as bool? ?? true,
      lastPolledAt: json['lastPolledAt'] is String ? json['lastPolledAt'] as String : null,
      lastError: json['lastError'] as String?,
      added: json['added'] is String ? json['added'] as String : null,
    );
  }
}

/// One row of `GET /api/youtube/queue/videos?status=…` (failed or pending downloads).
class YoutubeQueueVideo {
  const YoutubeQueueVideo({
    required this.id,
    required this.title,
    required this.status,
    this.videoId = '',
    this.channel,
    this.attempts = 0,
    this.error,
  });

  final int id;
  final String videoId;
  final String title;
  final String status;
  final String? channel;
  final int attempts;
  final String? error;

  factory YoutubeQueueVideo.fromJson(Map<String, dynamic> json) {
    return YoutubeQueueVideo(
      id: (json['id'] as num?)?.toInt() ?? 0,
      videoId: json['videoId'] as String? ?? '',
      title: json['title'] as String? ?? '',
      status: json['status'] as String? ?? '',
      channel: json['channel'] as String?,
      attempts: (json['attempts'] as num?)?.toInt() ?? 0,
      error: json['error'] as String?,
    );
  }
}
