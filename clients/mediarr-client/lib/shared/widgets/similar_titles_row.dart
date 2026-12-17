import 'dart:async';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/theme/mediarr_theme.dart';
import '../../core/widgets/netflix_scaffold.dart' show FocusableAction;
import '../../core/widgets/tv_context_menu.dart';
import '../services/api_config.dart';
import '../models/similar_title.dart';
import '../services/api_client.dart';

/// "More like this" row on the TV detail screens (owner request 2026-11-28: list TMDB similar
/// titles with availability and a request action). The TV is the only interface the owner uses, so
/// this is the surface that must work — the SPA grid is not a substitute.
class SimilarTitlesRow extends ConsumerStatefulWidget {
  const SimilarTitlesRow({
    super.key,
    required this.series,
    required this.id,
    required this.heading,
    this.onOpenLibraryTitle,
  });

  final bool series;
  final int id;
  final String heading;

  /// Called for titles already in the library; the detail screen pushes its own screen for them.
  final Future<void> Function(SimilarTitle title)? onOpenLibraryTitle;

  @override
  ConsumerState<SimilarTitlesRow> createState() => _SimilarTitlesRowState();
}

class _SimilarTitlesRowState extends ConsumerState<SimilarTitlesRow> {
  List<SimilarTitle> _items = const [];
  bool _loading = true;
  bool _failed = false;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  @override
  void didUpdateWidget(covariant SimilarTitlesRow oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.id != widget.id || oldWidget.series != widget.series) {
      unawaited(_load());
    }
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _failed = false;
    });
    try {
      final items = await ref
          .read(apiClientProvider.notifier)
          .getSimilarTitles(series: widget.series, id: widget.id);
      if (!mounted) return;
      setState(() {
        _items = items;
        _loading = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _failed = true;
        _loading = false;
      });
    }
  }

  void _openTile(SimilarTitle item) {
    if (item.inLibrary) {
      final open = widget.onOpenLibraryTitle;
      if (open != null) unawaited(open(item));
      return;
    }
    final canRequest = item.mediaType == 'MOVIE';
    showTvContextMenu(
      context,
      title: item.title,
      actions: [
        TvContextAction(
          label: canRequest ? 'Request movie' : 'Missing from the library',
          subtitle: canRequest ? 'Adds it to Wanted and searches now' : null,
          onSelected: () {
            if (canRequest) unawaited(_requestMovie(item));
          },
        ),
      ],
    );
  }

  Future<void> _requestMovie(SimilarTitle item) async {
    final messenger = ScaffoldMessenger.of(context);
    try {
      await ref.read(apiClientProvider.notifier).addMovie(
            tmdbId: item.tmdbId,
            title: item.title,
            year: item.year ?? 0,
            overview: item.overview,
            posterUrl: item.posterUrl,
            monitored: true,
            searchNow: true,
          );
      messenger.showSnackBar(
        SnackBar(content: Text('${item.title} requested')),
      );
    } catch (_) {
      messenger.showSnackBar(
        const SnackBar(content: Text('Request failed')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_failed || (!_loading && _items.isEmpty)) {
      return const SizedBox.shrink();
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 18, 16, 8),
          child: Text(
            widget.heading,
            style: const TextStyle(
              color: MediarrColors.textPrimary,
              fontSize: 22,
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
        SizedBox(
          height: 246,
          child: _loading
              ? const Center(
                  child: CircularProgressIndicator(
                    color: MediarrColors.accentPrimary,
                  ),
                )
              : ListView.separated(
                  scrollDirection: Axis.horizontal,
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  itemCount: _items.length,
                  separatorBuilder: (_, __) => const SizedBox(width: 12),
                  itemBuilder: (context, index) {
                    final item = _items[index];
                    return FocusableAction(
                      borderRadius: 8,
                      onSelect: () => _openTile(item),
                      child: SizedBox(
                        width: 150,
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Expanded(
                              child: Stack(
                                fit: StackFit.expand,
                                children: [
                                  ClipRRect(
                                    borderRadius: BorderRadius.circular(8),
                                    child: item.posterUrl != null
                                        ? CachedNetworkImage(
                                            imageUrl:
                                                ApiConfig.image(item.posterUrl!),
                                            fit: BoxFit.cover,
                                            placeholder: (_, __) => Container(
                                              color: MediarrColors.surfaceCard,
                                            ),
                                            errorWidget: (_, __, ___) =>
                                                Container(
                                              color: MediarrColors.surfaceCard,
                                            ),
                                          )
                                        : Container(
                                            color: MediarrColors.surfaceCard,
                                          ),
                                  ),
                                  Positioned(
                                    left: 6,
                                    top: 6,
                                    child: Container(
                                      padding: const EdgeInsets.symmetric(
                                          horizontal: 8, vertical: 3),
                                      decoration: BoxDecoration(
                                        color: item.inLibrary
                                            ? MediarrColors.statusSuccess
                                            : MediarrColors.statusError,
                                        borderRadius: BorderRadius.circular(999),
                                      ),
                                      child: Text(
                                        item.inLibrary ? 'In library' : 'Missing',
                                        style: const TextStyle(
                                          color: Colors.black,
                                          fontSize: 12,
                                          fontWeight: FontWeight.w700,
                                        ),
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            const SizedBox(height: 6),
                            Text(
                              item.title,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                color: MediarrColors.textPrimary,
                                fontSize: 16,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            Text(
                              item.inLibrary
                                  ? '${item.year ?? '—'}'
                                  : '${item.year ?? '—'} · Select to request',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                color: item.inLibrary
                                    ? MediarrColors.textMuted
                                    : MediarrColors.accentPrimary,
                                fontSize: 13,
                                fontWeight: item.inLibrary
                                    ? FontWeight.w400
                                    : FontWeight.w600,
                              ),
                            ),
                          ],
                        ),
                      ),
                    );
                  },
                ),
        ),
      ],
    );
  }
}
