import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/widgets/netflix_scaffold.dart';

import '../../core/widgets/tv_context_menu.dart';
import '../../shared/models/youtube_video.dart';
import '../../shared/services/api_client.dart';
import 'youtube_manage_screen.dart';

/// YouTube library screen (track feature_youtube_library_20261107).
///
/// Grouped by channel, D-pad navigable, one focus stop per video. Selecting a video hands it to
/// `onSelect` so the caller owns playback; this screen never touches movie/episode playback state.
class YoutubeLibraryScreen extends StatefulWidget {
  const YoutubeLibraryScreen({
    super.key,
    required this.api,
    this.onSelect,
    this.onPlayAll,
    this.baseUrl,
    this.autofocusFirst = true,
  });

  final MediarrApiClient api;
  final void Function(YoutubeVideo video)? onSelect;

  /// Starts ordered playback of the whole visible list ("Play all").
  ///
  /// The caller opens the player with this list as its queue, so autoplay and
  /// skip-next walk the same order the viewer is looking at (sort/filter/search
  /// already applied).
  final void Function(List<YoutubeVideo> videos)? onPlayAll;
  final String? baseUrl;
  final bool autofocusFirst;

  @override
  State<YoutubeLibraryScreen> createState() => _YoutubeLibraryScreenState();
}

