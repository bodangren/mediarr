import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:mediarr_client/shared/services/api_config.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/router/app_router.dart';
import '../../core/theme/mediarr_theme.dart';
import '../../shared/widgets/poster_card.dart';
import '../../core/widgets/netflix_scaffold.dart';
import '../playback/playback_queue.dart';
import '../../shared/models/library_item.dart';
import '../../shared/models/youtube_video.dart';
import '../../shared/models/movie.dart';
import '../../shared/models/series.dart';
import '../../shared/services/api_client.dart';
import '../../shared/widgets/update_prompt.dart';
import '../../shared/utils/async_value_ext.dart';
import '../library/continue_watching_section.dart';
import '../library/next_up_section.dart';
import '../library/movie_detail_screen.dart';
import '../library/see_all_screen.dart';
import '../library/series_detail_screen.dart';
import '../playback/playback_navigation.dart';
import '../playback/playback_screen.dart';

/// Provider for upcoming releases (used in hero banner selection).
final upcomingProvider = FutureProvider<List<UpcomingItem>>((ref) async {
  final client = ref.read(apiClientProvider.notifier);
  return client.getUpcoming();
});

/// Provider for "Recently Added" media.
///
/// Phase 4b follow-up: this previously fetched the ActivityEvent log
/// (download/import events with "Newest"/"Older" labels). It now hits
/// `/api/media/library?sortBy=added&sortDir=desc` to surface real recently
/// added MEDIA items (movies + episodes + series) as poster cards.
final recentlyAddedProvider = FutureProvider<List<LibraryItem>>((ref) async {
  final client = ref.read(apiClientProvider.notifier);
  final result = await client.getLibrary(
    sortBy: 'added',
    sortDir: 'desc',
    pageSize: 20,
  );
  return result.items;
});

/// Newest movies for the "New in Movies" row (library-added time, newest first).
final newMoviesProvider = FutureProvider<List<LibraryItem>>((ref) async {
  final client = ref.read(apiClientProvider.notifier);
  final result = await client.getLibrary(
    type: 'movie',
    sortBy: 'added',
    sortDir: 'desc',
    pageSize: 12,
  );
  return result.items;
});

/// Newest FILED episodes for the "New in Episodes" row (file time, newest first).
///
/// The episode feed is a separate `/api/media/library?type=episode` query from 2026-12-05; it carries
/// the series context the card needs instead of mixing into the movie/series library list.
final newEpisodesProvider = FutureProvider<List<LibraryItem>>((ref) async {
  final client = ref.read(apiClientProvider.notifier);
  final result = await client.getLibrary(
    type: 'episode',
    sortBy: 'added',
    sortDir: 'desc',
    pageSize: 12,
  );
  return result.items;
});

/// Newest episodes from podcast-shaped YouTube sources for the "New in Podcasts" row.
final newPodcastsProvider = FutureProvider<List<YoutubeVideo>>((ref) async {
  final client = ref.read(apiClientProvider.notifier);
  final page = await client.getYoutubeLatest(limit: 12, podcast: true);
  return page.items;
});

/// Provider for the featured movie behind the hero (FR-2).
///
/// Supplies year, runtime, quality, and landscape art for the meta line,
/// chips, synopsis, and backdrop. Returns null for series and episode heroes.
final heroMovieProvider = FutureProvider.family<Movie?, int>((
  ref,
  mediaId,
) async {
  final client = ref.read(apiClientProvider.notifier);
  return client.getMovie(mediaId);
});

/// Provider for the featured series behind the hero (FR-2, FR-14).
///
/// Episode heroes resolve their series for year, overview, quality, and
/// landscape art. Returns null for movie heroes.
final heroSeriesProvider = FutureProvider.family<Series?, int>((
  ref,
  seriesId,
) async {
  final client = ref.read(apiClientProvider.notifier);
  return client.getSeriesById(seriesId);
});

/// Netflix-style home screen.
///
/// Layout:
///   * Full-bleed hero banner (backdrop + title + synopsis + Play / More Info)
///   * Continue Watching horizontal row (D-pad scrollable)
///   * Recently Added horizontal row (real media items)
///   * Movies horizontal row
///   * TV Shows horizontal row
///
/// D-pad contract:
///   * On screen entry, the hero Play button autofocuses.
///   * Down moves focus to the first row's first poster.
///   * Left/Right scrolls the focused row.
///   * Up/Down moves between rows.
class HomeScreen extends ConsumerStatefulWidget {
  const HomeScreen({super.key});

