import 'dart:io';

import 'package:flutter/foundation.dart';

/// Runs a program to its end, as [Process.run] does.
///
/// With [onOutput] its output goes there as it arrives, in pieces that can end
/// anywhere, and is not in the result. Only then does [stop] count: once it
/// completes the program is stopped, unless it has ended by itself.
typedef RunProcess = Future<ProcessResult> Function(
  String executable,
  List<String> arguments, {
  void Function(List<int> bytes)? onOutput,
  Future<void>? stop,
});

/// The part of [Process.start] the app uses.
typedef StartProcess = Future<Process> Function(
  String executable,
  List<String> arguments, {
  ProcessStartMode mode,
});

/// Replaced in tests, see `test/helpers/desktop_start_guard.dart`.
@visibleForTesting
RunProcess debugRunProcess = runRealProcess;

/// Replaced in tests, see `test/helpers/desktop_start_guard.dart`.
@visibleForTesting
StartProcess debugStartProcess = Process.start;

/// Runs a program to its end, for the whole app. Everything that opens a
/// program or a window on the desktop (a file dialog, Explorer, the browser,
/// the installer) goes through this or [startProcess]: a widget test really
/// starts a process, so there has to be one place that can refuse it.
RunProcess get runProcess => debugRunProcess;

/// [Process.start] for the whole app, for the same reason as [runProcess].
StartProcess get startProcess => debugStartProcess;

/// What [runProcess] does in the app.
@visibleForTesting
Future<ProcessResult> runRealProcess(
  String executable,
  List<String> arguments, {
  void Function(List<int> bytes)? onOutput,
  Future<void>? stop,
}) async {
  if (onOutput == null) return Process.run(executable, arguments);
  final process = await Process.start(executable, arguments);
  // Of this very process: nothing happens once it has ended.
  stop?.then((_) => process.kill());
  // Both are read to their end, so it never waits for a full pipe.
  await [process.stdout.forEach(onOutput), process.stderr.drain<void>()].wait;
  return ProcessResult(process.pid, await process.exitCode, '', '');
}
