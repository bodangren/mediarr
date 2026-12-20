import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/theme/mediarr_theme.dart';
import '../../core/widgets/netflix_scaffold.dart';
import '../../shared/models/music.dart';
import '../../shared/services/api_client.dart';

/// Music management (owner console #6, 2026-12-20).
///
/// The engine already had `POST /api/music/scan`, `POST /api/music/ingest`,
/// `GET /api/music/receipts` and `DELETE /api/music/tracks/:id`, but the TV's Music screen called
/// none of them: the owner could not rescan the library, add a song from YouTube, or find out why
/// an ingest failed. This screen gives the owner:
///
/// * LIBRARY — "Scan library" (`POST /api/music/scan {dryRun:false}` with a summary after it);
/// * ADD BY URL — a YouTube URL dialog -> `POST /api/music/ingest` (m4a + beets), with the receipt
///   outcome reported (filed / needs review / failed / duplicate);
/// * RECEIPTS — the recent ingest receipts + the summary counts.
///
/// The per-track "Delete track" action lives in the Music screen's track menu (that is where a
/// track is selected); it deletes the audio file and its library row after a Cancel-focused
/// confirmation.
///
/// Reached from the Music screen's Manage pill.
class MusicManageScreen extends ConsumerStatefulWidget {
  const MusicManageScreen({super.key});

  @override
  ConsumerState<MusicManageScreen> createState() => _MusicManageScreenState();
}

class _MusicManageScreenState extends ConsumerState<MusicManageScreen> {
  MusicReceiptsPage? _receipts;
  MusicScanResult? _scan;
  Object? _error;
  bool _loading = true;
  String? _busy;

