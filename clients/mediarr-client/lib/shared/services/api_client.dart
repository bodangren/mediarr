import 'dart:async';
import 'package:path_provider/path_provider.dart';
import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart' show visibleForTesting;

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../models/collection.dart';
import '../models/similar_title.dart';
import 'library_request_paths.dart';
import '../models/adult_item.dart';
import '../models/music.dart';
import '../models/youtube_video.dart';
import '../models/library_item.dart';
import '../models/library_search_item.dart';
import '../models/movie.dart';
import '../models/subtitle_coverage.dart';
import 'subtitle_search_path.dart';
import '../models/search_result.dart';
import '../models/inbox.dart';
import '../models/wanted_item.dart';
import '../models/tv_settings.dart';
import '../models/series.dart';
import '../models/subtitle_models.dart';
import '../models/system_panel.dart';
import 'api_config.dart';
import 'error_reporter.dart';
import 'update_service.dart';

class SseEvent {
  const SseEvent({required this.event, required this.data});

  final String event;
  final dynamic data;
}

/// System status response from the server.
class SystemStatus {
  const SystemStatus({
    required this.version,
    required this.startTime,
    this.platform,
  });

  final String version;
  final String startTime;
  final String? platform;

  factory SystemStatus.fromJson(Map<String, dynamic> json) {
    // Accept the envelope itself ({ok, data}) and the real /api/system/status shape
    // ({health, system: {version, startTime, os}}); the old reader looked for top-level
    // version/startTime, so the connection state always said "unknown".
    final dynamic rawData = json['data'];
    final Map<String, dynamic> data =
        rawData is Map<String, dynamic> ? rawData : json;
    final dynamic rawSystem = data['system'];
    final Map<String, dynamic> system =
        rawSystem is Map<String, dynamic> ? rawSystem : data;
    return SystemStatus(
      version: system['version'] as String? ?? 'unknown',
      startTime: system['startTime'] as String? ?? '',
      platform: system['platform'] as String? ?? system['os'] as String?,
    );
  }
}

class PlaybackManifestMetadata {
  const PlaybackManifestMetadata({
    required this.mediaType,
    required this.mediaId,
    required this.title,
    this.overview,
    this.posterUrl,
    this.backdropUrl,
  });

  final String mediaType;
  final int mediaId;
  final String title;
  final String? overview;
  final String? posterUrl;
  final String? backdropUrl;

  factory PlaybackManifestMetadata.fromJson(Map<String, dynamic> json) {
    return PlaybackManifestMetadata(
      mediaType: json['mediaType'] as String? ?? '',
      mediaId: json['mediaId'] as int? ?? 0,
      title: json['title'] as String? ?? '',
      overview: json['overview'] as String?,
      posterUrl: json['posterUrl'] as String?,
      backdropUrl: json['backdropUrl'] as String?,
    );
  }
}

class PlaybackManifestResume {
  const PlaybackManifestResume({
    required this.userId,
    required this.position,
    required this.duration,
    required this.progress,
    required this.isWatched,
    required this.lastWatched,
  });

  final String userId;
  final int position;
  final int duration;
  final double progress;
  final bool isWatched;
  final DateTime lastWatched;

  factory PlaybackManifestResume.fromJson(Map<String, dynamic> json) {
    return PlaybackManifestResume(
      userId: json['userId'] as String? ?? 'lan-default',
      position: json['position'] as int? ?? 0,
      duration: json['duration'] as int? ?? 0,
      progress: (json['progress'] as num?)?.toDouble() ?? 0,
      isWatched: json['isWatched'] as bool? ?? false,
      lastWatched: DateTime.tryParse(json['lastWatched'] as String? ?? '') ??
          DateTime.fromMillisecondsSinceEpoch(0),
    );
  }
}

/// External subtitle track returned by the playback manifest.
class PlaybackManifestSubtitle {
  const PlaybackManifestSubtitle({
    required this.id,
    required this.url,
    this.languageCode,
    this.isForced = false,
    this.isHi = false,
    this.format = 'srt',
  });

  final int id;
  final String url;
  final String? languageCode;
  final bool isForced;
  final bool isHi;
  final String format;

  factory PlaybackManifestSubtitle.fromJson(Map<String, dynamic> json) {
    return PlaybackManifestSubtitle(
      id: (json['id'] as num?)?.toInt() ?? 0,
      url: json['url'] as String? ?? '',
      languageCode: json['languageCode'] as String?,
      isForced: json['isForced'] as bool? ?? false,
      isHi: json['isHi'] as bool? ?? false,
      format: json['format'] as String? ?? 'srt',
    );
  }
}

class PlaybackManifest {
  const PlaybackManifest({
    required this.streamUrl,
    required this.metadata,
    this.subtitles = const [],
    this.resume,
  });

  final String streamUrl;
  final PlaybackManifestMetadata metadata;
  final List<PlaybackManifestSubtitle> subtitles;
  final PlaybackManifestResume? resume;

  factory PlaybackManifest.fromJson(Map<String, dynamic> json) {
    return PlaybackManifest(
      streamUrl: json['streamUrl'] as String? ?? '',
      metadata: PlaybackManifestMetadata.fromJson(
        json['metadata'] as Map<String, dynamic>? ?? <String, dynamic>{},
      ),
      subtitles: (json['subtitles'] as List<dynamic>? ?? const [])
          .map((item) => PlaybackManifestSubtitle.fromJson(
                item as Map<String, dynamic>,
              ))
          .toList(),
      resume: json['resume'] != null
          ? PlaybackManifestResume.fromJson(
              json['resume'] as Map<String, dynamic>,
            )
          : null,
    );
  }
}

class ContinueWatchingItem {
  const ContinueWatchingItem({
    required this.mediaType,
    required this.mediaId,
    required this.title,
    required this.position,
    required this.duration,
    required this.progress,
    required this.lastWatched,
    this.episodeTitle,
    this.seriesId,
    this.seasonNumber,
    this.episodeNumber,
    this.posterUrl,
    this.backdropUrl,
  });

  final String mediaType;
  final int mediaId;
  final String title;
  final int position;
  final int duration;
  final double progress;
  final DateTime lastWatched;
  final String? episodeTitle;
  final int? seriesId;
  final int? seasonNumber;
  final int? episodeNumber;
  final String? posterUrl;
  final String? backdropUrl;

  String get mediaTypeQueryValue {
    final normalized = mediaType.toLowerCase();
    if (normalized == 'episode') return 'episode';
    if (normalized == 'movie') return 'movie';
    return normalized;
  }

  factory ContinueWatchingItem.fromJson(Map<String, dynamic> json) {
    return ContinueWatchingItem(
      mediaType: json['mediaType'] as String? ?? '',
      mediaId: json['mediaId'] as int? ?? 0,
      title: json['title'] as String? ?? '',
      position: json['position'] as int? ?? 0,
      duration: json['duration'] as int? ?? 0,
      progress: (json['progress'] as num?)?.toDouble() ?? 0,
      lastWatched: DateTime.tryParse(json['lastWatched'] as String? ?? '') ??
          DateTime.fromMillisecondsSinceEpoch(0),
      episodeTitle: json['episodeTitle'] as String?,
      seriesId: json['seriesId'] as int?,
      seasonNumber: json['seasonNumber'] as int?,
      episodeNumber: json['episodeNumber'] as int?,
      posterUrl: json['posterUrl'] as String?,
      backdropUrl: json['backdropUrl'] as String?,
    );
  }
}


/// One series in the Home "Next up" row: a partially watched series and the episode it is up to.
///
/// Owner request 2026-11-22: *"there should be an 'In progress' or 'Next up' section which lists all
/// the partially watched series and shows the next episode up in the series. Listed from most
/// recently watched first."* The engine orders them; the TV just renders.
class NextUpItem {
  const NextUpItem({
    required this.seriesId,
    required this.title,
    required this.watchedCount,
    required this.totalCount,
    required this.nextEpisodeId,
    required this.nextSeasonNumber,
    required this.nextEpisodeNumber,
    required this.nextEpisodeTitle,
    required this.lastWatchedAt,
    this.posterUrl,
    this.backdropUrl,
  });

  final int seriesId;
  final String title;
  final int watchedCount;
  final int totalCount;
  final int nextEpisodeId;
  final int nextSeasonNumber;
  final int nextEpisodeNumber;
  final String nextEpisodeTitle;
  final int lastWatchedAt;
  final String? posterUrl;
  final String? backdropUrl;

  String get episodeLabel {
    final season = nextSeasonNumber.toString().padLeft(2, '0');
    final episode = nextEpisodeNumber.toString().padLeft(2, '0');
    return 'S${season}E$episode';
  }

  factory NextUpItem.fromJson(Map<String, dynamic> json) {
    final episode = (json['nextEpisode'] as Map<String, dynamic>?) ?? const {};
    return NextUpItem(
      seriesId: json['seriesId'] as int? ?? 0,
      title: json['title'] as String? ?? '',
      watchedCount: json['watchedCount'] as int? ?? 0,
      totalCount: json['totalCount'] as int? ?? 0,
      nextEpisodeId: episode['episodeId'] as int? ?? 0,
      nextSeasonNumber: episode['seasonNumber'] as int? ?? 0,
      nextEpisodeNumber: episode['episodeNumber'] as int? ?? 0,
      nextEpisodeTitle: episode['title'] as String? ?? '',
      lastWatchedAt: json['lastWatchedAt'] as int? ?? 0,
      posterUrl: json['posterUrl'] as String?,
      backdropUrl: json['backdropUrl'] as String?,
    );
  }
}

class UpcomingItem {
  const UpcomingItem({
    required this.id,
    required this.type,
    required this.title,
    required this.date,
    this.status,
    this.posterUrl,
    this.seasonNumber,
    this.episodeNumber,
    this.episodeTitle,
  });

  final int id;
  final String type;
  final String title;
  final String date;
  final String? status;
  final String? posterUrl;
  final int? seasonNumber;
  final int? episodeNumber;
  final String? episodeTitle;

  factory UpcomingItem.fromJson(Map<String, dynamic> json) {
    return UpcomingItem(
      id: json['id'] as int? ?? 0,
      type: json['type'] as String? ?? '',
      title: json['title'] as String? ?? '',
      date: json['date'] as String? ?? '',
      status: json['status'] as String?,
      posterUrl: json['posterUrl'] as String?,
      seasonNumber: json['seasonNumber'] as int?,
      episodeNumber: json['episodeNumber'] as int?,
      episodeTitle: json['episodeTitle'] as String?,
    );
  }
}

