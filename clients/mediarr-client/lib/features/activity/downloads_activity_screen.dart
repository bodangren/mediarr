import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/theme/mediarr_theme.dart';
import '../../core/widgets/netflix_scaffold.dart';
import '../../shared/services/api_client.dart';
import '../../shared/widgets/delete_choice_dialog.dart';

/// Downloads & activity (API review item #2, 2026-12-19).
///
/// The engine already had torrents, pause/resume/remove and the activity log with failed-import
/// retry, but the TV had no screen for any of it: `/api/torrents`, `/api/activity` and
/// `/api/activity/:id/retry-import` had no call site. This screen shows the downloads with
/// progress/speed/ETA, lets the owner pause/resume and remove (with an explicit keep-vs-delete-files
/// confirmation — the server's own default is `deleteData=true`, so the TV always states its
/// choice), shows recent activity, and retries failed imports.
///
/// Reached from Settings → Manage.
class DownloadsActivityScreen extends ConsumerStatefulWidget {
  const DownloadsActivityScreen({super.key});

  @override
  ConsumerState<DownloadsActivityScreen> createState() =>
      _DownloadsActivityScreenState();
}

class _DownloadsActivityScreenState
    extends ConsumerState<DownloadsActivityScreen> {
  List<TorrentItem>? _torrents;
  List<ActivityEvent>? _activity;
  Object? _error;
  bool _loading = true;
  String? _busy;

  final FocusNode _backNode = FocusNode(debugLabel: 'Downloads.back');
  final FocusNode _firstActionNode = FocusNode(debugLabel: 'Downloads.first');
  final FocusNode _retryNode = FocusNode(debugLabel: 'Downloads.retry');

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  @override
  void dispose() {
    _backNode.dispose();
    _firstActionNode.dispose();
    _retryNode.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    if (_torrents == null && _activity == null) {
      setState(() {
        _loading = true;
        _error = null;
      });
    }
    try {
      final api = ref.read(apiClientProvider.notifier);
      final results = await Future.wait<Object>([
        api.getTorrents(),
        api.getActivity(pageSize: 25),
      ]);
      if (!mounted) return;
      setState(() {
        _torrents = (results[0] as List).cast<TorrentItem>();
        _activity = (results[1] as List).cast<ActivityEvent>();
        _loading = false;
        _error = null;
      });
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        _firstActionNode.requestFocus();
      });
    } catch (error, stack) {
      if (!mounted) return;
      setState(() {
        _error = error;
        _loading = false;
      });
      unawaited(ref.read(errorReporterProvider).report(
            message: 'downloads/activity load failed: $error',
            stack: stack.toString(),
            route: '/downloads-activity',
          ));
    }
  }

  Future<void> _toggleTorrent(TorrentItem torrent) async {
    if (_busy != null) return;
    final resume = torrent.isPaused;
    setState(() => _busy = torrent.infoHash);
    final messenger = ScaffoldMessenger.of(context);
    try {
      final api = ref.read(apiClientProvider.notifier);
      if (resume) {
        await api.resumeTorrent(torrent.infoHash);
      } else {
        await api.pauseTorrent(torrent.infoHash);
      }
      if (!mounted) return;
      messenger.clearSnackBars();
      messenger.showSnackBar(
        SnackBar(
          content: Text(
              '${resume ? 'Resumed' : 'Paused'} ${torrent.name}'),
        ),
      );
      await _load();
    } catch (error, stack) {
      if (!mounted) return;
      unawaited(ref.read(errorReporterProvider).report(
            message: 'torrent ${resume ? 'resume' : 'pause'} failed: $error',
            stack: stack.toString(),
            route: '/downloads-activity',
            context: {'infoHash': torrent.infoHash},
          ));
      messenger.clearSnackBars();
      messenger.showSnackBar(
        SnackBar(content: Text('Could not ${resume ? 'resume' : 'pause'}: $error')),
      );
    } finally {
      if (mounted) setState(() => _busy = null);
    }
  }

  Future<void> _removeTorrent(TorrentItem torrent) async {
    if (_busy != null) return;
    final choice = await showDeleteChoiceDialog(
      context,
      title: 'Remove download?',
      message: '${torrent.name}\n\n'
          'Keep files removes the download from the list and leaves the downloaded data on disk. '
          'Delete files also removes the downloaded data and cannot be undone.',
    );
    if (!mounted || choice == DeleteChoice.cancel) return;
    final deleteData = choice == DeleteChoice.deleteFiles;
    setState(() => _busy = torrent.infoHash);
    final messenger = ScaffoldMessenger.of(context);
    try {
      await ref
          .read(apiClientProvider.notifier)
          .removeTorrent(torrent.infoHash, deleteData: deleteData);
      if (!mounted) return;
      messenger.clearSnackBars();
      messenger.showSnackBar(
        SnackBar(
          content: Text(deleteData
              ? 'Removed ${torrent.name} and its files'
              : 'Removed ${torrent.name} (files kept)'),
        ),
      );
      await _load();
    } catch (error, stack) {
      if (!mounted) return;
      unawaited(ref.read(errorReporterProvider).report(
            message: 'torrent remove failed: $error',
            stack: stack.toString(),
            route: '/downloads-activity',
            context: {
              'infoHash': torrent.infoHash,
              'deleteData': deleteData,
            },
          ));
      messenger.clearSnackBars();
      messenger.showSnackBar(
        SnackBar(content: Text('Could not remove: $error')),
      );
    } finally {
      if (mounted) setState(() => _busy = null);
    }
  }

  Future<void> _retryImport(ActivityEvent event) async {
    if (_busy != null) return;
    setState(() => _busy = 'activity:${event.id}');
    final messenger = ScaffoldMessenger.of(context);
    try {
      await ref.read(apiClientProvider.notifier).retryImport(event.id);
      if (!mounted) return;
      messenger.clearSnackBars();
      messenger.showSnackBar(
        const SnackBar(content: Text('Import retry started')),
      );
      await _load();
    } catch (error, stack) {
      if (!mounted) return;
      unawaited(ref.read(errorReporterProvider).report(
            message: 'activity retry-import failed: $error',
            stack: stack.toString(),
            route: '/downloads-activity',
            context: {'activityId': event.id},
          ));
      messenger.clearSnackBars();
      messenger.showSnackBar(
        SnackBar(content: Text('Could not retry the import: $error')),
      );
    } finally {
      if (mounted) setState(() => _busy = null);
    }
  }

  @override
  Widget build(BuildContext context) {
    final torrents = _torrents ?? const <TorrentItem>[];
    final activity = _activity ?? const <ActivityEvent>[];
    final failedImports = activity
        .where((e) => e.eventType == 'IMPORT_FAILED' && !e.success)
        .length;
    final summary = _loading
        ? 'Loading…'
        : _error != null
            ? 'Could not load'
            : '${torrents.length} ${torrents.length == 1 ? 'download' : 'downloads'} · '
                '$failedImports failed ${failedImports == 1 ? 'import' : 'imports'}';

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
                            'Downloads & activity',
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
              Expanded(child: _buildBody(torrents, activity)),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildBody(List<TorrentItem> torrents, List<ActivityEvent> activity) {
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
            Text('Loading downloads…',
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
              'Could not load downloads',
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

    final firstTorrent = torrents.isNotEmpty ? torrents.first : null;
    ActivityEvent? firstFailed;
    for (final event in activity) {
      if (event.eventType == 'IMPORT_FAILED' && !event.success) {
        firstFailed = event;
        break;
      }
    }
    final firstActionIsTorrent = firstTorrent != null;
    final firstActionIsRetry = !firstActionIsTorrent && firstFailed != null;

    return ListView(
      padding: const EdgeInsets.fromLTRB(24, 8, 24, 28),
      children: [
        const _SectionHeader('DOWNLOADS'),
        if (torrents.isEmpty)
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 14),
            child: Text(
              'No active downloads',
              style: TextStyle(color: MediarrColors.textSecondary, fontSize: 18),
            ),
          )
        else
          for (final torrent in torrents) ...[
            _torrentRow(
              torrent,
              focusPause: firstActionIsTorrent && torrent.infoHash == firstTorrent.infoHash,
            ),
            const SizedBox(height: 8),
          ],
        const SizedBox(height: 14),
        const _SectionHeader('RECENT ACTIVITY'),
        if (activity.isEmpty)
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 14),
            child: Text(
              'No recent activity',
              style: TextStyle(color: MediarrColors.textSecondary, fontSize: 18),
            ),
          )
        else
          for (final event in activity) ...[
            _activityRow(
              event,
              focusRetry: firstActionIsRetry && event.id == firstFailed.id,
            ),
            const SizedBox(height: 6),
          ],
      ],
    );
  }

  Widget _torrentRow(TorrentItem torrent, {required bool focusPause}) {
    final pct = torrent.percent / 100;
    final status = torrent.isPaused
        ? 'Paused'
        : torrent.isSeeding
            ? 'Seeding'
            : torrent.isCompleted
                ? 'Completed'
                : torrent.status.toLowerCase() == 'queued'
                    ? 'Queued'
                    : 'Downloading';
    // The engine stores `size` 0 for some rows; show the downloaded bytes instead of "0 B".
    final sizeText = torrent.size > 0
        ? torrent.formattedSize
        : (torrent.downloaded != null && torrent.downloaded! > 0
            ? torrent.formattedDownloaded
            : 'size unknown');
    final meta = StringBuffer('$status · ${torrent.percent.round()}% · $sizeText');
    if (torrent.isDownloading) {
      meta.write(' · ${torrent.formattedSpeed}');
      if (torrent.eta != null && torrent.eta! > 0) {
        meta.write(' · ETA ${torrent.formattedEta}');
      }
    }
    final pauseBusy = _busy == torrent.infoHash;
    return Container(
      padding: const EdgeInsets.fromLTRB(18, 12, 12, 12),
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
                  torrent.displayName,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: MediarrColors.textPrimary,
                    fontSize: 19,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 8),
                ClipRRect(
                  borderRadius: BorderRadius.circular(3),
                  child: LinearProgressIndicator(
                    value: pct,
                    minHeight: 6,
                    color: torrent.isPaused
                        ? MediarrColors.textSecondary
                        : MediarrColors.accentPrimary,
                    backgroundColor: Colors.white12,
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  meta.toString(),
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
          const SizedBox(width: 12),
          if (pauseBusy)
            const Padding(
              padding: EdgeInsets.symmetric(horizontal: 18),
              child: SizedBox(
                width: 22,
                height: 22,
                child: CircularProgressIndicator(
                    strokeWidth: 3, color: MediarrColors.accentPrimary),
              ),
            )
          else
            FocusableAction(
              focusNode: focusPause ? _firstActionNode : null,
              variant: FocusableActionVariant.button,
              borderRadius: 8,
              onSelect: () => _toggleTorrent(torrent),
              child: _pill(torrent.isPaused ? 'Resume' : 'Pause'),
            ),
          const SizedBox(width: 8),
          FocusableAction(
            variant: FocusableActionVariant.button,
            borderRadius: 8,
            onSelect: () => _removeTorrent(torrent),
            child: _pill('Remove'),
          ),
        ],
      ),
    );
  }

  Widget _activityRow(ActivityEvent event, {required bool focusRetry}) {
    final isFailedImport =
        event.eventType == 'IMPORT_FAILED' && !event.success;
    final retryBusy = _busy == 'activity:${event.id}';
    final t = event.occurredAt.toLocal();
    final time =
        '${t.year}-${_two(t.month)}-${_two(t.day)} ${_two(t.hour)}:${_two(t.minute)}';
    final meta =
        '${event.eventType} · $time${event.success ? '' : ' · failed'}';
    return Container(
      padding: const EdgeInsets.fromLTRB(18, 10, 12, 10),
      decoration: BoxDecoration(
        color: MediarrColors.surfaceCard,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: MediarrColors.borderSubtle),
      ),
      child: Row(
        children: [
          Icon(
            event.success ? Icons.check_circle_outline : Icons.error_outline,
            color: event.success
                ? MediarrColors.textSecondary
                : MediarrColors.statusError,
            size: 24,
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  event.summary,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: MediarrColors.textPrimary,
                    fontSize: 17,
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
                    fontSize: 14,
                  ),
                ),
              ],
            ),
          ),
          if (isFailedImport) ...[
            const SizedBox(width: 10),
            if (retryBusy)
              const Padding(
                padding: EdgeInsets.symmetric(horizontal: 16),
                child: SizedBox(
                  width: 20,
                  height: 20,
                  child: CircularProgressIndicator(
                      strokeWidth: 3, color: MediarrColors.accentPrimary),
                ),
              )
            else
              FocusableAction(
                focusNode: focusRetry ? _firstActionNode : null,
                variant: FocusableActionVariant.button,
                borderRadius: 8,
                onSelect: () => _retryImport(event),
                child: _pill('Retry import'),
              ),
          ],
        ],
      ),
    );
  }

  Widget _pill(String label) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 11),
      decoration: BoxDecoration(
        color: MediarrColors.surfaceCard,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: MediarrColors.borderSubtle),
      ),
      child: Text(
        label,
        style: const TextStyle(
          color: MediarrColors.textPrimary,
          fontSize: 16,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }

  static String _two(int n) => n.toString().padLeft(2, '0');
}

class _SectionHeader extends StatelessWidget {
  const _SectionHeader(this.label);

  final String label;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Text(
        label,
        style: const TextStyle(
          color: MediarrColors.textSecondary,
          fontSize: 13,
          fontWeight: FontWeight.w700,
          letterSpacing: 1.2,
        ),
      ),
    );
  }
}