  @override
  ConsumerState<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends ConsumerState<HomeScreen>
    with WidgetsBindingObserver {
  final _heroPlayFocusNode = FocusNode(debugLabel: 'HomeScreen.hero.play');
  final _heroInfoFocusNode = FocusNode(debugLabel: 'HomeScreen.hero.info');

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) checkForClientUpdate(context, ref);
    });
  }

  /// Home rows are cached for the life of the app, so a TV that was left on
  /// the couch overnight came back showing yesterday's episodes and progress
  /// (measured 2026-11-19). Re-fetch when the app comes back to the foreground
  /// so power-on shows what is actually next.
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed) return;
    ref.invalidate(continueWatchingProvider);
    ref.invalidate(recentlyAddedProvider);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _heroPlayFocusNode.dispose();
    _heroInfoFocusNode.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final continueWatchingAsync = ref.watch(continueWatchingProvider);
    final nextUpAsync = ref.watch(nextUpProvider);
    final recentlyAddedAsync = ref.watch(recentlyAddedProvider);
    final newMoviesAsync = ref.watch(newMoviesProvider);
    final newEpisodesAsync = ref.watch(newEpisodesProvider);
    final newPodcastsAsync = ref.watch(newPodcastsProvider);

    // Phase 4b follow-up: the hero now shows a real media item. We prefer a
    // continue-watching entry (so Play resumes); otherwise the first
    // recently-added media item. The fallback generic "Welcome" copy is
    // only used when neither source has data yet.
    // A Continue Watching card must carry real progress: a 3-second sliver of a
    // 43-minute episode is an unstarted episode, not something to resume (UI
    // review round 2, 2026-12-18). The same list feeds the hero, so both the
    // row and the featured banner drop those entries.
    final continueWatching = (continueWatchingAsync.dataOrNull ??
            const <ContinueWatchingItem>[])
        .where(isResumeWorthy)
        .toList(growable: false);
    final nextUp = nextUpAsync.dataOrNull ?? const <NextUpItem>[];
    final recentlyAdded =
        recentlyAddedAsync.dataOrNull ?? const <LibraryItem>[];
    final newMovies = newMoviesAsync.dataOrNull ?? const <LibraryItem>[];
    final newEpisodes =
        newEpisodesAsync.dataOrNull ?? const <LibraryItem>[];
    final newPodcasts =
        newPodcastsAsync.dataOrNull ?? const <YoutubeVideo>[];
    final _HeroItem? recentItem = _selectHeroItem(
      continueWatching,
      recentlyAdded,
    );

    // Hero metadata (FR-2): the featured movie supplies year, runtime, and
    // quality. Fields the API does not provide stay hidden.
    final heroMovieId = switch (recentItem) {
      _HeroFromContinueWatching(:final item) =>
        item.mediaTypeQueryValue == 'movie' ? item.mediaId : null,
      _HeroFromLibrary(:final item) => item.type == 'movie' ? item.id : null,
      null => null,
    };
    final heroSeriesId = switch (recentItem) {
      _HeroFromContinueWatching(:final item) =>
        item.mediaTypeQueryValue == 'episode' ? item.seriesId : null,
      _HeroFromLibrary(:final item) => item.type == 'series' ? item.id : null,
      null => null,
    };
    final heroMovie = heroMovieId == null
        ? null
        : ref.watch(heroMovieProvider(heroMovieId)).dataOrNull;
    final heroSeries = heroSeriesId == null
        ? null
        : ref.watch(heroSeriesProvider(heroSeriesId)).dataOrNull;
    final homeError =
        continueWatchingAsync.error ??
        recentlyAddedAsync.error ??
        newMoviesAsync.error ??
        newEpisodesAsync.error ??
        newPodcastsAsync.error;

    return NetflixScaffold(
      child: Container(
        color: MediarrColors.surfaceBase,
        child: ListView(
          padding: EdgeInsets.zero,
          children: [
            _HeroBanner(
              item: recentItem,
              movie: heroMovie,
              series: heroSeries,
              playFocusNode: _heroPlayFocusNode,
              infoFocusNode: _heroInfoFocusNode,
              onPlay: () => _playHero(recentItem),
              onSearch: () => context.go(AppRoutes.search),
              onMoreInfo: () {
                if (recentItem == null) return;
                _openHeroDetail(context, ref, recentItem);
              },
            ),
            if (homeError != null)
              Padding(
                padding: const EdgeInsets.fromLTRB(24, 12, 24, 0),
                child: Row(
                  children: [
                    const Expanded(
                      child: Text(
                        'Some home rows failed to load.',
                        style: TextStyle(
                          color: MediarrColors.textMuted,
                          fontSize: 16,
                        ),
                      ),
                    ),
                    FocusableAction(
                      autofocus: false,
                      onSelect: () {
                        ref.invalidate(continueWatchingProvider);
                        ref.invalidate(recentlyAddedProvider);
                        ref.invalidate(newMoviesProvider);
                        ref.invalidate(newEpisodesProvider);
                        ref.invalidate(newPodcastsProvider);
                      },
                      borderRadius: 8,
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 18,
                          vertical: 8,
                        ),
                        decoration: BoxDecoration(
                          color: MediarrColors.surfaceCard,
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(color: MediarrColors.borderSubtle),
                        ),
                        child: const Text(
                          'Retry',
                          style: TextStyle(
                            color: MediarrColors.textPrimary,
                            fontSize: 16,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            const SizedBox(height: 10),
            // 2026-12-17 UI review: Continue Watching was an orphaned heading at
            // the bottom edge (cards below the fold). It is the viewer's primary
            // action, so it now leads the rows and Next up follows.
            if (continueWatching.isNotEmpty)
              ContinueWatchingSection(
                items: continueWatching,
                isLoading: continueWatchingAsync.isLoading,
                onResume: (item) => _resumeContinueWatching(context, ref, item),
              ),
            const SizedBox(height: 10),
            NextUpSection(
              items: nextUp,
              isLoading: nextUpAsync.isLoading,
              onOpenSeries: (item) => _openSeriesById(context, ref, item.seriesId),
            ),
            const SizedBox(height: 10),
            _RowSection(
              title: 'Recently Added',
              onSeeAll: () => Navigator.of(context, rootNavigator: true).push(
                MaterialPageRoute(
                  builder: (_) => const SeeAllScreen(title: 'Recently Added'),
                ),
              ),
              child: _RecentlyAddedRow(
                items: recentlyAdded,
                onOpen: (item) => _openLibraryItem(context, ref, item),
              ),
            ),
            const SizedBox(height: 12),
            _RowSection(
              title: 'New in Movies',
              onSeeAll: () => context.go(AppRoutes.movies),
              child: _RecentlyAddedRow(
                items: newMovies,
                emptyLabel: 'No new movies',
                onOpen: (item) => _openLibraryItem(context, ref, item),
              ),
            ),
            const SizedBox(height: 12),
            _RowSection(
              title: 'New in Episodes',
              onSeeAll: () => context.go(AppRoutes.series),
              child: _EpisodeRow(
                items: newEpisodes,
                onOpen: (item) => _openLibraryItem(context, ref, item),
              ),
            ),
            const SizedBox(height: 12),
            _RowSection(
              title: 'New in Podcasts',
              onSeeAll: () => context.go(AppRoutes.youtube),
              child: _PodcastRow(
                items: newPodcasts,
                baseUrl: ref.read(apiClientProvider).baseUrl ?? '',
                onOpen: (video) => openYoutubePlayback(
                  context,
                  client: ref.read(apiClientProvider.notifier),
                  video: video,
                  queue: newPodcasts,
                ),
              ),
            ),
            const SizedBox(height: 32),
          ],
        ),
      ),
    );
  }

  /// How long a continue-watching entry may lead the hero.
  ///
  /// The hero used to be `continueWatching.first` forever, so one in-progress
  /// show (Reacher for days on this library) owned the first screen while newly
  /// added content stayed below it. After this window the hero rotates to the
  /// newest library item until the viewer returns to the in-progress show.
  static const Duration _heroContinueWatchingWindow = Duration(days: 7);

  _HeroItem? _selectHeroItem(
    List<ContinueWatchingItem> continueWatching,
    List<LibraryItem> recentlyAdded,
  ) {
    if (continueWatching.isNotEmpty) {
      final candidate = continueWatching.first;
      final isFresh =
          DateTime.now().difference(candidate.lastWatched) <=
          _heroContinueWatchingWindow;
      if (isFresh || recentlyAdded.isEmpty) {
        return _HeroFromContinueWatching(candidate);
      }
      // The in-progress show is stale: feature the newest addition instead.
      return _HeroFromLibrary(recentlyAdded.first);
    }
    return recentlyAdded.isNotEmpty
        ? _HeroFromLibrary(recentlyAdded.first)
        : null;
  }

  Future<void> _playHero(_HeroItem? item) async {
    if (item == null) return;
    if (item is _HeroFromContinueWatching) {
      _resumeContinueWatching(context, ref, item.item);
      return;
    }
    final lib = (item as _HeroFromLibrary).item;
    final type = lib.type.toLowerCase();
    if (type == 'series') {
      // A recently-added series has no single stream, so Play used to be a dead
      // button (Kimi UX review 2026-11-09). Open the series detail screen instead;
      // the hero label says "View series" for this case.
      _openLibraryItem(context, ref, lib);
      return;
    }
    if (type != 'movie' && type != 'episode') return;
    final client = ref.read(apiClientProvider.notifier);
    final streamUrl = client.getStreamUrl(lib.id, type);
    // An episode started from Home gets the same next-episode queue as one started from Series
    // detail or Continue Watching (2026-12-19); before this it ended with no Up Next.
    final queue = type == 'episode'
        ? await _episodeQueue(client, lib.seriesId, lib.id)
        : const <PlaybackQueueItem>[];
    if (!mounted || !context.mounted) return;
    openFullscreenPlayback(
      context,
      streamUrl: streamUrl,
      title: lib.title,
      mediaId: lib.id,
      mediaType: type,
      queue: queue,
    );
  }

  /// The queue that follows [episodeId] in [seriesId], or empty when the series cannot be fetched.
  ///
  /// Kept best-effort: a failed detail fetch must never block starting the episode itself; it only
  /// loses the Up Next / skip-next queue for that playback.
  Future<List<PlaybackQueueItem>> _episodeQueue(
    MediarrApiClient client,
    int? seriesId,
    int episodeId,
  ) async {
    if (seriesId == null) return const [];
    try {
      final series = await client.getSeriesDetail(seriesId);
      if (series == null) return const [];
      return buildEpisodeQueue(series, episodeId: episodeId);
    } catch (_) {
      return const [];
    }
  }

  /// Opens the detail screen for the featured item.
  ///
  /// For a continue-watching entry this used to call `_resumeContinueWatching`,
  /// so the hero's **Details** button started playback — with the ring visibly
  /// on "Details" (device-captured 2026-11-08). Details now opens the series /
  /// movie detail screen; Resume still resumes.
  void _openHeroDetail(BuildContext context, WidgetRef ref, _HeroItem item) {
    if (item is _HeroFromContinueWatching) {
      _openContinueWatchingDetail(context, ref, item.item);
      return;
    }
    final lib = (item as _HeroFromLibrary).item;
    _openLibraryItem(context, ref, lib);
  }

  Future<void> _openContinueWatchingDetail(
    BuildContext context,
    WidgetRef ref,
    ContinueWatchingItem item,
  ) async {
    final client = ref.read(apiClientProvider.notifier);
    final navigator = Navigator.of(context, rootNavigator: true);
    try {
      if (item.mediaTypeQueryValue == 'movie') {
        final movie = await client.getMovie(item.mediaId);
        if (movie != null && mounted) {
          navigator.push(
            MaterialPageRoute(builder: (_) => MovieDetailScreen(movie: movie)),
          );
        }
        return;
      }
      if (item.seriesId != null) {
        final series = await client.getSeriesById(item.seriesId!);
        if (series != null && mounted) {
          navigator.push(
            MaterialPageRoute(builder: (_) => SeriesDetailScreen(series: series)),
          );
        }
      }
    } catch (_) {
      // Home has no Material Scaffold (NetflixScaffold is a focus wrapper), so there is no
      // SnackBar surface here; the tap simply does nothing and the next tap retries. What
      // matters is that the connection timeout no longer escapes as an uncaught exception
      // (2026-12-15 18:50: `uncaught` DioException from `_openSeriesById`).
    }
  }

  /// Opens the series behind a "Next up" card.
  Future<void> _openSeriesById(BuildContext context, WidgetRef ref, int seriesId) async {
    final client = ref.read(apiClientProvider.notifier);
    final navigator = Navigator.of(context, rootNavigator: true);
    try {
      final series = await client.getSeriesById(seriesId);
      if (series != null && mounted) {
        navigator.push(
          MaterialPageRoute(builder: (_) => SeriesDetailScreen(series: series)),
        );
      }
    } catch (_) {
      // Home has no Material Scaffold, so there is no SnackBar surface; the next tap retries.
    }
  }

  Future<void> _openLibraryItem(
    BuildContext context,
    WidgetRef ref,
    LibraryItem lib,
  ) async {
    final client = ref.read(apiClientProvider.notifier);
    final navigator = Navigator.of(context, rootNavigator: true);
    if (lib.type == 'movie') {
      try {
        final movie = await client.getMovie(lib.id);
        if (movie != null && mounted) {
          navigator.push(
            MaterialPageRoute(builder: (_) => MovieDetailScreen(movie: movie)),
          );
        }
      } catch (_) {
        // See _openSeriesById: swallow the transient timeout, the next tap retries.
      }
    } else if (lib.type == 'series') {
      try {
        final series = await client.getSeriesById(lib.id);
        if (series != null && mounted) {
          navigator.push(
            MaterialPageRoute(builder: (_) => SeriesDetailScreen(series: series)),
          );
        }
      } catch (_) {
        // See _openSeriesById: swallow the transient timeout, the next tap retries.
      }
    } else if (lib.type == 'episode') {
      final type = lib.type.toLowerCase();
      final streamUrl = client.getStreamUrl(lib.id, type);
      // The episode feed carries the series id, so an episode started from Home (New in Episodes
      // or the hero) gets the same next-episode queue as Series detail / Continue Watching
      // (2026-12-19).
      final queue = await _episodeQueue(client, lib.seriesId, lib.id);
      if (!mounted || !context.mounted) return;
      navigator.push(
        MaterialPageRoute(
          builder: (_) => PlaybackScreen(
            streamUrl: streamUrl,
            mediaId: lib.id,
            mediaType: type,
            title: lib.title,
            queue: queue,
          ),
        ),
      );
    }
  }

  /// Resumes a Continue Watching entry.
  ///
  /// FR-3b: when the entry is an episode, this also fetches the series detail
  /// and builds the same queue the series detail screen builds. Before this,
  /// the resume path pushed playback with an empty queue, so an episode
  /// resumed from Home reached the completed overlay and stopped — the owner
  /// reported exactly that on 2026-10-03.
  Future<void> _resumeContinueWatching(
    BuildContext context,
    WidgetRef ref,
    ContinueWatchingItem item,
  ) async {
    final client = ref.read(apiClientProvider.notifier);
    final streamUrl = client.getStreamUrl(
      item.mediaId,
      item.mediaTypeQueryValue,
    );

    var queue = const <PlaybackQueueItem>[];
    if (item.mediaTypeQueryValue == 'episode' && item.seriesId != null) {
      try {
        final series = await client.getSeriesDetail(item.seriesId!);
        if (series != null) {
          queue = buildEpisodeQueue(series, episodeId: item.mediaId);
        }
      } catch (_) {
        // Resume must still work when the detail fetch fails; it just loses
        // autoplay for this playback.
      }
    }

    if (!context.mounted) return;
    openFullscreenPlayback(
      context,
      streamUrl: streamUrl,
      title: item.title,
      mediaId: item.mediaId,
      mediaType: item.mediaTypeQueryValue,
      queue: queue,
      resumeFrom: Duration(seconds: item.position),
    );
  }

}

/// Section header + horizontally scrollable row.
///
/// No `Focus` wrapper here: a bare `Focus` node is a traversal stop with no
/// focus cue, and used to swallow every Down press (F1).
class _RowSection extends StatelessWidget {
  const _RowSection({required this.title, required this.child, this.onSeeAll});

  final String title;
  final Widget child;

  /// `See All >` action (FR-4). Omitted where no grid screen matches.
  final VoidCallback? onSeeAll;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Text(
                title,
                style: const TextStyle(
                  color: MediarrColors.textPrimary,
                  fontSize: 24,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const Spacer(),
              if (onSeeAll != null)
                FocusableAction(
                  onSelect: onSeeAll,
                  variant: FocusableActionVariant.button,
                  borderRadius: 8,
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 6,
                    ),
                    child: const Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          'See All',
                          style: TextStyle(
                            color: MediarrColors.textSecondary,
                            fontSize: 18,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        SizedBox(width: 2),
                        Icon(
                          Icons.chevron_right,
                          color: MediarrColors.textSecondary,
                          size: 22,
                        ),
                      ],
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 12),
          child,
        ],
      ),
    );
  }
}

