import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:mediarr_client/shared/services/api_config.dart';

import '../../core/theme/mediarr_theme.dart';
import '../../core/widgets/netflix_scaffold.dart';
import '../models/subtitle_availability.dart';
import 'subtitle_badge.dart';

/// A poster card showing a media item's cover art with metadata overlay.
///
/// Wrapped in [FocusableAction] for Netflix-style D-pad focus zoom + ring.
class PosterCard extends StatelessWidget {
  const PosterCard({
    super.key,
    required this.title,
    this.posterUrl,
    this.year,
    this.quality,
    this.monitored = false,
    this.hasFile = false,
    this.onPressed,
    this.autofocus = false,
    this.onFocusChange,
    this.onContextMenu,
    this.watched = false,
    this.watchedCount,
    this.focusNode,
    this.subtitleAvailability,
  });

  final String title;
  final String? posterUrl;
  final int? year;
  final String? quality;

  /// Whether the quality label says anything. The API falls back to the
  /// quality profile name, whose default is the meaningless "Any".
  bool get _hasMeaningfulQuality {
    final value = quality?.trim();
    if (value == null || value.isEmpty) return false;
    return value.toLowerCase() != 'any' && value.toLowerCase() != 'unknown';
  }
  final bool monitored;
  final bool hasFile;
  final VoidCallback? onPressed;
  final bool autofocus;

  /// Reports focus entering or leaving this tile, so the host can drive the
  /// D-pad hop from the grid into the header (FR-4).
  final ValueChanged<bool>? onFocusChange;
  /// Remote Menu-key action for this poster (context menu).
  final VoidCallback? onContextMenu;

  /// Watched state for a movie poster: shows `Watched` in the footer (library
  /// tracking). The tick used to sit on the artwork, where it covered the
  /// poster's own title (UI review round 2, 2026-12-18).
  final bool watched;

  /// Watched episode count for a series poster: shown as `n watched` in the
  /// footer.
  final int? watchedCount;

  /// Optional focus node, so the host can restore focus to this tile after a
  /// detail route pops (library screens keep one node per item).
  final FocusNode? focusNode;

  /// Server-truth subtitle availability for the tile's badge (FR-5). Shown in
  /// the card footer; null hides it — several list payloads do not carry the
  /// field yet, and a guess would be worse than nothing.
  final SubtitleAvailability? subtitleAvailability;