class TorrentItem {
  const TorrentItem({
    required this.infoHash,
    required this.name,
    required this.status,
    required this.progress,
    required this.downloadSpeed,
    required this.uploadSpeed,
    required this.size,
    this.eta,
    this.downloaded,
    this.uploaded,
    this.ratio,
    this.added,
    this.completedAt,
    this.path,
    this.magnetUrl,
    this.episodeId,
    this.movieId,
  });

  final String infoHash;
  final String name;
  final String status;
  final double progress;
  final int downloadSpeed;
  final int uploadSpeed;
  final int size;
  final int? eta;
  final int? downloaded;
  final int? uploaded;
  final double? ratio;
  final DateTime? added;
  final DateTime? completedAt;
  final String? path;
  final String? magnetUrl;
  final int? episodeId;
  final int? movieId;

  bool get isDownloading =>
      status.toLowerCase() == 'downloading' || status.toLowerCase() == 'queued';
  bool get isPaused => status.toLowerCase() == 'paused';
  bool get isSeeding => status.toLowerCase() == 'seeding';
  bool get isCompleted => percent >= 99.9 || status.toLowerCase() == 'completed';

  /// The server stores progress as a 0..1 fraction (WebTorrent); the TV shows a percentage.
  /// Real rows can also arrive as a whole number (older clients/tests); both are accepted.
  double get percent {
    if (progress <= 1.0001) return (progress * 100).clamp(0.0, 100.0);
    return progress.clamp(0.0, 100.0);
  }

  /// Row title: the real torrent name, or a short hash when the engine stored `Unknown`.
  String get displayName {
    final trimmed = name.trim();
    if (trimmed.isNotEmpty && trimmed.toLowerCase() != 'unknown') return trimmed;
    final short = infoHash.length > 8 ? infoHash.substring(0, 8) : infoHash;
    return 'Download $short';
  }

  String get formattedSize => _formatBytes(size);
  String get formattedDownloaded => _formatBytes(downloaded ?? 0);
  String get formattedSpeed => _formatSpeed(downloadSpeed);

  static String _formatBytes(int bytes) {
    if (bytes < 1024) return '$bytes B';
    if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(1)} KB';
    if (bytes < 1024 * 1024 * 1024) {
      return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
    }
    return '${(bytes / (1024 * 1024 * 1024)).toStringAsFixed(2)} GB';
  }

  static String _formatSpeed(int bytesPerSecond) {
    if (bytesPerSecond < 1024) return '$bytesPerSecond B/s';
    if (bytesPerSecond < 1024 * 1024) {
      return '${(bytesPerSecond / 1024).toStringAsFixed(1)} KB/s';
    }
    return '${(bytesPerSecond / (1024 * 1024)).toStringAsFixed(1)} MB/s';
  }

  static int _asInt(dynamic value) {
    if (value is int) return value;
    if (value is num) return value.round();
    if (value is String) return int.tryParse(value) ?? 0;
    return 0;
  }

  static int? _asIntOrNull(dynamic value) {
    if (value == null) return null;
    if (value is int) return value;
    if (value is num) return value.round();
    if (value is String) return int.tryParse(value);
    return null;
  }

  static double? _asDoubleOrNull(dynamic value) {
    if (value == null) return null;
    if (value is num) return value.toDouble();
    if (value is String) return double.tryParse(value);
    return null;
  }

  static DateTime? _asDate(dynamic value) {
    if (value == null) return null;
    if (value is String) return DateTime.tryParse(value);
    if (value is num) {
      final ms = value.abs() < 100000000000 ? value.toInt() * 1000 : value.toInt();
      return DateTime.fromMillisecondsSinceEpoch(ms);
    }
    return null;
  }

  String get formattedEta {
    if (eta == null || eta! <= 0) return '--';
    final seconds = eta!;
    if (seconds < 60) return '${seconds}s';
    if (seconds < 3600) return '${seconds ~/ 60}m ${seconds % 60}s';
    return '${seconds ~/ 3600}h ${(seconds % 3600) ~/ 60}m';
  }

  /// The server serializes byte counts as strings (BigInt-safe), speeds as floats and dates as
  /// ISO strings; this factory accepts both numeric and string forms (real `/api/torrents` payload
  /// verified on the TV 2026-12-19: size "0", downloaded "3194678753", downloadSpeed 552.8,
  /// progress 1.0).
  factory TorrentItem.fromJson(Map<String, dynamic> json) {
    return TorrentItem(
      infoHash: json['infoHash'] as String? ?? '',
      name: json['name'] as String? ?? '',
      status: json['status'] as String? ?? 'unknown',
      progress: _asDoubleOrNull(json['progress']) ?? 0,
      downloadSpeed: _asInt(json['downloadSpeed']),
      uploadSpeed: _asInt(json['uploadSpeed']),
      size: _asInt(json['size']),
      eta: _asIntOrNull(json['eta']),
      downloaded: _asIntOrNull(json['downloaded']),
      uploaded: _asIntOrNull(json['uploaded']),
      ratio: _asDoubleOrNull(json['ratio']),
      added: _asDate(json['added']),
      completedAt: _asDate(json['completedAt']),
      path: json['path'] as String?,
      magnetUrl: json['magnetUrl'] as String?,
      episodeId: _asIntOrNull(json['episodeId']),
      movieId: _asIntOrNull(json['movieId']),
    );
  }
}

class ActivityEvent {
  const ActivityEvent({
    required this.id,
    required this.eventType,
    required this.sourceModule,
    required this.success,
    required this.summary,
    required this.occurredAt,
    this.entityRef,
    this.details,
  });

  final int id;
  final String eventType;
  final String sourceModule;
  final bool success;
  final String summary;
  final DateTime occurredAt;
  final String? entityRef;
  final Map<String, dynamic>? details;

  factory ActivityEvent.fromJson(Map<String, dynamic> json) {
    return ActivityEvent(
      id: json['id'] as int? ?? 0,
      eventType: json['eventType'] as String? ?? '',
      sourceModule: json['sourceModule'] as String? ?? '',
      success: json['success'] as bool? ?? false,
      summary: json['summary'] as String? ?? '',
      occurredAt: DateTime.tryParse(json['occurredAt'] as String? ?? '') ??
          DateTime.fromMillisecondsSinceEpoch(0),
      entityRef: json['entityRef'] as String?,
      details: json['details'] as Map<String, dynamic>?,
    );
  }
}

/// Connection state for the API client.
enum ConnectionStatus { disconnected, connecting, connected, error }

class ApiClientState {
  const ApiClientState({
    this.status = ConnectionStatus.disconnected,
    this.baseUrl,
    this.lastError,
    this.serverVersion,
  });

  final ConnectionStatus status;
  final String? baseUrl;
  final String? lastError;
  final String? serverVersion;

  ApiClientState copyWith({
    ConnectionStatus? status,
    String? baseUrl,
    String? lastError,
    String? serverVersion,
  }) {
    return ApiClientState(
      status: status ?? this.status,
      baseUrl: baseUrl ?? this.baseUrl,
      lastError: lastError,
      serverVersion: serverVersion ?? this.serverVersion,
    );
  }
}

/// Mediarr API client. Wraps Dio for HTTP requests.
/// Timeout for best-effort progress beacons.
///
/// Both progress calls are fire-and-forget from the player's point of view, but
/// they carry the resume position: losing one loses the bookmark. The engine's
/// schedulers share this process and a library scan can take ~2 minutes, so the
/// 30 s default is too tight (dropped reports at 01:04 on 2026-11-18 while a
/// post-import scan ran). Errors are still swallowed by the caller.
final Options _progressBeaconOptions = Options(
  receiveTimeout: const Duration(seconds: 120),
  sendTimeout: const Duration(seconds: 120),
);

class MediarrApiClient extends StateNotifier<ApiClientState> {
  MediarrApiClient({Dio? dio})
      : _dio = dio ?? Dio(),
        super(const ApiClientState()) {
    _installErrorReporting();
  }

  final Dio _dio;
  Timer? _healthTimer;

  /// A reporter bound to this client, used by the global handlers.
  ErrorReporter? _reporter;

  /// Last time a connection-level failure was reported. A planned server restart makes every
  /// in-flight call fail at once and each one used to become its own "client error" record, which
  /// trained triage to ignore the signal. One record per 5 minutes is enough to notice an outage.
  DateTime? _lastConnectionErrorReported;

  /// Reports every failed HTTP call (network error or >= 400) with its method,
  /// path and server message. This is the broadest failure net the client has:
  /// any screen's data load that fails shows up here (owner requirement
  /// 2026-11-07: log all kinds of failures, not just playback).
  void _installErrorReporting() {
    _dio.interceptors.add(InterceptorsWrapper(
      onError: (error, handler) {
        final path = error.requestOptions.path;
        // Never report the telemetry endpoint itself: that would loop.
        //
        // The health poll also stays out of the automatic path: it retries once
        // before giving up, and reports explicitly. Without this, every server
        // restart wrote a "connection refused" record that masqueraded as a
        // client defect during triage (2026-11-08, twice).
        final isHealthPoll = path.contains('/api/system/status');
        // Best-effort background calls (music heartbeat) set this extra flag: a restart must not turn
        // them into client-error records, because the caller already treats failure as expected.
        final isSilentCall = error.requestOptions.extra['silentError'] == true;
        final isConnectionError = error.response?.statusCode == null
            && error.type == DioExceptionType.connectionError;
        final now = DateTime.now();
        final suppressConnectionNoise = isConnectionError
            && _lastConnectionErrorReported != null
            && now.difference(_lastConnectionErrorReported!) < const Duration(minutes: 5);
        if (!path.contains('/api/client-errors') && !isHealthPoll && !isSilentCall && !suppressConnectionNoise) {
          if (isConnectionError) _lastConnectionErrorReported = now;
          final status = error.response?.statusCode;
          final serverMessage = error.response?.data is Map
              ? (error.response!.data as Map)['error']
              : null;
          final reporter = _reporter;
          if (reporter != null) {
            unawaited(reporter.report(
              message: 'HTTP ${status ?? 'network'} ${error.requestOptions.method} $path'
                  '${serverMessage == null ? '' : ' :: $serverMessage'}'
                  '${error.message == null ? '' : ' :: ${error.message}'}',
              stack: error.stackTrace.toString(),
              severity: 'http',
              context: {
                'status': status,
                'method': error.requestOptions.method,
                'path': path,
                'type': error.type.name,
              },
            ));
          }
        }
        handler.next(error);
      },
    ));
  }

