import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/theme/mediarr_theme.dart';
import '../../core/widgets/netflix_scaffold.dart';
import '../../shared/models/search_result.dart';
import '../../shared/services/api_client.dart';

/// TV release picker (API review item #1, 2026-12-19).
///
/// Before this the movie/series detail screens called `POST /api/releases/search` and threw the
/// results away, and `grabRelease` had no call site — the owner could not choose a release. One
/// Select on a row now grabs it (`POST /api/releases/grab`) and the route pops with `true` so the
/// caller can confirm.
class ReleasePickerScreen extends ConsumerStatefulWidget {
  const ReleasePickerScreen({
    super.key,
    required this.subject,
    this.query,
    this.type,
    this.season,
    this.episode,
    this.tmdbId,
    this.tvdbId,
    this.year,
  });

  /// What is being searched, e.g. `Alien: Earth (2025)` or `Breaking Bad · S02E01 · Title`.
  final String subject;

  /// Search parameters passed straight to `searchReleases` (same contract the detail screens used).
  final String? query;
  final String? type;
  final int? season;
  final int? episode;
  final int? tmdbId;
  final int? tvdbId;
  final int? year;

  @override
  ConsumerState<ReleasePickerScreen> createState() => _ReleasePickerScreenState();
}

class _ReleasePickerScreenState extends ConsumerState<ReleasePickerScreen> {
  List<Release>? _releases;
  Object? _error;
  bool _loading = true;
  String? _busyGuid;

  final FocusNode _backNode = FocusNode(debugLabel: 'ReleasePicker.back');
  final FocusNode _firstRowNode = FocusNode(debugLabel: 'ReleasePicker.first');
  final FocusNode _retryNode = FocusNode(debugLabel: 'ReleasePicker.retry');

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
    super.dispose();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final releases = await ref.read(apiClientProvider.notifier).searchReleases(
            query: widget.query,
            type: widget.type,
            season: widget.season,
            episode: widget.episode,
            tmdbId: widget.tmdbId,
            tvdbId: widget.tvdbId,
            year: widget.year,
          );
      if (!mounted) return;
      setState(() {
        _releases = releases;
        _loading = false;
      });
      if (releases.isNotEmpty) {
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
            message: 'release search failed: $error',
            stack: stack.toString(),
            route: '/releases',
            context: {
              'subject': widget.subject,
              'query': widget.query,
              'type': widget.type,
              'season': widget.season,
              'episode': widget.episode,
            },
          ));
    }
  }

  Future<void> _grab(Release release) async {
    if (_busyGuid != null) return;
    setState(() => _busyGuid = release.guid);
    try {
      await ref.read(apiClientProvider.notifier).grabRelease(
            guid: release.guid,
            indexerId: release.indexerId,
          );
      if (!mounted) return;
      Navigator.of(context).pop(true);
    } catch (error, stack) {
      if (!mounted) return;
      setState(() => _busyGuid = null);
      unawaited(ref.read(errorReporterProvider).report(
            message: 'release grab failed: $error',
            stack: stack.toString(),
            route: '/releases',
            context: {
              'subject': widget.subject,
              'guid': release.guid,
              'indexerId': release.indexerId,
            },
          ));
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Could not grab that release: $error')),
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
                  crossAxisAlignment: CrossAxisAlignment.start,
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
                            'Releases',
                            style: TextStyle(
                              color: MediarrColors.textPrimary,
                              fontSize: 28,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            widget.subject,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              color: MediarrColors.textSecondary,
                              fontSize: 18,
                            ),
                          ),
                        ],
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
            Text('Searching releases…',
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
              'Release search failed',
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
            _RetryButton(focusNode: _retryNode, onSelect: _load),
          ],
        ),
      );
    }
    final releases = _releases ?? const <Release>[];
    if (releases.isEmpty) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.search_off,
                color: MediarrColors.textSecondary, size: 56),
            const SizedBox(height: 12),
            const Text(
              'No releases found',
              style: TextStyle(
                color: MediarrColors.textPrimary,
                fontSize: 22,
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(height: 6),
            const Text(
              'Try again later, or check the indexers in Settings.',
              style:
                  TextStyle(color: MediarrColors.textSecondary, fontSize: 16),
            ),
            const SizedBox(height: 20),
            _RetryButton(focusNode: _retryNode, onSelect: _load),
          ],
        ),
      );
    }
    return ListView.separated(
      padding: const EdgeInsets.fromLTRB(24, 8, 24, 28),
      itemCount: releases.length,
      separatorBuilder: (_, __) => const SizedBox(height: 8),
      itemBuilder: (context, index) {
        final release = releases[index];
        final busy = _busyGuid == release.guid;
        return FocusableAction(
          focusNode: index == 0 ? _firstRowNode : null,
          variant: FocusableActionVariant.button,
          borderRadius: 10,
          onSelect: () => _grab(release),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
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
                        release.title,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: MediarrColors.textPrimary,
                          fontSize: 20,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        _metaLine(release),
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
                const SizedBox(width: 14),
                if (busy)
                  const SizedBox(
                    width: 22,
                    height: 22,
                    child: CircularProgressIndicator(
                        strokeWidth: 3, color: MediarrColors.accentPrimary),
                  )
                else
                  const Icon(Icons.download_rounded,
                      color: MediarrColors.accentPrimary, size: 28),
              ],
            ),
          ),
        );
      },
    );
  }

  static String _metaLine(Release release) {
    final parts = <String>[
      '${release.seeders} seeders',
      release.sizeFormatted,
      if (release.quality != null && release.quality!.isNotEmpty)
        release.quality!,
      if (release.indexerName != null && release.indexerName!.isNotEmpty)
        release.indexerName!,
      if (release.age != null) '${release.age}d old',
    ];
    return parts.join(' · ');
  }
}

class _RetryButton extends StatelessWidget {
  const _RetryButton({required this.focusNode, required this.onSelect});

  final FocusNode focusNode;
  final VoidCallback onSelect;

  @override
  Widget build(BuildContext context) {
    return FocusableAction(
      focusNode: focusNode,
      autofocus: true,
      variant: FocusableActionVariant.button,
      borderRadius: 8,
      onSelect: onSelect,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 28, vertical: 14),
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
    );
  }
}