/// Internal hero-item union so the banner can accept either a continue-watching
/// item (preferred for "Play = resume") or a freshly added library item.
sealed class _HeroItem {
  const _HeroItem();
}

class _HeroFromContinueWatching extends _HeroItem {
  const _HeroFromContinueWatching(this.item);
  final ContinueWatchingItem item;
}

class _HeroFromLibrary extends _HeroItem {
  const _HeroFromLibrary(this.item);
  final LibraryItem item;
}

/// Full-bleed hero banner with Play + More Info actions.
class _HeroBanner extends StatelessWidget {
  const _HeroBanner({
    required this.item,
    required this.movie,
    required this.series,
    required this.playFocusNode,
    required this.infoFocusNode,
    required this.onPlay,
    required this.onMoreInfo,
    this.onSearch,
  });

  final _HeroItem? item;
  final Movie? movie;
  final Series? series;
  final FocusNode playFocusNode;
  final FocusNode infoFocusNode;
  final VoidCallback onPlay;
  final VoidCallback onMoreInfo;
  final VoidCallback? onSearch;

  String get _title {
    final i = item;
    if (i == null) return 'Welcome to Mediarr';
    if (i is _HeroFromContinueWatching) return i.item.title;
    return (i as _HeroFromLibrary).item.title;
  }