  /// Binds the global reporter to this client (set once from `main`).
  set errorReporter(ErrorReporter reporter) {
    _reporter = reporter;
  }

  /// Latest Android client build published by the server, if any.
  Future<Map<String, dynamic>?> fetchClientUpdate() async {
    try {
      final response = await _dio.get<Map<String, dynamic>>('/api/client/update');
      final data = response.data?['data'];
      return data is Map<String, dynamic> ? data : null;
    } catch (_) {
      return null;
    }
  }

  /// Downloads a published APK to the app cache and returns its path.
  Future<String> downloadClientUpdate(
    String file, {
    void Function(int received, int total)? onProgress,
  }) async {
    final dir = await getTemporaryDirectory();
    final target = '${dir.path}/$file';
    await _dio.download(
      '/api/client/download',
      target,
      queryParameters: {'file': file},
      onReceiveProgress: onProgress,
    );
    return target;
  }

  /// Connect to a server at the given base URL.
  Future<bool> connect(String baseUrl) async {
    state = state.copyWith(
      status: ConnectionStatus.connecting,
      baseUrl: baseUrl,
    );

    ApiConfig.baseUrl = baseUrl;
    _dio.options.baseUrl = baseUrl;
    _dio.options.connectTimeout = const Duration(seconds: 5);
    _dio.options.receiveTimeout = const Duration(seconds: 30);

    try {
      final status = await getSystemStatus();
      if (status != null) {
        state = state.copyWith(
          status: ConnectionStatus.connected,
          serverVersion: status.version,
        );
        _startHealthCheck();
        return true;
      }
      state = state.copyWith(
        status: ConnectionStatus.error,
        lastError: 'Server returned invalid status',
      );
      return false;
    } catch (e) {
      state = state.copyWith(
        status: ConnectionStatus.error,
        lastError: e.toString(),
      );
      return false;
    }
  }

  /// Disconnect and stop health checking.
  void disconnect() {
    _healthTimer?.cancel();
    _healthTimer = null;
    state = const ApiClientState();
  }

  /// Whether this client has already reported the current outage.
  ///
  /// A down server fails every 30 s probe; reporting each one wrote a record per
  /// poll (8 identical records during the 02:50-03:00 deploys on 2026-11-08).
  bool _outageReported = false;

  /// Consecutive failed probes. A planned restart takes a few seconds and
  /// recovers; only a failure that survives ~90 s is a real outage.
  int _consecutiveFailures = 0;

  @visibleForTesting
  static const int outageReportThreshold = 3;

  void _startHealthCheck() {
    _healthTimer?.cancel();
    _healthTimer = Timer.periodic(const Duration(seconds: 30), (_) async {
      await probeHealth(retrying: true);
    });
  }

  /// One health probe with one short retry.
  ///
  /// The probe is side-effect free (`_probeOnce`); the outage bookkeeping happens
  /// exactly once per probe. The previous nesting counted the inner retry's
  /// failure too, so two polls could reach the 3-failure threshold and report a
  /// planned restart as an outage (observed 2026-11-08).
  @visibleForTesting
  Future<bool> probeHealth({required bool retrying}) async {
    var up = await _probeOnce();
    if (!up && retrying) {
      await Future<void>.delayed(const Duration(milliseconds: 800));
      up = await _probeOnce();
    }

    if (up) {
      if (state.status != ConnectionStatus.connected) {
        state = state.copyWith(status: ConnectionStatus.connected);
      }
      _outageReported = false;
      _consecutiveFailures = 0;
      return true;
    }

    state = state.copyWith(status: ConnectionStatus.error);
    _consecutiveFailures += 1;
    if (_outageReported || _consecutiveFailures < outageReportThreshold) {
      return false;
    }
    _outageReported = true;
    // Awaited: the report must land before the next tick can race a duplicate.
    await _reporter?.report(
      message: 'Health check failed: server unreachable',
      stack: null,
      severity: 'network',
    );
    return false;
  }

  Future<bool> _probeOnce() async {
    try {
      await getSystemStatus();
      return true;
    } catch (_) {
      return false;
    }
  }

  // --- Helpers ---

  /// Decode raw response data (handles String or already-decoded Map/List).
  dynamic _decode(dynamic rawData) {
    if (rawData is String) return jsonDecode(rawData);
    return rawData;
  }

  /// Unwrap the server envelope: {ok: true, data: ...} → data
  dynamic _unwrap(dynamic rawData) {
    final raw = _decode(rawData);
    if (raw is Map<String, dynamic> && raw.containsKey('data')) {
      return raw['data'];
    }
    return raw;
  }

  // --- API Methods ---

  Future<SystemStatus?> getSystemStatus() async {
    final response = await _dio.get('/api/system/status');
    if (response.statusCode == 200 && response.data != null) {
      final data = _decode(response.data);
      return SystemStatus.fromJson(data as Map<String, dynamic>);
    }
    return null;
  }

  // --- System panel (owner console #5, 2026-12-19) ---

  /// Health checks + engine version/uptime from `GET /api/system/status`.
  Future<SystemPanelStatus?> getSystemPanelStatus() async {
    final response = await _dio.get('/api/system/status');
    if (response.statusCode == 200 && response.data != null) {
      final data = _unwrap(response.data);
      if (data is Map<String, dynamic>) return SystemPanelStatus.fromJson(data);
    }
    return null;
  }

  /// Storage for every library root + DB size + backups summary.
  Future<SystemStorageSummary?> getSystemStorage() async {
    final response = await _dio.get('/api/system/storage');
    if (response.statusCode == 200 && response.data != null) {
      final data = _unwrap(response.data);
      if (data is Map<String, dynamic>) {
        return SystemStorageSummary.fromJson(data);
      }
    }
    return null;
  }

  Future<List<SchedulerJobInfo>> getSchedulerJobs() async {
    final response = await _dio.get('/api/scheduler/tasks');
    if (response.statusCode == 200 && response.data != null) {
      final data = _unwrap(response.data);
      if (data is List) {
        return data
            .whereType<Map<String, dynamic>>()
            .map(SchedulerJobInfo.fromJson)
            .toList();
      }
    }
    return const [];
  }

  Future<List<TaskHistoryEntry>> getTaskHistory({int pageSize = 6}) async {
    final response = await _dio.get('/api/tasks/history',
        queryParameters: {'pageSize': pageSize});
    if (response.statusCode == 200 && response.data != null) {
      final data = _unwrap(response.data);
      if (data is List) {
        return data
            .whereType<Map<String, dynamic>>()
            .map(TaskHistoryEntry.fromJson)
            .toList();
      }
    }
    return const [];
  }

  Future<List<BackupFileInfo>> getBackups() async {
    final response = await _dio.get('/api/backups');
    if (response.statusCode == 200 && response.data != null) {
      final data = _unwrap(response.data);
      if (data is List) {
        return data
            .whereType<Map<String, dynamic>>()
            .map(BackupFileInfo.fromJson)
            .toList();
      }
    }
    return const [];
  }

  Future<BackupFileInfo?> createBackup() async {
    final response = await _dio.post('/api/backups');
    if (response.statusCode == 200 || response.statusCode == 201) {
      final data = _unwrap(response.data);
      if (data is Map<String, dynamic>) return BackupFileInfo.fromJson(data);
    }
    return null;
  }

  Future<List<LogFileInfo>> getLogFiles() async {
    final response = await _dio.get('/api/logs/files');
    if (response.statusCode == 200 && response.data != null) {
      final data = _unwrap(response.data);
      if (data is List) {
        return data
            .whereType<Map<String, dynamic>>()
            .map(LogFileInfo.fromJson)
            .toList();
      }
    }
    return const [];
  }

  /// The tail of a log file (`GET /api/logs/files/:filename?limit=`).
  Future<String?> getLogFileText(String filename, {int limit = 120}) async {
    final response = await _dio.get(
      '/api/logs/files/${Uri.encodeComponent(filename)}',
      queryParameters: {'limit': limit},
    );
    if (response.statusCode == 200 && response.data != null) {
      final data = _unwrap(response.data);
      if (data is Map<String, dynamic>) return data['contents'] as String?;
    }
    return null;
  }

  /// Trigger a scheduled job now (`POST /api/scheduler/:taskId/trigger`).
  Future<void> triggerSchedulerJob(String taskId) async {
    await _dio.post('/api/scheduler/${Uri.encodeComponent(taskId)}/trigger');
  }

  /// Fetch ALL movies from the library (handles server pagination).
  /// The server returns {ok, data: {items: [...], pagination: {page, pageSize, totalCount}}}.
  Future<List<Movie>> getMovies() async {
    return _fetchAllPaginated(
      '/api/movies',
      (json) => Movie.fromJson(json as Map<String, dynamic>),
    );
  }

  /// Server-side search/sort/filter for the TV library (title search, sort by title/year/added,
  /// monitored filter). The server already implements these query params on /api/movies.
  Future<List<Movie>> getMoviesFiltered({
    String search = '',
    String sortBy = 'title',
    bool sortAsc = true,
    bool? monitored,
  }) async {
    final query = <String, dynamic>{
      'sortBy': sortBy,
      'sortDir': sortAsc ? 'asc' : 'desc',
      if (search.isNotEmpty) 'search': search,
      if (monitored != null) 'monitored': monitored ? 'true' : 'false',
    };
    return _fetchAllPaginated(
      '/api/movies',
      (json) => Movie.fromJson(json as Map<String, dynamic>),
      query: query,
    );
  }

  /// Music browse/search (track feature_music_library_20261107). Own domain under /api/music/*.
  Future<List<MusicArtist>> getMusicArtists() async {
    final response = await _dio.get<Map<String, dynamic>>('/api/music/artists');
    final data = _unwrap(response.data) as List<dynamic>;
    return data.map((json) => MusicArtist.fromJson(json as Map<String, dynamic>)).toList();
  }

  Future<List<MusicAlbum>> getMusicAlbums({int? artistId, bool recent = false}) async {
    final query = <String, dynamic>{};
    if (artistId != null) query['artistId'] = artistId;
    if (recent) query['recent'] = 1;
    final response = await _dio.get<Map<String, dynamic>>(
      '/api/music/albums',
      queryParameters: query.isEmpty ? null : query,
    );
    final data = _unwrap(response.data) as List<dynamic>;
    return data.map((json) => MusicAlbum.fromJson(json as Map<String, dynamic>)).toList();
  }

  Future<List<MusicTrack>> getMusicTracks({String query = '', int limit = 100}) async {
    final page = await getMusicTrackPage(query: query, limit: limit);
    return page.items;
  }

