import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/theme/mediarr_theme.dart';
import '../../core/widgets/netflix_scaffold.dart';
import '../../shared/services/api_client.dart';

/// Read-only tail of an engine log file (owner console #5, 2026-12-19).
///
/// `GET /api/logs/files` and `GET /api/logs/files/:filename?limit=` existed but no client called
/// them. The System panel opens this viewer from the LOGS section; the last 120 lines are shown.
class LogViewerScreen extends ConsumerStatefulWidget {
  const LogViewerScreen({super.key, required this.filename});

  final String filename;

  @override
  ConsumerState<LogViewerScreen> createState() => _LogViewerScreenState();
}

class _LogViewerScreenState extends ConsumerState<LogViewerScreen> {
  String? _text;
  Object? _error;
  bool _loading = true;

  final FocusNode _backNode = FocusNode(debugLabel: 'LogViewer.back');
  final FocusNode _retryNode = FocusNode(debugLabel: 'LogViewer.retry');

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  @override
  void dispose() {
    _backNode.dispose();
    _retryNode.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final api = ref.read(apiClientProvider.notifier);
      final text = await api.getLogFileText(widget.filename, limit: 120);
      if (!mounted) return;
      setState(() {
        _text = text ?? '';
        _loading = false;
      });
    } catch (error, stack) {
      if (!mounted) return;
      setState(() {
        _error = error;
        _loading = false;
      });
      unawaited(ref.read(errorReporterProvider).report(
            message: 'log viewer load failed: $error',
            stack: stack.toString(),
            route: '/system',
            context: {'filename': widget.filename},
          ));
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _retryNode.requestFocus();
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final text = _text ?? '';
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
                          Text(
                            widget.filename,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              color: MediarrColors.textPrimary,
                              fontSize: 28,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          const SizedBox(height: 2),
                          const Text(
                            'Last 120 lines',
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
                    const SizedBox(width: 120),
                  ],
                ),
              ),
              Expanded(child: _body(text)),
            ],
          ),
        ),
      ),
    );
  }

  Widget _body(String text) {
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
              'Could not read the log',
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
    if (text.trim().isEmpty) {
      return const Center(
        child: Text(
          'The log is empty',
          style: TextStyle(color: MediarrColors.textSecondary, fontSize: 20),
        ),
      );
    }
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(24, 4, 24, 32),
      child: SelectableText(
        text,
        style: const TextStyle(
          color: MediarrColors.textSecondary,
          fontSize: 13,
          fontFamily: 'monospace',
          height: 1.4,
        ),
      ),
    );
  }
}