  /// Only a real landscape backdrop. A portrait poster must never be cropped
  /// into the banner (F11): it is shown as a poster tile instead. Landscape
  /// art comes from the movie/series detail response (`backdropUrl`) or from
  /// the continue-watching entry (FR-14).
  String? get _backdropUrl {
    final i = item;
    if (i == null) return null;
    if (i is _HeroFromContinueWatching) {
      return i.item.backdropUrl ?? movie?.backdropUrl ?? series?.backdropUrl;
    }
    return movie?.backdropUrl ?? series?.backdropUrl;
  }

  String? get _posterUrl {
    final i = item;
    if (i == null) return null;
    if (i is _HeroFromContinueWatching) return i.item.posterUrl;
    return (i as _HeroFromLibrary).item.posterUrl;
  }

  String? get _overview {
    final i = item;
    if (i is _HeroFromLibrary) {
      return (i).item.overview ?? movie?.overview ?? series?.overview;
    }
    return movie?.overview ?? series?.overview;
  }

  /// Runtime in minutes: the metadata field when the API provides one,
  /// otherwise the played duration of a continue-watching entry.
  int? get _runtimeMinutes {
    final runtime = movie?.runtime;
    if (runtime != null && runtime > 0) return runtime;
    final i = item;
    if (i is _HeroFromContinueWatching) {
      final minutes = i.item.duration ~/ 60;
      if (minutes > 0) return minutes;
    }
    return null;
  }