class _YoutubeLibraryScreenState extends State<YoutubeLibraryScreen> {
  List<YoutubeVideo> _videos = const [];
  /// Podcast surface: newest episodes across sources. Empty until the engine's date
  /// backfill fills `publishedAt`, in which case the row is hidden rather than shown
  /// with misleading "archive" labels.
  List<YoutubeVideo> _latest = const [];
  int _newCount = 0;
  YoutubeQueueSummary? _queue;
  bool _loading = false;
  String? _error;
  bool _allMode = false;
  String _query = '';
  String _sort = 'added';
  String _watched = 'all';
  List<YoutubeVideo> _filtered = const [];
  int _total = 0;
  Timer? _debounce;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _debounce?.cancel();
    super.dispose();
  }

  Future<void> _loadFiltered() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final page = await widget.api.getYoutubeVideoPage(
        query: _query,
        sort: _sort,
        watched: _watched,
        limit: 500,
      );
      if (!mounted) return;
      // The list endpoint sends `publishedAt` but not the freshness fields, so
      // mark the NEW items the header counts here (UI review round 2). The grid
      // then badges the 7 new videos instead of only the Latest row.
      final now = DateTime.now();
      setState(() {
        _filtered = page.items
            .map((video) => video.withLocalFreshness(now))
            .toList(growable: false);
        _total = page.total;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() => _error = 'Could not load videos: $error');
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  void _toggleAllMode() {
    setState(() => _allMode = !_allMode);
    if (_allMode && _filtered.isEmpty) unawaited(_loadFiltered());
  }

  /// The videos a "Play all" would start with, in the order they are shown:
  /// the filtered list in All videos mode, or the channel order (largest
  /// channel first) in Channels mode.
  List<YoutubeVideo> _playAllOrder() {
    if (_allMode) return _filtered;
    final groups = <String, List<YoutubeVideo>>{};
    for (final video in _videos) {
      final key = video.channelName == 'Uncategorized' ? 'Unsorted' : video.channelName;
      groups.putIfAbsent(key, () => []).add(video);
    }
    final ordered = groups.entries.toList()
      ..sort((a, b) => b.value.length.compareTo(a.value.length));
    return [for (final entry in ordered) ...entry.value];
  }

  void _playAll([List<YoutubeVideo>? videos]) {
    final queue = videos ?? _playAllOrder();
    if (queue.isEmpty) return;
    widget.onPlayAll?.call(List<YoutubeVideo>.unmodifiable(queue));
  }

  void _onQueryChanged(String value) {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 300), () {
      if (!mounted) return;
      setState(() => _query = value.trim());
      unawaited(_loadFiltered());
    });
  }

  /// Open the YouTube management screen (owner console #6): queue, subscriptions, videos.
  Future<void> _openManage() async {
    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => YoutubeManageScreen(api: widget.api),
      ),
    );
    if (mounted) unawaited(_load());
  }

  void _showYoutubeViewMenu() {
    final queue = _queue;
    showTvContextMenu(context, title: 'Sort & filter', actions: [
      if (queue != null)
        TvContextAction(
          label: 'Download queue',
          subtitle: '${queue.summaryLine} · downloads run every 20 minutes',
          // 2026-12-20: this row used to be a no-op; it now opens the management screen's queue.
          onSelected: () {
            WidgetsBinding.instance.addPostFrameCallback((_) {
              if (mounted) unawaited(_openManage());
            });
          },
        ),
      TvContextAction(
        label: _sort == 'added' ? '✓ Recently added' : 'Recently added',
        onSelected: () { setState(() => _sort = 'added'); unawaited(_loadFiltered()); },
      ),
      TvContextAction(
        label: _sort == 'published' ? '✓ Newest published' : 'Newest published',
        onSelected: () { setState(() => _sort = 'published'); unawaited(_loadFiltered()); },
      ),
      TvContextAction(
        label: _sort == 'title' ? '✓ Title A–Z' : 'Title A–Z',
        onSelected: () { setState(() => _sort = 'title'); unawaited(_loadFiltered()); },
      ),
      TvContextAction(
        label: _watched == 'all' ? '✓ All videos' : 'All videos',
        onSelected: () { setState(() => _watched = 'all'); unawaited(_loadFiltered()); },
      ),
      TvContextAction(
        label: _watched == 'unwatched' ? '✓ Unwatched' : 'Unwatched',
        onSelected: () { setState(() => _watched = 'unwatched'); unawaited(_loadFiltered()); },
      ),
      TvContextAction(
        label: _watched == 'watched' ? '✓ Watched' : 'Watched',
        onSelected: () { setState(() => _watched = 'watched'); unawaited(_loadFiltered()); },
      ),
    ]);
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    unawaited(_loadQueue());
    unawaited(_loadLatest());
    try {
      // Show the whole downloaded library: the default 200 silently hid ~100 videos while the
      // queue line counted all available ones (2026-11-09). The API caps at 500.
      final videos = await widget.api.getYoutubeVideos(limit: 500);
      if (!mounted) return;
      setState(() => _videos = videos);
    } catch (error) {
      if (!mounted) return;
      setState(() => _error = 'Could not load YouTube: $error');
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _loadQueue() async {
    try {
      final queue = await widget.api.getYoutubeQueue();
      if (mounted) setState(() => _queue = queue);
    } catch (_) {
      // Queue health is a hint, never a reason to hide the library.
    }
  }

  Future<void> _loadLatest() async {
    try {
      final latest = await widget.api.getYoutubeLatest(limit: 10);
      if (!mounted) return;
      final dated = latest.items
          .where((video) => video.ageLabel != null && video.ageLabel != 'archive')
          .toList();
      setState(() {
        _latest = dated;
        _newCount = latest.newCount;
      });
    } catch (_) {
      // An enhancement: the channel library below must still render.
    }
  }

  String? _thumbUrl(YoutubeVideo video) {
    final thumb = video.thumbUrl;
    if (thumb.isEmpty) return null;
    final base = widget.baseUrl ?? '';
    return thumb.startsWith('http') ? thumb : '$base$thumb';
  }

  @override
  Widget build(BuildContext context) {
    final groups = <String, List<YoutubeVideo>>{};
    for (final video in _videos) {
      final key = video.channelName == 'Uncategorized' ? 'Unsorted' : video.channelName;
      groups.putIfAbsent(key, () => []).add(video);
    }
    // Largest channels first: the storage bucket for files without a channel must not lead the page.
    final orderedGroups = groups.entries.toList()
      ..sort((a, b) => b.value.length.compareTo(a.value.length));
    var firstFocusSeen = false;

    return Scaffold(
      backgroundColor: const Color(0xFF0A0A0F),
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  const Text('YouTube',
                      style: TextStyle(color: Colors.white, fontSize: 28, fontWeight: FontWeight.w700)),
                  const SizedBox(width: 16),
                  Expanded(
                    child: Text(
                      (_allMode
                              ? '· ${_filtered.length}${_total > _filtered.length ? ' of $_total' : ''} videos'
                              : '· ${_videos.length} videos') +
                          (_newCount > 0 ? ' · $_newCount new' : ''),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(color: Color(0xFF9CA3AF), fontSize: 18),
                    ),
                  ),
                  const SizedBox(width: 12),
                  // Manage (owner console #6): queue, subscriptions and per-video actions. Kept in
                  // the header with the 120 px trailing gap so it clears the shell's top-right
                  // clock; in the pills row it overflowed the narrow test viewport.
                  FocusableAction(
                    variant: FocusableActionVariant.button,
                    borderRadius: 8,
                    onSelect: _openManage,
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
                      decoration: BoxDecoration(
                        color: const Color(0xFF111827),
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(color: const Color(0xFF262635)),
                      ),
                      child: const Row(children: [
                        Icon(Icons.settings, color: Colors.white, size: 20),
                        SizedBox(width: 6),
                        Text('Manage', style: TextStyle(color: Colors.white, fontSize: 16, fontWeight: FontWeight.w600)),
                      ]),
                    ),
                  ),
                  const SizedBox(width: 120),
                ],
              ),
              // 2026-12-17 UI review: the header exposed operator telemetry
              // ("704 quarantined · downloads run every 20 minutes"). Only
              // active work the viewer is waiting on stays here; quarantine and
              // cadence moved to View -> Download queue.
              if (_queue != null && _queue!.pending + _queue!.downloading > 0)
                Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: Text(
                    '${_queue!.downloading > 0 ? '${_queue!.downloading} downloading' : ''}'
                    '${_queue!.downloading > 0 && _queue!.pending > 0 ? ' · ' : ''}'
                    '${_queue!.pending > 0 ? '${_queue!.pending} queued' : ''}',
                    style: const TextStyle(color: Color(0xFF6B7280), fontSize: 15),
                    overflow: TextOverflow.ellipsis,
                    maxLines: 1,
                  ),
                ),
              const SizedBox(height: 12),
              Row(
                children: [
                  FocusableAction(
                    variant: FocusableActionVariant.button,
                    borderRadius: 8,
                    onSelect: _toggleAllMode,
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                      decoration: BoxDecoration(
                        color: const Color(0xFF111827),
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(color: const Color(0xFF262635)),
                      ),
                      child: Text(_allMode ? 'Channels' : 'All videos',
                          style: const TextStyle(color: Colors.white, fontSize: 17, fontWeight: FontWeight.w600)),
                    ),
                  ),
                  const SizedBox(width: 12),
                  FocusableAction(
                    variant: FocusableActionVariant.button,
                    borderRadius: 8,
                    onSelect: _playAll,
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                      decoration: BoxDecoration(
                        color: const Color(0xFF111827),
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(color: const Color(0xFF262635)),
                      ),
                      child: const Row(children: [
                        Icon(Icons.play_arrow, color: Colors.white, size: 20),
                        SizedBox(width: 6),
                        Text('Play all', style: TextStyle(color: Colors.white, fontSize: 16, fontWeight: FontWeight.w600)),
                      ]),
                    ),
                  ),
                  const SizedBox(width: 12),
                  FocusableAction(
                    variant: FocusableActionVariant.button,
                    borderRadius: 8,
                    onSelect: _showYoutubeViewMenu,
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                      decoration: BoxDecoration(
                        color: const Color(0xFF111827),
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(color: const Color(0xFF262635)),
                      ),
                      child: const Row(children: [
                        Icon(Icons.tune, color: Colors.white, size: 20),
                        SizedBox(width: 6),
                        Text('View', style: TextStyle(color: Colors.white, fontSize: 16, fontWeight: FontWeight.w600)),
                      ]),
                    ),
                  ),
                  const SizedBox(width: 12),
                  if (_allMode)
                    // Flexible: the pills row gained Manage (owner console #6); a fixed 420 px
                    // search field overflowed by 7 px at a 960-wide viewport. The search now
                    // takes what is left up to 420 px.
                    Flexible(
                      child: SizedBox(
                      width: 420,
                      child: TextField(
                        style: const TextStyle(color: Colors.white, fontSize: 16),
                        decoration: const InputDecoration(
                          isDense: true,
                          hintText: 'Search videos and channels',
                          hintStyle: TextStyle(color: Color(0xFF6B7280)),
                          prefixIcon: Icon(Icons.search, color: Color(0xFF9CA3AF)),
                          filled: true,
                          fillColor: Color(0xFF111827),
                          border: OutlineInputBorder(),
                        ),
                        onChanged: _onQueryChanged,
                      ),
                    ),
                    ),
                ],
              ),
              const SizedBox(height: 16),
              if (_error != null)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(_error!,
                            style: const TextStyle(color: Color(0xFFF87171), fontSize: 16)),
                      ),
                      FocusableAction(
                        variant: FocusableActionVariant.button,
                        borderRadius: 8,
                        onSelect: () {
                          if (_allMode) {
                            unawaited(_loadFiltered());
                          } else {
                            unawaited(_load());
                          }
                        },
                        child: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                          decoration: BoxDecoration(
                            color: const Color(0xFF111827),
                            borderRadius: BorderRadius.circular(8),
                            border: Border.all(color: const Color(0xFF262635)),
                          ),
                          child: const Text('Retry',
                              style: TextStyle(color: Colors.white, fontSize: 16, fontWeight: FontWeight.w600)),
                        ),
                      ),
                    ],
                  ),
                ),
              Expanded(
                child: _allMode
                    ? (_loading && _filtered.isEmpty
                        ? const Center(child: CircularProgressIndicator(color: Color(0xFF8B5CF6)))
                        : _filtered.isEmpty
                            ? const Center(
                                child: Text('No videos match this view',
                                    style: TextStyle(color: Color(0xFF9CA3AF), fontSize: 18)),
                              )
                            : GridView.builder(
                                padding: EdgeInsets.zero,
                                gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                                  crossAxisCount: 5,
                                  childAspectRatio: 0.95,
                                  crossAxisSpacing: 16,
                                  mainAxisSpacing: 16,
                                ),
                                itemCount: _filtered.length,
                                itemBuilder: (context, index) => _YoutubeCard(
                                  video: _filtered[index],
                                  imageUrl: _thumbUrl(_filtered[index]),
                                  autofocus: index == 0,
                                  width: null,
                                  onSelect: () => widget.onSelect?.call(_filtered[index]),
                                ),
                              ))
                    : _loading && _videos.isEmpty
                    ? const Center(child: CircularProgressIndicator(color: Color(0xFF8B5CF6)))
                    : _videos.isEmpty
                        ? const Center(
                            child: Text('No downloaded videos yet',
                                style: TextStyle(color: Color(0xFF9CA3AF), fontSize: 18)),
                          )
                        : ListView(
                            children: [
                              // Podcast surface: the newest episodes across sources lead
                              // the page so "what came out today" needs no searching.
                              if (_latest.isNotEmpty) ...[
                                Padding(
                                  padding: const EdgeInsets.only(top: 4, bottom: 8),
                                  child: Row(
                                    children: [
                                      const Text('Latest',
                                          style: TextStyle(
                                              color: Colors.white,
                                              fontSize: 22,
                                              fontWeight: FontWeight.w700)),
                                      const SizedBox(width: 10),
                                      if (_newCount > 0)
                                        Container(
                                          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                                          decoration: BoxDecoration(
                                            color: const Color(0xFF8B5CF6),
                                            borderRadius: BorderRadius.circular(4),
                                          ),
                                          child: Text('$_newCount new',
                                              style: const TextStyle(
                                                  color: Colors.white,
                                                  fontSize: 14,
                                                  fontWeight: FontWeight.w700)),
                                        ),
                                      const Spacer(),
                                      // Same row-level affordance as the channel
                                      // rows (UI review 2026-12-17).
                                      FocusableAction(
                                        autofocus: false,
                                        variant: FocusableActionVariant.button,
                                        borderRadius: 8,
                                        onSelect: _toggleAllMode,
                                        child: Container(
                                          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                                          decoration: BoxDecoration(
                                            color: const Color(0xFF111827),
                                            borderRadius: BorderRadius.circular(8),
                                            border: Border.all(color: const Color(0xFF262635)),
                                          ),
                                          child: const Text(
                                            'See all',
                                            style: TextStyle(color: Colors.white, fontSize: 16, fontWeight: FontWeight.w600),
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                                SizedBox(
                                  height: 262,
                                  child: ListView.separated(
                                    scrollDirection: Axis.horizontal,
                                    itemCount: _latest.length,
                                    separatorBuilder: (_, __) => const SizedBox(width: 16),
                                    itemBuilder: (context, index) => _YoutubeCard(
                                      video: _latest[index],
                                      imageUrl: _thumbUrl(_latest[index]),
                                      autofocus: false,
                                      width: 300,
                                      onSelect: () => widget.onSelect?.call(_latest[index]),
                                    ),
                                  ),
                                ),
                                const SizedBox(height: 12),
                              ],
                              for (final entry in orderedGroups) ...[
                                Padding(
                                  padding: const EdgeInsets.only(top: 8, bottom: 8),
                                  child: Row(
                                    children: [
                                      Expanded(
                                        child: Text(
                                          '${entry.key} · ${entry.value.length} ${entry.value.length == 1 ? 'video' : 'videos'}',
                                          style: const TextStyle(
                                            color: Color(0xFFD1D5DB),
                                            fontSize: 20,
                                            fontWeight: FontWeight.w600,
                                          ),
                                          overflow: TextOverflow.ellipsis,
                                        ),
                                      ),
                                      FocusableAction(
                                        autofocus: false,
                                        variant: FocusableActionVariant.button,
                                        borderRadius: 8,
                                        onSelect: () => _playAll(entry.value),
                                        child: Container(
                                          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                                          decoration: BoxDecoration(
                                            color: const Color(0xFF111827),
                                            borderRadius: BorderRadius.circular(8),
                                            border: Border.all(color: const Color(0xFF262635)),
                                          ),
                                          child: const Row(children: [
                                            Icon(Icons.play_arrow, color: Colors.white, size: 18),
                                            SizedBox(width: 4),
                                            Text('Play all',
                                                style: TextStyle(color: Colors.white, fontSize: 16, fontWeight: FontWeight.w600)),
                                          ]),
                                        ),
                                      ),
                                      const SizedBox(width: 12),
                                      // A 90-video channel cannot be browsed comfortably in one
                                      // horizontal strip (owner review 2026-11-08); See all opens a
                                      // vertical list for that channel.
                                      FocusableAction(
                                        autofocus: false,
                                        variant: FocusableActionVariant.button,
                                        borderRadius: 8,
                                        onSelect: () => Navigator.of(context).push(
                                          MaterialPageRoute(
                                            builder: (_) => _ChannelVideosScreen(
                                              title: entry.key,
                                              videos: entry.value,
                                              thumbUrl: _thumbUrl,
                                              onSelect: widget.onSelect,
                                              onPlayAll: widget.onPlayAll,
                                            ),
                                          ),
                                        ),
                                        child: Container(
                                          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                                          decoration: BoxDecoration(
                                            color: const Color(0xFF111827),
                                            borderRadius: BorderRadius.circular(8),
                                            border: Border.all(color: const Color(0xFF262635)),
                                          ),
                                          child: const Text(
                                            'See all',
                                            style: TextStyle(color: Colors.white, fontSize: 16, fontWeight: FontWeight.w600),
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                                // Row height must fit a 16:9 still + two title lines + duration; 168
                                // clipped the title into the next channel header (device, 2026-11-08).
                                SizedBox(
                                  height: 300,
                                  child: ListView.separated(
                                    scrollDirection: Axis.horizontal,
                                    itemCount: entry.value.length,
                                    separatorBuilder: (_, __) => const SizedBox(width: 16),
                                    itemBuilder: (context, index) {
                                      final video = entry.value[index];
                                      final autofocus = widget.autofocusFirst && !firstFocusSeen;
                                      firstFocusSeen = true;
                                      return _YoutubeCard(
                                        video: video,
                                        imageUrl: _thumbUrl(video),
                                        autofocus: autofocus,
                                        width: 340,
                                        onSelect: () => widget.onSelect?.call(video),
                                      );
                                    },
                                  ),
                                ),
                              ],
                            ],
                          ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _NoPreview extends StatelessWidget {
  const _NoPreview();

  @override
  Widget build(BuildContext context) {
    return Container(
      color: const Color(0xFF0B1220),
      alignment: Alignment.center,
      child: const Text('No preview',
          style: TextStyle(color: Color(0xFF6B7280), fontSize: 13)),
    );
  }
}

class _YoutubeCard extends StatelessWidget {
  const _YoutubeCard({
    required this.video,
    required this.imageUrl,
    required this.autofocus,
    required this.onSelect,
    this.width,
  });

  final YoutubeVideo video;
  final String? imageUrl;
  final bool autofocus;
  final VoidCallback onSelect;

  /// Fixed width for the horizontal channel strips. Null in the All videos
  /// grid, where the cell provides the width and a 340 px card would overflow
  /// its column and clip the watched/resume row (device, 2026-11-10).
  final double? width;

  String _resumeLabel(YoutubeVideo video) {
    String fmt(int total) {
      final minutes = total ~/ 60;
      final seconds = (total % 60).toString().padLeft(2, '0');
      return '$minutes:$seconds';
    }

    final duration = video.durationSeconds ?? 0;
    // "Resume · 14:06" read like a duration; showing position / total makes the
    // label unambiguous (UI review 2026-12-17).
    return duration > 0
        ? '${fmt(video.position)} / ${fmt(duration)}'
        : fmt(video.position);
  }

  @override
  Widget build(BuildContext context) {
    return Focus(
      autofocus: autofocus,
      onKeyEvent: (node, event) {
        if (event is KeyDownEvent &&
            (event.logicalKey == LogicalKeyboardKey.select ||
                event.logicalKey == LogicalKeyboardKey.enter)) {
          onSelect();
          return KeyEventResult.handled;
        }
        return KeyEventResult.ignored;
      },
      child: Builder(
        builder: (focusContext) {
          final focused = Focus.of(focusContext).hasFocus;
          return AnimatedScale(
            scale: focused ? 1.02 : 1.0,
            duration: const Duration(milliseconds: 120),
            child: Material(
              color: const Color(0xFF111827),
              borderRadius: BorderRadius.circular(10),
              child: InkWell(
                onTap: onSelect,
                borderRadius: BorderRadius.circular(10),
                child: Container(
                  width: width,
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(
                      color: focused ? Colors.white : const Color(0xFF262635),
                      width: focused ? 4 : 1,
                    ),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Stack(
                        children: [
                          AspectRatio(
                            aspectRatio: 16 / 9,
                            child: ClipRRect(
                              borderRadius: BorderRadius.circular(6),
                              child: imageUrl != null
                                  ? Image.network(imageUrl!, fit: BoxFit.cover,
                                      errorBuilder: (_, __, ___) => const _NoPreview())
                                  : const _NoPreview(),
                            ),
                          ),
                          if (video.ageLabel != null)
                            Positioned(
                              left: 6,
                              top: 6,
                              child: Container(
                                padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                                decoration: BoxDecoration(
                                  color: video.isNew ? const Color(0xCC8B5CF6) : const Color(0xCC000000),
                                  borderRadius: BorderRadius.circular(4),
                                ),
                                child: Text(
                                  video.isNew ? 'NEW · ${video.ageLabel}' : video.ageLabel!,
                                  style: const TextStyle(
                                      color: Colors.white, fontSize: 13, fontWeight: FontWeight.w700),
                                ),
                              ),
                            ),
                          if (video.durationLabel.isNotEmpty)
                            Positioned(
                              right: 6,
                              bottom: 6,
                              // Solid pill: a faint grey duration was unreadable over bright stills.
                              child: Container(
                                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                decoration: BoxDecoration(
                                  color: const Color(0xCC000000),
                                  borderRadius: BorderRadius.circular(4),
                                ),
                                child: Text(video.durationLabel,
                                    style: const TextStyle(color: Colors.white, fontSize: 14, fontWeight: FontWeight.w600)),
                              ),
                            ),
                        ],
                      ),
                      if (!video.isWatched &&
                          video.position > 0 &&
                          (video.durationSeconds ?? 0) > 0) ...[
                        const SizedBox(height: 6),
                        ClipRRect(
                          borderRadius: BorderRadius.circular(2),
                          child: LinearProgressIndicator(
                            value: (video.position / video.durationSeconds!).clamp(0.0, 1.0),
                            minHeight: 5,
                            backgroundColor: const Color(0xFF262635),
                            valueColor: const AlwaysStoppedAnimation(Color(0xFF8B5CF6)),
                          ),
                        ),
                      ],
                      const SizedBox(height: 8),
                      Text(
                        video.title,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(color: Colors.white, fontSize: 19, height: 1.25, fontWeight: FontWeight.w600),
                      ),
                      const SizedBox(height: 4),
                      Row(
                        children: [
                          if (video.isWatched) ...[
                            const Icon(Icons.check_circle, color: Color(0xFF22C55E), size: 16),
                            const SizedBox(width: 4),
                            const Flexible(
                              child: Text('Watched',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(color: Color(0xFF9CA3AF), fontSize: 15)),
                            ),
                          ] else if (video.position > 0)
                            Flexible(
                              child: Text(
                                'Resume · ${_resumeLabel(video)}',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(color: Color(0xFFC4B5FD), fontSize: 15),
                              ),
                            ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}


/// Vertical list for one YouTube channel (opened from "See all"), because large channels were stuck
/// in a single horizontal strip (owner review 2026-11-08).
class _ChannelVideosScreen extends StatelessWidget {
  const _ChannelVideosScreen({
    required this.title,
    required this.videos,
    required this.thumbUrl,
    this.onSelect,
    this.onPlayAll,
  });

  final String title;
  final List<YoutubeVideo> videos;
  final String? Function(YoutubeVideo video) thumbUrl;
  final void Function(YoutubeVideo video)? onSelect;
  final void Function(List<YoutubeVideo> videos)? onPlayAll;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFF0A0A0F),
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  FocusableAction(
                    autofocus: true,
                    variant: FocusableActionVariant.button,
                    borderRadius: 8,
                    onSelect: () => Navigator.of(context).pop(),
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                      decoration: BoxDecoration(
                        color: const Color(0xFF111827),
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(color: const Color(0xFF262635)),
                      ),
                      child: const Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(Icons.arrow_back, color: Colors.white, size: 22),
                          SizedBox(width: 8),
                          Text('Back', style: TextStyle(color: Colors.white, fontSize: 18, fontWeight: FontWeight.w600)),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(width: 16),
                  if (onPlayAll != null)
                    FocusableAction(
                      autofocus: false,
                      variant: FocusableActionVariant.button,
                      borderRadius: 8,
                      onSelect: () => onPlayAll!(videos),
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                        decoration: BoxDecoration(
                          color: const Color(0xFF111827),
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(color: const Color(0xFF262635)),
                        ),
                        child: const Row(mainAxisSize: MainAxisSize.min, children: [
                          Icon(Icons.play_arrow, color: Colors.white, size: 20),
                          SizedBox(width: 6),
                          Text('Play all', style: TextStyle(color: Colors.white, fontSize: 17, fontWeight: FontWeight.w600)),
                        ]),
                      ),
                    ),
                  const SizedBox(width: 16),
                  Expanded(
                    child: Text(
                      '$title · ${videos.length} ${videos.length == 1 ? 'video' : 'videos'}',
                      style: const TextStyle(color: Colors.white, fontSize: 26, fontWeight: FontWeight.w700),
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              Expanded(
                child: ListView.separated(
                  itemCount: videos.length,
                  separatorBuilder: (_, __) => const SizedBox(height: 12),
                  itemBuilder: (context, index) {
                    final video = videos[index];
                    return Align(
                      alignment: Alignment.centerLeft,
                      child: _YoutubeCard(
                        video: video,
                        imageUrl: thumbUrl(video),
                        autofocus: index == 0,
                        width: 340,
                        onSelect: () => onSelect?.call(video),
                      ),
                    );
                  },
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
