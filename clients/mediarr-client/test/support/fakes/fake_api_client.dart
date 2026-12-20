import 'dart:async';

import 'package:mediarr_client/shared/models/adult_item.dart';
import 'package:mediarr_client/shared/models/collection.dart';
import 'package:mediarr_client/shared/models/library_item.dart';
import 'package:mediarr_client/shared/models/library_search_item.dart';
import 'package:mediarr_client/shared/models/movie.dart';
import 'package:mediarr_client/shared/models/youtube_video.dart';
import 'package:mediarr_client/shared/models/music.dart';
import 'package:mediarr_client/shared/models/search_result.dart';
import 'package:mediarr_client/shared/models/inbox.dart';
import 'package:mediarr_client/shared/models/wanted_item.dart';
import 'package:mediarr_client/shared/models/tv_settings.dart';
import 'package:mediarr_client/shared/models/series.dart';
import 'package:mediarr_client/shared/models/subtitle_models.dart';
import 'package:mediarr_client/shared/models/system_panel.dart';
import 'package:mediarr_client/shared/services/api_client.dart';

/// Test fixture for [MediarrApiClient].
///
/// Pattern from `test-strategy.md` §3: extend the real `MediarrApiClient`
/// (the Riverpod notifier), implement every public method as
/// `throw UnimplementedError`, and override only the methods the test needs.
///
/// Why extend instead of `implements`: `library_screen_test.dart` already uses
/// `apiClientProvider.overrideWith((ref) => FakeMediarrApiClient(...))` style
/// overrides elsewhere. If we `implements`, every new API method added to
/// [MediarrApiClient] would force this fake to grow a stub (lessons-learned
/// 2026-04-17). Extending keeps the surface stable: only the methods we
/// explicitly throw surface as test failures.
///
/// Coverage scope (per test-strategy.md §3 — `fakes/fake_api_client.dart`):
///   - [getMovie]            — Phase 1 nav tap → MovieDetailScreen
///   - [getSeriesById]       — Phase 1 nav tap → SeriesDetailScreen
///   - [getSeriesDetail]     — SeriesDetailScreen.initState() refetch
///   - [getMovieSubtitles]   — Phase 3 subtitle fetch (Completer-driven
///                             loading/error/success test)
///   - [getStreamUrl]        — Phase 3 + Phase 4 Play action (records
///                             (movieId, type) / (episodeId, type) so the
///                             play test can assert the right id was
///                             fetched without needing to mount
///                             PlaybackScreen — which would crash a Flutter
///                             widget test environment via media_kit)
///   - [searchReleases]      — Phase 3 Search Upgrades + Phase 4 per-episode
///                             Search and series-level Search All Missing
///                             (records (query, type))
///   - [deleteSeries]        — Phase 4 Delete Series series-level action
///                             (records seriesId; the AlertDialog flow is
///                             tested via ActionBar's destructive path)
class FakeMediarrApiClient extends MediarrApiClient {
  /// Every playback-session signal the service sent: (state, stop).
  final List<({String type, int mediaId, String state, bool stop})> playbackSessionSignals = [];
  List<Movie> moviesReturn = const [];
  List<LibrarySearchItem> librarySearchReturn = const [];
  String? lastLibrarySearchQuery;

  @override
  Future<List<LibrarySearchItem>> searchLibrary({
    required String query,
    String type = 'all',
    int limit = 30,
  }) async {
    lastLibrarySearchQuery = query;
    return librarySearchReturn;
  }
  List<Series> seriesReturn = const [];

  @override
  Future<List<Movie>> getMovies() async => moviesReturn;

  @override
  Future<List<Series>> getSeries() async => seriesReturn;

  @override
  Future<List<YoutubeVideo>> getYoutubeVideos({int limit = 200}) async => youtubeVideosReturn;

  @override
  Future<YoutubeQueueSummary?> getYoutubeQueue() async => youtubeQueueReturn;

  @override
  Future<YoutubeLatestPage> getYoutubeLatest({int limit = 8, bool podcast = false}) async => youtubeLatestReturn;
  FakeMediarrApiClient() : super();

  // --- Test-controllable returns ---

  Movie? getMovieReturn;
  List<YoutubeVideo> youtubeVideosReturn = const [];
  YoutubeLatestPage youtubeLatestReturn = const YoutubeLatestPage(items: [], newCount: 0);
  final List<({int trackId, int position, int duration})> musicProgressCalls = [];

  @override
  Future<void> reportMusicProgress({required int trackId, required int positionSeconds, required int durationSeconds}) async {
    musicProgressCalls.add((trackId: trackId, position: positionSeconds, duration: durationSeconds));
  }
  final List<({int trackId, int position, int duration})> musicSkipCalls = [];

  @override
  Future<void> reportMusicSkip({required int trackId, required int positionSeconds, required int durationSeconds}) async {
    musicSkipCalls.add((trackId: trackId, position: positionSeconds, duration: durationSeconds));
  }
  YoutubeQueueSummary? youtubeQueueReturn;
  Object? getMovieError;

  // --- Collections (FR-4) ---

  List<MediaCollection> getCollectionsReturn = const [];
  List<CollectionMovie> getCollectionMoviesReturn = const [];
  final List<int> getCollectionMoviesCalls = [];

