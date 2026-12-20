/// Music domain models (track feature_music_library_20261107). Kept separate from Movie/Episode so
/// music state never leaks into Continue Watching.
class MusicArtist {
  const MusicArtist({required this.id, required this.name, this.albumCount = 0, this.trackCount = 0});

  final int id;
  final String name;
  final int albumCount;
  final int trackCount;

  factory MusicArtist.fromJson(Map<String, dynamic> json) => MusicArtist(
        id: json['id'] as int,
        name: json['name'] as String? ?? 'Unknown Artist',
        albumCount: (json['albumCount'] as num?)?.toInt() ?? 0,
        trackCount: (json['trackCount'] as num?)?.toInt() ?? 0,
      );
}

class MusicAlbum {
  const MusicAlbum({
    required this.id,
    required this.artistId,
    required this.title,
    this.year,
    this.trackCount = 0,
    this.artworkUrl,
  });

  final int id;
  final int artistId;
  final String title;
  final int? year;
  final int trackCount;
  final String? artworkUrl;

  factory MusicAlbum.fromJson(Map<String, dynamic> json) => MusicAlbum(
        id: json['id'] as int,
        artistId: (json['artistId'] as num?)?.toInt() ?? 0,
        title: json['title'] as String? ?? 'Unknown Album',
        year: (json['year'] as num?)?.toInt(),
        trackCount: (json['trackCount'] as num?)?.toInt() ?? 0,
        artworkUrl: json['artworkUrl'] as String?,
      );
}

class MusicTrack {
  const MusicTrack({
    required this.id,
    required this.title,
    required this.albumId,
    required this.artistId,
    this.trackNumber,
    this.discNumber,
    this.durationSeconds,
    this.isPlayed = false,
    this.playCount = 0,
    this.artistName,
    this.albumTitle,
    this.albumArtworkUrl,
    this.lastPlayedAt,
    this.loudnessLufs,
  });

  final int id;
  final String title;
  final int albumId;
  final int artistId;
  final int? trackNumber;
  final int? discNumber;
  final int? durationSeconds;
  final bool isPlayed;
  final int playCount;
  final String? artistName;
  final String? albumTitle;
  final String? albumArtworkUrl;
  final DateTime? lastPlayedAt;

  /// Integrated loudness measured by the engine (LUFS). Music masters sit around -10 LUFS while
  /// the library's films sit around -23, so playback is trimmed to the film level (see
  /// `music_loudness.dart`).
  final double? loudnessLufs;

  String get durationLabel {
    final total = durationSeconds ?? 0;
    if (total <= 0) return '';
    final minutes = total ~/ 60;
    final seconds = (total % 60).toString().padLeft(2, '0');
    return '$minutes:$seconds';
  }

  factory MusicTrack.fromJson(Map<String, dynamic> json) => MusicTrack(
        id: json['id'] as int,
        title: json['title'] as String? ?? 'Unknown Track',
        albumId: (json['albumId'] as num?)?.toInt() ?? 0,
        artistId: (json['artistId'] as num?)?.toInt() ?? 0,
        trackNumber: (json['trackNumber'] as num?)?.toInt(),
        discNumber: (json['discNumber'] as num?)?.toInt(),
        durationSeconds: (json['durationSeconds'] as num?)?.toInt(),
        isPlayed: json['isPlayed'] as bool? ?? false,
        playCount: (json['playCount'] as num?)?.toInt() ?? 0,
        artistName: json['artistName'] as String?,
        albumTitle: json['albumTitle'] as String?,
        albumArtworkUrl: json['albumArtworkUrl'] as String?,
        lastPlayedAt: DateTime.tryParse(json['lastPlayedAt'] as String? ?? ''),
        loudnessLufs: (json['loudnessLufs'] as num?)?.toDouble(),
      );
}

/// One page of the track library/search endpoint (`total` lets the TV paginate Play all).
class MusicTrackPage {
  const MusicTrackPage({required this.items, required this.total, required this.offset});

  final List<MusicTrack> items;
  final int total;
  final int offset;

  factory MusicTrackPage.fromJson(Map<String, dynamic> json) => MusicTrackPage(
        items: (json['items'] as List<dynamic>? ?? const [])
            .map((item) => MusicTrack.fromJson(item as Map<String, dynamic>))
            .toList(),
        total: (json['total'] as num?)?.toInt() ?? 0,
        offset: (json['offset'] as num?)?.toInt() ?? 0,
      );
}

