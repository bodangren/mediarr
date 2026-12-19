import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/theme/mediarr_theme.dart';
import '../../core/widgets/netflix_scaffold.dart';
import '../../shared/models/system_panel.dart';
import '../../shared/services/api_client.dart';
import '../../shared/services/update_service.dart';
import '../../shared/widgets/confirm_dialog.dart';
import 'log_viewer_screen.dart';

/// System panel (owner console #5, 2026-12-19).
///
/// Storage for every root (Movies, TV, Adult, Music, YouTube, downloads), the database and the
/// backups; engine health and version; the scheduler's jobs with an on-demand "Run now";
/// the backup list with "Create backup"; and the engine log viewer. Reached from Settings → Manage.
class SystemScreen extends ConsumerStatefulWidget {
  const SystemScreen({super.key});

  @override
  ConsumerState<SystemScreen> createState() => _SystemScreenState();
}

class _SystemScreenState extends ConsumerState<SystemScreen> {
  SystemPanelStatus? _status;
  SystemStorageSummary? _storage;
  List<SchedulerJobInfo> _jobs = const [];
  List<TaskHistoryEntry> _history = const [];
  List<BackupFileInfo> _backups = const [];
  List<LogFileInfo> _logFiles = const [];
  Object? _error;
  bool _loading = true;
  String? _busy;

