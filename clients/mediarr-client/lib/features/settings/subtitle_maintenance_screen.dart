import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/theme/mediarr_theme.dart';
import '../../core/widgets/netflix_scaffold.dart';
import '../../shared/models/subtitle_models.dart';
import '../../shared/models/tv_settings.dart';
import '../../shared/services/api_client.dart';
import '../../shared/widgets/confirm_dialog.dart';

enum SubtitleMaintenanceKind { movie, series }

/// Subtitle maintenance for one title (owner console #6, 2026-12-20).
///
/// The engine already had `DELETE /api/subtitles/:id`, `POST /api/subtitles/movie|series/:id/
/// scan|sync|match-sidecars` and the per-title variants inventory, but the TV called none of them:
/// the owner could search/download subtitles but could not remove a wrong one or rescan sidecars.
/// This screen gives the owner:
///
/// * PROVIDERS — the redacted provider status (configured / no key / unavailable) from
///   `GET /api/settings/subtitles` (never the keys);
/// * ACTIONS — Scan for subtitles (`.../scan`), Match sidecars (`.../match-sidecars {dryRun:false}`),
///   Sync subtitles (`.../sync`);
/// * FOUND SUBTITLES — movie: every video file's tracks with a **Delete** action (Cancel-focused
///   confirm -> `DELETE /api/subtitles/:id`); series: episodes missing subtitles.
///
/// Reached from a Movie/Series detail's Manage menu ("Subtitles…").
class SubtitleMaintenanceScreen extends ConsumerStatefulWidget {
  const SubtitleMaintenanceScreen({
    super.key,
    required this.kind,
    required this.id,
    required this.title,
  });

  final SubtitleMaintenanceKind kind;
  final int id;
  final String title;

  @override
  ConsumerState<SubtitleMaintenanceScreen> createState() =>
      _SubtitleMaintenanceScreenState();
}