  // --- Music (feature_music_library_20261107) ---

  List<MusicArtist> musicArtistsReturn = const [];
  List<MusicAlbum> musicAlbumsReturn = const [];
  List<MusicTrack> musicTracksReturn = const [];

  String? lastMoviesSearch;
  String? lastYoutubeQuery;

  @override
  Future<YoutubeVideoPage> getYoutubeVideoPage({
    String query = '',
    String sort = 'added',
    String watched = 'all',
    String? channel,
    int offset = 0,
    int limit = 200,
  }) async {
    lastYoutubeQuery = query;
    final all = await getYoutubeVideos(limit: limit);
    final filtered = query.isEmpty
        ? all
        : all.where((video) => '${video.title} ${video.channel ?? ''}'.toLowerCase().contains(query.toLowerCase())).toList();
    return YoutubeVideoPage(items: filtered, total: filtered.length, offset: offset);
  }

  @override
  Future<List<Movie>> getMoviesFiltered({
    String search = '',
    String sortBy = 'title',
    bool sortAsc = true,
    bool? monitored,
  }) async {
    lastMoviesSearch = search;
    return getMovies();
  }
  MusicAlbumDetail? musicAlbumReturn;
  final List<int?> musicAlbumsArtistCalls = [];
  final List<int> musicAlbumCalls = [];

  @override
  Future<List<MusicArtist>> getMusicArtists() async => musicArtistsReturn;

  @override
  Future<List<MusicAlbum>> getMusicAlbums({int? artistId, bool recent = false}) async {
    musicAlbumsArtistCalls.add(artistId);
    return musicAlbumsReturn;
  }

  @override
  Future<List<MusicTrack>> getMusicTracks({String query = '', int limit = 100}) async => musicTracksReturn;

  String? lastMusicTracksQuery;
  int? lastMusicTracksLimit;

  @override
  Future<MusicTrackPage> getMusicTrackPage({
    String query = '',
    int limit = 200,
    int offset = 0,
    String sort = 'title',
    int? artistId,
    int? albumId,
  }) async {
    lastMusicTracksQuery = query;
    lastMusicTracksLimit = limit;
    final filtered = query.isEmpty
        ? musicTracksReturn
        : musicTracksReturn.where((track) {
            final haystack = '${track.title} ${track.artistName ?? ''} ${track.albumTitle ?? ''}'.toLowerCase();
            return haystack.contains(query.toLowerCase());
          }).toList();
    return MusicTrackPage(items: filtered, total: filtered.length, offset: offset);
  }

  @override
  Future<MusicAlbumDetail> getMusicAlbum(int albumId) async {
    musicAlbumCalls.add(albumId);
    return musicAlbumReturn ??
        MusicAlbumDetail(
          album: MusicAlbum(id: albumId, artistId: 1, title: 'Album'),
          tracks: const [],
        );
  }

  @override
  String musicStreamUrl(int trackId) => 'http://example.com/music/$trackId';

  @override
  String musicArtworkUrl(int albumId) => 'http://example.com/art/$albumId';

  @override
  Future<List<MediaCollection>> getCollections() async =>
      getCollectionsReturn;

  @override
  Future<List<CollectionMovie>> getCollectionMovies(int collectionId) async {
    getCollectionMoviesCalls.add(collectionId);
    return getCollectionMoviesReturn;
  }

  Series? getSeriesByIdReturn;
  Object? getSeriesByIdError;

  Series? getSeriesDetailReturn;
  Object? getSeriesDetailError;

  /// When non-null, [getSeriesDetail] returns this completer's future
  /// instead of the synchronous [getSeriesDetailReturn]. Used by Phase 4
  /// loading-state tests to hold the screen in its loading state until the
  /// test is ready to assert.
  Completer<Series?>? getSeriesDetailCompleter;

  List<VariantInventory> getMovieSubtitlesReturn = const [];
  Object? getMovieSubtitlesError;

  /// When non-null, [getMovieSubtitles] returns this completer's future
  /// instead of the synchronous [getMovieSubtitlesReturn]. Used by Phase 3
  /// loading-state tests to hold the screen in its loading state until the
  /// test is ready to assert.
  Completer<List<VariantInventory>>? getMovieSubtitlesCompleter;

  // --- Recorded calls (for behavior assertions) ---

  final List<int> getMovieCalls = [];
  final List<int> getSeriesByIdCalls = [];
  final List<int> getSeriesDetailCalls = [];
  final List<int> getMovieSubtitlesCalls = [];
  final List<({int movieId, String type})> getStreamUrlCalls = [];

  // --- Overrides ---

  @override
  Future<Movie?> getMovie(int id) async {
    getMovieCalls.add(id);
    if (getMovieError != null) throw getMovieError!;
    return getMovieReturn;
  }

  @override
  Future<Series?> getSeriesById(int id) async {
    getSeriesByIdCalls.add(id);
    if (getSeriesByIdError != null) throw getSeriesByIdError!;
    return getSeriesByIdReturn;
  }

  final List<({int seasonId, bool watched})> seasonWatchedCalls = [];

