import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/theme/mediarr_theme.dart';
import '../../core/widgets/netflix_scaffold.dart';
import '../../shared/models/search_result.dart';
import '../../shared/services/api_client.dart';
import '../../shared/widgets/confirm_dialog.dart';

/// Add-title flow (owner console #6, 2026-12-20; review #9).
///
/// The TV could only add a movie from a Similar row and could not add a series: the Search screen
/// only searched the local library. This screen searches the metadata providers (`GET /api/search`,
/// the same call Fix match uses), shows movies and series side by side, and adds the chosen one to
/// the library (`POST /api/media`, monitored, `searchNow: true`) after a Cancel-focused confirm.
///
/// Reached from the Search screen's "Add a title" pill.
class AddTitleScreen extends ConsumerStatefulWidget {
  const AddTitleScreen({super.key});

  @override
  ConsumerState<AddTitleScreen> createState() => _AddTitleScreenState();
}

class _AddTitleScreenState extends ConsumerState<AddTitleScreen> {
  final _queryController = TextEditingController();
  final _queryNode = FocusNode(debugLabel: 'AddTitle.query');
  final _searchNode = FocusNode(debugLabel: 'AddTitle.search');
  final _backNode = FocusNode(debugLabel: 'AddTitle.back');
  final _retryNode = FocusNode(debugLabel: 'AddTitle.retry');

  List<SearchResult> _results = const [];
  bool _loading = false;
  bool _searched = false;
  Object? _error;
  String? _busy;
  final Set<String> _added = <String>{};

  @override
  void dispose() {
    _queryController.dispose();
    _queryNode.dispose();
    _searchNode.dispose();
    _backNode.dispose();
    _retryNode.dispose();
    super.dispose();
  }

  String _keyOf(SearchResult result) =>
      '${result.isMovie ? 'movie' : 'series'}:${result.tmdbId}:${result.tvdbId}';

  String _friendly(Object error) {
    final text = error.toString();
    return text.length > 160 ? '${text.substring(0, 160)}…' : text;
  }

