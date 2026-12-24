import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:projector_grid/core/services/desktop_process.dart';

/// A start the guard refused. [from] is where the app asked for it.
typedef RefusedStart = ({
  String executable,
  List<String> arguments,
  StackTrace from,
});

final _refused = <RefusedStart>[];

/// Refused while no test was running, so [_failOutsideTests] reports them
/// instead of the next test, which did nothing wrong.
final _refusedOutsideTests = <RefusedStart>[];

bool _guardsFile = false;
bool _guardsTest = false;

/// Keeps every test of the enclosing group (with [wholeFile], of the file)
/// from starting a program on the desktop, and fails the test that tried.
///
/// The app catches the error of a refused start and goes on, so a throw alone
/// would leave the test green: each attempt is recorded and checked in a tear
/// down. The first tear down registered runs last, so with [wholeFile] that is
/// after the test's own ones.
///
/// `test/flutter_test_config.dart` calls it for every file under `test/`;
/// `useTempConfigDir` does for a test file that lies elsewhere.
void guardDesktopStarts({bool wholeFile = false}) {
  if (_guardsFile) return;
  _guardsFile = wholeFile;
  // Not only in the set up: a `setUpAll` runs before it.
  _refuseStarts();
  setUp(_beginTest);
  tearDown(_endTest);
  tearDownAll(_failOutsideTests);
}

/// [guardDesktopStarts] for the running test, unless it is guarded already.
void guardDesktopStartsOfThisTest() {
  if (_guardsTest) return;
  _beginTest();
  addTearDown(_endTest);
}

/// Lets the running test really run the processes [only] accepts. For a
/// process that opens nothing; everything else is still refused.
void allowRealRun(
  bool Function(String executable, List<String> arguments) only,
) {
  debugRunProcess = (executable, arguments, {onOutput, stop}) =>
      only(executable, arguments)
      ? runRealProcess(executable, arguments, onOutput: onOutput, stop: stop)
      : _refuse(executable, arguments);
  addTearDown(_refuseStarts);
}

/// The starts refused so far, which are forgotten: the tear down fails the
/// test for the ones nobody took.
List<RefusedStart> takeRefusedStarts() {
  final starts = [..._refused];
  _refused.clear();
  return starts;
}

/// What a test fails with for [starts], null when there are none.
String? refusedStartsFailure(List<RefusedStart> starts) {
  if (starts.isEmpty) return null;
  return [
    'A test tried to start a program on the desktop. It was refused:',
    for (final s in starts) ...[
      '- ${[s.executable, ...s.arguments].join(' ').trim()}',
      ...'${s.from}'
          .split('\n')
          .where((line) => line.contains('package:projector_grid/'))
          .take(4),
    ],
    'Replace what starts it: projectSaveDialogProvider (Save, Save As, the '
        'unsaved changes question), projectOpenDialogProvider, '
        'panelSaveDialogProvider, panelOpenDialogProvider, '
        'warpDiagnosticsSaveDialogProvider, updateInstallerProvider, '
        'debugOpenInBrowserOverride (links), or debugRunProcess (logs folder, '
        'OSC reference).',
  ].join('\n');
}

void _beginTest() {
  if (_guardsTest) return;
  _guardsTest = true;
  _refusedOutsideTests.addAll(takeRefusedStarts());
  _refuseStarts();
}

Future<void> _endTest() async {
  _refuseStarts();
  // A start the body did not wait for still counts for this test.
  await pumpEventQueue();
  _guardsTest = false;
  final failure = refusedStartsFailure(takeRefusedStarts());
  if (failure != null) fail(failure);
}

void _failOutsideTests() {
  final starts = [..._refusedOutsideTests, ...takeRefusedStarts()];
  _refusedOutsideTests.clear();
  final failure = refusedStartsFailure(starts);
  if (failure != null) {
    fail('Outside a test (setUpAll, or after a test had ended). $failure');
  }
}

void _refuseStarts() {
  debugRunProcess = (executable, arguments, {onOutput, stop}) =>
      _refuse(executable, arguments);
  debugStartProcess = (
    executable,
    arguments, {
    mode = ProcessStartMode.normal,
  }) => _refuse(executable, arguments);
}

/// Fails the way a program that cannot be started does, so the app takes the
/// path it takes then.
Future<T> _refuse<T>(String executable, List<String> arguments) async {
  _refused.add((
    executable: executable,
    arguments: arguments,
    from: StackTrace.current,
  ));
  throw ProcessException(
    executable,
    arguments,
    'refused by test/helpers/desktop_start_guard.dart',
  );
}
