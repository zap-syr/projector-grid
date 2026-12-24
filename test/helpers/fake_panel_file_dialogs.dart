import 'dart:async';

import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:projector_grid/features/workspace/presentation/providers/panel_file_provider.dart';

/// A file dialog of the system that was opened, until the test answers it.
class FakeFileDialog {
  FakeFileDialog._(this.title, {this.name, this.extension, this.folder});

  final String title;
  final String? name;
  final String? extension;
  final String? folder;
  final _answer = Completer<String?>();

  /// Closes it with [path] chosen, or cancelled with null.
  void answer(String? path) => _answer.complete(path);
  void fail(Object error) => _answer.completeError(error);
}

/// The file dialogs of the panel's export and import, which open no window.
class FakePanelFileDialogs {
  /// Every one that was opened, in order.
  final opened = <FakeFileDialog>[];

  late final List<Override> overrides = [
    panelSaveDialogProvider.overrideWithValue(
      ({
        required title,
        required defaultName,
        required filterLabel,
        required extension,
        initialDirectory,
      }) => _open(
        FakeFileDialog._(
          title,
          name: defaultName,
          extension: extension,
          folder: initialDirectory,
        ),
      ),
    ),
    panelOpenDialogProvider.overrideWithValue(
      ({
        required title,
        required filterLabel,
        required extension,
        initialDirectory,
      }) => _open(
        FakeFileDialog._(title, extension: extension, folder: initialDirectory),
      ),
    ),
  ];

  Future<String?> _open(FakeFileDialog dialog) {
    opened.add(dialog);
    return dialog._answer.future;
  }
}
