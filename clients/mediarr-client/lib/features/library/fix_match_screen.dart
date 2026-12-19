import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/theme/mediarr_theme.dart';
import '../../core/widgets/netflix_scaffold.dart';
import '../../shared/models/search_result.dart';
import '../../shared/services/api_client.dart';

/// Whether the screen fixes a movie or a series match.
enum FixMatchKind { movie, series }

/// Fix match (owner console #4, 2026-12-19).
///
/// The owner's way out of a wrong metadata match: search TMDB/TVDB by title (prefilled with the
/// current title, editable with the on-screen keyboard), pick the right candidate, confirm, and
/// the server re-links the title (`POST /api/movies/:id/rematch` / `POST /api/series/:id/rematch`).
/// Pops with the matched title so the detail screen can refresh and confirm.
class FixMatchScreen extends ConsumerStatefulWidget {
  const FixMatchScreen({
    super.key,
    required this.kind,
    required this.id,
    required this.currentTitle,
    this.currentYear,
  });

  final FixMatchKind kind;
  final int id;
  final String currentTitle;

  /// Year of the current match, so only the real current entry is tagged "current title"
  /// (same-titled remakes like 12 Angry Men 1957/1997/2026 must not all be tagged).
  final int? currentYear;

  @override
  ConsumerState<FixMatchScreen> createState() => _FixMatchScreenState();
}

class _FixMatchScreenState extends ConsumerState<FixMatchScreen> {
  late final TextEditingController _queryController;
  final FocusNode _queryNode = FocusNode(debugLabel: 'FixMatch.query');
  final FocusNode _searchNode = FocusNode(debugLabel: 'FixMatch.search');
  final FocusNode _firstRowNode = FocusNode(debugLabel: 'FixMatch.first');
  final FocusNode _retryNode = FocusNode(debugLabel: 'FixMatch.retry');
  final FocusNode _backNode = FocusNode(debugLabel: 'FixMatch.back');

  List<SearchResult>? _results;
  Object? _error;
  bool _loading = true;
  String? _busyKey;

  @override
  void initState() {
    super.initState();
    _queryController = TextEditingController(text: widget.currentTitle);
    unawaited(_search(widget.currentTitle));
  }

  @override
  void dispose() {
    _queryController.dispose();
    _queryNode.dispose();
    _searchNode.dispose();
    _firstRowNode.dispose();
    _retryNode.dispose();
    _backNode.dispose();
    super.dispose();
  }

  bool _isCandidate(SearchResult result) {
    if (widget.kind == FixMatchKind.movie) {
      return result.isMovie && result.tmdbId > 0;
    }
    return result.isSeries && result.tvdbId > 0;
  }