  Future<MusicTrackPage> getMusicTrackPage({
    String query = '',
    int limit = 200,
    int offset = 0,
    String sort = 'title',
    int? artistId,
    int? albumId,
  }) async {
    final response = await _dio.get<Map<String, dynamic>>(
      '/api/music/tracks',
      queryParameters: {
        'q': query,
        'limit': limit,
        'offset': offset,
        'sort': sort,
        if (artistId != null) 'artistId': artistId,
        if (albumId != null) 'albumId': albumId,
      },
    );
    return MusicTrackPage.fromJson(_unwrap(response.data) as Map<String, dynamic>);
  }

  Future<MusicAlbumDetail> getMusicAlbum(int albumId) async {
    final response = await _dio.get<Map<String, dynamic>>('/api/music/albums/$albumId');
    return MusicAlbumDetail.fromJson(_unwrap(response.data) as Map<String, dynamic>);
  }

  String musicStreamUrl(int trackId) => '${_dio.options.baseUrl}/api/music/tracks/$trackId/stream';

  /// Heartbeat from the TV music player; feeds server-side "recently listened" for weekly picks.
  Future<void> reportMusicProgress({
    required int trackId,
    required int positionSeconds,
    required int durationSeconds,
  }) async {
    await _dio.post<Map<String, dynamic>>(
      '/api/music/tracks/$trackId/progress',
      data: {'position': positionSeconds, 'duration': durationSeconds},
      options: Options(extra: {'silentError': true}),
    );
  }

  /// Reports that the owner left a track before it completed (owner request 2026-11-28). The server
  /// treats a listen under the 90 % play threshold as a skip — negative evidence for the weekly run.
  Future<void> reportMusicSkip({
    required int trackId,
    required int positionSeconds,
    required int durationSeconds,
  }) async {
    await _dio.post<Map<String, dynamic>>(
      '/api/music/tracks/$trackId/skip',
      data: {'position': positionSeconds, 'duration': durationSeconds},
      options: Options(extra: {'silentError': true}),
    );
  }

  // --- Music management (owner console #6, 2026-12-20) ---

  /// Scan the music library for real (`dryRun: false`). The engine walks MUSIC_DIR and upserts
  /// artists/albums/tracks by path; a big library takes a while.
  Future<MusicScanResult?> scanMusicLibrary() async {
    final response = await _dio.post(
      '/api/music/scan',
      // Quick scan (owner console #6, triage 2026-12-20): skipping the loudness backfill keeps the
      // TV scan inside its 3-minute timeout; the scheduled/SPA scans still measure loudness.
      data: {'dryRun': false, 'skipLoudness': true},
      options: Options(
        receiveTimeout: const Duration(minutes: 3),
        sendTimeout: const Duration(seconds: 30),
      ),
    );
    if (response.statusCode == 200) {
      final data = _unwrap(response.data);
      if (data is Map<String, dynamic>) return MusicScanResult.fromJson(data);
    }
    return null;
  }

  /// Ingest one YouTube video as m4a + beets tag (blocking: yt-dlp + beets run inside the request).
  Future<MusicIngestOutcome?> ingestMusicUrl(String url) async {
    final response = await _dio.post(
      '/api/music/ingest',
      data: {'url': url},
      options: Options(
        receiveTimeout: const Duration(minutes: 4),
        sendTimeout: const Duration(seconds: 30),
      ),
    );
    if (response.statusCode == 200) {
      final data = _unwrap(response.data);
      if (data is Map<String, dynamic>) return MusicIngestOutcome.fromJson(data);
    }
    return null;
  }

  /// Recent ingest receipts + summary ("why did this song not appear?").
  Future<MusicReceiptsPage?> getMusicReceipts({int limit = 30}) async {
    final response = await _dio.get('/api/music/receipts', queryParameters: {'limit': limit});
    if (response.statusCode == 200 && response.data != null) {
      final data = _unwrap(response.data);
      if (data is Map<String, dynamic>) return MusicReceiptsPage.fromJson(data);
    }
    return null;
  }

  /// Delete a track's audio file and its library row (the server refuses paths outside MUSIC_DIR).
  Future<void> deleteMusicTrack(int id) async {
    await _dio.delete('/api/music/tracks/$id');
  }

  String musicArtworkUrl(int albumId) => '${_dio.options.baseUrl}/api/music/albums/$albumId/artwork';

  /// Marks every downloaded episode of a series watched/unwatched (TV series context menu).
  Future<int> setSeriesWatched({required int seriesId, required bool watched}) async {
    final response = await _dio.post<Map<String, dynamic>>(
      '/api/playback/series/$seriesId/watched',
      data: {'watched': watched},
    );
    final data = _unwrap(response.data) as Map<String, dynamic>;
    return (data['episodes'] as num?)?.toInt() ?? 0;
  }

  /// Marks every downloaded episode of one season watched/unwatched
  /// (TV season-chip context menu).
  Future<int> setSeasonWatched({required int seasonId, required bool watched}) async {
    final response = await _dio.post<Map<String, dynamic>>(
      '/api/playback/season/$seasonId/watched',
      data: {'watched': watched},
    );
    final data = _unwrap(response.data) as Map<String, dynamic>;
    return (data['episodes'] as num?)?.toInt() ?? 0;
  }

  /// Marks a movie/episode watched or unwatched (TV context-menu actions).
  Future<void> setWatched({
    required String mediaType,
    required int mediaId,
    required bool watched,
  }) async {
    await _dio.post<Map<String, dynamic>>(
      '/api/playback/$mediaId/watched',
      queryParameters: {'type': mediaType},
      data: {'watched': watched},
    );
  }

  /// YouTube download queue health (TV YouTube header).
  Future<YoutubeQueueSummary?> getYoutubeQueue() async {
    final response = await _dio.get<Map<String, dynamic>>('/api/youtube/queue');
    if (response.statusCode == 200 && response.data != null) {
      final data = _unwrap(response.data);
      if (data is Map<String, dynamic>) return YoutubeQueueSummary.fromJson(data);
    }
    return null;
  }

  // --- YouTube management (owner console #6, 2026-12-20) ---

  Future<List<YoutubeSubscription>> getYoutubeSubscriptions() async {
    final response = await _dio.get('/api/youtube/subscriptions');
    if (response.statusCode == 200 && response.data != null) {
      final data = _unwrap(response.data);
      if (data is List) {
        return data
            .whereType<Map<String, dynamic>>()
            .map(YoutubeSubscription.fromJson)
            .toList();
      }
    }
    return const [];
  }

  /// Add a channel (@handle or UC…) or playlist URL. Throws on an invalid URL (422).
  Future<YoutubeSubscription?> addYoutubeSubscription(String url) async {
    final response = await _dio.post('/api/youtube/subscriptions', data: {'url': url});
    if (response.statusCode == 200 || response.statusCode == 201) {
      final data = _unwrap(response.data);
      if (data is Map<String, dynamic>) return YoutubeSubscription.fromJson(data);
    }
    return null;
  }

  Future<void> pollYoutubeSubscription(int id) async {
    await _dio.post('/api/youtube/subscriptions/$id/poll');
  }

  Future<void> deleteYoutubeSubscription(int id) async {
    await _dio.delete('/api/youtube/subscriptions/$id');
  }

  Future<List<YoutubeQueueVideo>> getYoutubeQueueVideos({
    String status = 'PENDING',
    int limit = 50,
  }) async {
    final response = await _dio.get(
      '/api/youtube/queue/videos',
      queryParameters: {'status': status, 'limit': limit},
    );
    if (response.statusCode == 200 && response.data != null) {
      final data = _unwrap(response.data);
      if (data is Map<String, dynamic> && data['items'] is List) {
        return (data['items'] as List)
            .whereType<Map<String, dynamic>>()
            .map(YoutubeQueueVideo.fromJson)
            .toList();
      }
    }
    return const [];
  }

  /// Put a FAILED video back in the queue (instant; the scheduled worker downloads it).
  Future<void> retryYoutubeVideo(int id) async {
    await _dio.post('/api/youtube/videos/$id/retry');
  }

  /// Download one pending/failed video now. The engine runs yt-dlp inside the request, so the
  /// receive timeout is minutes rather than the default 30 s.
  Future<void> downloadYoutubeVideo(int id) async {
    await _dio.post(
      '/api/youtube/videos/$id/download',
      options: Options(
        receiveTimeout: const Duration(minutes: 4),
        sendTimeout: const Duration(seconds: 30),
      ),
    );
  }

  /// Delete the downloaded file + thumbnail; the queue row stays as a tombstone.
  Future<void> deleteYoutubeFile(int id) async {
    await _dio.delete('/api/youtube/videos/$id/file');
  }

  /// Explicit watched/unwatched (owner console #6, review #16).
  Future<bool> setYoutubeWatched(int id, {required bool watched}) async {
    final response = await _dio.post(
      '/api/youtube/videos/$id/watched',
      data: {'watched': watched},
    );
    final data = _unwrap(response.data);
    if (data is Map<String, dynamic>) {
      return data['isWatched'] as bool? ?? watched;
    }
    return watched;
  }

  /// Unified server-side library search (movies, series, episodes).
  Future<List<LibrarySearchItem>> searchLibrary({
    required String query,
    String type = 'all',
    int limit = 30,
  }) async {
    final response = await _dio.get<Map<String, dynamic>>(
      '/api/library/search',
      queryParameters: {'q': query, 'type': type, 'limit': limit},
    );
    final data = _unwrap(response.data) as Map<String, dynamic>;
    final items = data['items'] as List<dynamic>? ?? const [];
    return items
        .map((json) => LibrarySearchItem.fromJson(json as Map<String, dynamic>))
        .toList();
  }

  /// YouTube library listing (track feature_youtube_library_20261107). Its own domain: `/api/youtube/*`.
  /// Newest episodes across every source, newest first, with age labels and a NEW
  /// count — the podcast surface's Latest row (`/api/youtube/latest`).
  Future<YoutubeLatestPage> getYoutubeLatest({int limit = 8, bool podcast = false}) async {
    final response = await _dio.get<Map<String, dynamic>>(
      '/api/youtube/latest',
      queryParameters: {'limit': limit, if (podcast) 'podcast': 1},
    );
    final data = _unwrap(response.data) as Map<String, dynamic>? ?? const {};
    return YoutubeLatestPage.fromJson(data);
  }

