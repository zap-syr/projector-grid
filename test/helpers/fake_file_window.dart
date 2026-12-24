import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:projector_grid/core/services/desktop_process.dart';
import 'package:projector_grid/core/services/native_file_dialog.dart';

/// The process of a file window the app asked for. Nothing runs: the test says
/// what it prints and when it ends.
class FakeFileWindow {
  FakeFileWindow._(this.executable, this.arguments, this._onOutput);

  final String executable;
  final List<String> arguments;
  final void Function(List<int> bytes) _onOutput;
  final _end = Completer<ProcessResult>();

  /// How often the app stopped it.
  int stops = 0;

  String get script => arguments.last;

  void prints(List<int> bytes) => _onOutput(bytes);

  /// Closes the window with [path] chosen, or cancelled with null. The process
  /// stays after it, as PowerShell does; osascript has no other answer than
  /// its end.
  void answer(String? path) {
    if (executable == 'osascript') {
      if (path != null) prints(utf8.encode('$path\n'));
      end();
    } else {
      prints(utf8.encode('${path ?? ''}$windowsAnswerEnd\n'));
    }
  }

  void end() {
    if (!_end.isCompleted) _end.complete(ProcessResult(1, 0, '', ''));
  }

  void fail(Object error) => _end.completeError(error);
}

/// Takes the place of the process of every file window of the running test.
/// Any other start is still refused by the guard of the desktop starts.
class FakeFileWindows {
  FakeFileWindows() {
    final others = debugRunProcess;
    debugRunProcess = (executable, arguments, {onOutput, stop}) {
      final isDialog =
          executable == 'osascript' ||
          executable == 'powershell' && arguments.last.contains('ShowDialog');
      if (!isDialog || onOutput == null) {
        return others(executable, arguments, onOutput: onOutput, stop: stop);
      }
      final window = FakeFileWindow._(executable, arguments, onOutput);
      stop?.then((_) => window.stops++);
      opened.add(window);
      return window._end.future;
    };
    addTearDown(() => debugRunProcess = others);
  }

  /// Every one that was opened, in order.
  final opened = <FakeFileWindow>[];
}