  Future<void> _search(String rawQuery) async {
    final query = rawQuery.trim();
    if (query.isEmpty) return;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final raw = await ref.read(apiClientProvider.notifier).search(
            query,
            mediaType: widget.kind == FixMatchKind.movie ? 'MOVIE' : 'TV',
          );
      if (!mounted) return;
      final candidates = raw.where(_isCandidate).toList();
      setState(() {
        _results = candidates;
        _loading = false;
      });
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        if (candidates.isNotEmpty) {
          _firstRowNode.requestFocus();
        } else {
          _queryNode.requestFocus();
        }
      });
    } catch (error, stack) {
      if (!mounted) return;
      setState(() {
        _error = error;
        _loading = false;
      });
      unawaited(ref.read(errorReporterProvider).report(
            message: 'fix-match search failed: $error',
            stack: stack.toString(),
            route: '/fix-match',
            context: {'kind': widget.kind.name, 'query': query},
          ));
    }
  }

  Future<void> _confirmCandidate(SearchResult candidate) async {
    if (_busyKey != null) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (_) => _MatchDialog(
        candidate: candidate,
        isSeries: widget.kind == FixMatchKind.series,
        currentTitle: widget.currentTitle,
      ),
    );
    if (!mounted || confirmed != true) return;

    final key = '${candidate.tmdbId}-${candidate.tvdbId}';
    setState(() => _busyKey = key);
    final messenger = ScaffoldMessenger.of(context);
    try {
      final client = ref.read(apiClientProvider.notifier);
      if (widget.kind == FixMatchKind.movie) {
        await client.rematchMovie(widget.id, tmdbId: candidate.tmdbId);
      } else {
        await client.rematchSeries(widget.id, tvdbId: candidate.tvdbId);
      }
      if (!mounted) return;
      Navigator.of(context).pop(candidate.title);
    } catch (error, stack) {
      if (!mounted) return;
      setState(() => _busyKey = null);
      unawaited(ref.read(errorReporterProvider).report(
            message: 'fix-match apply failed: $error',
            stack: stack.toString(),
            route: '/fix-match',
            context: {
              'kind': widget.kind.name,
              'id': widget.id,
              'tmdbId': candidate.tmdbId,
              'tvdbId': candidate.tvdbId,
            },
          ));
      messenger.clearSnackBars();
      messenger.showSnackBar(
        SnackBar(content: Text('Could not match to ${candidate.title}: $error')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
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
                            'Fix match',
                            style: TextStyle(
                              color: MediarrColors.textPrimary,
                              fontSize: 28,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            'Currently matched to: ${widget.currentTitle}',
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
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(24, 4, 24, 8),
                child: Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: _queryController,
                        focusNode: _queryNode,
                        style: const TextStyle(
                            color: MediarrColors.textPrimary, fontSize: 18),
                        textInputAction: TextInputAction.search,
                        onSubmitted: (value) => unawaited(_search(value)),
                        decoration: const InputDecoration(
                          hintText: 'Search title on TMDB/TVDB',
                          hintStyle:
                              TextStyle(color: MediarrColors.textSecondary),
                          isDense: true,
                          contentPadding: EdgeInsets.symmetric(
                              horizontal: 14, vertical: 12),
                          enabledBorder: OutlineInputBorder(
                            borderSide:
                                BorderSide(color: MediarrColors.borderSubtle),
                          ),
                          focusedBorder: OutlineInputBorder(
                            borderSide:
                                BorderSide(color: MediarrColors.accentPrimary),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    FocusableAction(
                      focusNode: _searchNode,
                      variant: FocusableActionVariant.button,
                      borderRadius: 8,
                      onSelect: () => unawaited(_search(_queryController.text)),
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 18, vertical: 12),
                        decoration: BoxDecoration(
                          color: MediarrColors.accentPrimary,
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: const Text(
                          'Search',
                          style: TextStyle(
                            color: Colors.black,
                            fontSize: 17,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              Expanded(child: _buildBody()),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildBody() {
    if (_loading) {
      return const Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            SizedBox(
              width: 48,
              height: 48,
              child: CircularProgressIndicator(
                  strokeWidth: 4, color: MediarrColors.accentPrimary),
            ),
            SizedBox(height: 14),
            Text('Searching metadata…',
                style: TextStyle(color: MediarrColors.textSecondary, fontSize: 18)),
          ],
        ),
      );
    }
    if (_error != null) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.error_outline,
                color: MediarrColors.statusError, size: 56),
            const SizedBox(height: 12),
            const Text(
              'Metadata search failed',
              style: TextStyle(
                color: MediarrColors.textPrimary,
                fontSize: 22,
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(height: 6),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 48),
              child: Text(
                '$_error',
                maxLines: 3,
                overflow: TextOverflow.ellipsis,
                textAlign: TextAlign.center,
                style: const TextStyle(
                    color: MediarrColors.textSecondary, fontSize: 15),
              ),
            ),
            const SizedBox(height: 20),
            FocusableAction(
              focusNode: _retryNode,
              autofocus: true,
              variant: FocusableActionVariant.button,
              borderRadius: 8,
              onSelect: () => unawaited(_search(_queryController.text)),
              child: Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 28, vertical: 14),
                decoration: BoxDecoration(
                  color: MediarrColors.accentPrimary,
                  borderRadius: BorderRadius.circular(8),
                ),
                child: const Text(
                  'Retry',
                  style: TextStyle(
                    color: Colors.black,
                    fontSize: 18,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ),
          ],
        ),
      );
    }
    final candidates = _results ?? const <SearchResult>[];
    if (candidates.isEmpty) {
      return const Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.search_off,
                color: MediarrColors.textSecondary, size: 56),
            SizedBox(height: 12),
            Text(
              'No matches',
              style: TextStyle(
                color: MediarrColors.textPrimary,
                fontSize: 22,
                fontWeight: FontWeight.w600,
              ),
            ),
            SizedBox(height: 6),
            Text(
              'Edit the search title above and press Search.',
              style: TextStyle(color: MediarrColors.textSecondary, fontSize: 16),
            ),
          ],
        ),
      );
    }
    return ListView.separated(
      padding: const EdgeInsets.fromLTRB(24, 4, 24, 28),
      itemCount: candidates.length,
      separatorBuilder: (_, __) => const SizedBox(height: 8),
      itemBuilder: (context, index) {
        final candidate = candidates[index];
        final key = '${candidate.tmdbId}-${candidate.tvdbId}';
        final busy = _busyKey == key;
        final meta = <String>[
          if (candidate.year != null) '${candidate.year}',
          candidate.isMovie ? 'Movie' : 'TV',
          if (candidate.title == widget.currentTitle &&
              (widget.currentYear == null || candidate.year == widget.currentYear))
            'current title',
        ].join(' · ');
        return FocusableAction(
          focusNode: index == 0 ? _firstRowNode : null,
          variant: FocusableActionVariant.button,
          borderRadius: 10,
          onSelect: () => _confirmCandidate(candidate),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
            decoration: BoxDecoration(
              color: MediarrColors.surfaceCard,
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: MediarrColors.borderSubtle),
            ),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        candidate.title,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: MediarrColors.textPrimary,
                          fontSize: 19,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        meta,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: MediarrColors.textSecondary,
                          fontSize: 15,
                        ),
                      ),
                      if (candidate.overview != null &&
                          candidate.overview!.trim().isNotEmpty) ...[
                        const SizedBox(height: 4),
                        Text(
                          candidate.overview!.trim(),
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            color: MediarrColors.textSecondary,
                            fontSize: 14,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
                const SizedBox(width: 12),
                if (busy)
                  const SizedBox(
                    width: 22,
                    height: 22,
                    child: CircularProgressIndicator(
                        strokeWidth: 3, color: MediarrColors.accentPrimary),
                  )
                else
                  const Icon(Icons.link,
                      color: MediarrColors.accentPrimary, size: 28),
              ],
            ),
          ),
        );
      },
    );
  }
}