  @override
  Widget build(BuildContext context) {
    return FocusableAction(
      focusNode: focusNode,
      onSelect: onPressed,
      onFocusChange: onFocusChange,
      onContextMenu: onContextMenu,
      autofocus: autofocus,
      borderRadius: 8,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(
            child: posterUrl != null
                ? CachedNetworkImage(
                    imageUrl: ApiConfig.image(posterUrl!),
                    fit: BoxFit.cover,
                    placeholder: (_, __) =>
                        PosterPlaceholder(title: title, loading: true),
                    errorWidget: (_, __, ___) =>
                        PosterPlaceholder(title: title),
                  )
                : PosterPlaceholder(title: title),
          ),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
            color: MediarrColors.surfaceElevated,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // Two lines, not one. At the TV viewport a single line
                // ellipsized real titles ("A Knight of th…", "Dexter: Orig…"),
                // which Kimi K3.1's 2026-11-17 review called out and which makes
                // two different shows indistinguishable in the grid. The tile is
                // a fixed 165x285 with a flexible artwork area, so the second
                // line costs the poster ~10 px and keeps the 6-column density
                // contract intact.
                Text(
                  title,
                  style: const TextStyle(
                    color: MediarrColors.textPrimary,
                    fontSize: 17,
                    height: 1.15,
                    fontWeight: FontWeight.w600,
                  ),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
                const SizedBox(height: 2),
                Row(
                  children: [
                    // FR-1: the tile is 165 logical px wide at the TV viewport.
                    // The year absorbs the slack through Expanded and the
                    // badge is capped, so a long quality profile name can
                    // never overflow the card.
                    // A series row carries no year (the API returns 0), and a
                    // movie's quality often falls back to the profile name
                    // "Any". Rendering either is noise that made the tile look
                    // broken (10-foot UX review 2026-11-07).
                    if (year != null && year! > 0)
                      Expanded(
                        child: Text(
                          '$year',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            color: MediarrColors.textMuted,
                            fontSize: 18,
                          ),
                        ),
                      )
                    else
                      const Spacer(),
                    if (_hasMeaningfulQuality)
                      ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 64),
                        child: _QualityBadge(quality: quality!),
                      ),
                    if (!hasFile && monitored) ...[
                      const SizedBox(width: 6),
                      const _MissingBadge(),
                    ],
                  ],
                ),
                const SizedBox(height: 2),
                // Status line in the footer: the subtitle pill and the watched
                // marker used to sit on the artwork and cover poster titles
                // ("中文" over 50 First Dates, "无字幕" over Adele and
                // Everything After; UI review round 2, 2026-12-18). A fixed
                // height keeps the artwork the same height on every card.
                SizedBox(
                  height: 18,
                  child: Row(
                    children: [
                      if (hasFile && subtitleAvailability != null)
                        SubtitleBadge(
                          availability: subtitleAvailability!,
                          compact: true,
                        ),
                      // The watched label takes whatever width the subtitle
                      // pill leaves and ellipsizes instead of overflowing a
                      // 129 px unfocused footer (the old layout gave it its
                      // intrinsic width).
                      if (watched || (watchedCount ?? 0) > 0) ...[
                        const SizedBox(width: 6),
                        Expanded(
                          child: Row(
                            mainAxisAlignment: MainAxisAlignment.end,
                            children: [
                              const Icon(
                                Icons.check,
                                size: 13,
                                color: Color(0xFF22C55E),
                              ),
                              const SizedBox(width: 2),
                              Flexible(
                                child: Text(
                                  watchedCount != null && watchedCount! > 0
                                      ? '$watchedCount watched'
                                      : 'Watched',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    color: Color(0xFF22C55E),
                                    fontSize: 12,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Tile artwork for a title with no poster.
///
/// A flat grey rectangle with a film icon made missing artwork look like a
/// loading failure (several tiles in the owner's library have no poster). The
/// placeholder now derives a stable dark gradient from the title and shows its
/// initial, so a posterless library still reads as a designed grid
/// (10-foot UX review 2026-11-07).
class PosterPlaceholder extends StatelessWidget {
  const PosterPlaceholder({super.key, required this.title, this.loading = false});
  final String title;

  /// While the poster image is still downloading: a quiet skeleton instead of
  /// the big title-initial tile, which read as "artwork missing" during the
  /// first seconds of a grid (UI review 2026-12-17).
  final bool loading;

  static const _palette = <(Color, Color)>[
    (Color(0xFF2A3A55), Color(0xFF141A24)),
    (Color(0xFF3A2A45), Color(0xFF1A141F)),
    (Color(0xFF243A38), Color(0xFF121D1C)),
    (Color(0xFF3E3324), Color(0xFF1E1912)),
    (Color(0xFF2C2F45), Color(0xFF15161F)),
  ];

  String get _initial {
    final trimmed = title.trim();
    if (trimmed.isEmpty) return '?';
    // Skip a leading article so "The Boys" reads as B, not T.
    final withoutArticle = trimmed.replaceFirst(
      RegExp(r'^(the|a|an)\s+', caseSensitive: false),
      '',
    );
    final source = withoutArticle.isEmpty ? trimmed : withoutArticle;
    return source.characters.first.toUpperCase();
  }

  int get _paletteIndex {
    var hash = 0;
    for (final unit in title.codeUnits) {
      hash = (hash * 31 + unit) & 0x7fffffff;
    }
    return hash % _palette.length;
  }

  @override
  Widget build(BuildContext context) {
    if (loading) {
      return const DecoratedBox(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [Color(0xFF1C2230), Color(0xFF12161E)],
          ),
        ),
        child: Center(
          child: Icon(Icons.movie_outlined, color: Colors.white12, size: 34),
        ),
      );
    }
    final colours = _palette[_paletteIndex];
    return DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [colours.$1, colours.$2],
        ),
      ),
      child: Center(
        child: Text(
          _initial,
          style: TextStyle(
            color: Colors.white.withValues(alpha: 0.30),
            fontSize: 56,
            fontWeight: FontWeight.w800,
          ),
        ),
      ),
    );
  }
}

class _QualityBadge extends StatelessWidget {
  const _QualityBadge({required this.quality});
  final String quality;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 1),
      decoration: BoxDecoration(
        color: MediarrColors.accentPrimary.withValues(alpha: 0.2),
        borderRadius: BorderRadius.circular(3),
        border: Border.all(
          color: MediarrColors.accentPrimary.withValues(alpha: 0.4),
        ),
      ),
      child: Text(
        quality,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: const TextStyle(
          color: MediarrColors.accentPrimary,
          fontSize: 12,
          fontWeight: FontWeight.bold,
        ),
      ),
    );
  }
}

/// Shown only when a monitored title has no file on disk.
///
/// The grid used to carry an unlabeled coloured dot per card (green = file,
/// orange = monitored, grey = unmonitored) next to a subtitle badge, a watched
/// count and a quality badge. Kimi K3.1's review of the TV screens (2026-11-17)
/// called it "three status signals with no legend". The dot is gone: the poster
/// itself implies a file, and the one state a viewer must know about now says so
/// in words.
class _MissingBadge extends StatelessWidget {
  const _MissingBadge();

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(
        color: const Color(0xCC7F1D1D),
        borderRadius: BorderRadius.circular(4),
      ),
      child: const Text(
        'Missing',
        style: TextStyle(
          color: Colors.white,
          fontSize: 12,
          fontWeight: FontWeight.w700,
        ),
      ),
    );
  }
}