class _SubtitleMaintenanceScreenState
    extends ConsumerState<SubtitleMaintenanceScreen> {
  SubtitleSettings? _settings;
  List<VariantInventory> _variants = const [];
  List<SeriesSubtitleEpisode> _episodes = const [];
  Object? _error;
  bool _loading = true;
  String? _busy;
  String? _lastScan;

  final FocusNode _backNode = FocusNode(debugLabel: 'SubMaint.back');
  final FocusNode _refreshNode = FocusNode(debugLabel: 'SubMaint.refresh');
  final FocusNode _retryNode = FocusNode(debugLabel: 'SubMaint.retry');
  final FocusNode _firstActionNode = FocusNode(debugLabel: 'SubMaint.first');

  bool get _isMovie => widget.kind == SubtitleMaintenanceKind.movie;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  @override
  void dispose() {
    _backNode.dispose();
    _refreshNode.dispose();
    _retryNode.dispose();
    _firstActionNode.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    if (_variants.isEmpty && _episodes.isEmpty) {
      setState(() {
        _loading = true;
        _error = null;
      });
    }
    try {
      final api = ref.read(apiClientProvider.notifier);
      final results = await Future.wait<Object?>([
        api.getSubtitleSettings(),
        if (_isMovie)
          api.getMovieSubtitles(widget.id)
        else
          api.getSeriesSubtitleInventory(widget.id),
      ]);
      if (!mounted) return;
      setState(() {
        _settings = results[0] as SubtitleSettings?;
        if (_isMovie) {
          _variants = (results[1] as List).cast<VariantInventory>();
          _episodes = const [];
        } else {
          _episodes = (results[1] as List).cast<SeriesSubtitleEpisode>();
          _variants = const [];
        }
        _loading = false;
        _error = null;
      });
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _firstActionNode.requestFocus();
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _error = error;
        _loading = false;
      });
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _retryNode.requestFocus();
      });
    }
  }

  void _snack(String message) {
    if (!mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    messenger.clearSnackBars();
    messenger.showSnackBar(SnackBar(content: Text(message)));
  }

  String _friendly(Object error) {
    final text = error.toString();
    return text.length > 160 ? '${text.substring(0, 160)}…' : text;
  }

  int _n(dynamic value) {
    if (value is num) return value.toInt();
    if (value is List) return value.length;
    return 0;
  }

  Future<void> _run(String key, Future<String> Function() action) async {
    if (_busy != null) return;
    setState(() => _busy = key);
    try {
      final message = await action();
      if (!mounted) return;
      _snack(message);
      unawaited(_load());
    } catch (error) {
      if (!mounted) return;
      _snack('Failed: ${_friendly(error)}');
    } finally {
      if (mounted) setState(() => _busy = null);
    }
  }

  Future<void> _scan() => _run('scan', () async {
        final api = ref.read(apiClientProvider.notifier);
        final result = _isMovie
            ? await api.scanMovieSubtitles(widget.id)
            : await api.scanSeriesSubtitles(widget.id);
        final found = _n(result['subtitlesFound']);
        final added = _n(result['newSubtitles']);
        final message = 'Scan finished: $found subtitle(s), $added new';
        if (mounted) setState(() => _lastScan = message);
        return message;
      });

  Future<void> _match() => _run('match', () async {
        final api = ref.read(apiClientProvider.notifier);
        final result = _isMovie
            ? await api.matchMovieSidecars(widget.id)
            : await api.matchSeriesSidecars(widget.id);
        return 'Sidecars matched: ${_n(result['matched'])} matched, '
            '${_n(result['unmatched'])} unmatched';
      });

  Future<void> _sync() => _run('sync', () async {
        final api = ref.read(apiClientProvider.notifier);
        final result = _isMovie
            ? await api.syncMovieSubtitles(widget.id)
            : await api.syncSeriesSubtitles(widget.id);
        final updated = _n(result['episodesUpdated']);
        return 'Sync finished: $updated file(s) scanned';
      });

  Future<void> _deleteTrack(SubtitleTrack track) async {
    if (_busy != null || track.id == null) return;
    final confirmed = await showTvConfirmDialog(
      context,
      title: 'Delete subtitle?',
      message:
          '“${track.displayLabel}” (${track.source}) — the subtitle track is removed from the library'
          '${track.source == 'embedded' ? '' : ' and its subtitle file is deleted'}; this cannot be undone.',
      confirmLabel: 'Delete subtitle',
    );
    if (!confirmed || !mounted) return;
    await _run('delete:${track.id}', () async {
      await ref.read(apiClientProvider.notifier).deleteSubtitleTrack(track.id!);
      return 'Deleted subtitle: ${track.displayLabel}';
    });
  }

  @override
  Widget build(BuildContext context) {
    final providers = _settings?.providers ?? const <SubtitleProviderStatus>[];
    final configured = providers.where((provider) => provider.configured).length;
    final summary = _loading
        ? 'Loading…'
        : _error != null
            ? 'Could not load'
            : _isMovie
                ? '${widget.title} · ${_variants.length} file(s)'
                : '${widget.title} · ${_episodes.length} episode(s)';
    return NetflixScaffold(
      child: Scaffold(
        backgroundColor: MediarrColors.surfaceBase,
        body: SafeArea(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(24, 16, 24, 8),
                child: Row(
                  children: [
                    FocusableAction(
                      focusNode: _backNode,
                      variant: FocusableActionVariant.button,
                      borderRadius: 8,
                      onSelect: () => Navigator.of(context).maybePop(),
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
                    const SizedBox(width: 16),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text(
                            'Subtitles',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: MediarrColors.textPrimary,
                              fontSize: 28,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            summary,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              color: MediarrColors.textSecondary,
                              fontSize: 16,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 12),
                    FocusableAction(
                      focusNode: _refreshNode,
                      variant: FocusableActionVariant.button,
                      borderRadius: 8,
                      onSelect: _load,
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 14, vertical: 10),
                        decoration: BoxDecoration(
                          color: MediarrColors.surfaceCard,
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(color: MediarrColors.borderSubtle),
                        ),
                        child: const Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(Icons.refresh,
                                color: MediarrColors.textPrimary, size: 22),
                            SizedBox(width: 6),
                            Text(
                              'Refresh',
                              style: TextStyle(
                                color: MediarrColors.textPrimary,
                                fontSize: 16,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                    // Keep the header actions clear of the shell's top-right clock.
                    const SizedBox(width: 120),
                  ],
                ),
              ),
              Expanded(child: _body(providers, configured)),
            ],
          ),
        ),
      ),
    );
  }

  Widget _body(List<SubtitleProviderStatus> providers, int configured) {
    if (_loading) {
      return const Center(child: CircularProgressIndicator());
    }
    if (_error != null) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.error_outline,
                color: MediarrColors.statusError, size: 48),
            const SizedBox(height: 12),
            const Text(
              'Could not load the subtitle inventory',
              style: TextStyle(
                  color: MediarrColors.textPrimary,
                  fontSize: 22,
                  fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 6),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 48),
              child: Text(
                '$_error',
                textAlign: TextAlign.center,
                style: const TextStyle(
                    color: MediarrColors.textSecondary, fontSize: 16),
              ),
            ),
            const SizedBox(height: 16),
            FocusableAction(
              focusNode: _retryNode,
              variant: FocusableActionVariant.button,
              borderRadius: 8,
              onSelect: _load,
              child: Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 22, vertical: 12),
                decoration: BoxDecoration(
                  color: MediarrColors.surfaceCard,
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: MediarrColors.borderSubtle),
                ),
                child: const Text(
                  'Retry',
                  style: TextStyle(
                      color: MediarrColors.textPrimary,
                      fontSize: 18,
                      fontWeight: FontWeight.w600),
                ),
              ),
            ),
          ],
        ),
      );
    }
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(24, 4, 24, 32),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _sectionHeader('Providers'),
          _card(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  providers.isEmpty
                      ? 'No provider status available'
                      : '$configured of ${providers.length} provider(s) configured'
                          '${configured == 0 ? ' — subtitle fetching is idle; set keys in Settings → Subtitles' : ''}',
                  style: const TextStyle(
                      color: MediarrColors.textPrimary,
                      fontSize: 16,
                      fontWeight: FontWeight.w600),
                ),
                const SizedBox(height: 8),
                for (final provider in providers)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 4),
                    child: Row(
                      children: [
                        Icon(
                          provider.configured
                              ? Icons.check_circle
                              : (provider.available
                                  ? Icons.key_off
                                  : Icons.block),
                          size: 16,
                          color: provider.configured
                              ? MediarrColors.statusSuccess
                              : (provider.available
                                  ? MediarrColors.statusWarning
                                  : MediarrColors.textMuted),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            provider.name,
                            style: const TextStyle(
                                color: MediarrColors.textSecondary,
                                fontSize: 15),
                          ),
                        ),
                        Text(
                          provider.configured
                              ? 'configured'
                              : (provider.available
                                  ? 'no key'
                                  : (provider.unavailableReason ?? 'unavailable')),
                          style: const TextStyle(
                              color: MediarrColors.textSecondary, fontSize: 13),
                        ),
                      ],
                    ),
                  ),
                const SizedBox(height: 6),
                const Text(
                  'Subtitles are fetched by the operator (zimuku) for requested titles; '
                  'the provider keys power the SPA automation.',
                  style: TextStyle(color: MediarrColors.textMuted, fontSize: 13),
                ),
              ],
            ),
          ),
          const SizedBox(height: 18),
          _sectionHeader('Actions'),
          _card(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Wrap(
                  spacing: 10,
                  runSpacing: 8,
                  children: [
                    FocusableAction(
                      focusNode: _firstActionNode,
                      variant: FocusableActionVariant.button,
                      borderRadius: 8,
                      onSelect: _busy == null ? _scan : null,
                      child: _pill('Scan for subtitles', primary: true, busy: _busy == 'scan'),
                    ),
                    FocusableAction(
                      variant: FocusableActionVariant.button,
                      borderRadius: 8,
                      onSelect: _busy == null ? _match : null,
                      child: _pill('Match sidecars', busy: _busy == 'match'),
                    ),
                    FocusableAction(
                      variant: FocusableActionVariant.button,
                      borderRadius: 8,
                      onSelect: _busy == null ? _sync : null,
                      child: _pill('Sync subtitles', busy: _busy == 'sync'),
                    ),
                  ],
                ),
                if (_lastScan != null) ...[
                  const SizedBox(height: 8),
                  Text(
                    _lastScan!,
                    style: const TextStyle(
                        color: MediarrColors.textSecondary, fontSize: 14),
                  ),
                ],
                const SizedBox(height: 8),
                const Text(
                  'Scan registers sidecar subtitle files on disk. Match sidecars copies sidecars that '
                  'were named for an older release. Sync re-checks the embedded subtitle tracks.',
                  style: TextStyle(color: MediarrColors.textMuted, fontSize: 13),
                ),
              ],
            ),
          ),
          const SizedBox(height: 18),
          _sectionHeader('Found subtitles'),
          _isMovie ? _movieSubtitles() : _seriesSubtitles(),
        ],
      ),
    );
  }

  Widget _movieSubtitles() {
    if (_variants.isEmpty) {
      return _card(
        child: const Text(
          'No subtitle tracks found for this movie.',
          style: TextStyle(color: MediarrColors.textSecondary, fontSize: 16),
        ),
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (final variant in _variants)
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: _card(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    _fileName(variant.path),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                        color: MediarrColors.textPrimary,
                        fontSize: 15,
                        fontWeight: FontWeight.w600),
                  ),
                  const SizedBox(height: 6),
                  if (variant.subtitleTracks.isEmpty)
                    const Text(
                      'No subtitle tracks',
                      style: TextStyle(
                          color: MediarrColors.textSecondary, fontSize: 14),
                    )
                  else
                    for (final track in variant.subtitleTracks)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 6),
                        child: Row(
                          children: [
                            Expanded(
                              child: Text(
                                '${track.displayLabel} · ${track.source}',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                    color: MediarrColors.textSecondary,
                                    fontSize: 15),
                              ),
                            ),
                            if (track.id != null) ...[
                              const SizedBox(width: 8),
                              FocusableAction(
                                variant: FocusableActionVariant.button,
                                borderRadius: 8,
                                onSelect: _busy == null
                                    ? () => _deleteTrack(track)
                                    : null,
                                child: _pill('Delete', destructive: true),
                              ),
                            ],
                          ],
                        ),
                      ),
                  if (variant.missingSubtitles.isNotEmpty) ...[
                    const SizedBox(height: 4),
                    Text(
                      'Missing: ${variant.missingSubtitles.map((missing) => missing.languageCode).join(', ')}',
                      style: const TextStyle(
                          color: MediarrColors.statusWarning, fontSize: 13),
                    ),
                  ],
                ],
              ),
            ),
          ),
      ],
    );
  }

  Widget _seriesSubtitles() {
    if (_episodes.isEmpty) {
      return _card(
        child: const Text(
          'No episodes found for this series.',
          style: TextStyle(color: MediarrColors.textSecondary, fontSize: 16),
        ),
      );
    }
    final missing = _episodes.where((episode) => episode.missingSubtitles.isNotEmpty).toList();
    final noTracks = _episodes.where((episode) => episode.subtitleTracks.isEmpty).length;
    final shown = missing.take(40).toList();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _card(
          child: Text(
            '${_episodes.length} episode(s) · $noTracks with no subtitle track · '
            '${missing.length} missing a wanted language',
            style: const TextStyle(
                color: MediarrColors.textPrimary,
                fontSize: 15,
                fontWeight: FontWeight.w600),
          ),
        ),
        const SizedBox(height: 8),
        if (missing.isEmpty)
          _card(
            child: const Text(
              'Every episode has its wanted subtitles.',
              style: TextStyle(color: MediarrColors.textSecondary, fontSize: 16),
            ),
          )
        else
          for (final episode in shown)
            Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: Container(
                width: double.infinity,
                padding:
                    const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
                decoration: BoxDecoration(
                  color: MediarrColors.surfaceCard,
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: MediarrColors.borderSubtle),
                ),
                child: Row(
                  children: [
                    Text(
                      'S${episode.seasonNumber.toString().padLeft(2, '0')}'
                      'E${episode.episodeNumber.toString().padLeft(2, '0')}',
                      style: const TextStyle(
                          color: MediarrColors.textPrimary,
                          fontSize: 15,
                          fontWeight: FontWeight.w600),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        'missing ${episode.missingSubtitles.map((missing) => missing.languageCode).join(', ')}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                            color: MediarrColors.statusWarning, fontSize: 14),
                      ),
                    ),
                  ],
                ),
              ),
            ),
        if (missing.length > shown.length)
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Text(
              '+ ${missing.length - shown.length} more episode(s) missing subtitles',
              style: const TextStyle(
                  color: MediarrColors.textSecondary, fontSize: 13),
            ),
          ),
        const SizedBox(height: 4),
        const Text(
          'Episode-level subtitle deletion is not exposed on the TV; use the movie screen or the SPA.',
          style: TextStyle(color: MediarrColors.textMuted, fontSize: 13),
        ),
      ],
    );
  }

  String _fileName(String path) {
    final value = path.trim();
    if (value.isEmpty) return '(unknown file)';
    final index = value.lastIndexOf('/');
    return index >= 0 ? value.substring(index + 1) : value;
  }

  Widget _sectionHeader(String title) {
    return Padding(
      padding: const EdgeInsets.only(top: 10, bottom: 8),
      child: Text(
        title.toUpperCase(),
        style: const TextStyle(
          color: MediarrColors.textSecondary,
          fontSize: 14,
          fontWeight: FontWeight.w700,
          letterSpacing: 1.2,
        ),
      ),
    );
  }

  Widget _card({required Widget child}) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      decoration: BoxDecoration(
        color: MediarrColors.surfaceCard,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: MediarrColors.borderSubtle),
      ),
      child: child,
    );
  }

  Widget _pill(String label,
      {bool primary = false, bool busy = false, bool destructive = false}) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
      decoration: BoxDecoration(
        color:
            primary ? MediarrColors.accentPrimary : MediarrColors.surfaceElevated,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(
            color: primary
                ? MediarrColors.accentPrimary
                : MediarrColors.borderSubtle),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (busy) ...[
            const SizedBox(
                width: 15, height: 15, child: CircularProgressIndicator(strokeWidth: 2)),
            const SizedBox(width: 8),
          ],
          Text(
            label,
            style: TextStyle(
              color: destructive
                  ? MediarrColors.statusError
                  : (primary ? Colors.white : MediarrColors.textPrimary),
              fontSize: 15,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }
}
