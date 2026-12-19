import 'package:flutter/material.dart';

import '../../core/theme/mediarr_theme.dart';
import '../../core/widgets/netflix_scaffold.dart';

/// TV confirmation for a non-destructive action (owner console #5, 2026-12-19).
///
/// **Cancel** holds focus so a stray Select never starts a heavy job or a backup; Back dismisses
/// as Cancel. Returns true only when the confirm pill was chosen.
Future<bool> showTvConfirmDialog(
  BuildContext context, {
  required String title,
  required String message,
  String confirmLabel = 'Run',
}) async {
  final result = await showDialog<bool>(
    context: context,
    barrierDismissible: true,
    builder: (_) => _TvConfirmDialog(
      title: title,
      message: message,
      confirmLabel: confirmLabel,
    ),
  );
  return result ?? false;
}

class _TvConfirmDialog extends StatefulWidget {
  const _TvConfirmDialog({
    required this.title,
    required this.message,
    required this.confirmLabel,
  });

  final String title;
  final String message;
  final String confirmLabel;

  @override
  State<_TvConfirmDialog> createState() => _TvConfirmDialogState();
}

class _TvConfirmDialogState extends State<_TvConfirmDialog> {
  final FocusNode _cancelNode = FocusNode(debugLabel: 'TvConfirm.cancel');

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _cancelNode.requestFocus();
    });
  }

  @override
  void dispose() {
    _cancelNode.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return FocusScope(
      child: FocusTraversalGroup(
        policy: OrderedTraversalPolicy(),
        child: AlertDialog(
          backgroundColor: MediarrColors.surfaceElevated,
          title: Text(
            widget.title,
            style: const TextStyle(color: MediarrColors.textPrimary),
          ),
          content: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 560),
            child: Text(
              widget.message,
              style: const TextStyle(
                  color: MediarrColors.textSecondary, fontSize: 17),
            ),
          ),
          actions: [
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                FocusableAction(
                  focusNode: _cancelNode,
                  autofocus: true,
                  variant: FocusableActionVariant.button,
                  borderRadius: 8,
                  onSelect: () => Navigator.of(context).pop(false),
                  child: Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 22, vertical: 12),
                    decoration: BoxDecoration(
                      color: MediarrColors.surfaceCard,
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(color: MediarrColors.borderSubtle),
                    ),
                    child: const Text(
                      'Cancel',
                      style: TextStyle(
                        color: MediarrColors.textPrimary,
                        fontSize: 18,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                FocusableAction(
                  variant: FocusableActionVariant.button,
                  borderRadius: 8,
                  onSelect: () => Navigator.of(context).pop(true),
                  child: Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 22, vertical: 12),
                    decoration: BoxDecoration(
                      color: MediarrColors.accentPrimary,
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Text(
                      widget.confirmLabel,
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 18,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
