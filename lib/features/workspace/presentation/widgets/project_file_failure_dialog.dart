import 'package:material_ui/material_ui.dart';

import '../providers/project_provider.dart';
import 'common/file_failure_dialog.dart';

/// Tells the user that a project file could not be saved or opened, with the
/// path that was tried. A failed save of the open project offers Save As,
/// which the caller runs when this returns true.
Future<bool> showProjectFileFailure(
  BuildContext context,
  ProjectFileFailure failure,
) {
  final opening = switch (failure.kind) {
    ProjectFileFailureKind.openMissing ||
    ProjectFileFailureKind.openUnreadable => true,
    _ => false,
  };
  return showFileFailure(
    context,
    title: opening ? 'Project not opened' : 'Project not saved',
    path: failure.path,
    reason: switch (failure.kind) {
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
      ProjectFileFailureKind.openUnreadable => 'The file could not be read.',
    },
    offerSaveAs: failure.kind == ProjectFileFailureKind.save,
  );
}