  /// Metadata line (FR-2): `2024 | Sci-Fi | 2h 4m`, built only from fields
  /// the API provides. Episode entries lead with `S09E09`; the runtime falls
  /// back to the played duration when no runtime field exists.
  String? get _metaLine {
    final parts = <String>[];
    final i = item;
    if (i is _HeroFromContinueWatching) {
      final w = i.item;
      final isEpisode = w.mediaTypeQueryValue == 'episode';
      if (isEpisode && w.seasonNumber != null && w.episodeNumber != null) {
        parts.add(
          'S${w.seasonNumber.toString().padLeft(2, '0')}'
          'E${w.episodeNumber.toString().padLeft(2, '0')}',
        );
      }
      final year = movie?.year ?? series?.year;
      // A 0 / empty year from the API rendered as an unlabelled "0" between
      // pipes on the TV (UI review 2026-12-17); only real years belong here.
      if (year != null && year > 0) parts.add(year.toString());
      if (!isEpisode && w.mediaType.isNotEmpty) parts.add(_typeLabel(w.mediaType));
      final runtime = _runtimeMinutes;
      if (runtime != null) parts.add(_runtimeLabel(runtime));
    } else if (i is _HeroFromLibrary) {
      final lib = i.item;
      if (lib.year != null && lib.year! > 0) parts.add(lib.year.toString());
      if (lib.type.isNotEmpty) parts.add(_typeLabel(lib.type));
      final runtime = _runtimeMinutes;
      if (runtime != null) parts.add(_runtimeLabel(runtime));
    }
    return parts.isEmpty ? null : parts.join(' | ');
  }

  /// Quality chips (FR-2). The API exposes no rating field today, so the
  /// `PG-13` chip stays hidden until one exists. An `Any` quality profile is
  /// no quality signal, so it hides the chips instead of claiming `SD`.
  List<String> get _chips {
    final quality = (movie?.quality ?? series?.quality)?.toLowerCase();
    if (quality == null || quality.isEmpty || quality == 'any') return const [];
    final chips = <String>[];
    if (quality.contains('2160') || quality.contains('4k')) {
      chips.add('4K');
    }
    if (quality.contains('1080') ||
        quality.contains('720') ||
        quality.contains('hd')) {
      chips.add('HD');
    }
    if (chips.isEmpty) chips.add('SD');
    return chips;
  }

