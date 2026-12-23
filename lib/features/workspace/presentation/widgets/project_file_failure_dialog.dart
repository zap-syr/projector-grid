import 'package:material_ui/material_ui.dart';

import '../providers/project_provider.dart';
import 'common/confirm_dialog.dart';
import 'network_setup/activation_key_guard.dart';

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

/// Tells the user that a project file could not be saved or opened, with the
/// path that was tried. A failed save of the open project offers Save As,
/// which the caller runs when this returns true.
Future<bool> showProjectFileFailure(
  BuildContext context,
  ProjectFileFailure failure,
) async {
  final answer = await showDialog<_FailureAnswer>(
    context: context,
    builder: (_) => _ProjectFileFailureDialog(failure: failure),
  );
  return answer == _FailureAnswer.saveAs;
}

class _ProjectFileFailureDialog extends StatefulWidget {
  const _ProjectFileFailureDialog({required this.failure});

  final ProjectFileFailure failure;

  @override
  State<_ProjectFileFailureDialog> createState() =>
      _ProjectFileFailureDialogState();
}

class _ProjectFileFailureDialogState extends State<_ProjectFileFailureDialog> {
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
    final failure = widget.failure;
    final opening = switch (failure.kind) {
      ProjectFileFailureKind.openMissing ||
      ProjectFileFailureKind.openUnreadable => true,
      _ => false,
    };
    return ActivationKeyGuarded(
      guard: _guard,
      child: ConfirmDialog<_FailureAnswer?>(
        icon: Icons.error_outline,
        destructive: true,
        title: opening ? 'Project not opened' : 'Project not saved',
        subtitle: pathBreakingAtSeparators(failure.path),
        monoSubtitle: true,
        details: [
          switch (failure.kind) {
            ProjectFileFailureKind.save =>
              'The file could not be written. Choose another folder or name.',
            ProjectFileFailureKind.saveClosedProject =>
              'The file could not be written. Its project is no longer open.',
            ProjectFileFailureKind.saveAsAfterOpen =>
              'A project was opened in the meantime. '
                  'This file was not written.',
            ProjectFileFailureKind.saveAsAfterNew =>
              'A new project was started in the meantime. '
                  'This file was not written.',
            ProjectFileFailureKind.openMissing =>
              'The file no longer exists. It was removed from Recent.',
            ProjectFileFailureKind.openUnreadable =>
              'The file could not be read.',
          },
        ],
        actions: [
          if (failure.kind == ProjectFileFailureKind.save) ...[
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