/// Album plus its ordered tracks (the TV album view consumes this directly).
class MusicAlbumDetail {
  const MusicAlbumDetail({required this.album, required this.tracks});

  final MusicAlbum album;
  final List<MusicTrack> tracks;

  factory MusicAlbumDetail.fromJson(Map<String, dynamic> json) => MusicAlbumDetail(
        album: MusicAlbum.fromJson(json),
        tracks: (json['tracks'] as List<dynamic>? ?? const [])
            .map((track) => MusicTrack.fromJson(track as Map<String, dynamic>))
            .toList(),
      );
}

/// Result of `POST /api/music/scan` (owner console #6, 2026-12-20).
class MusicScanResult {
  const MusicScanResult({
    required this.scanned,
    required this.artists,
    required this.albums,
    required this.tracks,
    this.unreadable = 0,
  });

  final int scanned;
  final int artists;
  final int albums;
  final int tracks;
  final int unreadable;

  factory MusicScanResult.fromJson(Map<String, dynamic> json) {
    final rawUnreadable = json['unreadable'];
    return MusicScanResult(
      scanned: (json['scanned'] as num?)?.toInt() ?? 0,
      artists: (json['artists'] as num?)?.toInt() ?? 0,
      albums: (json['albums'] as num?)?.toInt() ?? 0,
      tracks: (json['tracks'] as num?)?.toInt() ?? 0,
      unreadable: rawUnreadable is List ? rawUnreadable.length : 0,
    );
  }
}

/// One ingest receipt row (`GET /api/music/receipts`).
class MusicReceipt {
  const MusicReceipt({
    required this.at,
    required this.videoId,
    required this.status,
    this.reason,
    this.path,
  });

  final String at;
  final String videoId;
  final String status;
  final String? reason;
  final String? path;

  factory MusicReceipt.fromJson(Map<String, dynamic> json) {
    return MusicReceipt(
      at: json['at'] as String? ?? '',
      videoId: json['videoId'] as String? ?? '',
      status: json['status'] as String? ?? 'UNKNOWN',
      reason: json['reason'] as String?,
      path: json['path'] as String?,
    );
  }
}

/// `GET /api/music/receipts` payload: recent receipts + the aggregated summary.
class MusicReceiptsPage {
  const MusicReceiptsPage({
    required this.receipts,
    this.attempted = 0,
    this.filed = 0,
    this.review = 0,
    this.failed = 0,
    this.skipped = 0,
  });

  final List<MusicReceipt> receipts;
  final int attempted;
  final int filed;
  final int review;
  final int failed;
  final int skipped;

  factory MusicReceiptsPage.fromJson(Map<String, dynamic> json) {
    final receipts = <MusicReceipt>[];
    final raw = json['receipts'];
    if (raw is List) {
      for (final item in raw) {
        if (item is Map<String, dynamic>) receipts.add(MusicReceipt.fromJson(item));
      }
    }
    final summary = json['summary'];
    int asInt(String key) => summary is Map ? (summary[key] as num?)?.toInt() ?? 0 : 0;
    return MusicReceiptsPage(
      receipts: receipts,
      attempted: asInt('attempted'),
      filed: asInt('filed'),
      review: asInt('review'),
      failed: asInt('failed'),
      skipped: asInt('skipped'),
    );
  }
}

/// Outcome of `POST /api/music/ingest` (one YouTube video ingested as audio).
class MusicIngestOutcome {
  const MusicIngestOutcome({
    required this.videoId,
    required this.ok,
    this.skipped,
    this.reason,
    this.status,
  });

  final String videoId;
  final bool ok;
  final String? skipped;
  final String? reason;
  final String? status;

  factory MusicIngestOutcome.fromJson(Map<String, dynamic> json) {
    final receipt = json['receipt'];
    return MusicIngestOutcome(
      videoId: json['videoId'] as String? ?? '',
      ok: json['ok'] as bool? ?? false,
      skipped: json['skipped'] as String?,
      reason: (json['error'] as String?) ??
          (receipt is Map ? receipt['reason'] as String? : null),
      status: receipt is Map ? receipt['status'] as String? : null,
    );
  }
}
