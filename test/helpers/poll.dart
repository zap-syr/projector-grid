import 'package:flutter_test/flutter_test.dart';

/// Waits on the real clock until [condition] holds, polling every [step].
///
/// For an expectation on something that really happens off the test's fake
/// time (a socket, an isolate, a file, a real timer). A slow or loaded runner
/// then takes longer instead of failing; the generous [timeout] only bounds a
/// condition that never comes, and the failure names it through [reason].
///
/// [onStep] runs after every wait, for a test that already sits inside
/// `tester.runAsync` and has to pump a frame between checks.
Future<void> pollUntil(
  bool Function() condition, {
  Duration timeout = const Duration(seconds: 10),
  Duration step = const Duration(milliseconds: 10),
  String? reason,
  Future<void> Function()? onStep,
}) async {
  final deadline = DateTime.now().add(timeout);
  while (!condition()) {
    if (!DateTime.now().isBefore(deadline)) {
      fail('Timed out after $timeout waiting for ${reason ?? 'the condition'}');
    }
    await Future<void>.delayed(step);
    await onStep?.call();
  }
}

/// [pollUntil] from a `testWidgets` body: real time passes through
/// `tester.runAsync` and a frame is pumped between checks, so widgets that
/// depend on the awaited result rebuild.
Future<void> pollUntilPumped(
  WidgetTester tester,
  bool Function() condition, {
  Duration timeout = const Duration(seconds: 10),
  Duration step = const Duration(milliseconds: 10),
  String? reason,
}) async {
  final deadline = DateTime.now().add(timeout);
  while (!condition()) {
    if (!DateTime.now().isBefore(deadline)) {
      fail('Timed out after $timeout waiting for ${reason ?? 'the condition'}');
    }
    await tester.runAsync(() => Future<void>.delayed(step));
    await tester.pump(step);
  }
}
