import 'dart:async';

import 'package:flutter/material.dart';

import '../../core/theme/mediarr_theme.dart';
import '../../core/widgets/netflix_scaffold.dart';
import '../../core/widgets/tv_context_menu.dart';
import '../../shared/models/youtube_video.dart';
import '../../shared/services/api_client.dart';
import '../../shared/widgets/confirm_dialog.dart';

/// YouTube management (owner console #6, 2026-12-20).
///
/// The engine already had subscriptions, the download queue and per-video file deletion, but the
/// TV could only watch: no surface called `POST /api/youtube/subscriptions` (add a channel),
/// `/:id/poll`, `DELETE /:id` (remove a source), `GET /api/youtube/queue/videos`,
/// `POST /videos/:id/retry|download`, `DELETE /videos/:id/file` or the new
/// `POST /videos/:id/watched`. This screen gives the owner the whole loop from the couch:
///
/// * QUEUE — failed rows (Retry) and pending rows (Download now);
/// * SOURCES — subscriptions with Poll now / Remove and an Add-subscription URL dialog;
/// * VIDEOS — the downloaded library (60 newest); Select opens Mark watched/unwatched and
///   Delete file (confirm, Cancel focused).
///
/// Reached from the YouTube screen's Manage pill and from View → Download queue.
class YoutubeManageScreen extends StatefulWidget {
  const YoutubeManageScreen({super.key, required this.api});

  final MediarrApiClient api;

  @override
  State<YoutubeManageScreen> createState() => _YoutubeManageScreenState();
}

class _YoutubeManageScreenState extends State<YoutubeManageScreen> {
  List<YoutubeSubscription> _subscriptions = const [];
  YoutubeQueueSummary? _queue;
  List<YoutubeQueueVideo> _failed = const [];
  List<YoutubeQueueVideo> _pending = const [];
  List<YoutubeVideo> _videos = const [];
  Object? _error;
  bool _loading = true;
  String? _busy;
  bool _firstNodeAssigned = false;

  final FocusNode _backNode = FocusNode(debugLabel: 'YTManage.back');
  final FocusNode _refreshNode = FocusNode(debugLabel: 'YTManage.refresh');
  final FocusNode _retryNode = FocusNode(debugLabel: 'YTManage.retry');
  final FocusNode _firstActionNode = FocusNode(debugLabel: 'YTManage.first');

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

  /// Attach the initial-focus node to the first actionable pill in build order.
  FocusNode? _takeFirst() {
    if (_firstNodeAssigned) return null;
    _firstNodeAssigned = true;
    return _firstActionNode;
  }

