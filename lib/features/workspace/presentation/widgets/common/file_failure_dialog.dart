import 'package:material_ui/material_ui.dart';

import '../network_setup/activation_key_guard.dart';
import 'confirm_dialog.dart';

/// [path] as the dialog shows it: a line may break only after a folder
/// separator, so no folder name is split across two lines. Spaces become
/// no-break spaces and a word joiner sits between the other characters, which
/// takes away their own break chances (spaces, hyphens); a single name longer
/// than the line still breaks inside, because the text engine splits a run
/// that cannot fit, so nothing is cut off.
String pathBreakingAtSeparators(String path) {
  const zeroWidthSpace = 0x200B;
  const wordJoiner = 0x2060;
  const space = 0x20;
  const noBreakSpace = 0xA0;
  bool isSeparator(int rune) => rune == 0x5C || rune == 0x2F;
  final runes = path.runes.toList();
  final out = StringBuffer();
  for (var i = 0; i < runes.length; i++) {
    final rune = runes[i];
    out.writeCharCode(rune == space ? noBreakSpace : rune);
    if (isSeparator(rune)) {
      out.writeCharCode(zeroWidthSpace);
    } else if (i + 1 < runes.length && !isSeparator(runes[i + 1])) {
      out.writeCharCode(wordJoiner);
    }
  }
  return out.toString();
}

/// What the failure dialog's buttons answer.
enum _FailureAnswer { saveAs }

/// Tells the user that a file could not be written or read: [title], the
/// [path] that was tried and the [reason]. With [offerSaveAs] it has a Save
/// As button, which the caller runs when this returns true. For
/// [guardPresses] see [ConfirmDialog.guardPresses].
Future<bool> showFileFailure(
  BuildContext context, {
  required String title,
  required String path,
  required String reason,
  bool offerSaveAs = false,
  bool guardPresses = false,
}) async {
  final answer = await showDialog<_FailureAnswer>(
    context: context,
    builder: (_) => _FileFailureDialog(
      title: title,
      path: path,
      reason: reason,
      offerSaveAs: offerSaveAs,
      guardPresses: guardPresses,
    ),
  );
  return answer == _FailureAnswer.saveAs;
}

class _FileFailureDialog extends StatefulWidget {
  const _FileFailureDialog({
    required this.title,
    required this.path,
    required this.reason,
    required this.offerSaveAs,
    required this.guardPresses,
  });

  final String title;
  final String path;
  final String reason;
  final bool offerSaveAs;
  final bool guardPresses;

  @override
  State<_FileFailureDialog> createState() => _FileFailureDialogState();
}

class _FileFailureDialogState extends State<_FileFailureDialog> {
  // The failure often follows the Enter that pressed Save in the unsaved
  // changes question; its repeats must not press Save As here.
  final _guard = ActivationKeyGuard();

  @override
  void initState() {
    super.initState();
    _guard.attach();
    _guard.record();
  }

  @override
  void dispose() {
    _guard.detach();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ActivationKeyGuarded(
      guard: _guard,
      child: ConfirmDialog<_FailureAnswer?>(
        icon: Icons.error_outline,
        destructive: true,
        title: widget.title,
        subtitle: pathBreakingAtSeparators(widget.path),
        monoSubtitle: true,
        details: [widget.reason],
        guardPresses: widget.guardPresses,
        actions: [
          if (widget.offerSaveAs) ...[
            const ConfirmAction(label: 'Cancel', value: null),
            const ConfirmAction(
              label: 'Save As...',
              value: _FailureAnswer.saveAs,
              kind: ConfirmActionKind.filled,
            ),
          ] else
            const ConfirmAction(
              label: 'OK',
              value: null,
              kind: ConfirmActionKind.filled,
            ),
        ],
      ),
    );
  }
}