  @override
  Future<int> setSeasonWatched({required int seasonId, required bool watched}) async {
    seasonWatchedCalls.add((seasonId: seasonId, watched: watched));
    return 0;
  }

  @override
  Future<Series?> getSeriesDetail(int id) async {
    getSeriesDetailCalls.add(id);
    if (getSeriesDetailCompleter != null) {
      return getSeriesDetailCompleter!.future;
    }
    if (getSeriesDetailError != null) throw getSeriesDetailError!;
    return getSeriesDetailReturn;
  }

  @override
  Future<List<VariantInventory>> getMovieSubtitles(int movieId) async {
    getMovieSubtitlesCalls.add(movieId);
    if (getMovieSubtitlesCompleter != null) {
      return getMovieSubtitlesCompleter!.future;
    }
    if (getMovieSubtitlesError != null) throw getMovieSubtitlesError!;
    return getMovieSubtitlesReturn;
  }

  // --- searchReleases (Phase 3 Search Upgrades + Phase 4 Search All Missing
  //     and per-episode Search) ---

  List<Release> searchReleasesReturn = const [];
  Object? searchReleasesError;
  final List<({String? query, String? type, int? season, int? episode})>
      searchReleasesCalls = [];

  @override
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
    searchReleasesCalls
        .add((query: query, type: type, season: season, episode: episode));
    if (searchReleasesError != null) throw searchReleasesError!;
    return searchReleasesReturn;
  }

  // --- wanted / missing + auto search (API review item #1, 2026-12-19) ---

  List<WantedItem> wantedReturn = const [];
  int wantedTotalCount = 0;
  Object? wantedError;
  final List<({String? type, int page, int pageSize})> getWantedCalls = [];

  @override
  Future<WantedList> getWanted({String? type, int page = 1, int pageSize = 500}) async {
    getWantedCalls.add((type: type, page: page, pageSize: pageSize));
    if (wantedError != null) throw wantedError!;
    return WantedList(items: wantedReturn, totalCount: wantedTotalCount);
  }

  final List<({int id, String type})> autoSearchCalls = [];
  Object? autoSearchError;

  @override
  Future<void> autoSearchMedia({required int id, required String type}) async {
    autoSearchCalls.add((id: id, type: type));
    if (autoSearchError != null) throw autoSearchError!;
  }

  int searchAllWantedCount = 0;
  Object? searchAllWantedError;

  @override
  Future<void> searchAllWanted() async {
    searchAllWantedCount += 1;
    if (searchAllWantedError != null) throw searchAllWantedError!;
  }

  // --- downloads / activity (owner console #2, 2026-12-19) ---

  List<TorrentItem> torrentsReturn = const [];
  Object? getTorrentsError;
  int getTorrentsCalls = 0;

  @override
  Future<List<TorrentItem>> getTorrents() async {
    getTorrentsCalls += 1;
    if (getTorrentsError != null) throw getTorrentsError!;
    return torrentsReturn;
  }

  List<ActivityEvent> activityReturn = const [];
  Object? getActivityError;
  final List<
      ({
        int page,
        int pageSize,
        String? eventType,
        String? sourceModule,
        bool? success,
        String? types,
      })> getActivityCalls = [];

  @override
  Future<List<ActivityEvent>> getActivity({
    int page = 1,
    int pageSize = 50,
    String? eventType,
    String? sourceModule,
    bool? success,
    String? types,
  }) async {
    getActivityCalls.add((
      page: page,
      pageSize: pageSize,
      eventType: eventType,
      sourceModule: sourceModule,
      success: success,
      types: types,
    ));
    if (getActivityError != null) throw getActivityError!;
    return activityReturn;
  }

  final List<String> pauseTorrentCalls = [];
  final List<String> resumeTorrentCalls = [];
  final List<({String infoHash, bool deleteData})> removeTorrentCalls = [];
  Object? torrentActionError;

  @override
  Future<void> pauseTorrent(String infoHash) async {
    pauseTorrentCalls.add(infoHash);
    if (torrentActionError != null) throw torrentActionError!;
  }

  @override
  Future<void> resumeTorrent(String infoHash) async {
    resumeTorrentCalls.add(infoHash);
    if (torrentActionError != null) throw torrentActionError!;
  }

  @override
  Future<void> removeTorrent(String infoHash, {bool deleteData = false}) async {
    removeTorrentCalls.add((infoHash: infoHash, deleteData: deleteData));
    if (torrentActionError != null) throw torrentActionError!;
  }

  final List<int> retryImportCalls = [];
  Object? retryImportError;

  @override
  Future<void> retryImport(int activityId) async {
    retryImportCalls.add(activityId);
    if (retryImportError != null) throw retryImportError!;
  }

  // --- TV-safe settings (owner console #3, 2026-12-19) ---

  TvSettings clientSettingsReturn = const TvSettings();
  Object? clientSettingsError;
  Object? patchClientSettingsError;
  int getClientSettingsCalls = 0;
  final List<Map<String, dynamic>> patchClientSettingsCalls = [];

  @override
  Future<TvSettings> getClientSettings() async {
    getClientSettingsCalls += 1;
    if (clientSettingsError != null) throw clientSettingsError!;
    return clientSettingsReturn;
  }

  @override
  Future<TvSettings> patchClientSettings(Map<String, dynamic> patch) async {
    patchClientSettingsCalls.add(patch);
    if (patchClientSettingsError != null) throw patchClientSettingsError!;
    // Simulate the server: merge the section objects and return the redacted projection.
    final limits = clientSettingsReturn.torrentLimits;
    final mergedLimits = <String, dynamic>{
      'maxActiveDownloads': limits.maxActiveDownloads,
      'maxActiveSeeds': limits.maxActiveSeeds,
      'globalDownloadLimitKbps': limits.globalDownloadLimitKbps,
      'globalUploadLimitKbps': limits.globalUploadLimitKbps,
      'seedRatioLimit': limits.seedRatioLimit,
      'seedTimeLimitMinutes': limits.seedTimeLimitMinutes,
      'seedLimitAction': limits.seedLimitAction,
      ...?((patch['torrentLimits'] as Map?)?.map((k, v) => MapEntry(k.toString(), v))),
    };
    final streaming = <String, dynamic>{
      'watchedThreshold': clientSettingsReturn.streaming.watchedThreshold,
      'discoveryEnabled': clientSettingsReturn.streaming.discoveryEnabled,
      ...?((patch['streaming'] as Map?)?.map((k, v) => MapEntry(k.toString(), v))),
    };
    clientSettingsReturn = TvSettings(
      wantedLanguages: (patch['wantedLanguages'] as List?)?.cast<String>() ??
          clientSettingsReturn.wantedLanguages,
      torrentLimits: TvTorrentLimits.fromJson(mergedLimits),
      streaming: TvStreaming.fromJson(streaming),
    );
    return clientSettingsReturn;
  }

  SubtitleSettings subtitleSettingsReturn = const SubtitleSettings();
  Object? subtitleSettingsError;
  Object? putSubtitleSettingsError;
  int getSubtitleSettingsCalls = 0;
  final List<Map<String, dynamic>> putSubtitleSettingsCalls = [];

  @override
  Future<SubtitleSettings> getSubtitleSettings() async {
    getSubtitleSettingsCalls += 1;
    if (subtitleSettingsError != null) throw subtitleSettingsError!;
    return subtitleSettingsReturn;
  }

  @override
  Future<SubtitleSettings> putSubtitleSettings({
    List<String>? wantedLanguages,
    Map<String, String?>? providers,
  }) async {
    putSubtitleSettingsCalls.add({
      if (wantedLanguages != null) 'wantedLanguages': wantedLanguages,
      if (providers != null) 'providers': providers,
    });
    if (putSubtitleSettingsError != null) throw putSubtitleSettingsError!;
    final nextProviders = subtitleSettingsReturn.providers.map((p) {
      final provided = providers != null && providers.containsKey(p.id);
      if (!provided) return p;
      final value = providers[p.id];
      final configured = value != null && value.isNotEmpty;
      return SubtitleProviderStatus(
        id: p.id,
        name: p.name,
        available: p.available,
        configured: configured,
        status: !p.available
            ? 'unavailable'
            : configured
                ? 'active'
                : 'disabled',
        unavailableReason: p.unavailableReason,
      );
    }).toList();
    subtitleSettingsReturn = SubtitleSettings(
      wantedLanguages:
          List.of(wantedLanguages ?? subtitleSettingsReturn.wantedLanguages),
      providers: nextProviders,
    );
    return subtitleSettingsReturn;
  }

  // --- deleteSeries (Phase 4 Delete Series series-level action) ---

  Object? deleteSeriesError;
  final List<int> deleteSeriesCalls = [];
  final List<bool> deleteSeriesDeleteFilesCalls = [];

  @override
  Future<void> deleteSeries(int seriesId, {bool deleteFiles = false}) async {
    deleteSeriesCalls.add(seriesId);
    deleteSeriesDeleteFilesCalls.add(deleteFiles);
    if (deleteSeriesError != null) throw deleteSeriesError!;
  }

  // --- deleteMovie (movie-level Delete action) ---

  Object? deleteMovieError;
  final List<int> deleteMovieCalls = [];
  final List<bool> deleteMovieDeleteFilesCalls = [];

  @override
  Future<void> deleteMovie(int movieId, {bool deleteFiles = false}) async {
    deleteMovieCalls.add(movieId);
    deleteMovieDeleteFilesCalls.add(deleteFiles);
    if (deleteMovieError != null) throw deleteMovieError!;
  }

  // --- library management (owner console #4, 2026-12-19) ---

  final List<({int id, bool monitored})> setMovieMonitoredCalls = [];
  final List<({int id, bool monitored})> setSeriesMonitoredCalls = [];
  Object? monitoredError;

  @override
  Future<void> setMovieMonitored(int movieId, bool monitored) async {
    setMovieMonitoredCalls.add((id: movieId, monitored: monitored));
    if (monitoredError != null) throw monitoredError!;
  }

  @override
  Future<void> setSeriesMonitored(int seriesId, bool monitored) async {
    setSeriesMonitoredCalls.add((id: seriesId, monitored: monitored));
    if (monitoredError != null) throw monitoredError!;
  }

  final List<int> rescanMovieCalls = [];
  final List<int> rescanSeriesCalls = [];
  Object? rescanError;
  Map<String, dynamic> rescanMovieResult = const {'filesLinked': 1};
  Map<String, dynamic> rescanSeriesResult = const {
    'episodeCount': 2,
    'filesLinked': 2,
  };

  @override
  Future<Map<String, dynamic>> rescanMovie(int movieId) async {
    rescanMovieCalls.add(movieId);
    if (rescanError != null) throw rescanError!;
    return rescanMovieResult;
  }

  @override
  Future<Map<String, dynamic>> rescanSeries(int seriesId) async {
    rescanSeriesCalls.add(seriesId);
    if (rescanError != null) throw rescanError!;
    return rescanSeriesResult;
  }

  final List<({int id, int tmdbId})> rematchMovieCalls = [];
  final List<({int id, int? tvdbId, int? tmdbId})> rematchSeriesCalls = [];
  Object? rematchError;

  @override
  Future<Map<String, dynamic>> rematchMovie(int movieId, {required int tmdbId}) async {
    rematchMovieCalls.add((id: movieId, tmdbId: tmdbId));
    if (rematchError != null) throw rematchError!;
    return {'id': movieId, 'tmdbId': tmdbId};
  }

  @override
  Future<Map<String, dynamic>> rematchSeries(int seriesId, {int? tvdbId, int? tmdbId}) async {
    rematchSeriesCalls.add((id: seriesId, tvdbId: tvdbId, tmdbId: tmdbId));
    if (rematchError != null) throw rematchError!;
    return {'id': seriesId, 'tvdbId': tvdbId, 'tmdbId': tmdbId};
  }


  // --- searchSubtitles (SubtitleSearchSheet) ---

  List<SubtitleSearchResult> searchSubtitlesReturn = const [];
  Object? searchSubtitlesError;
  final List<({int? movieId, int? episodeId, int? variantId})> searchSubtitlesCalls = [];

  @override
  Future<List<SubtitleSearchResult>> searchSubtitles({
    int? movieId,
    int? episodeId,
    int? variantId,
  }) async {
    searchSubtitlesCalls.add((movieId: movieId, episodeId: episodeId, variantId: variantId));
    if (searchSubtitlesError != null) throw searchSubtitlesError!;
    return searchSubtitlesReturn;
  }

  // --- getPlaybackManifest (PlaybackScreen._startPlayback) ---

  PlaybackManifest? getPlaybackManifestReturn;
  final List<({String mediaType, int mediaId, bool watched})> setWatchedCalls = [];

  @override
  Future<void> setWatched({required String mediaType, required int mediaId, required bool watched}) async {
    setWatchedCalls.add((mediaType: mediaType, mediaId: mediaId, watched: watched));
  }
  Object? getPlaybackManifestError;
  /// When set, the manifest request waits for this before answering. Lets tests
  /// dispose the playback screen while the request is still in flight.
  Completer<void>? getPlaybackManifestGate;
  final List<({int mediaId, String type})> getPlaybackManifestCalls = [];

  @override
  Future<PlaybackManifest?> getPlaybackManifest({
    required int mediaId,
    required String type,
    String? userId,
  }) async {
    getPlaybackManifestCalls.add((mediaId: mediaId, type: type));
    final gate = getPlaybackManifestGate;
    if (gate != null) await gate.future;
    if (getPlaybackManifestError != null) throw getPlaybackManifestError!;
    return getPlaybackManifestReturn;
  }

  // --- reportPlaybackProgress (PlaybackService progress timer) ---

  final List<({int mediaId, String type, int positionSeconds, int durationSeconds})>
      reportPlaybackProgressCalls = [];
  Object? reportPlaybackProgressError;

  @override
  Future<void> reportPlaybackProgress({
    required int mediaId,
    required String type,
    required int positionSeconds,
    required int durationSeconds,
  }) async {
    reportPlaybackProgressCalls.add((
      mediaId: mediaId,
      type: type,
      positionSeconds: positionSeconds,
      durationSeconds: durationSeconds,
    ));
    if (reportPlaybackProgressError != null) throw reportPlaybackProgressError!;
  }

  // --- downloadSubtitle (SubtitleSearchSheet) ---

  String? downloadSubtitleReturn;
  Object? downloadSubtitleError;

  @override
  Future<String?> downloadSubtitle({
    required SubtitleSearchResult candidate,
    int? movieId,
    int? episodeId,
    int? variantId,
  }) async {
    if (downloadSubtitleError != null) throw downloadSubtitleError!;
    return downloadSubtitleReturn;
  }

  // --- grabRelease (QualityUpgradeSheet) ---

  Object? grabReleaseError;
  final List<({String guid, int indexerId})> grabReleaseCalls = [];

  @override
  Future<void> grabRelease({
    required String guid,
    required int indexerId,
    int? downloadClientId,
  }) async {
    grabReleaseCalls.add((guid: guid, indexerId: indexerId));
    if (grabReleaseError != null) throw grabReleaseError!;
  }

  // --- Default no-op stubs for methods not exercised by tests ---
  // LibraryScreen calls getLibrary via libraryProvider; tests
  // override libraryProvider directly so getLibrary is not invoked here.

  @override
  Future<({List<LibraryItem> items, int page, int pageSize, int totalCount, int totalPages})> getLibrary({
    String? type,
    String? sortBy,
    String? sortDir,
    int page = 1,
    int pageSize = 25,
  }) async {
    throw UnimplementedError('FakeMediarrApiClient.getLibrary — override libraryProvider in test');
  }

  // --- metadata search (fix match / add title) ---
  List<SearchResult> metadataSearchReturn = const [];
  Object? metadataSearchError;
  final List<({String query, String? mediaType})> metadataSearchCalls = [];

  @override
  Future<List<SearchResult>> search(String query, {String? mediaType}) async {
    metadataSearchCalls.add((query: query, mediaType: mediaType));
    if (metadataSearchError != null) throw metadataSearchError!;
    return metadataSearchReturn;
  }

  @override
  Future<List<VariantInventory>> getEpisodeSubtitles(int episodeId) async {
    throw UnimplementedError('FakeMediarrApiClient.getEpisodeSubtitles');
  }

  @override
  String getStreamUrl(int mediaId, String type) {
    getStreamUrlCalls.add((movieId: mediaId, type: type));
    return 'http://fake/$type/$mediaId';
  }

  // --- Adult library + retention decisions (feature_adult_retention_keep_delete_20261111) ---

  AdultItemsPage adultItemsReturn = const AdultItemsPage(
    items: [],
    page: 1,
    pageSize: 24,
    totalCount: 0,
    needsReview: 0,
  );
  Object? getAdultItemsError;
  final List<({String? query, int page, int pageSize, List<String> tags})> getAdultItemsCalls = [];

  AdultSeriesPage adultSeriesReturn = const AdultSeriesPage(series: [], unshelved: 0);
  List<AdultTagCount> adultTagsReturn = const [];

  AdultDecisions adultDecisionsReturn = const AdultDecisions();
  Object? fetchAdultDecisionsError;
  int fetchAdultDecisionsCalls = 0;

  /// Overrides the default effect of a decision, which mirrors the server: the item leaves the
  /// undecided list and — for delete — disappears from the library, because the file is gone.
  AdultDecisionResult Function(int id, String decision)? decideAdultItemHandler;
  Object? decideAdultItemError;
  final List<({int id, String decision})> decideAdultItemCalls = [];

  @override
  Future<void> reportPlaybackSession({
    required String type,
    required int mediaId,
    required String state,
    String? sessionId,
    bool stop = false,
  }) async {
    playbackSessionSignals.add((type: type, mediaId: mediaId, state: state, stop: stop));
  }

  /// Home "Next up" row (owner request 2026-11-22); empty unless a test sets it.
  List<NextUpItem> nextUpItems = const [];

  @override
  Future<List<NextUpItem>> getNextUp({int limit = 20}) async => nextUpItems;

  @override
  Future<AdultItemsPage> getAdultItems({
    String? query,
    int page = 1,
    int pageSize = 24,
    List<String> tags = const [],
    bool reviewOnly = false,
  }) async {
    getAdultItemsCalls.add((query: query, page: page, pageSize: pageSize, tags: tags));
    if (getAdultItemsError != null) throw getAdultItemsError!;
    return adultItemsReturn;
  }

  @override
  Future<AdultSeriesPage> getAdultSeries() async => adultSeriesReturn;

  @override
  Future<List<AdultTagCount>> getAdultTags() async => adultTagsReturn;

  @override
  Future<AdultDecisions> fetchAdultDecisions() async {
    fetchAdultDecisionsCalls += 1;
    if (fetchAdultDecisionsError != null) throw fetchAdultDecisionsError!;
    return adultDecisionsReturn;
  }

  @override
  Future<AdultDecisionResult> decideAdultItem(int id, String decision) async {
    decideAdultItemCalls.add((id: id, decision: decision));
    if (decideAdultItemError != null) throw decideAdultItemError!;
    final handler = decideAdultItemHandler;
    if (handler != null) return handler(id, decision);
    final remaining =
        adultDecisionsReturn.items.where((candidate) => candidate.id != id).toList();
    adultDecisionsReturn = AdultDecisions(items: remaining, total: remaining.length);
    if (decision == 'delete') {
      adultItemsReturn = AdultItemsPage(
        items: adultItemsReturn.items.where((item) => item.id != id).toList(),
        page: adultItemsReturn.page,
        pageSize: adultItemsReturn.pageSize,
        totalCount:
            adultItemsReturn.totalCount > 0 ? adultItemsReturn.totalCount - 1 : 0,
        needsReview: adultItemsReturn.needsReview,
      );
    }
    return AdultDecisionResult(
      id: id,
      decision: decision,
      kept: decision == 'keep',
      deleted: decision == 'delete',
    );
  }

  @override
  String adultStreamUrl(int id) => 'http://fake/adult/$id';

  final List<({int mediaId, int positionSeconds, int durationSeconds})>
      reportAdultProgressCalls = [];

  @override
  Future<void> reportAdultProgress({
    required int mediaId,
    required int positionSeconds,
    required int durationSeconds,
  }) async {
    reportAdultProgressCalls.add((
      mediaId: mediaId,
      positionSeconds: positionSeconds,
      durationSeconds: durationSeconds,
    ));
  }

  // --- System panel (owner console #5, 2026-12-19) ---

  SystemPanelStatus? systemPanelStatusReturn = const SystemPanelStatus(
    health: SystemHealthInfo(overall: 'ok', checks: []),
    version: SystemVersionInfo(version: '1.0.0'),
  );
  SystemStorageSummary? systemStorageReturn = const SystemStorageSummary(
    roots: [],
    dbPath: '/config/mediarr.db',
    dbSizeBytes: 88752128,
    backupsDir: '/config/backups',
    backupsCount: 0,
    backupsSizeBytes: 0,
  );
  List<SchedulerJobInfo> schedulerJobsReturn = const [];
  List<TaskHistoryEntry> taskHistoryReturn = const [];
  List<BackupFileInfo> backupsReturn = const [];
  List<LogFileInfo> logFilesReturn = const [];
  String logTextReturn = '';
  Object? systemPanelError;
  Object? createBackupError;
  Object? triggerJobError;
  final List<String> triggerJobCalls = [];
  int createBackupCalls = 0;
  BackupFileInfo? createBackupResult;

  @override
  Future<SystemPanelStatus?> getSystemPanelStatus() async {
    if (systemPanelError != null) throw systemPanelError!;
    return systemPanelStatusReturn;
  }

  @override
  Future<SystemStorageSummary?> getSystemStorage() async {
    if (systemPanelError != null) throw systemPanelError!;
    return systemStorageReturn;
  }

  @override
  Future<List<SchedulerJobInfo>> getSchedulerJobs() async {
    if (systemPanelError != null) throw systemPanelError!;
    return schedulerJobsReturn;
  }

  @override
  Future<List<TaskHistoryEntry>> getTaskHistory({int pageSize = 6}) async {
    if (systemPanelError != null) throw systemPanelError!;
    return taskHistoryReturn;
  }

  @override
  Future<List<BackupFileInfo>> getBackups() async {
    if (systemPanelError != null) throw systemPanelError!;
    return backupsReturn;
  }

  @override
  Future<BackupFileInfo?> createBackup() async {
    createBackupCalls += 1;
    if (createBackupError != null) throw createBackupError!;
    return createBackupResult ?? BackupFileInfo(
      id: 'manual_backup_test.db', name: 'manual_backup_test.db', sizeBytes: 88 * 1024 * 1024, created: '2026-12-20T07:00:00.000Z', type: 'manual');
  }

  @override
  Future<List<LogFileInfo>> getLogFiles() async {
    if (systemPanelError != null) throw systemPanelError!;
    return logFilesReturn;
  }

  @override
  Future<String?> getLogFileText(String filename, {int limit = 120}) async {
    if (systemPanelError != null) throw systemPanelError!;
    return logTextReturn;
  }

  @override
  Future<void> triggerSchedulerJob(String taskId) async {
    triggerJobCalls.add(taskId);
    if (triggerJobError != null) throw triggerJobError!;
  }

  // --- YouTube management (owner console #6, 2026-12-20) ---

  List<YoutubeSubscription> youtubeSubscriptionsReturn = const [];
  List<YoutubeQueueVideo> youtubeFailedReturn = const [];
  List<YoutubeQueueVideo> youtubePendingReturn = const [];
  Object? youtubeManageError;
  Object? youtubeAddError;
  final List<String> youtubeAddCalls = [];
  final List<int> youtubePollCalls = [];
  final List<int> youtubeRemoveCalls = [];
  final List<int> youtubeRetryCalls = [];
  final List<int> youtubeDownloadCalls = [];
  final List<int> youtubeDeleteFileCalls = [];
  final List<({int id, bool watched})> youtubeWatchedCalls = [];

  @override
  Future<List<YoutubeSubscription>> getYoutubeSubscriptions() async {
    if (youtubeManageError != null) throw youtubeManageError!;
    return youtubeSubscriptionsReturn;
  }

  @override
  Future<YoutubeSubscription?> addYoutubeSubscription(String url) async {
    youtubeAddCalls.add(url);
    if (youtubeAddError != null) throw youtubeAddError!;
    return YoutubeSubscription(id: 99, kind: 'CHANNEL', url: url, title: url);
  }

  @override
  Future<void> pollYoutubeSubscription(int id) async {
    youtubePollCalls.add(id);
  }

  @override
  Future<void> deleteYoutubeSubscription(int id) async {
    youtubeRemoveCalls.add(id);
  }

  @override
  Future<List<YoutubeQueueVideo>> getYoutubeQueueVideos({
    String status = 'PENDING',
    int limit = 50,
  }) async {
    if (youtubeManageError != null) throw youtubeManageError!;
    return status == 'FAILED' ? youtubeFailedReturn : youtubePendingReturn;
  }

  @override
  Future<void> retryYoutubeVideo(int id) async {
    youtubeRetryCalls.add(id);
  }

  @override
  Future<void> downloadYoutubeVideo(int id) async {
    youtubeDownloadCalls.add(id);
  }

  @override
  Future<void> deleteYoutubeFile(int id) async {
    youtubeDeleteFileCalls.add(id);
  }

  @override
  Future<bool> setYoutubeWatched(int id, {required bool watched}) async {
    youtubeWatchedCalls.add((id: id, watched: watched));
    return watched;
  }

  // --- Music management (owner console #6, 2026-12-20) ---

  MusicReceiptsPage? musicReceiptsReturn;
  MusicScanResult? musicScanResult;
  MusicIngestOutcome? musicIngestOutcome;
  Object? musicManageError;
  Object? musicDeleteTrackError;
  int musicScanCalls = 0;
  final List<String> musicIngestCalls = [];
  final List<int> musicDeleteTrackCalls = [];

  @override
  Future<MusicScanResult?> scanMusicLibrary() async {
    musicScanCalls += 1;
    if (musicManageError != null) throw musicManageError!;
    return musicScanResult;
  }

  @override
  Future<MusicIngestOutcome?> ingestMusicUrl(String url) async {
    musicIngestCalls.add(url);
    if (musicManageError != null) throw musicManageError!;
    return musicIngestOutcome ??
        MusicIngestOutcome(videoId: 'vid-1', ok: true, status: 'FILED');
  }

  @override
  Future<MusicReceiptsPage?> getMusicReceipts({int limit = 30}) async {
    if (musicManageError != null) throw musicManageError!;
    return musicReceiptsReturn;
  }

  @override
  Future<void> deleteMusicTrack(int id) async {
    musicDeleteTrackCalls.add(id);
    if (musicDeleteTrackError != null) throw musicDeleteTrackError!;
  }

  // --- Subtitle maintenance (owner console #6, 2026-12-20) ---

  List<SeriesSubtitleEpisode> seriesSubtitlesReturn = const [];
  Object? subtitleMaintenanceError;
  final List<int> deleteSubtitleTrackCalls = [];
  final List<int> scanSubtitleCalls = [];
  final List<int> matchSidecarCalls = [];
  final List<int> syncSubtitleCalls = [];

  @override
  Future<List<SeriesSubtitleEpisode>> getSeriesSubtitleInventory(int seriesId) async {
    if (subtitleMaintenanceError != null) throw subtitleMaintenanceError!;
    return seriesSubtitlesReturn;
  }

  @override
  Future<void> deleteSubtitleTrack(int id) async {
    deleteSubtitleTrackCalls.add(id);
    if (subtitleMaintenanceError != null) throw subtitleMaintenanceError!;
  }

  @override
  Future<Map<String, dynamic>> scanMovieSubtitles(int movieId) async {
    scanSubtitleCalls.add(movieId);
    return {'subtitlesFound': 3, 'newSubtitles': 1};
  }

  @override
  Future<Map<String, dynamic>> matchMovieSidecars(int movieId) async {
    matchSidecarCalls.add(movieId);
    return {'matched': 2, 'unmatched': 1};
  }

  @override
  Future<Map<String, dynamic>> syncMovieSubtitles(int movieId) async {
    syncSubtitleCalls.add(movieId);
    return {'episodesUpdated': 3};
  }

  @override
  Future<Map<String, dynamic>> scanSeriesSubtitles(int seriesId) async {
    scanSubtitleCalls.add(seriesId);
    return {'subtitlesFound': 5, 'newSubtitles': 2};
  }

  @override
  Future<Map<String, dynamic>> matchSeriesSidecars(int seriesId) async {
    matchSidecarCalls.add(seriesId);
    return {'matched': 2, 'unmatched': 0};
  }

  @override
  Future<Map<String, dynamic>> syncSeriesSubtitles(int seriesId) async {
    syncSubtitleCalls.add(seriesId);
    return {'episodesUpdated': 5};
  }

  // --- Add-title flow (owner console #6, 2026-12-20) ---

  final List<({int tmdbId, String title, int year, String? overview})> addMovieCalls = [];
  final List<({int tvdbId, String title, int year, int? tmdbId})> addSeriesCalls = [];
  Object? addTitleError;

  @override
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
    addMovieCalls.add(
      (tmdbId: tmdbId, title: title, year: year, overview: overview),
    );
    if (addTitleError != null) throw addTitleError!;
  }

  @override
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
    addSeriesCalls.add(
      (tvdbId: tvdbId, title: title, year: year, tmdbId: tmdbId),
    );
    if (addTitleError != null) throw addTitleError!;
  }

  // --- Owner inbox (owner console #6, 2026-12-20) ---

  InboxPage inboxReturn = InboxPage.empty;
  Object? getInboxError;
  Object? markInboxError;
  int getInboxCalls = 0;
  final List<int> markInboxReadCalls = [];
  int markAllInboxReadCalls = 0;
  final List<({int limit, bool unreadOnly})> getInboxArgs = [];

  @override
  Future<InboxPage> getInbox({int limit = 20, bool unreadOnly = false}) async {
    getInboxCalls += 1;
    getInboxArgs.add((limit: limit, unreadOnly: unreadOnly));
    if (getInboxError != null) throw getInboxError!;
    return inboxReturn;
  }

  @override
  Future<void> markInboxRead(int id) async {
    markInboxReadCalls.add(id);
    if (markInboxError != null) throw markInboxError!;
  }

  @override
  Future<int> markAllInboxRead() async {
    markAllInboxReadCalls += 1;
    if (markInboxError != null) throw markInboxError!;
    return inboxReturn.unreadCount;
  }
}