  void _snack(String message) {
    if (!mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    messenger.clearSnackBars();
    messenger.showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _runSearch() async {
    final term = _queryController.text.trim();
    if (term.isEmpty) {
      _snack('Type a title first');
      _queryNode.requestFocus();
      return;
    }
    setState(() {
      _loading = true;
      _searched = true;
      _error = null;
    });
    try {
      final results = await ref.read(apiClientProvider.notifier).search(term);
      if (!mounted) return;
      setState(() {
        _results = results;
        _loading = false;
      });
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _searchNode.requestFocus();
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

  Future<void> _confirmAdd(SearchResult result) async {
    if (_busy != null) return;
    final kind = result.isMovie ? 'movie' : 'series';
    final confirmed = await showTvConfirmDialog(
      context,
      title: 'Add “${result.title}” to the library?',
      message: result.isMovie
          ? 'Adds the movie as monitored. The engine searches for releases when indexers are configured.'
          : 'Adds the series as monitored and fetches its episode list in the background. Releases are searched when indexers are configured.',
      confirmLabel: 'Add',
    );
    if (!confirmed || !mounted) return;
    setState(() => _busy = _keyOf(result));
    try {
      final api = ref.read(apiClientProvider.notifier);
      if (result.isMovie) {
        await api.addMovie(
          tmdbId: result.tmdbId,
          title: result.title,
          year: result.year ?? 0,
          overview: result.overview,
          posterUrl: result.posterUrl,
        );
      } else {
        await api.addSeries(
          tvdbId: result.tvdbId,
          title: result.title,
          year: result.year ?? 0,
          overview: result.overview,
          posterUrl: result.posterUrl,
          tmdbId: result.tmdbId > 0 ? result.tmdbId : null,
        );
      }
      if (!mounted) return;
      setState(() => _added.add(_keyOf(result)));
      _snack('Added $kind: ${result.title}');
    } catch (error) {
      _snack('Could not add: ${_friendly(error)}');
    } finally {
      if (mounted) setState(() => _busy = null);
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
                    const Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Add a title',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: MediarrColors.textPrimary,
                              fontSize: 28,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          SizedBox(height: 2),
                          Text(
                            'Search movies & series, then add one to the library',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: MediarrColors.textSecondary,
                              fontSize: 16,
                            ),
                          ),
                        ],
                      ),
                    ),
                    // Keep the header clear of the shell's top-right clock.
                    const SizedBox(width: 120),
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
                          autofocus: true,
                          textInputAction: TextInputAction.search,
                          onSubmitted: (_) => _runSearch(),
                          style: const TextStyle(
                            color: MediarrColors.textPrimary,
                            fontSize: 20,
                          ),
                          decoration: InputDecoration(
                            hintText: 'Movie or series title',
                            hintStyle: const TextStyle(
                              color: MediarrColors.textMuted,
                              fontSize: 18,
                            ),
                            filled: true,
                            fillColor: MediarrColors.surfaceCard,
                            contentPadding: const EdgeInsets.symmetric(
                                horizontal: 16, vertical: 14),
                            border: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(10),
                              borderSide: const BorderSide(
                                  color: MediarrColors.borderSubtle),
                            ),
                            enabledBorder: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(10),
                              borderSide: const BorderSide(
                                  color: MediarrColors.borderSubtle),
                            ),
                            focusedBorder: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(10),
                              borderSide: const BorderSide(
                                  color: MediarrColors.accentPrimary, width: 2),
                            ),
                          ),
                        ),
                    ),
                    const SizedBox(width: 12),
                    FocusableAction(
                      focusNode: _searchNode,
                      variant: FocusableActionVariant.button,
                      borderRadius: 10,
                      onSelect: _loading ? null : _runSearch,
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 22, vertical: 15),
                        decoration: BoxDecoration(
                          color: MediarrColors.accentPrimary,
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            if (_loading) ...[
                              const SizedBox(
                                  width: 16,
                                  height: 16,
                                  child: CircularProgressIndicator(
                                      strokeWidth: 2, color: Colors.white)),
                              const SizedBox(width: 8),
                            ],
                            const Text(
                              'Search',
                              style: TextStyle(
                                color: Colors.white,
                                fontSize: 18,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              Expanded(child: _body()),
            ],
          ),
        ),
      ),
    );
  }

  Widget _body() {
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
              'Could not search the metadata providers',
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
              onSelect: _runSearch,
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
    if (!_searched) {
      return Padding(
        padding: const EdgeInsets.fromLTRB(24, 8, 24, 24),
        child: Text(
          'Type the name of a movie or series and press Search. Pick a result to add it to the '
          'library: it is added as monitored and the engine looks for releases when indexers are '
          'configured.',
          style: const TextStyle(
              color: MediarrColors.textSecondary, fontSize: 17, height: 1.35),
        ),
      );
    }
    if (_results.isEmpty) {
      return Padding(
        padding: const EdgeInsets.fromLTRB(24, 8, 24, 24),
        child: Text(
          'No titles found for “${_queryController.text.trim()}”. Check the spelling or try a '
          'shorter name.',
          style: const TextStyle(
              color: MediarrColors.textSecondary, fontSize: 17, height: 1.35),
        ),
      );
    }
    return ListView.builder(
      padding: const EdgeInsets.fromLTRB(24, 4, 24, 28),
      itemCount: _results.length,
      itemBuilder: (context, index) => _resultRow(_results[index]),
    );
  }

  Widget _resultRow(SearchResult result) {
    final key = _keyOf(result);
    final added = _added.contains(key);
    final busy = _busy == key;
    final meta = [
      if (result.year != null) '${result.year}',
      result.isMovie ? 'Movie' : 'Series',
    ].join(' · ');
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: FocusableAction(
        variant: FocusableActionVariant.button,
        borderRadius: 10,
        onSelect: () => _confirmAdd(result),
        child: Container(
          width: double.infinity,
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          decoration: BoxDecoration(
            color: MediarrColors.surfaceCard,
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: MediarrColors.borderSubtle),
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      result.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                          color: MediarrColors.textPrimary,
                          fontSize: 19,
                          fontWeight: FontWeight.w700),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      meta,
                      style: const TextStyle(
                          color: MediarrColors.textSecondary, fontSize: 14),
                    ),
                    if (result.overview != null &&
                        result.overview!.trim().isNotEmpty) ...[
                      const SizedBox(height: 4),
                      Text(
                        result.overview!.trim(),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                            color: MediarrColors.textMuted,
                            fontSize: 14,
                            height: 1.3),
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(width: 12),
              Padding(
                padding: const EdgeInsets.only(top: 2),
                child: Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                  decoration: BoxDecoration(
                    color: added
                        ? MediarrColors.surfaceElevated
                        : MediarrColors.accentPrimary,
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(
                        color: added
                            ? MediarrColors.borderSubtle
                            : MediarrColors.accentPrimary),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (busy) ...[
                        const SizedBox(
                            width: 14,
                            height: 14,
                            child: CircularProgressIndicator(strokeWidth: 2)),
                        const SizedBox(width: 6),
                      ],
                      Text(
                        added ? 'Added' : 'Add',
                        style: TextStyle(
                          color: added
                              ? MediarrColors.textSecondary
                              : Colors.white,
                          fontSize: 15,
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
      ),
    );
  }
}
