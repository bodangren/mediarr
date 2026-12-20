import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/theme/mediarr_theme.dart';
import '../../core/widgets/netflix_scaffold.dart';
import '../../shared/models/movie.dart';
import '../../shared/models/subtitle_models.dart';
import '../../shared/services/api_client.dart';
import '../../shared/widgets/manage_menu.dart';
import '../../shared/widgets/media_detail/action_bar.dart';
import '../../shared/widgets/media_detail/file_info_card.dart';
import '../../shared/widgets/media_detail/media_hero.dart';
import '../../shared/widgets/media_detail/metadata_section.dart';
import '../../shared/widgets/similar_titles_row.dart';
import '../../shared/widgets/subtitle_badge.dart';
import '../playback/playback_navigation.dart';
import 'subtitle_search_sheet.dart';
import 'release_picker_screen.dart';
import '../../shared/widgets/delete_choice_dialog.dart';
import 'fix_match_screen.dart';
import '../settings/subtitle_maintenance_screen.dart';

class MovieDetailScreen extends ConsumerStatefulWidget {
  const MovieDetailScreen({super.key, required this.movie});

  final Movie movie;

  @override
  ConsumerState<MovieDetailScreen> createState() => _MovieDetailScreenState();
}

class _MovieDetailScreenState extends ConsumerState<MovieDetailScreen> {
  List<VariantInventory> _subtitles = const [];
  bool _loadingSubtitles = false;
  bool _subtitleError = false;
  PlaybackManifestResume? _resume;

  /// The movie shown on screen. Starts as the tapped list row; refreshed after a monitor change,
  /// a rescan or a fix-match (owner console #4, 2026-12-19).
  late Movie _movie;

  /// FR-7: the primary Play/Resume action takes initial focus.
  ///
  /// The Back control used to carry `autofocus: true`, so opening a movie put
  /// the viewer's first Select on Back and dropped them out of the screen
  /// (owner report 2026-11-16).
  final FocusNode _firstActionFocusNode = FocusNode(
    debugLabel: 'MovieDetail.actionBar.first',
  );

  /// FR-7: focus starts on Play/Resume, so Back must stay one Up away and the
  /// hop must be explicit rather than a geometric guess.
  final FocusNode _backNode = FocusNode(debugLabel: 'MovieDetail.back');

  @override
  void dispose() {
    _firstActionFocusNode.dispose();
    _backNode.dispose();
    super.dispose();
  }

  @override
  void initState() {
    super.initState();
    _movie = widget.movie;
    _loadSubtitles();
    _loadResume();
  }

  /// The movie's own playback position, so the action bar can say "Watched" or
  /// "38% · 5:00" instead of offering Play with no indication anything happened.
  Future<void> _loadResume() async {
    if (!_movie.effectiveHasFile) return;
    try {
      final manifest = await ref.read(apiClientProvider.notifier).getPlaybackManifest(
            mediaId: _movie.id,
            type: 'movie',
          );
      if (mounted) setState(() => _resume = manifest?.resume);
    } catch (_) {
      // A failed resume lookup must never block the detail screen.
    }
  }

  Future<void> _loadSubtitles() async {
    if (!_movie.effectiveHasFile) return;
    setState(() {
      _loadingSubtitles = true;
      _subtitleError = false;
    });
    try {
      final client = ref.read(apiClientProvider.notifier);
      final subtitles = await client.getMovieSubtitles(_movie.id);
      if (mounted) {
        setState(() {
          _subtitles = subtitles;
          _loadingSubtitles = false;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _loadingSubtitles = false;
          _subtitleError = true;
        });
      }
    }
  }

