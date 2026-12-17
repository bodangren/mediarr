import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/theme/mediarr_theme.dart';
import '../../core/widgets/netflix_scaffold.dart';
import '../../shared/services/api_client.dart';
import '../../shared/services/api_config.dart';

/// Home "Next up" row — owner request 2026-11-22: partially watched series with the next episode up,
/// most recently watched first. Each card opens the series (Select), and the whole row is D-pad
/// scrollable like Continue Watching.
final nextUpProvider = FutureProvider<List<NextUpItem>>((ref) async {
  final client = ref.read(apiClientProvider.notifier);
  return client.getNextUp();
});

class NextUpSection extends StatelessWidget {
  const NextUpSection({
    super.key,
    required this.items,
    required this.isLoading,
    required this.onOpenSeries,
  });

  final List<NextUpItem> items;
  final bool isLoading;
  final void Function(NextUpItem item) onOpenSeries;

  @override
  Widget build(BuildContext context) {
    // Plain text while loading: a spinner here left a pending animation/timer in widget tests
    // that dispose the tree while the provider is still resolving (home_error_state_test).
    if (isLoading) {
      return const Padding(
        padding: EdgeInsets.fromLTRB(24, 0, 24, 12),
        child: Text(
          'Next up · loading…',
          style: TextStyle(
            color: MediarrColors.textSecondary,
            fontSize: 20,
            fontWeight: FontWeight.w600,
          ),
        ),
      );
    }

    // Hidden when nothing is in progress: the owner asked for a section of in-progress series,
    // and an empty box adds noise to the 10-foot screen.
    if (items.isEmpty) return const SizedBox.shrink();

    return Padding(
      padding: const EdgeInsets.fromLTRB(24, 0, 24, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'Next up',
            style: TextStyle(
              color: MediarrColors.textPrimary,
              fontSize: 24,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 8),
          LayoutBuilder(
            builder: (context, constraints) {
              const gap = 12.0;
              // 2026-12-17: seven slimmer cards (was six tall ones) and a
              // two-line title, so the row does not push Continue Watching
              // below the fold and long series names stay readable.
              final cardWidth = ((constraints.maxWidth - gap * 6) / 7).clamp(110.0, 220.0);
              final cardHeight = cardWidth * 1.5 + 102;
              return SizedBox(
                height: cardHeight,
                child: ListView.separated(
                  scrollDirection: Axis.horizontal,
                  itemCount: items.length,
                  separatorBuilder: (_, __) => const SizedBox(width: gap),
                  itemBuilder: (context, index) => SizedBox(
                    width: cardWidth,
                    child: _NextUpCard(item: items[index], onSelect: () => onOpenSeries(items[index])),
                  ),
                ),
              );
            },
          ),
        ],
      ),
    );
  }
}

/// Portrait poster card: `SxxEyy`, series title, watched count. Select opens the series.
class _NextUpCard extends StatelessWidget {
  const _NextUpCard({required this.item, required this.onSelect});

  final NextUpItem item;
  final VoidCallback onSelect;

  @override
  Widget build(BuildContext context) {
    final poster = item.posterUrl ?? item.backdropUrl;
    return FocusableAction(
      onSelect: onSelect,
      borderRadius: 12,
      focusPadding: 4,
      debugLabel: 'next-up ${item.seriesId}',
      child: Container(
        decoration: BoxDecoration(
          color: MediarrColors.surfaceCard,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: MediarrColors.borderSubtle),
        ),
        clipBehavior: Clip.antiAlias,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: poster == null
                  ? Container(color: MediarrColors.surfaceElevated)
                  : CachedNetworkImage(
                      imageUrl: ApiConfig.image(poster),
                      fit: BoxFit.cover,
                      width: double.infinity,
                      placeholder: (_, __) => Container(color: MediarrColors.surfaceElevated),
                      errorWidget: (_, __, ___) => Container(color: MediarrColors.surfaceElevated),
                    ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(10, 6, 10, 8),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    item.episodeLabel,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: MediarrColors.accentPrimary,
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  Text(
                    item.title,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: MediarrColors.textPrimary,
                      fontSize: 15,
                      height: 1.15,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    '${item.watchedCount}/${item.totalCount} watched',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: MediarrColors.textSecondary,
                      fontSize: 13,
                      fontWeight: FontWeight.w500,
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
}