  bool get _hasProgress => item is _HeroFromContinueWatching;

  /// FR-2: `Resume` when the title has playback progress, else `Play`. A series
  /// has no single stream, so its primary action opens the series instead.
  String get _primaryLabel {
    if (_hasProgress) return 'Resume';
    final i = item;
    if (i is _HeroFromLibrary && i.item.type.toLowerCase() == 'series') {
      return 'View series';
    }
    return 'Play';
  }

  String _typeLabel(String type) =>
      type.isEmpty ? type : type[0].toUpperCase() + type.substring(1);

  String _runtimeLabel(int minutes) {
    final hours = minutes ~/ 60;
    final rest = minutes % 60;
    return hours > 0 ? '${hours}h ${rest}m' : '${rest}m';
  }

  @override
  Widget build(BuildContext context) {
    final backdrop = _backdropUrl;
    final poster = _posterUrl;
    final hasOverview = _overview?.isNotEmpty ?? false;
    // FR-14: the hero fills the mockup's top band (about 48 % of the view)
    // and always keeps room for the two-line title, the meta line, the
    // three-line synopsis, and the action row.
    // 10-foot budget (UX review 2026-11-07): the banner is a header, not the
    // page. At 0.48 x 720 = 348 px plus the Continue Watching row it pushed
    // Recently Added off screen, so the first viewport looked static and the
    // only way down was blind scrolling.
    final viewportHeight = MediaQuery.sizeOf(context).height;
    // 2026-12-17 UI review: one notch shorter so the leading rows fit above the
    // fold at 1080p (the band is a header, not the page).
    // 0.34 keeps the Resume/Details/Search row fully inside the band while
    // still leaving Continue Watching above the fold (device check 1.4.9:
    // 0.32 clipped the bottom of the action row). The inner gaps are tightened
    // to fit the same content in the smaller band.
    final band = hasOverview ? 0.34 : 0.30;
    final contentMin = hasOverview ? 236.0 : 210.0;
    final height = (viewportHeight * band).clamp(contentMin, 288.0);
    return SizedBox(
      height: height,
      width: double.infinity,
      child: Stack(
        fit: StackFit.expand,
        children: [
          if (backdrop != null)
            CachedNetworkImage(
              imageUrl: ApiConfig.image(backdrop),
              fit: BoxFit.cover,
              placeholder: (_, __) =>
                  Container(color: MediarrColors.surfaceCard),
              errorWidget: (_, __, ___) =>
                  Container(color: MediarrColors.surfaceCard),
            )
          else
            const DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: [
                    MediarrColors.surfaceElevated,
                    MediarrColors.surfaceBase,
                  ],
                ),
              ),
            ),
          const DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.centerLeft,
                end: Alignment.centerRight,
                colors: [
                  Color(0xCC000000),
                  Color(0x55000000),
                  Color(0x00000000),
                ],
                stops: [0.0, 0.58, 1.0],
              ),
            ),
          ),
          // Portrait posters render as a tile, never cropped into the banner.
          if (backdrop == null && poster != null)
            Positioned(
              right: 48,
              top: 24,
              bottom: 24,
              child: AspectRatio(
                aspectRatio: 2 / 3,
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(12),
                  child: CachedNetworkImage(
                    imageUrl: ApiConfig.image(poster),
                    fit: BoxFit.cover,
                    placeholder: (_, __) =>
                        Container(color: MediarrColors.surfaceCard),
                    errorWidget: (_, __, ___) =>
                        Container(color: MediarrColors.surfaceCard),
                  ),
                ),
              ),
            ),
          const DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [
                  Color(0x99000000),
                  Color(0x66000000),
                  Color(0xCC000000),
                ],
                stops: [0.0, 0.45, 1.0],
              ),
            ),
          ),
          Positioned(
            left: 48,
            right: 48,
            top: 14,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                const Text(
                  'FEATURED',
                  style: TextStyle(
                    color: Colors.white70,
                    fontSize: 14,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 3,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  _title,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 36,
                    height: 1.05,
                    fontWeight: FontWeight.w800,
                    shadows: [Shadow(blurRadius: 12, color: Colors.black)],
                  ),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
                if (_metaLine != null || _chips.isNotEmpty) ...[
                  const SizedBox(height: 4),
                  Row(
                    children: [
                      if (_metaLine != null)
                        Flexible(
                          child: Text(
                            _metaLine!,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              color: Colors.white70,
                              fontSize: 18,
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                        ),
                      for (final chip in _chips) ...[
                        const SizedBox(width: 10),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 3,
                          ),
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(4),
                            border: Border.all(color: Colors.white54),
                          ),
                          child: Text(
                            chip,
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 13,
                              fontWeight: FontWeight.w700,
                              letterSpacing: 0.5,
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                ],
                // Resume-position bar: the hero only said "Resume" without
                // showing how far in the viewer is (UI review 2026-12-17).
                if (item case final _HeroFromContinueWatching cw
                    when cw.item.progress > 0) ...[
                  const SizedBox(height: 6),
                  SizedBox(
                    width: 260,
                    height: 5,
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(3),
                      child: LinearProgressIndicator(
                        value: cw.item.progress.clamp(0.0, 1.0),
                        backgroundColor: Colors.white24,
                        valueColor: const AlwaysStoppedAnimation<Color>(
                          MediarrColors.accentPrimary,
                        ),
                      ),
                    ),
                  ),
                ],
                if (_overview != null && _overview!.isNotEmpty) ...[
                  const SizedBox(height: 4),
                  Text(
                    _overview!,
                    // Two lines: at 260 px the third line pushed the action
                    // row out of the band (verified on the TV 2026-11-07).
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: Colors.white70,
                      fontSize: 17,
                      height: 1.25,
                    ),
                  ),
                ],
                const SizedBox(height: 8),
                // Wrap: Play/Details/Search overflowed the hero band by
                // ~15 px at the narrower shell widths (router test surface,
                // 2026-11-10); wrapping keeps every action reachable and the
                // equal pill geometry.
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    _HeroActionPill(
                      focusNode: playFocusNode,
                      autofocus: true,
                      onSelect: onPlay,
                      icon: Icons.play_arrow,
                      label: _primaryLabel,
                      gradient: MediarrColors.heroCtaGradient,
                      foreground: MediarrColors.heroCtaForeground,
                    ),
                    const SizedBox(width: 8),
                    _HeroActionPill(
                      focusNode: infoFocusNode,
                      onSelect: onMoreInfo,
                      icon: Icons.info_outline,
                      label: 'Details',
                      foreground: Colors.white,
                      border: Border.all(color: Colors.white24),
                    ),
                    if (onSearch != null) ...[
                      const SizedBox(width: 8),
                      _HeroActionPill(
                        onSelect: onSearch!,
                        icon: Icons.search,
                        label: 'Search',
                        foreground: Colors.white,
                        border: Border.all(color: Colors.white24),
                      ),
                    ],
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// One hero action pill (FR-2). Both actions share the geometry, so the
/// mockup's equal pill sizes hold whatever the text metrics are.
class _HeroActionPill extends StatelessWidget {
  const _HeroActionPill({
    this.focusNode,
    required this.onSelect,
    required this.icon,
    required this.label,
    required this.foreground,
    this.autofocus = false,
    this.gradient,
    this.border,
  });

  final FocusNode? focusNode;
  final VoidCallback onSelect;
  final IconData icon;
  final String label;
  final Color foreground;
  final bool autofocus;
  final Gradient? gradient;
  final Border? border;

  @override
  Widget build(BuildContext context) {
    // Fixed outer height: the focus cue grows the child into its reserved
    // padding, so without this the focused pill measured 58 px next to an
    // unfocused 72 px one and the mockup's equal-pill contract broke whenever
    // the row had to wrap (2026-11-10).
    return SizedBox(
      height: 72,
      child: FocusableAction(
        focusNode: focusNode,
        autofocus: autofocus,
        onSelect: onSelect,
        borderRadius: 12,
        scale: 1.04,
        child: Container(
          height: 52,
          padding: const EdgeInsets.symmetric(horizontal: 12),
          decoration: BoxDecoration(
            gradient: gradient,
            color: gradient == null ? MediarrColors.heroSecondarySurface : null,
            borderRadius: BorderRadius.circular(12),
            border: border,
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(icon, color: foreground, size: 24),
              const SizedBox(width: 8),
              Text(
                label,
                style: TextStyle(
                  color: foreground,
                  fontSize: 18,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _RecentlyAddedRow extends StatelessWidget {
  const _RecentlyAddedRow({
    required this.items,
    required this.onOpen,
    this.emptyLabel = 'No recent media',
  });

  final List<LibraryItem> items;
  final void Function(LibraryItem item) onOpen;
  final String emptyLabel;

  @override
  Widget build(BuildContext context) {
    if (items.isEmpty) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 12),
        child: Text(
          emptyLabel,
          style: const TextStyle(color: MediarrColors.textMuted),
        ),
      );
    }
    // FR-4: landscape cards with a bottom title bar (the mockup's row).
    return SizedBox(
      height: 140,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        itemCount: items.length,
        separatorBuilder: (_, __) => const SizedBox(width: 12),
        itemBuilder: (context, index) {
          final item = items[index];
          return SizedBox(
            width: 240,
            child: _LibraryPosterCard(item: item, onSelect: () => onOpen(item)),
          );
        },
      ),
    );
  }
}

/// Landscape "Recently Added" card (owner mockup 2026-09-24, FR-4): 16:9
/// artwork with a bottom title bar over a dark scrim.
class _LibraryPosterCard extends StatelessWidget {
  const _LibraryPosterCard({
    required this.item,
    required this.onSelect,
    this.subtitle,
  });

  final LibraryItem item;
  final VoidCallback onSelect;

  /// Second line under the title (series · SxxExx for episodes).
  final String? subtitle;

  /// Landscape art first: this card is 16:9, and a 2:3 poster cropped into it
  /// loses most of the artwork (10-foot review). Falls back to the poster when
  /// the item has no backdrop.
  String? get _artUrl => item.backdropUrl ?? item.posterUrl;

  @override
  Widget build(BuildContext context) {
    final art = _artUrl;
    return FocusableAction(
      onSelect: onSelect,
      borderRadius: 12,
      child: AspectRatio(
        aspectRatio: 16 / 9,
        child: Stack(
          fit: StackFit.expand,
          children: [
            if (art != null)
              CachedNetworkImage(
                imageUrl: ApiConfig.image(art),
                fit: BoxFit.cover,
                placeholder: (_, __) =>
                    Container(color: MediarrColors.surfaceCard),
                errorWidget: (_, __, ___) =>
                    Container(color: MediarrColors.surfaceCard),
              )
            else
              PosterPlaceholder(title: item.title),
            const DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [Color(0x00000000), Color(0xCC000000)],
                  stops: [0.5, 1.0],
                ),
              ),
            ),
            Positioned(
              left: 14,
              right: 14,
              bottom: 10,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    item.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 22,
                      fontWeight: FontWeight.w700,
                      shadows: [Shadow(blurRadius: 8, color: Colors.black)],
                    ),
                  ),
                  if (subtitle != null && subtitle!.isNotEmpty) ...[
                    const SizedBox(height: 2),
                    Text(
                      subtitle!,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: Colors.white70,
                        fontSize: 14,
                        shadows: [Shadow(blurRadius: 6, color: Colors.black)],
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}


/// "New in Episodes" row: the same landscape card as Recently Added, with a
/// second line carrying the series and episode number so an episode is
/// identifiable without opening it.
class _EpisodeRow extends StatelessWidget {
  const _EpisodeRow({required this.items, required this.onOpen});

  final List<LibraryItem> items;
  final void Function(LibraryItem item) onOpen;

  @override
  Widget build(BuildContext context) {
    if (items.isEmpty) {
      return const Padding(
        padding: EdgeInsets.symmetric(vertical: 12),
        child: Text(
          'No new episodes',
          style: TextStyle(color: MediarrColors.textMuted),
        ),
      );
    }
    return SizedBox(
      height: 140,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        itemCount: items.length,
        separatorBuilder: (_, __) => const SizedBox(width: 12),
        itemBuilder: (context, index) {
          final item = items[index];
          return SizedBox(
            width: 240,
            child: _LibraryPosterCard(
              item: item,
              subtitle: _episodeSubtitle(item),
              onSelect: () => onOpen(item),
            ),
          );
        },
      ),
    );
  }

  static String _episodeSubtitle(LibraryItem item) {
    final series = item.seriesTitle ?? '';
    final code = item.seasonNumber != null && item.episodeNumber != null
        ? 'S${item.seasonNumber!.toString().padLeft(2, '0')}E${item.episodeNumber!.toString().padLeft(2, '0')}'
        : '';
    if (series.isEmpty) return code;
    return code.isEmpty ? series : '$series · $code';
  }
}

/// "New in Podcasts" row: the newest episodes from podcast-shaped YouTube
/// sources, using the same landscape card language as the YouTube screen.
class _PodcastRow extends StatelessWidget {
  const _PodcastRow({
    required this.items,
    required this.onOpen,
    this.baseUrl = '',
  });

  final List<YoutubeVideo> items;
  final void Function(YoutubeVideo video) onOpen;
  final String baseUrl;

  @override
  Widget build(BuildContext context) {
    if (items.isEmpty) {
      return const Padding(
        padding: EdgeInsets.symmetric(vertical: 12),
        child: Text(
          'No new podcasts',
          style: TextStyle(color: MediarrColors.textMuted),
        ),
      );
    }
    return SizedBox(
      height: 140,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        itemCount: items.length,
        separatorBuilder: (_, __) => const SizedBox(width: 12),
        itemBuilder: (context, index) {
          final video = items[index];
          return SizedBox(
            width: 240,
            child: _PodcastCard(
              video: video,
              baseUrl: baseUrl,
              onSelect: () => onOpen(video),
            ),
          );
        },
      ),
    );
  }
}

class _PodcastCard extends StatelessWidget {
  const _PodcastCard({
    required this.video,
    required this.onSelect,
    this.baseUrl = '',
  });

  final YoutubeVideo video;
  final VoidCallback onSelect;
  final String baseUrl;

  String? get _thumbUrl {
    final thumb = video.thumbUrl;
    if (thumb.isEmpty) return null;
    return thumb.startsWith('http') ? thumb : '$baseUrl$thumb';
  }

  @override
  Widget build(BuildContext context) {
    final art = _thumbUrl;
    return FocusableAction(
      onSelect: onSelect,
      borderRadius: 12,
      child: AspectRatio(
        aspectRatio: 16 / 9,
        child: Stack(
          fit: StackFit.expand,
          children: [
            if (art != null)
              CachedNetworkImage(
                imageUrl: ApiConfig.image(art),
                fit: BoxFit.cover,
                placeholder: (_, __) =>
                    Container(color: MediarrColors.surfaceCard),
                errorWidget: (_, __, ___) =>
                    Container(color: MediarrColors.surfaceCard),
              )
            else
              PosterPlaceholder(title: video.title),
            const DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [Color(0x33000000), Color(0xF2000000)],
                  stops: [0.35, 1.0],
                ),
              ),
            ),
            Positioned(
              left: 14,
              right: 14,
              bottom: 10,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    video.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 22,
                      fontWeight: FontWeight.w700,
                      shadows: [Shadow(blurRadius: 8, color: Colors.black)],
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    _metaLine,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: Colors.white70,
                      fontSize: 14,
                      shadows: [Shadow(blurRadius: 6, color: Colors.black)],
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  String get _metaLine {
    final parts = <String>[
      video.channelName,
      if (video.ageLabel != null && video.ageLabel!.isNotEmpty) video.ageLabel!,
    ];
    return parts.join(' · ');
  }
}
