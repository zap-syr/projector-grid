import 'package:material_ui/material_ui.dart';

import '../providers/project_provider.dart';
import 'common/confirm_dialog.dart';
import 'network_setup/activation_key_guard.dart';

/// What the failure dialog's buttons answer.
enum _FailureAnswer { saveAs }

/// Tells the user that a project file could not be saved or opened, with the
/// path that was tried. A failed save offers Save As, which the caller runs
/// when this returns true.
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
    final saving = failure.kind == ProjectFileFailureKind.save;
    return ActivationKeyGuarded(
      guard: _guard,
      child: ConfirmDialog<_FailureAnswer?>(
        icon: Icons.error_outline,
        destructive: true,
        title: saving ? 'Project not saved' : 'Project not opened',
        subtitle: failure.path,
        monoSubtitle: true,
        detail: switch (failure.kind) {
          ProjectFileFailureKind.save =>
            'The file could not be written. Choose another folder or name.',
          ProjectFileFailureKind.openMissing =>
            'The file no longer exists. It was removed from Recent.',
          ProjectFileFailureKind.openUnreadable =>
            'The file could not be read.',
        },
        actions: [
          if (saving) ...[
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
