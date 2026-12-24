import 'dart:convert';
import 'dart:io';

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

/// Runs the process of a native dialog and returns the path it printed, or
/// null when it printed nothing (the dialog was cancelled). The output is
/// read as UTF-8, whatever the system code page is.
Future<String?> runNativeDialog(
  String executable,
  List<String> arguments,
) async {
  final result = await runProcess(executable, arguments, stdoutEncoding: utf8);
  final path = result.stdout.toString().trim();
  return path.isEmpty ? null : path;
}

/// Runs a PowerShell dialog script, which starts with
/// [windowsUtf8OutputPrelude].
Future<String?> runWindowsDialogScript(String script) => runNativeDialog(
  'powershell',
  ['-NoProfile', '-NonInteractive', '-Command', script],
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
\$r = \$dialog.ShowDialog(\$owner)
\$owner.Dispose()
if (\$r -eq 'OK') { Write-Output \$dialog.FileName }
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
\$r = \$dialog.ShowDialog(\$owner)
\$owner.Dispose()
if (\$r -eq 'OK') { Write-Output \$dialog.FileName }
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