  final FocusNode _backNode = FocusNode(debugLabel: 'MusicManage.back');
  final FocusNode _refreshNode = FocusNode(debugLabel: 'MusicManage.refresh');
  final FocusNode _retryNode = FocusNode(debugLabel: 'MusicManage.retry');
  final FocusNode _firstActionNode = FocusNode(debugLabel: 'MusicManage.first');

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
    if (_receipts == null) {
      setState(() {
        _loading = true;
        _error = null;
      });
    }
    try {
      final page = await ref.read(apiClientProvider.notifier).getMusicReceipts(limit: 30);
      if (!mounted) return;
      setState(() {
        _receipts = page ?? const MusicReceiptsPage(receipts: []);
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

  Future<void> _runScan() async {
    if (_busy != null) return;
    setState(() => _busy = 'scan');
    try {
      final result = await ref.read(apiClientProvider.notifier).scanMusicLibrary();
      if (!mounted) return;
      setState(() => _scan = result);
      _snack(
        result == null
            ? 'Scan finished'
            : 'Scan finished: ${result.scanned} files · ${result.artists} artists · '
                '${result.albums} albums · ${result.tracks} tracks',
      );
    } catch (error) {
      if (!mounted) return;
      _snack('Scan failed: ${_friendly(error)}');
    } finally {
      if (mounted) setState(() => _busy = null);
    }
  }

  Future<void> _addByUrl() async {
    if (_busy != null) return;
    final url = await showDialog<String>(
      context: context,
      builder: (_) => const _IngestUrlDialog(),
    );
    if (url == null || url.isEmpty || !mounted) return;
    setState(() => _busy = 'ingest');
    try {
      final outcome = await ref.read(apiClientProvider.notifier).ingestMusicUrl(url);
      if (!mounted) return;
      if (outcome == null) {
        _snack('Ingest finished');
      } else if (outcome.skipped != null && outcome.skipped!.isNotEmpty) {
        _snack('Already in the library (${outcome.skipped})');
      } else if (outcome.status == 'FILED') {
        _snack('Ingested and filed: ${outcome.videoId}');
      } else if (outcome.status == 'REVIEW') {
        _snack('Needs review: ${outcome.videoId}${outcome.reason != null ? ' — ${outcome.reason}' : ''}');
      } else if (outcome.ok) {
        _snack('Ingested: ${outcome.videoId}');
      } else {
        _snack('Could not ingest: ${outcome.reason ?? 'unknown error'}');
      }
      unawaited(_load());
    } catch (error) {
      if (!mounted) return;
      _snack('Could not add the song: ${_friendly(error)}');
    } finally {
      if (mounted) setState(() => _busy = null);
    }
  }

  @override
  Widget build(BuildContext context) {
    final page = _receipts;
    final summary = _loading
        ? 'Loading…'
        : _error != null
            ? 'Could not load'
            : '${page?.attempted ?? 0} attempted · ${page?.filed ?? 0} filed · '
                '${page?.review ?? 0} review · ${page?.failed ?? 0} failed';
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
                            'Music management',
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
              'Could not load music management',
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
    final receipts = _receipts?.receipts ?? const <MusicReceipt>[];
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(24, 4, 24, 32),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _sectionHeader('Library'),
          _card(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Scans /data/Music and adds any file the library does not know yet. '
                  'Existing tracks are updated in place. This is a quick scan; loudness is '
                  'measured by the scheduled pass.',
                  style: TextStyle(
                      color: MediarrColors.textSecondary, fontSize: 15),
                ),
                const SizedBox(height: 10),
                if (_scan != null) ...[
                  Text(
                    'Last scan: ${_scan!.scanned} files · ${_scan!.artists} artists · '
                    '${_scan!.albums} albums · ${_scan!.tracks} tracks'
                    '${_scan!.unreadable > 0 ? ' · ${_scan!.unreadable} unreadable' : ''}',
                    style: const TextStyle(
                        color: MediarrColors.textPrimary,
                        fontSize: 15,
                        fontWeight: FontWeight.w600),
                  ),
                  const SizedBox(height: 10),
                ],
                FocusableAction(
                  focusNode: _firstActionNode,
                  variant: FocusableActionVariant.button,
                  borderRadius: 8,
                  onSelect: _busy == 'scan' ? null : _runScan,
                  child: _pill('Scan library', primary: true, busy: _busy == 'scan'),
                ),
              ],
            ),
          ),
          const SizedBox(height: 18),
          _sectionHeader('Add by URL'),
          _card(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Downloads one YouTube video as m4a into the staging folder and lets beets tag '
                  'and file it. Duplicates are skipped.',
                  style: TextStyle(
                      color: MediarrColors.textSecondary, fontSize: 15),
                ),
                const SizedBox(height: 10),
                FocusableAction(
                  variant: FocusableActionVariant.button,
                  borderRadius: 8,
                  onSelect: _busy == 'ingest' ? null : _addByUrl,
                  child: _pill('Add by URL', busy: _busy == 'ingest'),
                ),
              ],
            ),
          ),
          const SizedBox(height: 18),
          _sectionHeader('Receipts'),
          _card(
            child: receipts.isEmpty
                ? const Text(
                    'No ingest receipts yet',
                    style: TextStyle(
                        color: MediarrColors.textSecondary, fontSize: 16),
                  )
                : Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      for (final receipt in receipts) ...[
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            _statusPill(receipt.status),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    receipt.videoId,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                        color: MediarrColors.textPrimary,
                                        fontSize: 15,
                                        fontWeight: FontWeight.w600),
                                  ),
                                  if (receipt.reason != null &&
                                      receipt.reason!.isNotEmpty)
                                    Text(
                                      receipt.reason!,
                                      maxLines: 2,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(
                                          color: MediarrColors.textSecondary,
                                          fontSize: 13),
                                    ),
                                ],
                              ),
                            ),
                            const SizedBox(width: 8),
                            Text(
                              _fmtDateTime(receipt.at),
                              style: const TextStyle(
                                  color: MediarrColors.textSecondary,
                                  fontSize: 13),
                            ),
                          ],
                        ),
                        const SizedBox(height: 8),
                      ],
                    ],
                  ),
          ),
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

  Widget _pill(String label, {bool primary = false, bool busy = false}) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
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
              color: primary ? Colors.white : MediarrColors.textPrimary,
              fontSize: 16,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }

  Widget _statusPill(String status) {
    final color = status == 'FILED'
        ? MediarrColors.statusSuccess
        : status == 'REVIEW'
            ? MediarrColors.statusWarning
            : status == 'FAILED'
                ? MediarrColors.statusError
                : MediarrColors.textMuted;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.16),
        borderRadius: BorderRadius.circular(5),
        border: Border.all(color: color.withValues(alpha: 0.5)),
      ),
      child: Text(
        status,
        style: TextStyle(color: color, fontSize: 12, fontWeight: FontWeight.w700),
      ),
    );
  }
}

String _fmtDateTime(String? iso) {
  final parsed = iso == null ? null : DateTime.tryParse(iso);
  if (parsed == null) return iso ?? '';
  final local = parsed.toLocal();
  String two(int n) => n.toString().padLeft(2, '0');
  return '${two(local.month)}-${two(local.day)} ${two(local.hour)}:${two(local.minute)}';
}

/// URL dialog for adding a song from YouTube (owner console #6).
/// Returns the trimmed URL, or null when cancelled.
class _IngestUrlDialog extends StatefulWidget {
  const _IngestUrlDialog();

  @override
  State<_IngestUrlDialog> createState() => _IngestUrlDialogState();
}

class _IngestUrlDialogState extends State<_IngestUrlDialog> {
  final TextEditingController _controller = TextEditingController();
  final FocusNode _cancelNode = FocusNode(debugLabel: 'MusicIngest.cancel');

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
            'Add song from YouTube',
            style: TextStyle(color: MediarrColors.textPrimary),
          ),
          content: SizedBox(
            width: 680,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Paste a YouTube video URL (or just its video id). It is downloaded as m4a and tagged with beets.',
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
                    hintText: 'https://www.youtube.com/watch?v=…',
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
                          'Ingest',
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