  Future<List<YoutubeVideo>> getYoutubeVideos({int limit = 200}) async {
    final page = await getYoutubeVideoPage(limit: limit);
    return page.items;
  }

  Future<YoutubeVideoPage> getYoutubeVideoPage({
    String query = '',
    String sort = 'added',
    String watched = 'all',
    String? channel,
    int offset = 0,
    int limit = 200,
  }) async {
    final response = await _dio.get<Map<String, dynamic>>(
      '/api/youtube/videos',
      queryParameters: {
        'q': query,
        'sort': sort,
        'watched': watched,
        'offset': offset,
        'limit': limit,
        if (channel != null && channel.isNotEmpty) 'channel': channel,
      },
    );
    return YoutubeVideoPage.fromJson(_unwrap(response.data) as Map<String, dynamic>);
  }

  /// Reports YouTube playback progress; the server marks watched at 95% and keeps it monotonic.
  Future<void> reportYoutubeProgress({
    required int videoId,
    required int positionSeconds,
    required int durationSeconds,
  }) async {
    await _dio.post<Map<String, dynamic>>(
      '/api/youtube/videos/$videoId/progress',
      data: {'position': positionSeconds, 'duration': durationSeconds},
    );
  }

  /// Range-capable stream URL for one YouTube video.
  String youtubeStreamUrl(int id) => '${_dio.options.baseUrl}/api/youtube/videos/$id/stream';

  /// Adult library listing (track feature_adult_library_20261107).
  ///
  /// A separate domain: `/api/adult/*` only, so these items never mix with movies or episodes.
  Future<AdultItemsPage> getAdultItems({
    String? query,
    int page = 1,
    int pageSize = 24,
    List<String> tags = const [],
    bool reviewOnly = false,
  }) async {
    final response = await _dio.get<Map<String, dynamic>>(
      '/api/adult/items',
      queryParameters: {
        if (query != null && query.trim().isNotEmpty) 'q': query.trim(),
        if (tags.isNotEmpty) 'tags': tags.join(','),
        if (reviewOnly) 'review': '1',
        'page': page,
        'pageSize': pageSize,
      },
    );
    final data = _unwrap(response.data) as Map<String, dynamic>;
    return AdultItemsPage.fromJson(data);
  }

  /// Series shelves with counts (most populated first) plus how many items have no shelf.
  Future<AdultSeriesPage> getAdultSeries() async {
    final response = await _dio.get<Map<String, dynamic>>('/api/adult/series');
    final data = _unwrap(response.data) as Map<String, dynamic>;
    return AdultSeriesPage(
      series: (data['series'] as List<dynamic>? ?? const [])
          .whereType<Map<String, dynamic>>()
          .map(AdultSeriesShelf.fromJson)
          .toList(growable: false),
      unshelved: (data['unshelved'] as num?)?.toInt() ?? 0,
    );
  }

  /// Derived tag counts for the filter chips (most used first).
  Future<List<AdultTagCount>> getAdultTags() async {
    final response = await _dio.get<Map<String, dynamic>>('/api/adult/tags');
    final data = _unwrap(response.data) as List<dynamic>;
    return data
        .whereType<Map<String, dynamic>>()
        .map(AdultTagCount.fromJson)
        .toList(growable: false);
  }

  /// Tells the server that this client is playing (or paused) right now.
  ///
  /// Owner request 2026-11-21: the engine throttles downloads and transcoding while a
  /// stream is being watched, so it must know immediately instead of inferring playback
  /// from position beacons. Fire-and-forget: a missed signal only costs throttling, never
  /// playback.
  Future<void> reportPlaybackSession({
    required String type,
    required int mediaId,
    required String state,
    String? sessionId,
    bool stop = false,
  }) async {
    try {
      await _dio.post(
        '/api/playback/session',
        data: {
          'type': type,
          'mediaId': mediaId,
          'state': state,
          if (sessionId != null) 'sessionId': sessionId,
          if (stop) 'action': 'stop',
        },
        options: Options(receiveTimeout: const Duration(seconds: 4), sendTimeout: const Duration(seconds: 4)),
      );
    } catch (_) {
      // Best effort by design.
    }
  }

  /// Range-capable stream URL for one adult item.
  String adultStreamUrl(int id) => '${_dio.options.baseUrl}/api/adult/items/$id/stream';

  /// Adult playback progress — its own endpoint, so it never enters movie/episode Continue Watching.
  Future<void> reportAdultProgress({
    required int mediaId,
    required int positionSeconds,
    required int durationSeconds,
  }) async {
    await _dio.post<Map<String, dynamic>>(
      '/api/adult/items/$mediaId/progress',
      data: {'position': positionSeconds, 'duration': durationSeconds},
      options: _progressBeaconOptions,
    );
  }

  /// Watched-but-undecided adult items, newest watched first (retention track, 2026-11-11).
  ///
  /// This is the prompt surface: an item lands here once its playback crosses the server's watched
  /// threshold and stays until the owner records a keep/delete decision.
  Future<AdultDecisions> fetchAdultDecisions() async {
    final response = await _dio.get<Map<String, dynamic>>('/api/adult/decisions');
    final data = _unwrap(response.data) as Map<String, dynamic>;
    return AdultDecisions.fromJson(data);
  }

  /// Records the owner's one durable decision for a watched adult item.
  ///
  /// `delete` physically quarantines then purges the file, so callers must confirm first and
  /// surface the outcome; `keep` is durable and excludes the item from future retention proposals.
  /// Re-posting the same decision is idempotent and reports `alreadyDecided`.
  Future<AdultDecisionResult> decideAdultItem(int id, String decision) async {
    assert(
      decision == 'keep' || decision == 'delete',
      'decision must be "keep" or "delete"',
    );
    final response = await _dio.post<Map<String, dynamic>>(
      '/api/adult/items/$id/decision',
      data: {'decision': decision},
    );
    final data = _unwrap(response.data) as Map<String, dynamic>;
    return AdultDecisionResult.fromJson(data);
  }

  Future<Movie?> getMovie(int id) async {
    final response = await _dio.get('/api/movies/$id');
    if (response.statusCode == 200 && response.data != null) {
      final data = _unwrap(response.data);
      return Movie.fromJson(data as Map<String, dynamic>);
    }
    return null;
  }

  /// Subtitle coverage for the viewing-priority buckets (TV wanted screen).
  Future<SubtitleCoverage?> getSubtitleCoverage() async {
    final response = await _dio.get('/api/subtitles/coverage');
    if (response.statusCode == 200 && response.data != null) {
      final data = _unwrap(response.data);
      if (data is Map<String, dynamic>) return SubtitleCoverage.fromJson(data);
    }
    return null;
  }

  /// Viewing-priority subtitle coverage with per-item honest reasons (TV wanted screen).
  Future<PriorityCoverage?> getPriorityCoverage() async {
    final response = await _dio.get('/api/subtitles/priority-coverage');
    if (response.statusCode == 200 && response.data != null) {
      final data = _unwrap(response.data);
      if (data is Map<String, dynamic>) return PriorityCoverage.fromJson(data);
    }
    return null;
  }

  Future<PlaybackManifest?> getPlaybackManifest({
    required int mediaId,
    required String type,
    String? userId,
  }) async {
    final queryParameters = <String, dynamic>{'type': type};
    if (userId != null && userId.trim().isNotEmpty) {
      queryParameters['userId'] = userId.trim();
    }

    final response = await _dio.get(
      '/api/playback/$mediaId',
      queryParameters: queryParameters,
    );
    if (response.statusCode == 200 && response.data != null) {
      final data = _unwrap(response.data);
      return PlaybackManifest.fromJson(data as Map<String, dynamic>);
    }
    return null;
  }

  Future<List<ContinueWatchingItem>> getContinueWatching({int limit = 20}) async {
    final response = await _dio.get(
      '/api/playback/continue-watching',
      queryParameters: {'limit': limit},
    );
    if (response.statusCode == 200 && response.data != null) {
      final data = _unwrap(response.data);
      if (data is List) {
        return data
            .map((item) => ContinueWatchingItem.fromJson(item as Map<String, dynamic>))
            .toList();
      }
    }
    return const [];
  }

  Future<List<NextUpItem>> getNextUp({int limit = 20}) async {
    final response = await _dio.get(
      '/api/playback/next-up',
      queryParameters: {'limit': limit},
    );
    if (response.statusCode == 200 && response.data != null) {
      final data = _unwrap(response.data);
      if (data is List) {
        return data
            .map((item) => NextUpItem.fromJson(item as Map<String, dynamic>))
            .toList();
      }
    }
    return const [];
  }

  /// Fetch ALL series from the library (handles server pagination).
  Future<List<Series>> getSeries() async {
    return _fetchAllPaginated(
      '/api/series',
      (json) => Series.fromJson(json as Map<String, dynamic>),
    );
  }

  /// Fetch a single series by ID.
  Future<Series?> getSeriesById(int id) async {
    final response = await _dio.get('/api/series/$id');
    if (response.statusCode == 200 && response.data != null) {
      final data = _unwrap(response.data);
      return Series.fromJson(data as Map<String, dynamic>);
    }
    return null;
  }

  /// Fetch paginated library items (movies and/or series).
  Future<({List<LibraryItem> items, int page, int pageSize, int totalCount, int totalPages})> getLibrary({
    String? type,
    String? sortBy,
    String? sortDir,
    int page = 1,
    int pageSize = 25,
  }) async {
    final response = await _dio.get(
      '/api/media/library',
      queryParameters: {
        if (type != null) 'type': type,
        if (sortBy != null) 'sortBy': sortBy,
        if (sortDir != null) 'sortDir': sortDir,
        'page': page,
        'pageSize': pageSize,
      },
    );

    if (response.statusCode == 200 && response.data != null) {
      final envelope = _decode(response.data) as Map<String, dynamic>;
      final data = envelope['data'] as List<dynamic>;
      final meta = envelope['meta'] as Map<String, dynamic>;

      final items = data
          .map((json) => LibraryItem.fromJson(json as Map<String, dynamic>))
          .toList();

      return (
        items: items,
        page: (meta['page'] as int?) ?? page,
        pageSize: (meta['pageSize'] as int?) ?? pageSize,
        totalCount: (meta['totalCount'] as int?) ?? items.length,
        totalPages: (meta['totalPages'] as int?) ?? 1,
      );
    }

    return (
      items: const <LibraryItem>[],
      page: page,
      pageSize: pageSize,
      totalCount: 0,
      totalPages: 0,
    );
  }

