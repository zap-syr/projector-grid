import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:projector_grid/features/workspace/presentation/providers/event_log_provider.dart';
import 'package:projector_grid/features/workspace/presentation/providers/project_provider.dart';
import 'package:projector_grid/features/workspace/presentation/providers/workspace_provider.dart';

import '../helpers/app_harness.dart';
import '../helpers/desktop_start_guard.dart';
import '../helpers/fake_protocol_service.dart';
import '../helpers/poll.dart';
import '../helpers/provider_harness.dart';
import '../helpers/test_config_dir.dart';
import '../helpers/update_fakes.dart';

void main() {
  useTempConfigDir();

  testWidgets('Ctrl+S in the app without a fake dialog fails the test, though '
      'the app catches the error', (tester) async {
    await pumpApp(tester, FakeProtocolService());
    final c = appContainer(tester);
    c.read(workspaceProvider.notifier).setNodes([node('1')]);
    drag(c, '1', const Offset(20, 0));
    await tester.pumpAndSettle();
    expect(c.read(projectStateProvider).isDirty, isTrue);

    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyS);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    expect(
      c.read(eventLogProvider).map((e) => e.message),
      contains(contains('Failed to open the file picker')),
    );
    final starts = takeRefusedStarts();
    expect(starts, hasLength(1));
    expect(
      refusedStartsFailure(starts),
      allOf(
        contains(Platform.isWindows ? 'powershell' : 'osascript'),
        contains('Save Project'),
        contains('projectSaveDialogProvider'),
      ),
    );
  });

  testWidgets('Help > OSC Reference without a fake fails the test', (
    tester,
  ) async {
    await pumpApp(
      tester,
      FakeProtocolService(),
      overrides: updateBaseOverrides(FakeUpdateService()),
    );
    await tester.tap(find.text('Help'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('OSC Reference'));

    // The page is written to a real file first.
    final starts = <RefusedStart>[];
    await pollUntilPumped(tester, () {
      starts.addAll(takeRefusedStarts());
      return starts.isNotEmpty;
    }, reason: 'the start of the browser');
    expect(starts.single.arguments.last, endsWith('osc_reference.html'));
    expect(refusedStartsFailure(starts), contains(starts.single.executable));
  });
}