  Future<void> _delete() async {
    // Owner console #4: the confirmation is our own keep-vs-delete-files choice (Cancel focused by
    // default); the Manage menu defers to it via handlesConfirmation.
    final choice = await showDeleteChoiceDialog(
      context,
      title: 'Delete movie?',
      message: '“${_movie.title}”\n\n'
          'Keep files removes the movie from Mediarr and leaves the video files on disk. '
          'Delete files also deletes the video files and cannot be undone.',
    );
    if (!mounted || choice == DeleteChoice.cancel) return;
    final deleteFiles = choice == DeleteChoice.deleteFiles;
    final client = ref.read(apiClientProvider.notifier);
    try {
      await client.deleteMovie(_movie.id, deleteFiles: deleteFiles);
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Failed to delete ${_movie.title}: $e')),
        );
      }
      return;
    }
    if (mounted) {
      Navigator.of(context).pop();
    }
  }

  /// Monitor / unmonitor the movie (PATCH /api/movies/:id/monitored), then refresh the row so the
  /// Manage label reflects the stored state.
  Future<void> _toggleMonitored() async {
    final next = !_movie.monitored;
    final client = ref.read(apiClientProvider.notifier);
    final messenger = ScaffoldMessenger.of(context);
    try {
      await client.setMovieMonitored(_movie.id, next);
      Movie? fresh;
      try {
        fresh = await client.getMovie(_movie.id);
      } catch (_) {
        fresh = null;
      }
      if (!mounted) return;
      if (fresh != null) setState(() => _movie = fresh!);
      messenger.clearSnackBars();
      messenger.showSnackBar(
        SnackBar(content: Text(next ? 'Monitoring ${_movie.title}' : 'Unmonitored ${_movie.title}')),
      );
    } catch (e) {
      if (!mounted) return;
      messenger.clearSnackBars();
      messenger.showSnackBar(
        SnackBar(content: Text('Could not change monitoring: $e')),
      );
    }
  }

  /// Relink the movie folder's files as variants (POST /api/movies/:id/rescan).
  Future<void> _rescan() async {
    final client = ref.read(apiClientProvider.notifier);
    final messenger = ScaffoldMessenger.of(context);
    try {
      final result = await client.rescanMovie(_movie.id);
      final linked = result['filesLinked'];
      Movie? fresh;
      try {
        fresh = await client.getMovie(_movie.id);
      } catch (_) {
        fresh = null;
      }
      if (!mounted) return;
      if (fresh != null) setState(() => _movie = fresh!);
      messenger.clearSnackBars();
      messenger.showSnackBar(
        SnackBar(
          content: Text(
            linked is num
                ? 'Rescan finished — $linked file(s) linked'
                : 'Rescan finished',
          ),
        ),
      );
    } catch (e) {
      if (!mounted) return;
      messenger.clearSnackBars();
      messenger.showSnackBar(
        SnackBar(content: Text('Rescan failed: $e')),
      );
    }
  }

  /// Fix a wrong match: pick the right TMDB title, then reload the movie on return.
  Future<void> _subtitlesMaintenance() async {
    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => SubtitleMaintenanceScreen(
          kind: SubtitleMaintenanceKind.movie,
          id: _movie.id,
          title: _movie.title,
        ),
      ),
    );
    if (mounted) unawaited(_loadSubtitles());
  }

  Future<void> _fixMatch() async {
    final matched = await Navigator.of(context).push<String>(
      MaterialPageRoute(
        builder: (_) => FixMatchScreen(
          kind: FixMatchKind.movie,
          id: _movie.id,
          currentTitle: _movie.title,
          currentYear: _movie.year,
        ),
      ),
    );
    if (!mounted || matched == null) return;
    final client = ref.read(apiClientProvider.notifier);
    final messenger = ScaffoldMessenger.of(context);
    Movie? fresh;
    try {
      fresh = await client.getMovie(_movie.id);
    } catch (_) {
      fresh = null;
    }
    if (!mounted) return;
    if (fresh != null) setState(() => _movie = fresh!);
    messenger.clearSnackBars();
    messenger.showSnackBar(SnackBar(content: Text('Matched to $matched')));
  }

  Future<void> _play({bool fromStart = false}) async {
    final movie = _movie;
    final apiClient = ref.read(apiClientProvider.notifier);
    final streamUrl = apiClient.getStreamUrl(movie.id, 'movie');
    await openFullscreenPlayback(
      context,
      streamUrl: streamUrl,
      title: movie.title,
      mediaId: movie.id,
      mediaType: 'movie',
      resumeFrom: Duration(seconds: fromStart ? 0 : (_resume?.position ?? 0)),
    );
    // Playback writes progress as it runs; refresh the chip so Resume is honest
    // when the viewer comes back (Kimi movies review).
    if (mounted) unawaited(_loadResume());
  }

  Future<void> _setWatched(bool watched) async {
    final movie = _movie;
    try {
      await ref.read(apiClientProvider.notifier).setWatched(
            mediaType: 'movie',
            mediaId: movie.id,
            watched: watched,
          );
      if (!mounted) return;
      setState(() {
        _resume = PlaybackManifestResume(
          userId: 'lan-default',
          position: watched ? 0 : (_resume?.position ?? 0),
          duration: _resume?.duration ?? 0,
          progress: watched ? 1 : 0,
          isWatched: watched,
          lastWatched: DateTime.now(),
        );
      });
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(watched ? 'Marked as watched' : 'Marked as unwatched')),
      );
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Failed to update watched state: $e')),
        );
      }
    }
  }

  /// Opens the release picker (API review item #1, 2026-12-19). Before this the search results
  /// were thrown away and `grabRelease` had no call site, so the owner could not choose a release.
  Future<void> _searchUpgrades() async {
    final movie = _movie;
    final grabbed = await Navigator.of(context).push<bool>(
      MaterialPageRoute(
        builder: (_) => ReleasePickerScreen(
          subject: movie.year != null
              ? '${movie.title} (${movie.year})'
              : movie.title,
          query: movie.title,
          type: MediarrApiClient.searchTypeMovie,
          year: movie.year,
        ),
      ),
    );
    if (grabbed == true && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Sent to downloader')),
      );
    }
  }

  void _showSubtitleSearch() {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (context) => SubtitleSearchSheet(
        movieId: _movie.id,
        onDownloaded: _loadSubtitles,
      ),
    );
  }

  /// FR-7: Up from the first action reaches Back, Down from Back returns.
  KeyEventResult _handleKey(FocusNode node, KeyEvent event) {
    if (event is! KeyDownEvent) return KeyEventResult.ignored;
    if (event.logicalKey == LogicalKeyboardKey.arrowUp &&
        _firstActionFocusNode.hasFocus) {
      _backNode.requestFocus();
      return KeyEventResult.handled;
    }
    if (event.logicalKey == LogicalKeyboardKey.arrowDown &&
        _backNode.hasFocus) {
      _firstActionFocusNode.requestFocus();
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  @override
  Widget build(BuildContext context) {
    final movie = _movie;

    final actions = <ActionBarAction>[
      if (movie.effectiveHasFile)
        ActionBarAction(
          label: _resume != null && !_resume!.isWatched && _resume!.position > 10
              ? 'Resume · ${(_resume!.progress.clamp(0, 1) * 100).round()}%'
              : 'Play',
          icon: Icons.play_arrow,
          isPrimary: true,
          onPressed: _play,
        ),
      if (movie.effectiveHasFile &&
          _resume != null &&
          !_resume!.isWatched &&
          _resume!.position > 10)
        ActionBarAction(
          label: 'Start over',
          icon: Icons.replay,
          onPressed: () => _play(fromStart: true),
        ),
      // Maintenance and destructive actions live behind Manage, so the primary
      // row stays "how do I watch this" (owner + Kimi review 2026-11-17).
      ActionBarAction(
        label: 'Manage',
        icon: Icons.tune,
        onPressed: () => showManageMenu(
          context,
          title: movie.title,
          actions: [
            ManageMenuAction(
              label: _resume?.isWatched == true ? 'Mark unwatched' : 'Mark watched',
              icon: _resume?.isWatched == true ? Icons.remove_done : Icons.check,
              onSelected: () => _setWatched(_resume?.isWatched != true),
            ),
            ManageMenuAction(
              label: _movie.monitored ? 'Unmonitor movie' : 'Monitor movie',
              icon: _movie.monitored
                  ? Icons.notifications_off_outlined
                  : Icons.notifications_active_outlined,
              onSelected: () => unawaited(_toggleMonitored()),
            ),
            ManageMenuAction(
              label: 'Search upgrades',
              icon: Icons.upgrade,
              onSelected: () => unawaited(_searchUpgrades()),
            ),
            ManageMenuAction(
              label: 'Rescan files',
              icon: Icons.refresh,
              onSelected: () => unawaited(_rescan()),
            ),
            ManageMenuAction(
              label: 'Subtitles…',
              icon: Icons.subtitles_outlined,
              onSelected: () => unawaited(_subtitlesMaintenance()),
            ),
            ManageMenuAction(
              label: 'Fix match',
              icon: Icons.find_replace,
              onSelected: () => unawaited(_fixMatch()),
            ),
            ManageMenuAction(
              label: 'Delete movie',
              icon: Icons.delete,
              isDestructive: true,
              handlesConfirmation: true,
              onSelected: () => unawaited(_delete()),
            ),
          ],
        ),
      ),
    ];

    return NetflixScaffold(
      child: Scaffold(
        backgroundColor: MediarrColors.surfaceBase,
        body: Focus(
          canRequestFocus: false,
          skipTraversal: true,
          onKeyEvent: _handleKey,
          child: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 16, 0, 0),
                child: FocusableAction(
                  variant: FocusableActionVariant.button,
                  focusNode: _backNode,
                  onSelect: () => Navigator.of(context).pop(),
                  borderRadius: 8,
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                        horizontal: 20, vertical: 12),
                    color: MediarrColors.surfaceCard,
                    child: const Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(Icons.arrow_back,
                            size: 28, color: MediarrColors.textPrimary),
                        SizedBox(width: 8),
                        Text(
                          'Back',
                          style: TextStyle(
                            color: MediarrColors.textPrimary,
                            fontSize: 20,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              MediaHero(
                backdropUrl: movie.backdropUrl,
                posterUrl: movie.posterUrl,
                title: movie.title,
                subtitle: movie.year?.toString(),
              ),
              if (movie.effectiveHasFile)
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: SubtitleBadge(
                      availability: movie.subtitleAvailability,
                    ),
                  ),
                ),
              if (_resume != null)
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 4, 16, 0),
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: Container(
                      key: const Key('movie-watch-chip'),
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                      decoration: BoxDecoration(
                        color: _resume!.isWatched
                            ? const Color(0x3322C55E)
                            : const Color(0x338B5CF6),
                        borderRadius: BorderRadius.circular(6),
                      ),
                      child: Text(
                        _resume!.isWatched
                            ? '✓ Watched'
                            : '▶ ${(_resume!.progress.clamp(0, 1) * 100).round()}% · ${_formatPosition(_resume!.position)}',
                        style: TextStyle(
                          color: _resume!.isWatched
                              ? const Color(0xFF86EFAC)
                              : const Color(0xFFC4B5FD),
                          fontSize: 16,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ),
                ),
              // Play belongs on the first screen: the old layout put it below
              // the synopsis, file card and subtitle list, so a viewer had to
              // arrow past everything to start the film (device capture
              // 2026-11-08 — same defect the series detail had).
              ActionBar(
                actions: actions,
                firstActionFocusNode: _firstActionFocusNode,
                autofocusFirstAction: true,
              ),
              MetadataSection(
                synopsis: movie.overview,
                runtime: movie.runtime,
              ),
              if (movie.effectiveHasFile)
                Padding(
                  padding: const EdgeInsets.symmetric(
                      horizontal: 16, vertical: 8),
                  child: FileInfoCard(
                    quality: movie.quality,
                    path: movie.path,
                    sizeBytes: movie.sizeOnDisk,
                  ),
                ),
              if (movie.effectiveHasFile) ...[
                Padding(
                  padding: const EdgeInsets.symmetric(
                      horizontal: 16, vertical: 8),
                  child: Row(
                    children: [
                      Text(
                        'Subtitles',
                        style: Theme.of(context).textTheme.titleMedium,
                      ),
                      // Beside the heading, not at the far right edge: the
                      // Search button used to sit ~1,000 px away from the list
                      // it searches (UI review round 2, 2026-12-18).
                      const SizedBox(width: 12),
                      FocusableAction(
                        variant: FocusableActionVariant.button,
                        onSelect: _showSubtitleSearch,
                        borderRadius: 8,
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 16, vertical: 10),
                          child: const Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(Icons.search,
                                  size: 24, color: MediarrColors.textPrimary),
                              SizedBox(width: 8),
                              Text(
                                'Search',
                                style: TextStyle(
                                  color: MediarrColors.textPrimary,
                                  fontSize: 18,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  child: _buildSubtitleArea(),
                ),
              ],
              // Recommendations follow the film info and Play/Manage actions:
              // the old order put the CTA below More like this, so the initial
              // focus reveal scrolled the Play button to the bottom edge and
              // pushed the Back control off screen (UI review 2026-12-17).
              SimilarTitlesRow(
                series: false,
                id: movie.id,
                heading: 'More like this',
                onOpenLibraryTitle: (item) async {
                  final libraryId = item.libraryId;
                  if (libraryId == null) return;
                  final full = await ref
                      .read(apiClientProvider.notifier)
                      .getMovie(libraryId);
                  if (full == null || !context.mounted) return;
                  await Navigator.of(context).push(
                    MaterialPageRoute(
                      builder: (_) => MovieDetailScreen(movie: full),
                    ),
                  );
                },
              ),
            ],
          ),
          ),
        ),
      ),
    );
  }

  static String _formatPosition(int seconds) {
    final minutes = seconds ~/ 60;
    final remainder = seconds % 60;
    final hours = minutes ~/ 60;
    if (hours > 0) {
      return '$hours:${(minutes % 60).toString().padLeft(2, '0')}:${remainder.toString().padLeft(2, '0')}';
    }
    return '$minutes:${remainder.toString().padLeft(2, '0')}';
  }

  Widget _buildSubtitleArea() {
    if (_loadingSubtitles) {
      return const SizedBox(
        height: 40,
        child: Center(
          child: CircularProgressIndicator(
            strokeWidth: 2,
            color: MediarrColors.accentPrimary,
          ),
        ),
      );
    }
    if (_subtitleError) {
      return const Text(
        'Error loading subtitles',
        style: TextStyle(color: MediarrColors.statusError),
      );
    }
    // Flatten across variants: a movie with two file variants used to print
    // one "No subtitle tracks" line per variant (two identical lines on the
    // device, 2026-11-08).
    final seen = <String>{};
    final tracks = _subtitles
        .expand((variant) => variant.subtitleTracks)
        // The same physical track appears once per file variant (duplicate
        // releases), so dedupe by what the viewer actually sees.
        .where((track) => seen.add(
              '${track.languageCode}|${track.isForced}|${track.isHi}',
            ))
        .toList(growable: false);
    if (tracks.isEmpty) {
      return const Text(
        'No subtitle data available',
        style: TextStyle(color: MediarrColors.textMuted),
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (final track in tracks)
          Padding(
            padding: const EdgeInsets.only(bottom: 4),
            child: Row(
              children: [
                const Icon(
                  Icons.subtitles,
                  size: 16,
                  color: MediarrColors.textSecondary,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    track.displayLabel,
                    style: const TextStyle(
                      color: MediarrColors.textPrimary,
                      fontSize: 14,
                    ),
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }
}