  /// Fetch full series detail with nested seasons and episodes.
  Future<Series?> getSeriesDetail(int id) async {
    final response = await _dio.get('/api/series/$id');
    if (response.statusCode == 200 && response.data != null) {
      final data = _unwrap(response.data);
      return Series.fromJson(data as Map<String, dynamic>);
    }
    return null;
  }

  /// Fetch every movie collection (FR-4).
  ///
  /// The server returns a bare list, not the paginated envelope.
  Future<List<MediaCollection>> getCollections() async {
    final response = await _dio.get('/api/collections');
    if (response.statusCode != 200 || response.data == null) return const [];
    final data = _unwrap(response.data);
    if (data is! List) return const [];
    return data
        .map((item) =>
            MediaCollection.fromJson(item as Map<String, dynamic>))
        .toList();
  }

  /// Fetch the movies of one collection (FR-4).
  Future<List<CollectionMovie>> getCollectionMovies(int collectionId) async {
    final response = await _dio.get('/api/collections/$collectionId');
    if (response.statusCode != 200 || response.data == null) return const [];
    final data = _unwrap(response.data);
    if (data is! Map) return const [];
    final movies = data['movies'];
    if (movies is! List) return const [];
    return movies
        .map((item) => CollectionMovie.fromJson(item as Map<String, dynamic>))
        .toList();
  }

  /// Search for movies and series by query term.
  Future<List<SearchResult>> search(String query, {String? mediaType}) async {
    final queryParams = <String, dynamic>{'term': query};
    if (mediaType != null) {
      queryParams['mediaType'] = mediaType;
    }
    final response = await _dio.get('/api/search', queryParameters: queryParams);
    if (response.statusCode == 200 && response.data != null) {
      final data = _unwrap(response.data);
      if (data is List) {
        return data
            .map((item) => SearchResult.fromJson(item as Map<String, dynamic>))
            .toList();
      }
    }
    return const [];
  }

  /// Search for releases (torrents) matching a search result.
  /// Valid `type` values accepted by `POST /api/releases/search`.
  ///
  /// The server enum is `generic | tvsearch | movie | music | book`. The client
  /// used to send `episode` / `series`, which the server rejected with HTTP 422
  /// (`body/type must be equal to one of the allowed values`) — measured on the
  /// TV 2026-11-07 via the client error pipeline.
  static const String searchTypeGeneric = 'generic';
  static const String searchTypeTv = 'tvsearch';
  static const String searchTypeMovie = 'movie';

  Future<List<Release>> searchReleases({
    String? query,
    String? type,
    int? season,
    int? episode,
    int? tmdbId,
    int? tvdbId,
    int? year,
    int? qualityProfileId,
  }) async {
    final body = <String, dynamic>{};
    if (query != null) body['query'] = query;
    if (type != null) body['type'] = type;
    if (season != null) body['season'] = season;
    if (episode != null) body['episode'] = episode;
    if (tmdbId != null) body['tmdbId'] = tmdbId;
    if (tvdbId != null) body['tvdbId'] = tvdbId;
    if (year != null) body['year'] = year;
    if (qualityProfileId != null) body['qualityProfileId'] = qualityProfileId;

    final response = await _dio.post('/api/releases/search', data: body);
    if (response.statusCode == 200 && response.data != null) {
      final data = _unwrap(response.data);
      if (data is Map<String, dynamic> && data['items'] is List) {
        return (data['items'] as List)
            .map((item) => Release.fromJson(item as Map<String, dynamic>))
            .toList();
      }
      if (data is List) {
        return data
            .map((item) => Release.fromJson(item as Map<String, dynamic>))
            .toList();
      }
    }
    return const [];
  }

  /// Delete a series by ID.
  ///
  /// [deleteFiles] is always sent explicitly (owner console #4, 2026-12-19): the TV's delete dialog
  /// asks Keep files / Delete files / Cancel and the client default is the safe one (keep files).
  Future<void> deleteSeries(int seriesId, {bool deleteFiles = false}) async {
    await _dio.delete(
      '/api/series/$seriesId',
      queryParameters: {'deleteFiles': deleteFiles},
    );
  }

  /// Delete a movie by ID (see [deleteSeries] for [deleteFiles]).
  Future<void> deleteMovie(int movieId, {bool deleteFiles = false}) async {
    await _dio.delete(
      '/api/movies/$movieId',
      queryParameters: {'deleteFiles': deleteFiles},
    );
  }

  /// Monitor / unmonitor one movie (PATCH /api/movies/:id/monitored).
  Future<void> setMovieMonitored(int movieId, bool monitored) async {
    await _dio.patch('/api/movies/$movieId/monitored', data: {'monitored': monitored});
  }

  /// Monitor / unmonitor one series (PATCH /api/series/:id/monitored).
  Future<void> setSeriesMonitored(int seriesId, bool monitored) async {
    await _dio.patch('/api/series/$seriesId/monitored', data: {'monitored': monitored});
  }

  /// Relink a movie folder's files as variants without touching metadata.
  Future<Map<String, dynamic>> rescanMovie(int movieId) async {
    final response = await _dio.post('/api/movies/$movieId/rescan');
    final data = response.data == null ? null : _unwrap(response.data);
    return data is Map ? Map<String, dynamic>.from(data) : <String, dynamic>{};
  }

  /// Refetch a series' metadata, upsert seasons/episodes and relink files.
  Future<Map<String, dynamic>> rescanSeries(int seriesId) async {
    final response = await _dio.post('/api/series/$seriesId/rescan');
    final data = response.data == null ? null : _unwrap(response.data);
    return data is Map ? Map<String, dynamic>.from(data) : <String, dynamic>{};
  }

  /// Fix a wrong match: point the movie at another TMDB id and refresh its metadata.
  Future<Map<String, dynamic>> rematchMovie(int movieId, {required int tmdbId}) async {
    final response = await _dio.post('/api/movies/$movieId/rematch', data: {'tmdbId': tmdbId});
    final data = response.data == null ? null : _unwrap(response.data);
    return data is Map ? Map<String, dynamic>.from(data) : <String, dynamic>{};
  }

  /// Fix a wrong match: point the series at another TVDB/TMDB id, replace its episodes and relink.
  Future<Map<String, dynamic>> rematchSeries(int seriesId, {int? tvdbId, int? tmdbId}) async {
    final body = <String, dynamic>{
      if (tvdbId != null) 'tvdbId': tvdbId,
      if (tmdbId != null) 'tmdbId': tmdbId,
    };
    final response = await _dio.post('/api/series/$seriesId/rematch', data: body);
    final data = response.data == null ? null : _unwrap(response.data);
    return data is Map ? Map<String, dynamic>.from(data) : <String, dynamic>{};
  }

  /// Grab a specific release by GUID and indexer ID.
  Future<void> grabRelease({
    required String guid,
    required int indexerId,
    int? downloadClientId,
  }) async {
    final body = <String, dynamic>{
      'guid': guid,
      'indexerId': indexerId,
    };
    if (downloadClientId != null) {
      body['downloadClientId'] = downloadClientId;
    }
    await _dio.post('/api/releases/grab', data: body);
  }

  /// Wanted & missing list (API review item #1, 2026-12-19): monitored movies with no file plus
  /// missing episodes of monitored series, ordered by the server's viewing priority. The TV shows
  /// the first page (the server allows up to 10k rows; 500 keeps one request).
  Future<WantedList> getWanted({String? type, int page = 1, int pageSize = 500}) async {
    final response = await _dio.get<Map<String, dynamic>>(
      '/api/media/wanted',
      queryParameters: {
        'page': page,
        'pageSize': pageSize,
        if (type != null) 'type': type,
      },
    );
    final raw = _decode(response.data);
    final items = <WantedItem>[];
    if (raw is Map<String, dynamic>) {
      final data = raw['data'];
      if (data is List) {
        for (final entry in data) {
          if (entry is Map) {
            items.add(WantedItem.fromJson(Map<String, dynamic>.from(entry)));
          }
        }
      }
    }
    final meta = raw is Map<String, dynamic> ? raw['meta'] : null;
    final total = meta is Map && meta['totalCount'] is num
        ? (meta['totalCount'] as num).toInt()
        : items.length;
    return WantedList(items: items, totalCount: total);
  }

  /// Ask the server to search and grab the best release for one wanted movie/episode.
  /// The server answers 404 `NO_RELEASES` when nothing matched.
  Future<void> autoSearchMedia({required int id, required String type}) async {
    await _dio.post('/api/media/$id/auto-search', data: {'type': type});
  }

  /// Trigger the background search for every wanted movie/episode.
  Future<void> searchAllWanted() async {
    await _dio.post('/api/wanted/search-all');
  }

  /// TV-safe client settings (owner console #3, 2026-12-19): the server's redacted projection
  /// (wantedLanguages, torrentLimits, streaming, mediaManagement, schedulerIntervals, logging) —
  /// never apiKeys/security/host.
  Future<TvSettings> getClientSettings() async {
    final response = await _dio.get<Map<String, dynamic>>('/api/settings/client');
    final data = _unwrap(response.data);
    return TvSettings.fromJson(Map<String, dynamic>.from(data as Map));
  }

  /// Patch the TV-safe settings subset; the server validates strictly and returns the redacted
  /// projection. A torrentLimits speed-limit change is applied to the running torrent manager.
  Future<TvSettings> patchClientSettings(Map<String, dynamic> patch) async {
    final response =
        await _dio.patch<Map<String, dynamic>>('/api/settings/client', data: patch);
    final data = _unwrap(response.data);
    return TvSettings.fromJson(Map<String, dynamic>.from(data as Map));
  }

  /// Subtitle settings for the TV: wanted-language priority + provider statuses (never keys).
  Future<SubtitleSettings> getSubtitleSettings() async {
    final response = await _dio.get<Map<String, dynamic>>('/api/settings/subtitles');
    final data = _unwrap(response.data);
    return SubtitleSettings.fromJson(Map<String, dynamic>.from(data as Map));
  }

  /// Update wanted languages and/or provider keys (write-only: null clears a key). Returns the
  /// redacted view, never the keys.
  Future<SubtitleSettings> putSubtitleSettings({
    List<String>? wantedLanguages,
    Map<String, String?>? providers,
  }) async {
    final body = <String, dynamic>{
      if (wantedLanguages != null) 'wantedLanguages': wantedLanguages,
      if (providers != null) 'providers': providers,
    };
    final response =
        await _dio.put<Map<String, dynamic>>('/api/settings/subtitles', data: body);
    final data = _unwrap(response.data);
    return SubtitleSettings.fromJson(Map<String, dynamic>.from(data as Map));
  }

