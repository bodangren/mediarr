import 'package:flutter/material.dart';

import '../../core/theme/mediarr_theme.dart';
import '../../core/widgets/netflix_scaffold.dart';

/// What the viewer chose when a removal/deletion could destroy files.
enum DeleteChoice { cancel, keepFiles, deleteFiles }

/// TV confirmation for an action that can delete files (owner console #2/#4, 2026-12-19).
///
/// The safe answer — **Cancel** — holds focus; Keep files is the middle option; deleting files is
/// the destructive one and must be chosen deliberately with the D-pad. Back dismisses as Cancel.
/// Returns [DeleteChoice.cancel] when dismissed.
Future<DeleteChoice> showDeleteChoiceDialog(
  BuildContext context, {
  required String title,
  required String message,
  String keepLabel = 'Keep files',
  String deleteLabel = 'Delete files',
}) async {
  final result = await showDialog<DeleteChoice>(
    context: context,
    barrierDismissible: true,
    builder: (_) => _DeleteChoiceDialog(
      title: title,
      message: message,
      keepLabel: keepLabel,
      deleteLabel: deleteLabel,
    ),
  );
  return result ?? DeleteChoice.cancel;
}

class _DeleteChoiceDialog extends StatefulWidget {
  const _DeleteChoiceDialog({
    required this.title,
    required this.message,
    required this.keepLabel,
    required this.deleteLabel,
  });

  final String title;
  final String message;
  final String keepLabel;
  final String deleteLabel;

  @override
  State<_DeleteChoiceDialog> createState() => _DeleteChoiceDialogState();
}

class _DeleteChoiceDialogState extends State<_DeleteChoiceDialog> {
  late final FocusNode _cancelNode;

  @override
  void initState() {
    super.initState();
    // Explicit node: the dialog must open with the safe option focused even though the route
    // underneath had focus (same reason the playback pickers use one).
    _cancelNode = FocusNode(debugLabel: 'DeleteChoice.cancel');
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
                  onSelect: () =>
                      Navigator.of(context).pop(DeleteChoice.cancel),
                  child: _pill('Cancel', safe: true),
                ),
                const SizedBox(width: 10),
                FocusableAction(
                  variant: FocusableActionVariant.button,
                  borderRadius: 8,
                  onSelect: () =>
                      Navigator.of(context).pop(DeleteChoice.keepFiles),
                  child: _pill(widget.keepLabel),
                ),
                const SizedBox(width: 10),
                FocusableAction(
                  variant: FocusableActionVariant.button,
                  borderRadius: 8,
                  onSelect: () =>
                      Navigator.of(context).pop(DeleteChoice.deleteFiles),
                  child: _pill(widget.deleteLabel, destructive: true),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _pill(String label,
      {bool safe = false, bool destructive = false}) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
      decoration: BoxDecoration(
        color: safe
            ? MediarrColors.accentPrimary
            : destructive
                ? MediarrColors.statusError.withValues(alpha: 0.22)
                : MediarrColors.surfaceCard,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(
          color: destructive ? MediarrColors.statusError : Colors.white24,
        ),
      ),
      child: Text(
        label,
        style: TextStyle(
          color: safe ? Colors.black : MediarrColors.textPrimary,
          fontSize: 18,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }
}
