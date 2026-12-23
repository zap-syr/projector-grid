import 'package:clock/clock.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../domain/panel_file.dart';
import '../../../domain/panel_import_words.dart';
import '../../providers/panel_file_provider.dart';
import '../common/file_failure_dialog.dart';
import '../control_bar/answer_guard.dart';
import '../control_bar/panel_menu.dart';
import 'panel_import_dialog.dart';

/// `Export Panel...`: asks where, writes the file, and says so only when that
/// failed, with another go at another place.
Future<void> exportPanelToFile(BuildContext context, WidgetRef ref) async {
  while (true) {
    final export = await ref.read(panelFileProvider.notifier).exportPanel();
    if (export == null || export.saved || !context.mounted) return;
    final again = await _answered(
      context,
      () => showFileFailure(
        context,
        title: 'Panel not exported',
        path: export.path,
        reason: 'The file could not be written. Choose another folder or name.',
        offerSaveAs: true,
        guardPresses: true,
      ),
    );
    if (!again || !context.mounted) return;
  }
}

/// `Import Panel...`: asks for a file, then what to do with it. True once the
/// panel has its pages.
Future<bool> importPanelFromFile(BuildContext context, WidgetRef ref) async {
  final picked = await ref.read(panelFileProvider.notifier).pickFile();
  if (picked == null || !context.mounted) return false;
  switch (picked.content) {
    case PanelFileRefusal(:final problem):
      await _answered(
        context,
        () => showFileFailure(
          context,
          title: 'Panel not imported',
          path: picked.path,
          reason: panelFileRefusalText(problem),
          guardPresses: true,
        ),
      );
      return false;
    case final PanelFile file:
      return _answered(
        context,
        () => showPanelImportDialog(
          context,
          path: picked.path,
          file: file,
          at: clock.now(),
        ),
      );
  }
}

/// The answer of a dialog that comes after the system's file window; a menu
/// left open closes with it. The key that gave it does nothing more on what gets
/// the focus back, nor the second click of a double click on what is under the
/// button.
Future<bool> _answered(
  BuildContext context,
  Future<bool> Function() dialog,
) async {
  final input = AnswerInput();
  WidgetsBinding.instance.addPostFrameCallback(
    (_) => closePanelMenuUnderDialog(),
  );
  final bool answer;
  try {
    answer = await dialog();
  } finally {
    input.dispose();
  }
  swallowHeldAnswerKeys();
  if (input.byPointer && context.mounted) absorbClicksAfterAnswer(context);
  return answer;
}