  /// Owner request 2026-11-28: request the missing parts of a collection from the TV. The server
  /// syncs the TMDB parts, monitors the missing ones and hands them to the search worker.
  Future<Map<String, dynamic>> requestCollectionMissing(int collectionId) async {
    final response = await _dio.post<Map<String, dynamic>>(
      collectionRequestPath(collectionId),
      options: Options(extra: {'silentError': true}),
    );
    return (response.data == null ? null : _unwrap(response.data)) as Map<String, dynamic>? ??
        const {};
  }

  /// Request the missing parts of one series season (monitor + search hand-off).
  Future<Map<String, dynamic>> requestSeason(int seriesId, int seasonNumber) async {
    final response = await _dio.post<Map<String, dynamic>>(
      seasonRequestPath(seriesId, seasonNumber),
      options: Options(extra: {'silentError': true}),
    );
    return (response.data == null ? null : _unwrap(response.data)) as Map<String, dynamic>? ??
        const {};
  }

  /// Request every season's missing episodes at once.
  Future<Map<String, dynamic>> requestMissingSeasons(int seriesId) async {
    final response = await _dio.post<Map<String, dynamic>>(
      missingSeasonsRequestPath(seriesId),
      options: Options(extra: {'silentError': true}),
    );
    return (response.data == null ? null : _unwrap(response.data)) as Map<String, dynamic>? ??
        const {};
  }

  /// TMDB "similar" titles with library availability (also available: series variant).
  Future<List<SimilarTitle>> getSimilarTitles({required bool series, required int id}) async {
    final response = await _dio.get<Map<String, dynamic>>(
      similarTitlesPath(series: series, id: id),
    );
    if (response.data == null) return const [];
    final data = _unwrap(response.data);
    final items = (data as Map<String, dynamic>)['items'] as List<dynamic>? ?? const [];
    return items
        .map((item) => SimilarTitle.fromJson(item as Map<String, dynamic>))
        .toList();
  }

  /// Add a movie to the library.
  Future<void> addMovie({
    required int tmdbId,
    required String title,
    required int year,
    int? qualityProfileId,
    bool monitored = true,
    bool searchNow = true,
    String? overview,
    String? posterUrl,
    int? imdbId,
  }) async {
    await _dio.post('/api/media', data: {
      'mediaType': 'MOVIE',
      'tmdbId': tmdbId,
      'title': title,
      'year': year,
      'qualityProfileId': qualityProfileId ?? 1,
      'monitored': monitored,
      'searchNow': searchNow,
      if (overview != null) 'overview': overview,
      if (posterUrl != null) 'posterUrl': posterUrl,
      if (imdbId != null) 'imdbId': imdbId,
    });
  }

  /// Add a series to the library.
  Future<void> addSeries({
    required int tvdbId,
    required String title,
    required int year,
    int? qualityProfileId,
    bool monitored = true,
    bool searchNow = true,
    String? overview,
    String? posterUrl,
    int? tmdbId,
    String? imdbId,
  }) async {
    await _dio.post('/api/media', data: {
      'mediaType': 'TV',
      'tvdbId': tvdbId,
      'title': title,
      'year': year,
      'qualityProfileId': qualityProfileId ?? 1,
      'monitored': monitored,
      'searchNow': searchNow,
      if (overview != null) 'overview': overview,
      if (posterUrl != null) 'posterUrl': posterUrl,
      if (tmdbId != null) 'tmdbId': tmdbId,
      if (imdbId != null) 'imdbId': imdbId,
    });
  }

  /// Ship a client failure to the server for triage.
  ///
  /// Best-effort and short-timeout: telemetry must never delay or break the
  /// flow that hit the error.
  Future<void> reportClientError({
    required String message,
    String? stack,
    String severity = 'error',
    String? route,
    Map<String, dynamic>? context,
  }) async {
    await _dio.post(
      '/api/client-errors',
      data: {
        'message': message,
        'severity': severity,
        if (stack != null) 'stack': stack,
        if (route != null) 'route': route,
        if (context != null) 'context': context,
        'appVersion': kClientVersionName,
        'versionCode': clientVersionCode(),
        'platform': 'android',
        'clientTs': DateTime.now().toUtc().toIso8601String(),
      },
      options: Options(receiveTimeout: const Duration(seconds: 4)),
    );
  }

  /// Report playback position to the server.
  /// Server expects: {type, mediaId, position (seconds), duration (seconds)}
  Future<void> reportPlaybackProgress({
    required int mediaId,
    required String type,
    required int positionSeconds,
    required int durationSeconds,
  }) async {
    await _dio.post(
      '/api/playback/progress',
      data: {
        'type': type,
        'mediaId': mediaId,
        'position': positionSeconds,
        'duration': durationSeconds,
      },
      // This beacon owns the resume point, and the engine's own scans can keep
      // the server busy for a minute or two (library scan measured at 113 s).
      // The default 30 s receive timeout dropped progress reports while a scan
      // was running - the TV logged "took longer than 0:00:30 to receive data"
      // at 01:04 on 2026-11-18, exactly while the post-import scan ran.
      options: _progressBeaconOptions,
    );
  }

  /// Get the streaming URL for a media item by its ID and type.
  /// Server uses: GET /api/stream/:id?type=movie|episode
  String getStreamUrl(int mediaId, String type) {
    return '${state.baseUrl}/api/stream/$mediaId?type=$type';
  }

  /// Fetch upcoming releases for the next 7 days.
  Future<List<UpcomingItem>> getUpcoming() async {
    final response = await _dio.get('/api/dashboard/upcoming');
    if (response.statusCode == 200 && response.data != null) {
      final data = _unwrap(response.data);
      if (data is Map<String, dynamic> && data['items'] is List) {
        return (data['items'] as List)
            .map((item) => UpcomingItem.fromJson(item as Map<String, dynamic>))
            .toList();
      }
      if (data is List) {
        return data
            .map((item) => UpcomingItem.fromJson(item as Map<String, dynamic>))
            .toList();
      }
    }
    return const [];
  }

  /// Fetch calendar data for a specific month.
  Future<Map<String, List<UpcomingItem>>> getCalendarData(int year, int month) async {
    final response = await _dio.get('/api/dashboard/upcoming', queryParameters: {
      'range': 'month',
      'year': year,
      'month': month,
    });
    if (response.statusCode == 200 && response.data != null) {
      final data = _unwrap(response.data);
      List<dynamic> items;
      if (data is Map<String, dynamic> && data['items'] is List) {
        items = data['items'] as List;
      } else if (data is List) {
        items = data;
      } else {
        return {};
      }
      final result = <String, List<UpcomingItem>>{};
      for (final item in items) {
        final upcoming = UpcomingItem.fromJson(item as Map<String, dynamic>);
        result.putIfAbsent(upcoming.date, () => []).add(upcoming);
      }
      return result;
    }
    return {};
  }

  /// Fetch all active torrents.
  Future<List<TorrentItem>> getTorrents() async {
    final response = await _dio.get('/api/torrents');
    if (response.statusCode == 200 && response.data != null) {
      final data = _unwrap(response.data);
      if (data is Map<String, dynamic> && data['items'] is List) {
        return (data['items'] as List)
            .map((item) => TorrentItem.fromJson(item as Map<String, dynamic>))
            .toList();
      }
      if (data is List) {
        return data
            .map((item) => TorrentItem.fromJson(item as Map<String, dynamic>))
            .toList();
      }
    }
    return const [];
  }

  // --- Owner inbox (owner console #6, 2026-12-20; review #22) ---

  /// Recent owner-facing failure notices (IMPORT_FAILED etc.; search noise excluded) with read state.
  Future<InboxPage> getInbox({int limit = 20, bool unreadOnly = false}) async {
    final response = await _dio.get('/api/notifications/inbox', queryParameters: {
      'limit': limit,
      if (unreadOnly) 'unreadOnly': true,
    });
    if (response.statusCode == 200 && response.data != null) {
      final data = _unwrap(response.data);
      if (data is Map<String, dynamic>) return InboxPage.fromJson(data);
    }
    return InboxPage.empty;
  }

  Future<void> markInboxRead(int id) async {
    await _dio.post('/api/notifications/inbox/$id/read');
  }

  Future<int> markAllInboxRead() async {
    final response = await _dio.post('/api/notifications/inbox/read-all');
    if (response.statusCode == 200 && response.data != null) {
      final data = _unwrap(response.data);
      if (data is Map<String, dynamic>) {
        return (data['marked'] as num?)?.toInt() ?? 0;
      }
    }
    return 0;
  }

  /// Fetch activity events from the server.
  Future<List<ActivityEvent>> getActivity({
    int page = 1,
    int pageSize = 50,
    String? eventType,
    String? sourceModule,
    bool? success,
    String? types,
  }) async {
    final queryParams = <String, dynamic>{
      'page': page,
      'pageSize': pageSize,
    };
    if (eventType != null) queryParams['eventType'] = eventType;
    if (sourceModule != null) queryParams['sourceModule'] = sourceModule;
    if (success != null) queryParams['success'] = success;
    if (types != null) queryParams['types'] = types;

    final response = await _dio.get('/api/activity', queryParameters: queryParams);
    if (response.statusCode == 200 && response.data != null) {
      final data = _unwrap(response.data);
      if (data is Map<String, dynamic> && data['items'] is List) {
        return (data['items'] as List)
            .map((item) => ActivityEvent.fromJson(item as Map<String, dynamic>))
            .toList();
      }
      if (data is List) {
        return data
            .map((item) => ActivityEvent.fromJson(item as Map<String, dynamic>))
            .toList();
      }
    }
    return const [];
  }

  /// Pause a torrent by info hash.
  Future<void> pauseTorrent(String infoHash) async {
    await _dio.patch('/api/torrents/$infoHash/pause');
  }

  /// Resume a torrent by info hash.
  Future<void> resumeTorrent(String infoHash) async {
    await _dio.patch('/api/torrents/$infoHash/resume');
  }

  /// Remove a torrent by info hash.
  ///
  /// [deleteData] is always sent explicitly (owner console #2, 2026-12-19): the server's own
  /// default is `deleteData=true`, so the TV states its choice; this client default is the safe one
  /// (keep the files). The Wanted-owned confirmation dialog picks the value.
  Future<void> removeTorrent(String infoHash, {bool deleteData = false}) async {
    await _dio.delete(
      '/api/torrents/$infoHash',
      queryParameters: {'deleteData': deleteData},
    );
  }

