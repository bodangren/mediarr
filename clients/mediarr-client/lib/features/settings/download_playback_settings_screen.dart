import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/theme/mediarr_theme.dart';
import '../../core/widgets/netflix_scaffold.dart';
import '../../shared/models/tv_settings.dart';
import '../../shared/services/api_client.dart';

/// Downloads & playback defaults on the TV (owner console #3, 2026-12-19).
///
/// Edits the TV-safe `PATCH /api/settings/client` subset: active download/seed counts, global
/// speed limits (applied to the running torrent manager by the server), seeding limits and the
/// mark-watched threshold. Every row is a D-pad cycle: Select moves to the next value and the
/// server's redacted projection is applied back. The directory paths and everything secret stay
/// SPA-only and are not writable through this endpoint.
///
/// Reached from Settings → Manage → Downloads & playback.
class DownloadPlaybackSettingsScreen extends ConsumerStatefulWidget {
  const DownloadPlaybackSettingsScreen({super.key});

  @override
  ConsumerState<DownloadPlaybackSettingsScreen> createState() =>
      _DownloadPlaybackSettingsScreenState();
}

class _CycleOption {
  const _CycleOption(this.value, this.label);

  final Object? value;
  final String label;
}

class _CycleRow {
  const _CycleRow({
    required this.key,
    required this.section,
    required this.label,
    required this.current,
    required this.options,
    required this.patch,
  });

  final String key;
  final String section;
  final String label;
  final Object? current;
  final List<_CycleOption> options;
  final Map<String, dynamic> Function(Object? value) patch;

  String get currentLabel {
    for (final option in options) {
      if (option.value == current) return option.label;
    }
    return current == null ? 'Unlimited' : '$current';
  }

  _CycleOption get next {
    final index = options.indexWhere((option) => option.value == current);
    if (index < 0) return options.first;
    return options[(index + 1) % options.length];
  }
}