  final FocusNode _backNode = FocusNode(debugLabel: 'System.back');
  final FocusNode _refreshNode = FocusNode(debugLabel: 'System.refresh');
  final FocusNode _retryNode = FocusNode(debugLabel: 'System.retry');
  final FocusNode _storageCardNode = FocusNode(debugLabel: 'System.storage');
  final FocusNode _firstActionNode = FocusNode(debugLabel: 'System.first');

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
    _storageCardNode.dispose();
    _firstActionNode.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    if (_status == null && _storage == null) {
      setState(() {
        _loading = true;
        _error = null;
      });
    }
    try {
      final api = ref.read(apiClientProvider.notifier);
      final results = await Future.wait<Object?>([
        api.getSystemPanelStatus(),
        api.getSystemStorage(),
        api.getSchedulerJobs(),
        api.getTaskHistory(pageSize: 6),
        api.getBackups(),
        api.getLogFiles(),
      ]);
      if (!mounted) return;
      setState(() {
        _status = results[0] as SystemPanelStatus?;
        _storage = results[1] as SystemStorageSummary?;
        _jobs = (results[2] as List).cast<SchedulerJobInfo>();
        _history = (results[3] as List).cast<TaskHistoryEntry>();
        _backups = (results[4] as List).cast<BackupFileInfo>();
        _logFiles = (results[5] as List).cast<LogFileInfo>();
        _loading = false;
        _error = null;
      });
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        // Focus the storage card first: it is the top of the page, so the screen opens showing
        // the roots instead of jumping down to the first job row (which hid STORAGE off-screen).
        _storageCardNode.requestFocus();
      });
    } catch (error, stack) {
      if (!mounted) return;
      setState(() {
        _error = error;
        _loading = false;
      });
      unawaited(ref.read(errorReporterProvider).report(
            message: 'system panel load failed: $error',
            stack: stack.toString(),
            route: '/system',
          ));
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _retryNode.requestFocus();
      });
    }
  }

  Future<void> _runJob(SchedulerJobInfo job) async {
    if (_busy != null) return;
    final confirmed = await showTvConfirmDialog(
      context,
      title: 'Run ${job.taskName} now?',
      message:
          'Starts the scheduled task immediately. It runs in the background and can take a while.',
      confirmLabel: 'Run',
    );
    if (!confirmed || !mounted) return;
    setState(() => _busy = 'job:${job.taskName}');
    final messenger = ScaffoldMessenger.of(context);
    try {
      await ref.read(apiClientProvider.notifier).triggerSchedulerJob(job.taskName);
      if (!mounted) return;
      messenger.clearSnackBars();
      messenger.showSnackBar(
        SnackBar(content: Text('Run requested: ${job.taskName}')),
      );
      unawaited(_load());
    } catch (error, stack) {
      if (!mounted) return;
      unawaited(ref.read(errorReporterProvider).report(
            message: 'scheduler trigger failed: $error',
            stack: stack.toString(),
            route: '/system',
            context: {'task': job.taskName},
          ));
      messenger.clearSnackBars();
      messenger.showSnackBar(
        SnackBar(content: Text('Could not start ${job.taskName}: $error')),
      );
    } finally {
      if (mounted) setState(() => _busy = null);
    }
  }

  Future<void> _createBackup() async {
    if (_busy != null) return;
    final confirmed = await showTvConfirmDialog(
      context,
      title: 'Create a backup now?',
      message:
          'Writes a fresh copy of the database to the backups folder (about 88 MB). The existing backups are kept.',
      confirmLabel: 'Create',
    );
    if (!confirmed || !mounted) return;
    setState(() => _busy = 'backup');
    final messenger = ScaffoldMessenger.of(context);
    try {
      final created = await ref.read(apiClientProvider.notifier).createBackup();
      if (!mounted) return;
      messenger.clearSnackBars();
      messenger.showSnackBar(
        SnackBar(content: Text('Backup created: ${created?.name ?? 'done'}')),
      );
      unawaited(_load());
    } catch (error, stack) {
      if (!mounted) return;
      unawaited(ref.read(errorReporterProvider).report(
            message: 'backup create failed: $error',
            stack: stack.toString(),
            route: '/system',
          ));
      messenger.clearSnackBars();
      messenger.showSnackBar(
        SnackBar(content: Text('Could not create the backup: $error')),
      );
    } finally {
      if (mounted) setState(() => _busy = null);
    }
  }

  @override
  Widget build(BuildContext context) {
    final storage = _storage;
    final summary = _loading
        ? 'Loading…'
        : _error != null
            ? 'Could not load'
            : '${storage?.roots.length ?? 0} roots · ${_jobs.length} scheduled '
                '${_jobs.length == 1 ? 'job' : 'jobs'} · ${_backups.length} '
                '${_backups.length == 1 ? 'backup' : 'backups'}';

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
                            'System',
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
              'Could not load the system panel',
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
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(24, 4, 24, 32),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _sectionHeader('Storage'),
          _focusableCard(_storageCardNode, _storageCard()),
          const SizedBox(height: 18),
          _sectionHeader('System'),
          _focusableCard(null, _systemCard()),
          if (_history.isNotEmpty) ...[
            const SizedBox(height: 18),
            _sectionHeader('Recent tasks'),
            _focusableCard(null, _historyCard()),
          ],
          const SizedBox(height: 18),
          _sectionHeader('Backups'),
          _backupsCard(),
          const SizedBox(height: 18),
          _sectionHeader('Logs'),
          _logsCard(),
          const SizedBox(height: 18),
          _sectionHeader('Scheduled jobs'),
          _jobsList(),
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

  /// Read-only cards are focusable so the remote can move through them (as the user).
  Widget _focusableCard(FocusNode? node, Widget card) {
    return FocusableAction(
      focusNode: node,
      variant: FocusableActionVariant.button,
      borderRadius: 10,
      onSelect: _load,
      child: card,
    );
  }

  Widget _card({required Widget child}) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
      decoration: BoxDecoration(
        color: MediarrColors.surfaceCard,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: MediarrColors.borderSubtle),
      ),
      child: child,
    );
  }

  Widget _storageCard() {
    final storage = _storage;
    if (storage == null) {
      return _card(
        child: const Text('No storage information',
            style: TextStyle(color: MediarrColors.textSecondary, fontSize: 17)),
      );
    }
    return _card(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (final root in storage.roots) ...[
            _storageRow(root),
            const SizedBox(height: 10),
          ],
          const Divider(color: MediarrColors.borderSubtle, height: 18),
          _valueRow(
            'Database',
            storage.dbSizeBytes == null
                ? '—'
                : '${_bytes(storage.dbSizeBytes)} · ${storage.dbPath ?? ''}',
          ),
          const SizedBox(height: 8),
          _valueRow(
            'Backups',
            '${storage.backupsCount} files · ${_bytes(storage.backupsSizeBytes)}'
                '${storage.backupsDir != null ? ' · ${storage.backupsDir}' : ''}',
          ),
        ],
      ),
    );
  }

  Widget _storageRow(StorageRootInfo root) {
    final pct = root.usedPercent ?? 0;
    final color = pct >= 95
        ? MediarrColors.statusError
        : pct >= 85
            ? MediarrColors.statusWarning
            : MediarrColors.accentPrimary;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    root.label,
                    style: const TextStyle(
                        color: MediarrColors.textPrimary,
                        fontSize: 18,
                        fontWeight: FontWeight.w700),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    root.path,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                        color: MediarrColors.textMuted, fontSize: 13),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 12),
            Text(
              root.exists
                  ? '${_bytes(root.free)} free · $pct% used of ${_bytes(root.total)}'
                  : 'not found',
              style: const TextStyle(
                  color: MediarrColors.textSecondary, fontSize: 15),
            ),
          ],
        ),
        if (root.exists) ...[
          const SizedBox(height: 6),
          ClipRRect(
            borderRadius: BorderRadius.circular(3),
            child: SizedBox(
              height: 6,
              width: double.infinity,
              child: Stack(
                children: [
                  Container(color: MediarrColors.borderSubtle),
                  FractionallySizedBox(
                    widthFactor: (pct.clamp(0, 100)) / 100.0,
                    alignment: Alignment.centerLeft,
                    child: Container(color: color),
                  ),
                ],
              ),
            ),
          ),
        ],
      ],
    );
  }

  Widget _systemCard() {
    final status = _status;
    final health = status?.health;
    final version = status?.version;
    final overall = health?.overall ?? 'unknown';
    final overallColor = overall == 'ok'
        ? MediarrColors.statusSuccess
        : overall == 'warning'
            ? MediarrColors.statusWarning
            : overall == 'error'
                ? MediarrColors.statusError
                : MediarrColors.textMuted;
    final appLabel = kClientVersionName == 'dev'
        ? 'build ${clientVersionCode()}'
        : '$kClientVersionName (build ${clientVersionCode()})';
    return _card(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 12,
                height: 12,
                decoration:
                    BoxDecoration(color: overallColor, shape: BoxShape.circle),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  overall == 'ok'
                      ? 'All systems OK'
                      : overall == 'unknown'
                          ? 'Health unknown'
                          : 'Health: $overall',
                  style: const TextStyle(
                      color: MediarrColors.textPrimary,
                      fontSize: 19,
                      fontWeight: FontWeight.w700),
                ),
              ),
            ],
          ),
          for (final check in health?.checks ?? const <SystemHealthCheck>[]) ...[
            const SizedBox(height: 8),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(
                  check.status == 'ok'
                      ? Icons.check_circle
                      : check.status == 'error'
                          ? Icons.error
                          : Icons.warning_amber_rounded,
                  size: 18,
                  color: check.status == 'ok'
                      ? MediarrColors.statusSuccess
                      : check.status == 'error'
                          ? MediarrColors.statusError
                          : MediarrColors.statusWarning,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    '${check.source}: ${check.message}',
                    style: const TextStyle(
                        color: MediarrColors.textSecondary, fontSize: 15),
                  ),
                ),
              ],
            ),
          ],
          const Divider(color: MediarrColors.borderSubtle, height: 20),
          _valueRow(
            'Engine',
            '${version?.version ?? '—'}'
                '${version?.branch != null && version!.branch!.isNotEmpty ? ' · ${version.branch}' : ''}'
                '${version?.commit != null && version!.commit != 'unknown' && version.commit!.isNotEmpty ? ' · ${version.commit}' : ''}',
          ),
          const SizedBox(height: 6),
          _valueRow('Uptime', _uptime(version?.uptimeSeconds ?? 0)),
          const SizedBox(height: 6),
          _valueRow('App', appLabel),
        ],
      ),
    );
  }

  Widget _historyCard() {
    return _card(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (final entry in _history.take(6)) ...[
            Row(
              children: [
                Icon(
                  entry.status == 'success'
                      ? Icons.check_circle
                      : Icons.error,
                  size: 16,
                  color: entry.status == 'success'
                      ? MediarrColors.statusSuccess
                      : MediarrColors.statusError,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    entry.taskName,
                    style: const TextStyle(
                        color: MediarrColors.textPrimary, fontSize: 15),
                  ),
                ),
                Text(
                  '${_fmtDateTime(entry.started)}'
                  '${entry.durationMs != null ? ' · ${_duration(entry.durationMs)}' : ''}',
                  style: const TextStyle(
                      color: MediarrColors.textSecondary, fontSize: 14),
                ),
              ],
            ),
            const SizedBox(height: 6),
          ],
        ],
      ),
    );
  }

  Widget _jobsList() {
    if (_jobs.isEmpty) {
      return _card(
        child: const Text('No scheduled jobs',
            style: TextStyle(color: MediarrColors.textSecondary, fontSize: 17)),
      );
    }
    var firstEnabled = true;
    final rows = <Widget>[];
    for (final job in _jobs) {
      final isFirst = job.enabled && firstEnabled;
      if (isFirst) firstEnabled = false;
      final dotColor = !job.enabled
          ? MediarrColors.textMuted
          : job.status == 'error' || job.status == 'failed'
              ? MediarrColors.statusError
              : MediarrColors.statusSuccess;
      final meta = job.enabled
          ? 'next ${_fmtWhen(job.nextRunAt)}'
              '${job.lastRunAt != null ? ' · last ${_fmtTime(job.lastRunAt)} (${_duration(job.lastDurationMs)})' : ''}'
          : 'disabled · ${job.cronExpression}';
      final child = Row(
        children: [
          Container(
            width: 9,
            height: 9,
            decoration: BoxDecoration(color: dotColor, shape: BoxShape.circle),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  job.taskName,
                  style: TextStyle(
                    color: job.enabled
                        ? MediarrColors.textPrimary
                        : MediarrColors.textMuted,
                    fontSize: 16,
                    fontWeight: FontWeight.w600,
                  ),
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
          if (job.enabled) ...[
            const SizedBox(width: 10),
            _busy == 'job:${job.taskName}'
                ? const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(strokeWidth: 2))
                : const Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(Icons.play_arrow,
                          color: MediarrColors.textSecondary, size: 18),
                      SizedBox(width: 2),
                      Text(
                        'Run now',
                        style: TextStyle(
                            color: MediarrColors.textSecondary,
                            fontSize: 13,
                            fontWeight: FontWeight.w600),
                      ),
                    ],
                  ),
          ],
        ],
      );
      rows.add(
        Padding(
          padding: const EdgeInsets.only(bottom: 6),
          child: job.enabled
              ? FocusableAction(
                  focusNode: isFirst ? _firstActionNode : null,
                  variant: FocusableActionVariant.button,
                  borderRadius: 8,
                  onSelect: () => _runJob(job),
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                        horizontal: 14, vertical: 9),
                    decoration: BoxDecoration(
                      color: MediarrColors.surfaceCard,
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(color: MediarrColors.borderSubtle),
                    ),
                    child: child,
                  ),
                )
              : Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
                  decoration: BoxDecoration(
                    color: MediarrColors.surfaceCard,
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: MediarrColors.borderSubtle),
                  ),
                  child: child,
                ),
        ),
      );
    }
    return Column(children: rows);
  }

  Widget _backupsCard() {
    final backups = [..._backups]
      ..sort((a, b) => b.created.compareTo(a.created));
    final recent = backups.take(6).toList();
    return _card(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (recent.isEmpty)
            const Text('No backups yet',
                style:
                    TextStyle(color: MediarrColors.textSecondary, fontSize: 17))
          else
            for (final backup in recent) ...[
              Row(
                children: [
                  const Icon(Icons.archive_outlined,
                      color: MediarrColors.textSecondary, size: 18),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      _fmtDateTime(backup.created),
                      style: const TextStyle(
                          color: MediarrColors.textPrimary, fontSize: 15),
                    ),
                  ),
                  Text(
                    '${backup.type ?? 'backup'} · ${_bytes(backup.sizeBytes)}',
                    style: const TextStyle(
                        color: MediarrColors.textSecondary, fontSize: 14),
                  ),
                ],
              ),
              const SizedBox(height: 6),
            ],
          const SizedBox(height: 8),
          FocusableAction(
            variant: FocusableActionVariant.button,
            borderRadius: 8,
            onSelect: _createBackup,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 10),
              decoration: BoxDecoration(
                color: MediarrColors.surfaceElevated,
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: MediarrColors.borderSubtle),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (_busy == 'backup') ...[
                    const SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(strokeWidth: 2)),
                    const SizedBox(width: 8),
                  ] else ...[
                    const Icon(Icons.backup_outlined,
                        color: MediarrColors.textPrimary, size: 18),
                    const SizedBox(width: 8),
                  ],
                  const Text(
                    'Create backup',
                    style: TextStyle(
                        color: MediarrColors.textPrimary,
                        fontSize: 16,
                        fontWeight: FontWeight.w600),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _logsCard() {
    if (_logFiles.isEmpty) {
      return _card(
        child: const Text('No log files',
            style: TextStyle(color: MediarrColors.textSecondary, fontSize: 17)),
      );
    }
    return Column(
      children: [
        for (final file in _logFiles)
          Padding(
            padding: const EdgeInsets.only(bottom: 6),
            child: FocusableAction(
              variant: FocusableActionVariant.button,
              borderRadius: 8,
              onSelect: () => Navigator.of(context).push(
                MaterialPageRoute(
                  builder: (_) => LogViewerScreen(filename: file.filename),
                ),
              ),
              child: Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                decoration: BoxDecoration(
                  color: MediarrColors.surfaceCard,
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: MediarrColors.borderSubtle),
                ),
                child: Row(
                  children: [
                    const Icon(Icons.description_outlined,
                        color: MediarrColors.textSecondary, size: 20),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        file.filename,
                        style: const TextStyle(
                            color: MediarrColors.textPrimary,
                            fontSize: 16,
                            fontWeight: FontWeight.w600),
                      ),
                    ),
                    Text(
                      '${_bytes(file.sizeBytes)}'
                      '${file.lastModified != null ? ' · ${_fmtTime(file.lastModified)}' : ''}',
                      style: const TextStyle(
                          color: MediarrColors.textSecondary, fontSize: 14),
                    ),
                    const SizedBox(width: 6),
                    const Icon(Icons.chevron_right,
                        color: MediarrColors.textSecondary, size: 22),
                  ],
                ),
              ),
            ),
          ),
      ],
    );
  }

  Widget _valueRow(String label, String value) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          width: 110,
          child: Text(
            label,
            style: const TextStyle(
                color: MediarrColors.textSecondary, fontSize: 16),
          ),
        ),
        Expanded(
          child: Text(
            value,
            textAlign: TextAlign.right,
            style: const TextStyle(
                color: MediarrColors.textPrimary,
                fontSize: 16,
                fontWeight: FontWeight.w600),
          ),
        ),
      ],
    );
  }
}