  /// Retry the import for a failed `IMPORT_FAILED` activity event (owner console #2).
  Future<void> retryImport(int activityId) async {
    await _dio.post('/api/activity/$activityId/retry-import');
  }

  /// Connects to the server's SSE stream and yields parsed events.
  /// The returned stream emits SseEvent objects with event type and data.
  /// The caller is responsible for canceling the subscription when done.
  Stream<SseEvent> streamEvents() {
    final controller = StreamController<SseEvent>();

    void parseSseData(String raw) {
      final lines = raw.split('\n');
      String? eventType;
      String? data;

      for (final line in lines) {
        if (line.startsWith('event:')) {
          eventType = line.substring(6).trim();
        } else if (line.startsWith('data:')) {
          data = line.substring(5).trim();
        }
      }

      if (eventType != null && data != null) {
        dynamic parsed;
        try {
          parsed = jsonDecode(data);
        } catch (_) {
          parsed = data;
        }
        controller.add(SseEvent(event: eventType, data: parsed));
      }
    }

    Future<void> connect() async {
      if (state.baseUrl == null) {
        controller.close();
        return;
      }

      try {
        final response = await _dio.get<ResponseBody>(
          '/api/events/stream',
          options: Options(
            responseType: ResponseType.stream,
            headers: {
              'Accept': 'text/event-stream',
              'Cache-Control': 'no-cache',
            },
          ),
        );

        if (response.data == null) {
          controller.close();
          return;
        }

        String buffer = '';

        await for (final chunk in response.data!.stream) {
          final str = utf8.decode(chunk, allowMalformed: true);
          buffer += str;

          while (buffer.contains('\n\n')) {
            final frameEnd = buffer.indexOf('\n\n');
            final frame = buffer.substring(0, frameEnd);
            buffer = buffer.substring(frameEnd + 2);

            if (frame.startsWith('data:') || frame.startsWith('event:')) {
              parseSseData(frame);
            }
          }
        }
      } catch (e) {
        if (!controller.isClosed) {
          controller.addError(e);
        }
      } finally {
        if (!controller.isClosed) {
          controller.close();
        }
      }
    }

    connect();

    return controller.stream;
  }

  // --- Subtitle Methods ---

  /// Fetch subtitle variants for a movie.
  Future<List<VariantInventory>> getMovieSubtitles(int movieId) async {
    final response = await _dio.get('/api/subtitles/movie/$movieId/variants');
    if (response.statusCode == 200 && response.data != null) {
      final data = _unwrap(response.data);
      if (data is List) {
        return data
            .map((item) => VariantInventory.fromJson(item as Map<String, dynamic>))
            .toList();
      }
    }
    return const [];
  }

  /// Fetch subtitle variants for an episode.
  Future<List<VariantInventory>> getEpisodeSubtitles(int episodeId) async {
    final response = await _dio.get('/api/subtitles/episode/$episodeId/variants');
    if (response.statusCode == 200 && response.data != null) {
      final data = _unwrap(response.data);
      if (data is List) {
        return data
            .map((item) => VariantInventory.fromJson(item as Map<String, dynamic>))
            .toList();
      }
    }
    return const [];
  }

  // --- Subtitle maintenance (owner console #6, 2026-12-20) ---

  /// Series subtitle inventory: per-episode tracks + missing languages
  /// (`GET /api/subtitles/series/:id/variants`).
  Future<List<SeriesSubtitleEpisode>> getSeriesSubtitleInventory(int seriesId) async {
    final response = await _dio.get('/api/subtitles/series/$seriesId/variants');
    if (response.statusCode == 200 && response.data != null) {
      return parseSeriesSubtitleInventory(_unwrap(response.data));
    }
    return const [];
  }

  /// Remove one subtitle track (and its external file when it has one): `DELETE /api/subtitles/:id`.
  Future<void> deleteSubtitleTrack(int id) async {
    await _dio.delete('/api/subtitles/$id');
  }

  Future<Map<String, dynamic>> scanMovieSubtitles(int movieId) async {
    final response = await _dio.post('/api/subtitles/movie/$movieId/scan');
    return response.data == null
        ? const {}
        : (_unwrap(response.data) as Map<String, dynamic>? ?? const {});
  }

  Future<Map<String, dynamic>> matchMovieSidecars(int movieId) async {
    final response = await _dio.post(
      '/api/subtitles/movie/$movieId/match-sidecars',
      data: {'dryRun': false},
    );
    return response.data == null
        ? const {}
        : (_unwrap(response.data) as Map<String, dynamic>? ?? const {});
  }

  Future<Map<String, dynamic>> syncMovieSubtitles(int movieId) async {
    final response = await _dio.post('/api/subtitles/movie/$movieId/sync');
    return response.data == null
        ? const {}
        : (_unwrap(response.data) as Map<String, dynamic>? ?? const {});
  }

  Future<Map<String, dynamic>> scanSeriesSubtitles(int seriesId) async {
    final response = await _dio.post('/api/subtitles/series/$seriesId/scan');
    return response.data == null
        ? const {}
        : (_unwrap(response.data) as Map<String, dynamic>? ?? const {});
  }

  Future<Map<String, dynamic>> matchSeriesSidecars(int seriesId) async {
    final response = await _dio.post(
      '/api/subtitles/series/$seriesId/match-sidecars',
      data: {'dryRun': false},
    );
    return response.data == null
        ? const {}
        : (_unwrap(response.data) as Map<String, dynamic>? ?? const {});
  }

  Future<Map<String, dynamic>> syncSeriesSubtitles(int seriesId) async {
    final response = await _dio.post('/api/subtitles/series/$seriesId/sync');
    return response.data == null
        ? const {}
        : (_unwrap(response.data) as Map<String, dynamic>? ?? const {});
  }

  /// Owner request 2026-11-29: the TV context menus need one call per surface to run the subtitle
  /// automation (the same run the SPA menus use). Returns the number of subtitles downloaded.
  Future<int> runSubtitleAutomation({
    int? movieId,
    int? seriesId,
    int? seasonNumber,
    int? episodeId,
    int? collectionId,
  }) async {
    final path = subtitleSearchPath(
      movieId: movieId,
      seriesId: seriesId,
      seasonNumber: seasonNumber,
      episodeId: episodeId,
      collectionId: collectionId,
    );
    final response = await _dio.post<Map<String, dynamic>>(
      path,
      options: Options(extra: {'silentError': true}),
    );
    if (response.statusCode == 200 && response.data != null) {
      final data = _unwrap(response.data);
      if (data is Map<String, dynamic>) {
        // The engine queues client requests for the operator's zimuku SOP; `requested` is the
        // durable count. Older provider replies used `subtitlesDownloaded` — still tolerated.
        return (data['requested'] as num?)?.toInt()
            ?? (data['subtitlesDownloaded'] as num?)?.toInt()
            ?? 0;
      }
    }
    return 0;
  }

  /// Search for subtitles for a movie or episode.
  Future<List<SubtitleSearchResult>> searchSubtitles({
    int? movieId,
    int? episodeId,
    int? variantId,
  }) async {
    final body = <String, dynamic>{};
    if (movieId != null) body['movieId'] = movieId;
    if (episodeId != null) body['episodeId'] = episodeId;
    if (variantId != null) body['variantId'] = variantId;

    final response = await _dio.post('/api/subtitles/search', data: body);
    if (response.statusCode == 200 && response.data != null) {
      final data = _unwrap(response.data);
      if (data is List) {
        return data
            .map((item) => SubtitleSearchResult.fromJson(item as Map<String, dynamic>))
            .toList();
      }
    }
    return const [];
  }

  /// Download a subtitle candidate.
  Future<String?> downloadSubtitle({
    required SubtitleSearchResult candidate,
    int? movieId,
    int? episodeId,
    int? variantId,
  }) async {
    final body = <String, dynamic>{
      'candidate': {
        'languageCode': candidate.languageCode,
        'isForced': candidate.isForced,
        'isHi': candidate.isHi,
        'provider': candidate.provider,
        'score': candidate.score,
        if (candidate.extension != null) 'extension': candidate.extension,
      },
    };
    if (movieId != null) body['movieId'] = movieId;
    if (episodeId != null) body['episodeId'] = episodeId;
    if (variantId != null) body['variantId'] = variantId;

    final response = await _dio.post('/api/subtitles/download', data: body);
    if (response.statusCode == 200 && response.data != null) {
      final data = _unwrap(response.data);
      if (data is Map<String, dynamic>) {
        return data['storedPath'] as String?;
      }
    }
    return null;
  }

  /// Fetch all pages for a paginated endpoint.
  /// Requests pageSize=500 to minimize round-trips for large libraries.
  Future<List<T>> _fetchAllPaginated<T>(
    String path,
    T Function(dynamic json) fromJson, {
    Map<String, dynamic> query = const {},
  }) async {
    const pageSize = 500;
    final allItems = <T>[];
    var page = 1;

    while (true) {
      final response = await _dio.get(path, queryParameters: {
        ...query,
        'page': page,
        'pageSize': pageSize,
      });

      if (response.statusCode != 200 || response.data == null) break;

      final envelope = _unwrap(response.data);

      // The server returns either {items: [...], pagination: {...}}
      // or a flat list depending on the endpoint.
      List<dynamic> items;
      int totalCount;

      if (envelope is Map<String, dynamic> &&
          envelope.containsKey('items')) {
        items = envelope['items'] as List<dynamic>;
        final pagination =
            envelope['pagination'] as Map<String, dynamic>?;
        totalCount = (pagination?['totalCount'] as int?) ?? items.length;
      } else if (envelope is List) {
        items = envelope;
        totalCount = items.length;
      } else {
        break;
      }

      allItems.addAll(items.map(fromJson));

      // If we've fetched everything, stop
      if (allItems.length >= totalCount || items.length < pageSize) {
        break;
      }
      page++;
    }

    return allItems;
  }

  @override
  void dispose() {
    _healthTimer?.cancel();
    super.dispose();
  }
}

/// Provider for the API client.
final apiClientProvider =
    StateNotifierProvider<MediarrApiClient, ApiClientState>((ref) {
  return MediarrApiClient();
});

/// Ships client failures to the server for triage (owner requirement
/// 2026-11-07). Depends on the live client so the report goes to the server the
/// TV is actually connected to.
final errorReporterProvider = Provider<ErrorReporter>((ref) {
  final client = ref.read(apiClientProvider.notifier);
  final reporter = ErrorReporter(client);
  // The HTTP interceptor reports through this binding.
  client.errorReporter = reporter;
  return reporter;
});