/// Confirm before replacing the match. Cancel holds focus; Back cancels.
class _MatchDialog extends StatefulWidget {
  const _MatchDialog({
    required this.candidate,
    required this.isSeries,
    required this.currentTitle,
  });

  final SearchResult candidate;
  final bool isSeries;
  final String currentTitle;

  @override
  State<_MatchDialog> createState() => _MatchDialogState();
}

class _MatchDialogState extends State<_MatchDialog> {
  final FocusNode _cancelNode = FocusNode(debugLabel: 'MatchDialog.cancel');

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _cancelNode.requestFocus();
    });
  }

  @override
  void dispose() {
    _cancelNode.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final candidate = widget.candidate;
    final id = candidate.isMovie ? 'TMDB ${candidate.tmdbId}' : 'TVDB ${candidate.tvdbId}';
    final note = widget.isSeries
        ? 'The episodes of the old match are removed, the new show\'s episodes are fetched and the folder is re-linked by SxxEyy. Your video files are not deleted.'
        : 'The movie keeps its files and path; only its identity and metadata change.';
    return FocusScope(
      child: FocusTraversalGroup(
        policy: OrderedTraversalPolicy(),
        child: AlertDialog(
          backgroundColor: MediarrColors.surfaceElevated,
          title: const Text(
            'Match to this title?',
            style: TextStyle(color: MediarrColors.textPrimary),
          ),
          content: SizedBox(
            width: 640,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  candidate.year != null
                      ? '${candidate.title} (${candidate.year})'
                      : candidate.title,
                  style: const TextStyle(
                    color: MediarrColors.textPrimary,
                    fontSize: 20,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  '$id · was: ${widget.currentTitle}',
                  style: const TextStyle(
                      color: MediarrColors.textSecondary, fontSize: 15),
                ),
                const SizedBox(height: 14),
                Text(
                  note,
                  style: const TextStyle(
                      color: MediarrColors.textSecondary, fontSize: 15),
                ),
                const SizedBox(height: 18),
                Row(
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: [
                    FocusableAction(
                      focusNode: _cancelNode,
                      autofocus: true,
                      variant: FocusableActionVariant.button,
                      borderRadius: 8,
                      onSelect: () => Navigator.of(context).pop(false),
                      child: _dialogPill('Cancel'),
                    ),
                    const SizedBox(width: 10),
                    FocusableAction(
                      variant: FocusableActionVariant.button,
                      borderRadius: 8,
                      onSelect: () => Navigator.of(context).pop(true),
                      child: _dialogPill('Match', primary: true),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _dialogPill(String label, {bool primary = false}) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 12),
      decoration: BoxDecoration(
        color: primary ? MediarrColors.accentPrimary : MediarrColors.surfaceCard,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(
          color: primary ? MediarrColors.accentPrimary : Colors.white24,
        ),
      ),
      child: Text(
        label,
        style: TextStyle(
          color: primary ? Colors.black : MediarrColors.textPrimary,
          fontSize: 18,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }
}
