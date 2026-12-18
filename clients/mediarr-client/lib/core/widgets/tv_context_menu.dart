import 'package:flutter/material.dart';

import 'netflix_scaffold.dart';

void _noopContextAction() {}

/// One action in a TV context menu. The menu is D-pad navigable and Back closes it (standard modal
/// pop), so it never traps the remote.
class TvContextAction {
  const TvContextAction({required this.label, required this.onSelected, this.subtitle})
      : isHeader = false;

  /// A non-focusable group heading ("Sort", "Show"). It gives a mixed menu such
  /// as "Sort & filter" two labelled groups instead of one unlabeled list with
  /// two check marks at once (UI review round 2, 2026-12-18).
  const TvContextAction.heading(this.label)
      : onSelected = _noopContextAction,
        subtitle = null,
        isHeader = true;

  final String label;
  final String? subtitle;
  final void Function() onSelected;
  final bool isHeader;
}

/// Shows a centred context menu for the focused item. Selection runs the action after the menu
/// closes, so an action can navigate or start playback without fighting the dialog route.
Future<void> showTvContextMenu(
  BuildContext context, {
  required String title,
  required List<TvContextAction> actions,
}) {
  return showDialog<void>(
    context: context,
    barrierColor: const Color(0x99000000),
    builder: (dialogContext) => _TvContextMenuDialog(title: title, actions: actions),
  );
}

class _TvContextMenuDialog extends StatelessWidget {
  const _TvContextMenuDialog({required this.title, required this.actions});

  final String title;
  final List<TvContextAction> actions;

  @override
  Widget build(BuildContext context) {
    // The first selectable row takes autofocus; headings are not focus stops.
    final firstActionIndex = actions.indexWhere((action) => !action.isHeader);
    return Dialog(
      backgroundColor: const Color(0xFF111827),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      child: ConstrainedBox(
        // Long menus (7+ actions, subtitled rows) can exceed a 720px screen;
        // the action list scrolls inside a bounded dialog (UI review 2026-12-17).
        constraints: const BoxConstraints(maxWidth: 560, maxHeight: 600),
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(title,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(color: Colors.white, fontSize: 22, fontWeight: FontWeight.w700)),
              const SizedBox(height: 14),
              Flexible(
                child: SingleChildScrollView(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
              for (var index = 0; index < actions.length; index++)
                if (actions[index].isHeader)
                  Padding(
                    padding: EdgeInsets.only(
                      top: index == 0 ? 0 : 10,
                      bottom: 6,
                      left: 4,
                    ),
                    child: Text(
                      actions[index].label.toUpperCase(),
                      style: const TextStyle(
                        color: Color(0xFF9CA3AF),
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                        letterSpacing: 1.2,
                      ),
                    ),
                  )
                else
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: FocusableAction(
                      variant: FocusableActionVariant.button,
                      autofocus: index == firstActionIndex,
                      onSelect: () {
                        Navigator.of(context).pop();
                        actions[index].onSelected();
                      },
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
                        decoration: BoxDecoration(
                          color: const Color(0xFF1F2937),
                          borderRadius: BorderRadius.circular(8),
                        ),
                        // Long subtitles wrap under the label instead of
                        // overflowing the dialog (the YouTube "Download queue"
                        // telemetry line, UI review 2026-12-17).
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(actions[index].label,
                                style: const TextStyle(color: Colors.white, fontSize: 18)),
                            if (actions[index].subtitle != null)
                              Padding(
                                padding: const EdgeInsets.only(top: 2),
                                child: Text(actions[index].subtitle!,
                                    maxLines: 3,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                        color: Color(0xFF9CA3AF), fontSize: 15, height: 1.25)),
                              ),
                          ],
                        ),
                      ),
                    ),
                  ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 4),
              const Text('Back closes this menu',
                  style: TextStyle(color: Color(0xFF6B7280), fontSize: 14)),
            ],
          ),
        ),
      ),
    );
  }
}