  Future<void> _load() async {
    if (_subscriptions.isEmpty && _videos.isEmpty) {
      setState(() {
        _loading = true;
        _error = null;
      });
    }
    try {
      final results = await Future.wait<Object?>([
        widget.api.getYoutubeSubscriptions(),
        widget.api.getYoutubeQueue(),
        widget.api.getYoutubeQueueVideos(status: 'FAILED'),
        widget.api.getYoutubeQueueVideos(status: 'PENDING'),
        widget.api.getYoutubeVideos(limit: 60),
      ]);
      if (!mounted) return;
      setState(() {
        _subscriptions = (results[0] as List).cast<YoutubeSubscription>();
        _queue = results[1] as YoutubeQueueSummary?;
        _failed = (results[2] as List).cast<YoutubeQueueVideo>();
        _pending = (results[3] as List).cast<YoutubeQueueVideo>();
        _videos = (results[4] as List).cast<YoutubeVideo>();
        _loading = false;
        _error = null;
        _firstNodeAssigned = false;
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

  Future<void> _run(String key, Future<void> Function() action, String done) async {
    if (_busy != null) return;
    setState(() => _busy = key);
    try {
      await action();
      if (!mounted) return;
      _snack(done);
      unawaited(_load());
    } catch (error) {
      if (!mounted) return;
      _snack('Failed: ${_friendly(error)}');
    } finally {
      if (mounted) setState(() => _busy = null);
    }
  }

  Future<void> _retry(YoutubeQueueVideo video) =>
      _run('retry:${video.id}', () => widget.api.retryYoutubeVideo(video.id),
          'Retry queued: ${video.title}');

  Future<void> _download(YoutubeQueueVideo video) =>
      _run('download:${video.id}', () => widget.api.downloadYoutubeVideo(video.id),
          'Download finished: ${video.title}');

  Future<void> _poll(YoutubeSubscription source) =>
      _run('poll:${source.id}', () => widget.api.pollYoutubeSubscription(source.id),
          'Polled: ${source.displayName}');

  Future<void> _remove(YoutubeSubscription source) async {
    if (_busy != null) return;
    final confirmed = await showTvConfirmDialog(
      context,
      title: 'Remove ${source.displayName}?',
      message:
          'The source and its queued rows are removed. Downloaded videos stay in the library.',
      confirmLabel: 'Remove',
    );
    if (!confirmed || !mounted) return;
    await _run('remove:${source.id}', () => widget.api.deleteYoutubeSubscription(source.id),
        'Removed: ${source.displayName}');
  }

  Future<void> _add() async {
    if (_busy != null) return;
    final url = await showDialog<String>(
      context: context,
      builder: (_) => const _AddSubscriptionDialog(),
    );
    if (url == null || url.isEmpty || !mounted) return;
    setState(() => _busy = 'add');
    try {
      await widget.api.addYoutubeSubscription(url);
      if (!mounted) return;
      _snack('Subscription added');
      unawaited(_load());
    } catch (error) {
      if (!mounted) return;
      _snack('Could not add the subscription: ${_friendly(error)}');
    } finally {
      if (mounted) setState(() => _busy = null);
    }
  }

  void _openVideoMenu(YoutubeVideo video) {
    showTvContextMenu(
      context,
      title: video.title,
      actions: [
        TvContextAction(
          label: video.isWatched ? 'Mark unwatched' : 'Mark watched',
          onSelected: () {
            WidgetsBinding.instance.addPostFrameCallback((_) {
              if (mounted) unawaited(_setWatched(video, !video.isWatched));
            });
          },
        ),
        TvContextAction(
          label: 'Delete file',
          onSelected: () {
            WidgetsBinding.instance.addPostFrameCallback((_) {
              if (mounted) unawaited(_deleteFile(video));
            });
          },
        ),
      ],
    );
  }

  Future<void> _setWatched(YoutubeVideo video, bool watched) =>
      _run('watch:${video.id}',
          () => widget.api.setYoutubeWatched(video.id, watched: watched),
          watched ? 'Marked watched: ${video.title}' : 'Marked unwatched: ${video.title}');

  Future<void> _deleteFile(YoutubeVideo video) async {
    if (_busy != null) return;
    final confirmed = await showTvConfirmDialog(
      context,
      title: 'Delete the downloaded file?',
      message:
          '“${video.title}” — the video file and its thumbnail are deleted and cannot be recovered. '
          'The queue row stays as a tombstone.',
      confirmLabel: 'Delete file',
    );
    if (!confirmed || !mounted) return;
    await _run('delete:${video.id}', () => widget.api.deleteYoutubeFile(video.id),
        'Deleted file: ${video.title}');
  }

  @override
  Widget build(BuildContext context) {
    final summary = _loading
        ? 'Loading…'
        : _error != null
            ? 'Could not load'
            : '${_subscriptions.length} ${_subscriptions.length == 1 ? 'source' : 'sources'} · '
                '${_failed.length} failed · ${_pending.length} queued · ${_videos.length} videos';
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
                            'YouTube management',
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
              'Could not load YouTube management',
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
    _firstNodeAssigned = false;
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(24, 4, 24, 32),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _sectionHeader('Queue'),
          _queueSection(),
          const SizedBox(height: 18),
          _sectionHeader('Sources'),
          _sourcesSection(),
          const SizedBox(height: 18),
          _sectionHeader('Videos'),
          _videosSection(),
        ],
      ),
    );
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

  Widget _pill(String label, {bool primary = false, bool busy = false, Color? color}) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
      decoration: BoxDecoration(
        color: primary ? MediarrColors.accentPrimary : MediarrColors.surfaceElevated,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(
            color: primary ? MediarrColors.accentPrimary : MediarrColors.borderSubtle),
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
              color: color ?? (primary ? Colors.white : MediarrColors.textPrimary),
              fontSize: 15,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }

  Widget _queueSection() {
    final queue = _queue;
    final rows = <Widget>[];
    for (final video in _failed) {
      final key = 'retry:${video.id}';
      rows.add(_queueRow(
        video,
        failed: true,
        actionLabel: 'Retry',
        busy: _busy == key,
        focusNode: _takeFirst(),
        onAction: () => _retry(video),
      ));
    }
    for (final video in _pending) {
      final key = 'download:${video.id}';
      rows.add(_queueRow(
        video,
        failed: false,
        actionLabel: 'Download now',
        busy: _busy == key,
        focusNode: _takeFirst(),
        onAction: () => _download(video),
      ));
    }
    return _card(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (queue != null)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Text(
                queue.summaryLine,
                style: const TextStyle(
                    color: MediarrColors.textSecondary, fontSize: 14),
              ),
            ),
          if (rows.isEmpty)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 4),
              child: Text(
                'Nothing to fix — no failed or pending downloads.',
                style: TextStyle(color: MediarrColors.textSecondary, fontSize: 16),
              ),
            )
          else
            ...rows,
        ],
      ),
    );
  }

  Widget _queueRow(
    YoutubeQueueVideo video, {
    required bool failed,
    required String actionLabel,
    required bool busy,
    required FocusNode? focusNode,
    required VoidCallback onAction,
  }) {
    final meta = failed
        ? 'failed ×${video.attempts}${video.error != null && video.error!.isNotEmpty ? ' · ${video.error}' : ''}'
        : 'queued${video.channel != null && video.channel!.isNotEmpty ? ' · ${video.channel}' : ''}';
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  video.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                      color: MediarrColors.textPrimary,
                      fontSize: 16,
                      fontWeight: FontWeight.w600),
                ),
                const SizedBox(height: 1),
                Text(
                  meta,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                      color: failed
                          ? MediarrColors.statusError
                          : MediarrColors.textSecondary,
                      fontSize: 13),
                ),
              ],
            ),
          ),
          const SizedBox(width: 10),
          FocusableAction(
            focusNode: focusNode,
            variant: FocusableActionVariant.button,
            borderRadius: 8,
            onSelect: busy ? null : onAction,
            child: _pill(actionLabel, busy: busy),
          ),
        ],
      ),
    );
  }

  Widget _sourcesSection() {
    final rows = <Widget>[];
    for (final source in _subscriptions) {
      final pollKey = 'poll:${source.id}';
      final removeKey = 'remove:${source.id}';
      final meta = '${source.kind.toLowerCase()} · ${source.url}'
          '${source.enabled ? '' : ' · disabled'}'
          '${source.lastError != null && source.lastError!.isNotEmpty ? ' · error: ${source.lastError}' : ''}';
      rows.add(
        Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      source.displayName,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                          color: MediarrColors.textPrimary,
                          fontSize: 16,
                          fontWeight: FontWeight.w600),
                    ),
                    const SizedBox(height: 1),
                    Text(
                      meta,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                          color: MediarrColors.textSecondary, fontSize: 13),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 10),
              FocusableAction(
                focusNode: _takeFirst(),
                variant: FocusableActionVariant.button,
                borderRadius: 8,
                onSelect: _busy == pollKey ? null : () => _poll(source),
                child: _pill('Poll now', busy: _busy == pollKey),
              ),
              const SizedBox(width: 8),
              FocusableAction(
                variant: FocusableActionVariant.button,
                borderRadius: 8,
                onSelect: _busy == removeKey ? null : () => _remove(source),
                child: _pill('Remove',
                    busy: _busy == removeKey, color: MediarrColors.statusError),
              ),
            ],
          ),
        ),
      );
    }
    return _card(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (rows.isEmpty)
            const Padding(
              padding: EdgeInsets.only(bottom: 8),
              child: Text(
                'No subscriptions — add a channel or playlist URL.',
                style: TextStyle(color: MediarrColors.textSecondary, fontSize: 16),
              ),
            )
          else
            ...rows,
          FocusableAction(
            focusNode: _takeFirst(),
            variant: FocusableActionVariant.button,
            borderRadius: 8,
            onSelect: _busy == 'add' ? null : _add,
            child: _pill('Add subscription', primary: true, busy: _busy == 'add'),
          ),
        ],
      ),
    );
  }

  Widget _videosSection() {
    if (_videos.isEmpty) {
      return _card(
        child: const Text(
          'No downloaded videos',
          style: TextStyle(color: MediarrColors.textSecondary, fontSize: 16),
        ),
      );
    }
    return Column(
      children: [
        for (final video in _videos)
          Padding(
            padding: const EdgeInsets.only(bottom: 6),
            child: FocusableAction(
              focusNode: _takeFirst(),
              variant: FocusableActionVariant.button,
              borderRadius: 8,
              onSelect: _busy != null ? null : () => _openVideoMenu(video),
              child: Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
                decoration: BoxDecoration(
                  color: MediarrColors.surfaceCard,
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: MediarrColors.borderSubtle),
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            video.title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                                color: MediarrColors.textPrimary,
                                fontSize: 15,
                                fontWeight: FontWeight.w600),
                          ),
                          const SizedBox(height: 1),
                          Text(
                            '${video.channelName}${video.isWatched ? ' · watched' : ''}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                                color: MediarrColors.textSecondary, fontSize: 13),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 8),
                    const Icon(Icons.tune,
                        color: MediarrColors.textSecondary, size: 18),
                  ],
                ),
              ),
            ),
          ),
      ],
    );
  }
}