class _DownloadPlaybackSettingsScreenState
    extends ConsumerState<DownloadPlaybackSettingsScreen> {
  TvSettings? _settings;
  Object? _error;
  bool _loading = true;
  String? _busy;

  final FocusNode _backNode = FocusNode(debugLabel: 'DownloadSettings.back');
  final FocusNode _firstRowNode = FocusNode(debugLabel: 'DownloadSettings.first');
  final FocusNode _retryNode = FocusNode(debugLabel: 'DownloadSettings.retry');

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
      final settings = await ref.read(apiClientProvider.notifier).getClientSettings();
      if (!mounted) return;
      setState(() {
        _settings = settings;
        _loading = false;
      });
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _firstRowNode.requestFocus();
      });
    } catch (error, stack) {
      if (!mounted) return;
      setState(() {
        _error = error;
        _loading = false;
      });
      unawaited(ref.read(errorReporterProvider).report(
            message: 'client settings load failed: $error',
            stack: stack.toString(),
            route: '/settings/downloads-playback',
          ));
    }
  }

  Future<void> _cycle(_CycleRow row) async {
    if (_busy != null) return;
    final next = row.next;
    setState(() => _busy = row.key);
    final messenger = ScaffoldMessenger.of(context);
    try {
      final updated = await ref
          .read(apiClientProvider.notifier)
          .patchClientSettings(row.patch(next.value));
      if (!mounted) return;
      setState(() => _settings = updated);
    } catch (error, stack) {
      if (!mounted) return;
      unawaited(ref.read(errorReporterProvider).report(
            message: 'client settings save failed: $error',
            stack: stack.toString(),
            route: '/settings/downloads-playback',
            context: {'setting': row.key},
          ));
      messenger.clearSnackBars();
      messenger.showSnackBar(
        SnackBar(content: Text('Could not change ${row.label}: $error')),
      );
    } finally {
      if (mounted) setState(() => _busy = null);
    }
  }

  List<_CycleRow> _rows(TvSettings settings) {
    final limits = settings.torrentLimits;
    Map<String, dynamic> torrent(Map<String, dynamic> body) =>
        <String, dynamic>{'torrentLimits': body};
    const activeOptions = [
      _CycleOption(1, '1'),
      _CycleOption(2, '2'),
      _CycleOption(3, '3'),
      _CycleOption(4, '4'),
      _CycleOption(5, '5'),
      _CycleOption(6, '6'),
      _CycleOption(8, '8'),
    ];
    const speedOptions = [
      _CycleOption(null, 'Unlimited'),
      _CycleOption(20480, '20 MB/s'),
      _CycleOption(10240, '10 MB/s'),
      _CycleOption(5120, '5 MB/s'),
      _CycleOption(2048, '2 MB/s'),
      _CycleOption(1024, '1 MB/s'),
    ];
    return [
      _CycleRow(
        key: 'maxActiveDownloads',
        section: 'DOWNLOADS',
        label: 'Max active downloads',
        current: limits.maxActiveDownloads,
        options: activeOptions,
        patch: (value) => torrent({'maxActiveDownloads': value}),
      ),
      _CycleRow(
        key: 'maxActiveSeeds',
        section: 'DOWNLOADS',
        label: 'Max active seeds',
        current: limits.maxActiveSeeds,
        options: activeOptions,
        patch: (value) => torrent({'maxActiveSeeds': value}),
      ),
      _CycleRow(
        key: 'globalDownloadLimitKbps',
        section: 'DOWNLOADS',
        label: 'Download speed limit',
        current: limits.globalDownloadLimitKbps,
        options: speedOptions,
        patch: (value) => torrent({'globalDownloadLimitKbps': value}),
      ),
      _CycleRow(
        key: 'globalUploadLimitKbps',
        section: 'DOWNLOADS',
        label: 'Upload speed limit',
        current: limits.globalUploadLimitKbps,
        options: speedOptions,
        patch: (value) => torrent({'globalUploadLimitKbps': value}),
      ),
      _CycleRow(
        key: 'seedRatioLimit',
        section: 'DOWNLOADS',
        label: 'Seed ratio limit',
        current: limits.seedRatioLimit,
        options: const [
          _CycleOption(0.0, 'Off'),
          _CycleOption(0.5, '0.5'),
          _CycleOption(1.0, '1.0'),
          _CycleOption(1.5, '1.5'),
          _CycleOption(2.0, '2.0'),
          _CycleOption(3.0, '3.0'),
        ],
        patch: (value) => torrent({'seedRatioLimit': value}),
      ),
      _CycleRow(
        key: 'seedTimeLimitMinutes',
        section: 'DOWNLOADS',
        label: 'Seed time limit',
        current: limits.seedTimeLimitMinutes,
        options: const [
          _CycleOption(0, 'Off'),
          _CycleOption(60, '1 hour'),
          _CycleOption(120, '2 hours'),
          _CycleOption(180, '3 hours'),
          _CycleOption(360, '6 hours'),
          _CycleOption(720, '12 hours'),
        ],
        patch: (value) => torrent({'seedTimeLimitMinutes': value}),
      ),
      _CycleRow(
        key: 'seedLimitAction',
        section: 'DOWNLOADS',
        label: 'When a seeding limit is reached',
        current: limits.seedLimitAction,
        options: const [
          _CycleOption('pause', 'Pause'),
          _CycleOption('remove', 'Remove'),
        ],
        patch: (value) => torrent({'seedLimitAction': value}),
      ),
      _CycleRow(
        key: 'watchedThreshold',
        section: 'PLAYBACK',
        label: 'Mark watched at',
        current: settings.streaming.watchedThreshold,
        options: const [
          _CycleOption(0.8, '80%'),
          _CycleOption(0.85, '85%'),
          _CycleOption(0.9, '90%'),
          _CycleOption(0.95, '95%'),
        ],
        patch: (value) => <String, dynamic>{
          'streaming': {'watchedThreshold': value},
        },
      ),
    ];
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
                            'Downloads & playback',
                            style: TextStyle(
                              color: MediarrColors.textPrimary,
                              fontSize: 28,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          SizedBox(height: 2),
                          Text(
                            'Select a row to change it — download, seeding and watched defaults',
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
            Text('Loading settings…',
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
              'Could not load settings',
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
    final settings = _settings ?? const TvSettings();
    final rows = _rows(settings);
    final children = <Widget>[];
    String? section;
    var rowIndex = 0;
    for (final row in rows) {
      if (row.section != section) {
        section = row.section;
        if (children.isNotEmpty) children.add(const SizedBox(height: 12));
        children.add(_SectionHeader(section));
      }
      children.add(
        Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: _row(row, first: rowIndex == 0),
        ),
      );
      rowIndex++;
    }
    return ListView(
      padding: const EdgeInsets.fromLTRB(24, 8, 24, 28),
      children: children,
    );
  }

  Widget _row(_CycleRow row, {required bool first}) {
    final busy = _busy == row.key;
    return FocusableAction(
      focusNode: first ? _firstRowNode : null,
      variant: FocusableActionVariant.button,
      borderRadius: 10,
      onSelect: () => _cycle(row),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 13),
        decoration: BoxDecoration(
          color: MediarrColors.surfaceCard,
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: MediarrColors.borderSubtle),
        ),
        child: Row(
          children: [
            Expanded(
              child: Text(
                row.label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  color: MediarrColors.textPrimary,
                  fontSize: 18,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
            const SizedBox(width: 12),
            if (busy)
              const SizedBox(
                width: 20,
                height: 20,
                child: CircularProgressIndicator(
                    strokeWidth: 3, color: MediarrColors.accentPrimary),
              )
            else
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    row.currentLabel,
                    style: const TextStyle(
                      color: MediarrColors.accentPrimary,
                      fontSize: 18,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(width: 6),
                  const Icon(Icons.chevron_right,
                      color: MediarrColors.textSecondary, size: 24),
                ],
              ),
          ],
        ),
      ),
    );
  }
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
