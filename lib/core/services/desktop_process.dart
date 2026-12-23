import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';

/// The part of [Process.run] the app uses.
typedef RunProcess = Future<ProcessResult> Function(
  String executable,
  List<String> arguments, {
  Encoding? stdoutEncoding,
});

/// The part of [Process.start] the app uses.
typedef StartProcess = Future<Process> Function(
  String executable,
  List<String> arguments, {
  ProcessStartMode mode,
});

/// Replaced in tests, see `test/helpers/desktop_start_guard.dart`.
@visibleForTesting
RunProcess debugRunProcess = Process.run;

/// Replaced in tests, see `test/helpers/desktop_start_guard.dart`.
@visibleForTesting
StartProcess debugStartProcess = Process.start;

/// [Process.run] for the whole app. Everything that opens a program or a
/// window on the desktop (a file dialog, Explorer, the browser, the
/// installer) goes through this or [startProcess]: a widget test really
/// starts a process, so there has to be one place that can refuse it.
RunProcess get runProcess => debugRunProcess;

/// [Process.start] for the whole app, for the same reason as [runProcess].
StartProcess get startProcess => debugStartProcess;