/// URL dialog for adding a YouTube channel or playlist (owner console #6).
/// Returns the trimmed URL, or null when cancelled. A TextField takes the keyboard focus; Cancel is
/// still reachable with the D-pad and Back dismisses.
class _AddSubscriptionDialog extends StatefulWidget {
  const _AddSubscriptionDialog();

  @override
  State<_AddSubscriptionDialog> createState() => _AddSubscriptionDialogState();
}

class _AddSubscriptionDialogState extends State<_AddSubscriptionDialog> {
  final TextEditingController _controller = TextEditingController();
  final FocusNode _cancelNode = FocusNode(debugLabel: 'YTAdd.cancel');

  @override
  void dispose() {
    _controller.dispose();
    _cancelNode.dispose();
    super.dispose();
  }

  void _submit() {
    final value = _controller.text.trim();
    if (value.isEmpty) return;
    Navigator.of(context).pop(value);
  }

  @override
  Widget build(BuildContext context) {
    return FocusScope(
      child: FocusTraversalGroup(
        policy: OrderedTraversalPolicy(),
        child: AlertDialog(
          backgroundColor: MediarrColors.surfaceElevated,
          title: const Text(
            'Add YouTube subscription',
            style: TextStyle(color: MediarrColors.textPrimary),
          ),
          content: SizedBox(
            width: 680,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Paste a channel URL (@handle or UC…), a playlist URL, or just the @handle / UC id.',
                  style: TextStyle(
                      color: MediarrColors.textSecondary, fontSize: 15),
                ),
                const SizedBox(height: 14),
                TextField(
                  controller: _controller,
                  autofocus: true,
                  style: const TextStyle(
                      color: MediarrColors.textPrimary, fontSize: 18),
                  decoration: const InputDecoration(
                    hintText: 'https://www.youtube.com/@channel',
                    hintStyle: TextStyle(color: MediarrColors.textSecondary),
                    enabledBorder: OutlineInputBorder(
                      borderSide: BorderSide(color: MediarrColors.borderSubtle),
                    ),
                    focusedBorder: OutlineInputBorder(
                      borderSide: BorderSide(color: MediarrColors.accentPrimary),
                    ),
                  ),
                  onSubmitted: (_) => _submit(),
                ),
                const SizedBox(height: 16),
                Row(
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: [
                    FocusableAction(
                      focusNode: _cancelNode,
                      variant: FocusableActionVariant.button,
                      borderRadius: 8,
                      onSelect: () => Navigator.of(context).pop(),
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 20, vertical: 11),
                        decoration: BoxDecoration(
                          color: MediarrColors.surfaceCard,
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(color: MediarrColors.borderSubtle),
                        ),
                        child: const Text(
                          'Cancel',
                          style: TextStyle(
                              color: MediarrColors.textPrimary,
                              fontSize: 17,
                              fontWeight: FontWeight.w600),
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    FocusableAction(
                      variant: FocusableActionVariant.button,
                      borderRadius: 8,
                      onSelect: _submit,
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 20, vertical: 11),
                        decoration: BoxDecoration(
                          color: MediarrColors.accentPrimary,
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: const Text(
                          'Add',
                          style: TextStyle(
                              color: Colors.white,
                              fontSize: 17,
                              fontWeight: FontWeight.w700),
                        ),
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
  }
}
