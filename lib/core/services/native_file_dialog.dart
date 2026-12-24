import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/foundation.dart';

import 'desktop_process.dart';

/// The signature of [showNativeSaveDialog], so a provider can hand it out and
/// a test can replace it with a function that opens nothing.
typedef NativeSaveDialog = Future<String?> Function({
  required String title,
  required String defaultName,
  required String filterLabel,
  required String extension,
  String? initialDirectory,
});

/// The signature of [showNativeOpenDialog], for the same reason.
typedef NativeOpenDialog = Future<String?> Function({
  required String title,
  required String filterLabel,
  required String extension,
  String? initialDirectory,
});

/// The first line of every Windows dialog script. PowerShell 5.1 writes to
/// the console's OEM code page, which turns every character outside it (a
/// Cyrillic folder name) into `?`; this makes it write UTF-8, without a byte
/// order mark, which [runNativeDialog] reads back as UTF-8.
const String windowsUtf8OutputPrelude =
    r'[Console]::OutputEncoding = New-Object System.Text.UTF8Encoding $false';

/// What a Windows dialog script prints after the path, or after nothing when
/// the dialog was cancelled. No Windows path can hold it.
const String windowsAnswerEnd = '\n<end of answer>';

/// How long a dialog process that has given its answer may take to end.
const Duration dialogProcessLimit = Duration(seconds: 60);

/// Tells its listeners at once that a file dialog has closed, with or without
/// a file, before whoever opened it hears of it.
final fileDialogClosed = FileDialogClosed._();

class FileDialogClosed extends ChangeNotifier {
  FileDialogClosed._();

  void _tell() => notifyListeners();
}

/// Runs the process of a native dialog and returns the path it printed, or
/// null when it printed none (the dialog was cancelled). The output is read as
/// UTF-8, whatever the system code page is.
///
/// With [answerEnd] the answer is what comes before that text, and it is taken
/// as soon as it is there. The process is left to end by itself, whatever it
/// does then, and stopped only when it is still there after
/// [dialogProcessLimit]. If it ends without [answerEnd] there was no answer.
/// Without [answerEnd] the answer is the whole output, less the line end.
Future<String?> runNativeDialog(
  String executable,
  List<String> arguments, {
  String? answerEnd,
}) {
  final answer = Completer<String?>();
  final output = BytesBuilder();
  final stop = Completer<void>();
  Timer? limit;

  void give(List<int> bytes) {
    final path = utf8.decode(bytes, allowMalformed: true);
    fileDialogClosed._tell();
    answer.complete(path.isEmpty ? null : path);
  }

  void read(List<int> bytes) {
    if (answer.isCompleted) return;
    output.add(bytes);
    if (answerEnd == null) return;
    final all = output.toBytes();
    // One character for each byte, so it finds the place of a byte.
    final end = latin1.decode(all).indexOf(answerEnd);
    if (end < 0) return;
    limit = Timer(dialogProcessLimit, stop.complete);
    give(all.sublist(0, end));
  }

  runProcess(
    executable,
    arguments,
    onOutput: read,
    stop: stop.future,
  ).then<void>(
    (_) {
      limit?.cancel();
      if (answer.isCompleted) return;
      final all = output.takeBytes();
      final lineEnd = all.isNotEmpty && all.last == 10 ? 1 : 0;
      give(answerEnd == null ? all.sublist(0, all.length - lineEnd) : const []);
    },
    onError: (Object error, StackTrace stack) {
      limit?.cancel();
      if (!answer.isCompleted) answer.completeError(error, stack);
    },
  );
  return answer.future;
}

/// Runs a PowerShell dialog script, which starts with
/// [windowsUtf8OutputPrelude] and prints [windowsAnswerEnd] after its answer.
Future<String?> runWindowsDialogScript(String script) => runNativeDialog(
  'powershell',
  ['-NoProfile', '-NonInteractive', '-Command', script],
  answerEnd: windowsAnswerEnd,
);

/// Asks for a file to save to with the operating system's own dialog (a
/// PowerShell `SaveFileDialog` on Windows, `choose file name` on macOS), so no
/// plugin is needed. Returns null when the user cancels, and on a platform
/// without a dialog.
///
/// [defaultName] gets [extension] (without the dot) appended when it lacks
/// it. [filterLabel] names the file type in the Windows filter list, as in
/// `Text file (*.txt)`. [initialDirectory] must exist: the dialog is not
/// asked to create it.
Future<String?> showNativeSaveDialog({
  required String title,
  required String defaultName,
  required String filterLabel,
  required String extension,
  String? initialDirectory,
}) async {
  final name = defaultName.endsWith('.$extension')
      ? defaultName
      : '$defaultName.$extension';
  if (Platform.isWindows) {
    return runWindowsDialogScript(
      windowsSaveDialogScript(
        title: title,
        defaultName: name,
        filterLabel: filterLabel,
        extension: extension,
        initialDirectory: initialDirectory,
      ),
    );
  } else if (Platform.isMacOS) {
    return runNativeDialog('osascript', [
      '-e',
      macSaveDialogScript(
        title: title,
        defaultName: name,
        initialDirectory: initialDirectory,
      ),
    ]);
  }
  return null;
}