String _bytes(int? value) {
  if (value == null) return '—';
  final bytes = value.toDouble();
  if (bytes >= 1e12) return '${(bytes / 1e12).toStringAsFixed(2)} TB';
  if (bytes >= 1e9) return '${(bytes / 1e9).toStringAsFixed(1)} GB';
  if (bytes >= 1e6) return '${(bytes / 1e6).toStringAsFixed(0)} MB';
  if (bytes >= 1e3) return '${(bytes / 1e3).toStringAsFixed(0)} KB';
  return '$value B';
}

String _uptime(int seconds) {
  if (seconds <= 0) return '—';
  final days = seconds ~/ 86400;
  final hours = (seconds % 86400) ~/ 3600;
  final minutes = (seconds % 3600) ~/ 60;
  if (days > 0) return '${days}d ${hours}h';
  if (hours > 0) return '${hours}h ${minutes}m';
  return '${minutes}m';
}

String _duration(int? ms) {
  if (ms == null) return '—';
  if (ms < 1000) return '$ms ms';
  if (ms < 60000) return '${(ms / 1000).toStringAsFixed(1)} s';
  return '${ms ~/ 60000}m ${(ms % 60000) ~/ 1000}s';
}

String _fmtTime(String? iso) {
  final parsed = iso == null ? null : DateTime.tryParse(iso);
  if (parsed == null) return '—';
  final local = parsed.toLocal();
  String two(int n) => n.toString().padLeft(2, '0');
  return '${two(local.hour)}:${two(local.minute)}';
}

String _fmtDateTime(String? iso) {
  final parsed = iso == null ? null : DateTime.tryParse(iso);
  if (parsed == null) return iso ?? '—';
  final local = parsed.toLocal();
  String two(int n) => n.toString().padLeft(2, '0');
  return '${two(local.month)}-${two(local.day)} ${two(local.hour)}:${two(local.minute)}';
}

String _fmtWhen(String? iso) {
  final parsed = iso == null ? null : DateTime.tryParse(iso);
  if (parsed == null) return '—';
  final now = DateTime.now();
  final local = parsed.toLocal();
  String two(int n) => n.toString().padLeft(2, '0');
  if (local.difference(now).inHours < 24) {
    return '${two(local.hour)}:${two(local.minute)}';
  }
  return '${two(local.month)}-${two(local.day)} ${two(local.hour)}:${two(local.minute)}';
}
