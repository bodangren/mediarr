import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/theme/mediarr_theme.dart';
import '../../core/widgets/netflix_scaffold.dart';
import '../../shared/models/wanted_item.dart';
import '../../shared/services/api_client.dart';
import 'release_picker_screen.dart';

/// Wanted & missing (API review item #1, 2026-12-19).
///
/// The TV could not see what was missing or ask for it: `/api/media/wanted`,
/// `/api/media/:id/auto-search` and `/api/wanted/search-all` existed but no screen used them.
/// Select on a title opens the release picker; **Auto** lets the server search and grab; Search all
/// runs the background search for everything. Reached from Settings → Manage.
class WantedMissingScreen extends ConsumerStatefulWidget {
  const WantedMissingScreen({super.key});

  @override
  ConsumerState<WantedMissingScreen> createState() => _WantedMissingScreenState();
}

class _WantedMissingScreenState extends ConsumerState<WantedMissingScreen> {
  List<WantedItem>? _items;
  int _total = 0;
  Object? _error;
  bool _loading = true;
  bool _searchingAll = false;
  int? _autoBusyId;

  final FocusNode _backNode = FocusNode(debugLabel: 'Wanted.back');
  final FocusNode _firstRowNode = FocusNode(debugLabel: 'Wanted.first');
  final FocusNode _retryNode = FocusNode(debugLabel: 'Wanted.retry');
  final FocusNode _searchAllNode = FocusNode(debugLabel: 'Wanted.searchAll');

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  @override
  void dispose() {
    _backNode.dispose();
    _firstRowNode.dispose();
    _retryNode.dispose();
    _searchAllNode.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      // One request: the engine allows up to 10k rows and answers 1186 in ~1.3 s. Then list the
      // regular missing movies/episodes first and the S00 specials last.
      final wanted =
          await ref.read(apiClientProvider.notifier).getWanted(pageSize: 2000);
      if (!mounted) return;
      final regular = wanted.items.where((item) => !item.isSpecial).toList();
      final specials = wanted.items.where((item) => item.isSpecial).toList();
      final ordered = [...regular, ...specials];
      setState(() {
        _items = ordered;
        _total = wanted.totalCount;
        _loading = false;
      });
      if (ordered.isNotEmpty) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) _firstRowNode.requestFocus();
        });
      }
    } catch (error, stack) {
      if (!mounted) return;
      setState(() {
        _error = error;
        _loading = false;
      });
      unawaited(ref.read(errorReporterProvider).report(
            message: 'wanted list failed: $error',
            stack: stack.toString(),
            route: '/wanted-missing',
          ));
    }
  }

  Future<void> _openPicker(WantedItem item) async {
    final grabbed = await Navigator.of(context).push<bool>(
      MaterialPageRoute(
        builder: (_) => ReleasePickerScreen(
          subject: item.heading,
          query: item.isEpisode
              ? (item.seriesTitle?.isNotEmpty == true ? item.seriesTitle : item.title)
              : item.title,
          type: item.isEpisode
              ? MediarrApiClient.searchTypeTv
              : MediarrApiClient.searchTypeMovie,
          season: item.isEpisode ? item.seasonNumber : null,
          episode: item.isEpisode ? item.episodeNumber : null,
          year: item.isEpisode ? null : item.year,
        ),
      ),
    );
    if (!mounted) return;
    if (grabbed == true) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Sent to downloader')),
      );
    }
  }

  Future<void> _autoSearch(WantedItem item) async {
    if (_autoBusyId != null || _searchingAll) return;
    setState(() => _autoBusyId = item.id);
    final messenger = ScaffoldMessenger.of(context);
    messenger.showSnackBar(
      SnackBar(content: Text('Auto-searching ${item.heading}…')),
    );
    try {
      await ref
          .read(apiClientProvider.notifier)
          .autoSearchMedia(id: item.id, type: item.type);
      if (!mounted) return;
      // Replace the "Auto-searching…" notice immediately: a queued SnackBar would otherwise hide
      // the result behind the 4 s default duration.
      messenger.clearSnackBars();
      messenger.showSnackBar(
        SnackBar(content: Text('Auto search done for ${item.heading}')),
      );
    } catch (error, stack) {
      if (!mounted) return;
      unawaited(ref.read(errorReporterProvider).report(
            message: 'auto search failed: $error',
            stack: stack.toString(),
            route: '/wanted-missing',
            context: {'type': item.type, 'id': item.id},
          ));
      messenger.clearSnackBars();
      messenger.showSnackBar(
        SnackBar(content: Text(_autoSearchError(error))),
      );
    } finally {
      if (mounted) setState(() => _autoBusyId = null);
    }
  }

  static String _autoSearchError(Object error) {
    if (error is DioException) {
      final data = error.response?.data;
      final text = data is Map
          ? '${data['error'] ?? data}'
          : '$data';
      if (text.contains('NO_RELEASES')) return 'No releases found for that title';
    }
    return 'Auto search failed: $error';
  }

  Future<void> _searchAll() async {
    if (_searchingAll) return;
    setState(() => _searchingAll = true);
    final messenger = ScaffoldMessenger.of(context);
    try {
      await ref.read(apiClientProvider.notifier).searchAllWanted();
      if (!mounted) return;
      messenger.showSnackBar(
        const SnackBar(content: Text('Background search started for all wanted media')),
      );
    } catch (error, stack) {
      if (!mounted) return;
      unawaited(ref.read(errorReporterProvider).report(
            message: 'search-all wanted failed: $error',
            stack: stack.toString(),
            route: '/wanted-missing',
          ));
      messenger.showSnackBar(
        SnackBar(content: Text('Could not start the search: $error')),
      );
    } finally {
      if (mounted) setState(() => _searchingAll = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final items = _items ?? const <WantedItem>[];
    final movies = items.where((i) => i.isMovie).length;
    final episodes = items.where((i) => i.isEpisode && !i.isSpecial).length;
    final specials = items.where((i) => i.isSpecial).length;
    final total = _total > 0 ? _total : items.length;
    final summary = _loading
        ? 'Loading…'
        : _error != null
            ? 'Could not load the wanted list'
            : items.isEmpty
                ? 'Nothing is missing — the library is complete'
                : '$total missing${_total > items.length ? ' (${items.length} shown)' : ''} · '
                    '$movies ${movies == 1 ? 'movie' : 'movies'} · '
                    '$episodes ${episodes == 1 ? 'episode' : 'episodes'}'
                    '${specials > 0 ? ' · $specials specials last' : ''}';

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
                            'Wanted & missing',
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
                    _HeaderPill(
                      icon: Icons.refresh,
                      label: 'Refresh',
                      onPressed: _load,
                    ),
                    const SizedBox(width: 10),
                    _HeaderPill(
                      focusNode: _searchAllNode,
                      icon: Icons.manage_search,
                      label: _searchingAll ? 'Searching…' : 'Search all',
                      onPressed: _searchAll,
                    ),
                    // Keep the header actions clear of the shell's top-right clock.
                    const SizedBox(width: 120),
                  ],
                ),
              ),
              Expanded(child: _buildBody(items)),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildBody(List<WantedItem> items) {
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
            Text('Loading wanted list…',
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
              'Could not load the wanted list',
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
              onSelect: _load,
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
    if (items.isEmpty) {
      return const Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.task_alt, color: MediarrColors.statusSuccess, size: 56),
            SizedBox(height: 12),
            Text(
              'Nothing missing',
              style: TextStyle(
                color: MediarrColors.textPrimary,
                fontSize: 22,
                fontWeight: FontWeight.w600,
              ),
            ),
            SizedBox(height: 6),
            Text(
              'Every monitored movie and episode has a file.',
              style: TextStyle(color: MediarrColors.textSecondary, fontSize: 16),
            ),
          ],
        ),
      );
    }
    final firstSpecial =
        items.indexWhere((item) => item.isSpecial);
    final specialsHeaderIndex = firstSpecial > 0 ? firstSpecial : -1;
    final rowCount = items.length + (specialsHeaderIndex >= 0 ? 1 : 0);
    return ListView.separated(
      padding: const EdgeInsets.fromLTRB(24, 8, 24, 28),
      itemCount: rowCount,
      separatorBuilder: (_, __) => const SizedBox(height: 8),
      itemBuilder: (context, rawIndex) {
        var index = rawIndex;
        if (specialsHeaderIndex >= 0) {
          if (rawIndex == specialsHeaderIndex) {
            return const Padding(
              padding: EdgeInsets.only(top: 8, bottom: 2),
              child: Text(
                'SPECIAL EPISODES (S00) — rarely have releases',
                style: TextStyle(
                  color: MediarrColors.textSecondary,
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                  letterSpacing: 1.2,
                ),
              ),
            );
          }
          if (rawIndex > specialsHeaderIndex) index = rawIndex - 1;
        }
        final item = items[index];
        final busy = _autoBusyId == item.id;
        return Row(
          children: [
            Expanded(
              child: FocusableAction(
                focusNode: index == 0 ? _firstRowNode : null,
                variant: FocusableActionVariant.button,
                borderRadius: 10,
                onSelect: () => _openPicker(item),
                child: Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
                  decoration: BoxDecoration(
                    color: MediarrColors.surfaceCard,
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: MediarrColors.borderSubtle),
                  ),
                  child: Row(
                    children: [
                      Icon(
                        item.isEpisode ? Icons.tv : Icons.movie_outlined,
                        color: MediarrColors.textSecondary,
                        size: 26,
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              item.heading,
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
                              item.subline,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                color: MediarrColors.textSecondary,
                                fontSize: 15,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 10),
                      const Icon(Icons.search,
                          color: MediarrColors.textSecondary, size: 26),
                    ],
                  ),
                ),
              ),
            ),
            const SizedBox(width: 8),
            FocusableAction(
              variant: FocusableActionVariant.button,
              borderRadius: 8,
              onSelect: () => _autoSearch(item),
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                decoration: BoxDecoration(
                  color: MediarrColors.surfaceCard,
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: MediarrColors.borderSubtle),
                ),
                child: busy
                    ? const SizedBox(
                        width: 20,
                        height: 20,
                        child: CircularProgressIndicator(
                            strokeWidth: 3,
                            color: MediarrColors.accentPrimary),
                      )
                    : const Text(
                        'Auto',
                        style: TextStyle(
                          color: MediarrColors.textPrimary,
                          fontSize: 16,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
              ),
            ),
          ],
        );
      },
    );
  }
}

class _HeaderPill extends StatelessWidget {
  const _HeaderPill({
    required this.icon,
    required this.label,
    required this.onPressed,
    this.focusNode,
  });

  final IconData icon;
  final String label;
  final VoidCallback onPressed;
  final FocusNode? focusNode;

  @override
  Widget build(BuildContext context) {
    return FocusableAction(
      focusNode: focusNode,
      variant: FocusableActionVariant.button,
      borderRadius: 8,
      onSelect: onPressed,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        decoration: BoxDecoration(
          color: MediarrColors.surfaceCard,
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: MediarrColors.borderSubtle),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, color: MediarrColors.textPrimary, size: 22),
            const SizedBox(width: 6),
            Text(
              label,
              style: const TextStyle(
                color: MediarrColors.textPrimary,
                fontSize: 16,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