/// Asks for an existing file with the operating system's own dialog, the
/// same way as [showNativeSaveDialog]. Returns null when the user cancels,
/// and on a platform without a dialog. [initialDirectory] must exist.
Future<String?> showNativeOpenDialog({
  required String title,
  required String filterLabel,
  required String extension,
  String? initialDirectory,
}) async {
  if (Platform.isWindows) {
    return runWindowsDialogScript(
      windowsOpenDialogScript(
        title: title,
        filterLabel: filterLabel,
        extension: extension,
        initialDirectory: initialDirectory,
      ),
    );
  } else if (Platform.isMacOS) {
    return runNativeDialog('osascript', [
      '-e',
      macOpenDialogScript(
        title: title,
        extension: extension,
        initialDirectory: initialDirectory,
      ),
    ]);
  }
  return null;
}

/// A value inside a PowerShell single-quoted string literal.
String _psQuoted(String value) => "'${value.replaceAll("'", "''")}'";

/// The script line for the folder a Windows dialog opens in, or nothing.
String _windowsFolderLine(String? folder) =>
    folder == null ? '' : '\$dialog.InitialDirectory = ${_psQuoted(folder)}\n';

/// The end of every Windows dialog script. The answer goes out first, whole and
/// with [windowsAnswerEnd]: the window is gone by then, and PowerShell can take
/// many seconds to end.
const String _windowsShowAndAnswer = r'''
$r = $dialog.ShowDialog($owner)
$path = if ($r -eq 'OK') { $dialog.FileName } else { '' }
[Console]::Out.Write($path + [char]10 + '<end of answer>' + [char]10)
[Console]::Out.Flush()
$owner.Dispose()''';

/// The PowerShell script of the Windows save dialog; it prints the chosen
/// path, or nothing when the dialog is cancelled. Shown on top of every other
/// window through a topmost owner form.
String windowsSaveDialogScript({
  required String title,
  required String defaultName,
  required String filterLabel,
  required String extension,
  String? initialDirectory,
}) {
  final filter = '$filterLabel (*.$extension)|*.$extension';
  return '''
$windowsUtf8OutputPrelude
Add-Type -AssemblyName System.Windows.Forms
\$owner = New-Object System.Windows.Forms.Form
\$owner.TopMost = \$true
\$dialog = New-Object System.Windows.Forms.SaveFileDialog
\$dialog.Filter = ${_psQuoted(filter)}
\$dialog.DefaultExt = ${_psQuoted(extension)}
\$dialog.FileName = ${_psQuoted(defaultName)}
${_windowsFolderLine(initialDirectory)}\$dialog.Title = ${_psQuoted(title)}
$_windowsShowAndAnswer
''';
}

/// The PowerShell script of the Windows open dialog; it prints the chosen
/// path, or nothing when the dialog is cancelled.
String windowsOpenDialogScript({
  required String title,
  required String filterLabel,
  required String extension,
  String? initialDirectory,
}) {
  final filter = '$filterLabel (*.$extension)|*.$extension';
  return '''
$windowsUtf8OutputPrelude
Add-Type -AssemblyName System.Windows.Forms
\$owner = New-Object System.Windows.Forms.Form
\$owner.TopMost = \$true
\$dialog = New-Object System.Windows.Forms.OpenFileDialog
\$dialog.Filter = ${_psQuoted(filter)}
${_windowsFolderLine(initialDirectory)}\$dialog.Title = ${_psQuoted(title)}
$_windowsShowAndAnswer
''';
}

/// A value inside an AppleScript string literal.
String _asQuoted(String value) =>
    '"${value.replaceAll(r'\', r'\\').replaceAll('"', r'\"')}"';

/// The end of an AppleScript dialog command for the folder it opens in, or
/// nothing.
String _macLocation(String? folder) =>
    folder == null ? '' : ' default location (POSIX file ${_asQuoted(folder)})';

/// The AppleScript of the macOS save dialog; it prints the chosen POSIX path.
String macSaveDialogScript({
  required String title,
  required String defaultName,
  String? initialDirectory,
}) {
  return 'POSIX path of (choose file name with prompt ${_asQuoted(title)} '
      'default name ${_asQuoted(defaultName)}'
      '${_macLocation(initialDirectory)})';
}

/// The AppleScript of the macOS open dialog; it prints the chosen POSIX path.
String macOpenDialogScript({
  required String title,
  required String extension,
  String? initialDirectory,
}) {
  return 'POSIX path of (choose file with prompt ${_asQuoted(title)} '
      'of type {${_asQuoted(extension)}}'
      '${_macLocation(initialDirectory)})';
}
