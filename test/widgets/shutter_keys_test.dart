import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:projector_grid/core/services/panasonic_protocol_service.dart';
import 'package:projector_grid/features/workspace/domain/confirmation_policy.dart';
import 'package:projector_grid/features/workspace/domain/keyboard_shortcuts.dart';
import 'package:projector_grid/features/workspace/domain/projector_node.dart';
import 'package:projector_grid/features/workspace/presentation/providers/alignment_provider.dart';
import 'package:projector_grid/features/workspace/presentation/providers/app_settings_provider.dart';
import 'package:projector_grid/features/workspace/presentation/providers/custom_commands_provider.dart';
import 'package:projector_grid/features/workspace/presentation/providers/selection_provider.dart';
import 'package:projector_grid/features/workspace/presentation/providers/workspace_provider.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/common/confirm_dialog.dart';

import '../helpers/app_harness.dart';
import '../helpers/fake_protocol_service.dart';
import '../helpers/fake_shutters.dart';
import '../helpers/provider_harness.dart';
import '../helpers/test_config_dir.dart';

/// The shutter keys in the whole app, with the canvas in front.
void main() {
  useTempConfigDir();

  late FakeShutters fake;
  setUp(() {
    fake = FakeShutters()
      ..rawResponses.addAll({
        'QTS': '00',
        'QVX:SEFS1': 'SEFS1=0.0',
        'QVX:SEFS2': 'SEFS2=0.0',
      });
  });

  List<String> sentTo(String ip) => [
    for (final (i, cmd) in fake.sentCommands)
      if (i == ip) cmd,
  ];

  /// The app with [count] projectors, all selected.
  Future<void> pumpSelected(WidgetTester tester, {int count = 2}) async {
    for (var i = 1; i <= count; i++) {
      fake.pollResults['10.0.0.$i'] = (ProbeResult.online, telemetry());
    }
    await pumpApp(tester, fake);
    final c = appContainer(tester);
    c.read(workspaceProvider.notifier).setNodes([
      for (var i = 1; i <= count; i++) node('$i', x: 40.0 + 160 * (i - 1)),
    ]);
    c.read(selectionProvider.notifier).set({
      for (var i = 1; i <= count; i++) '$i',
    });
    await tester.pumpAndSettle();
  }

  // Found by their words and pressed by their keys, so the list can not say
  // anything else than what the keys do.
  final rows = [
    for (final s in shortcutSections(macOS: false))
      for (final e in s.entries)
        if (e.description.contains('the shutter')) e,
  ];

  test('the list has the shutter keys', () {
    expect(
      {for (final r in rows) r.inputs.single.label: r.description},
      {
        'O': 'Open the shutter',
        'I': 'Close the shutter',
        'P': 'Toggle the shutter',
      },
    );
  });

  for (final row in rows) {
    final key = row.inputs.single.label;
    testWidgets('$key does what its row says: ${row.description}', (
      tester,
    ) async {
      await pumpSelected(tester);
      await tester.sendKeyEvent(
        LogicalKeyboardKey(key.toLowerCase().codeUnitAt(0)),
      );
      await tester.pumpAndSettle();
      final expected = switch (row.description.split(' ').first) {
        'Open' => 'OSH:0',
        'Close' => 'OSH:1',
        'Toggle' => 'OSH',
        final verb => fail('no command for $verb'),
      };
      expect(sentTo('10.0.0.1'), [expected]);
      expect(sentTo('10.0.0.2'), [expected]);
    });
  }

  group('P', () {
    Future<void> pressP(WidgetTester tester) async {
      await tester.sendKeyEvent(LogicalKeyboardKey.keyP);
      await tester.pumpAndSettle();
    }

    void ask(WidgetTester tester, ConfirmWhen when) => appContainer(tester)
        .read(appSettingsProvider.notifier)
        .setConfirmations(
          const ConfirmationPolicy().withDesktop(ConfirmGroup.shutter, when),
        );

    final dialog = find.byType(ConfirmDialog<bool>);
    const line = 'Open shutters close, closed ones open.';

    testWidgets('flips each shutter of a mixed selection, and the cards show '
        'it', (tester) async {
      fake.closed.add('10.0.0.2');
      await pumpSelected(tester);
      await pressP(tester);
      expect(fake.sentCommands, [('10.0.0.1', 'OSH'), ('10.0.0.2', 'OSH')]);
      expect(
        [
          for (final n in appContainer(tester).read(workspaceProvider))
            n.shutterStatus,
        ],
        [ShutterStatus.closed, ShutterStatus.open],
      );
    });

    testWidgets('acts once however long it is held', (tester) async {
      await pumpSelected(tester);
      await tester.sendKeyDownEvent(LogicalKeyboardKey.keyP);
      for (var i = 0; i < 5; i++) {
        await tester.sendKeyRepeatEvent(LogicalKeyboardKey.keyP);
        await tester.pump(const Duration(milliseconds: 40));
      }
      await tester.sendKeyUpEvent(LogicalKeyboardKey.keyP);
      await tester.pumpAndSettle();
      expect(sentTo('10.0.0.1'), ['OSH']);
      expect(sentTo('10.0.0.2'), ['OSH']);
    });

    testWidgets('sends nothing with Shift or without a selection', (
      tester,
    ) async {
      await pumpSelected(tester);
      await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
      await pressP(tester);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
      appContainer(tester).read(selectionProvider.notifier).clear();
      await pressP(tester);
      expect(fake.sentCommands, isEmpty);
    });

    testWidgets('works in Alignment mode, on the focused projector', (
      tester,
    ) async {
      await pumpSelected(tester);
      final mode = appContainer(tester).read(alignmentProvider.notifier);
      await mode.enter();
      await tester.pumpAndSettle();
      fake.sentCommands.clear();
      await pressP(tester);
      expect(fake.sentCommands, [('10.0.0.1', 'OSH')]);
      await mode.exit();
      await tester.pumpAndSettle();
      expect(fake.closed, isEmpty);
    });

    testWidgets('asks for one projector when the choice is Always', (
      tester,
    ) async {
      await pumpSelected(tester, count: 1);
      ask(tester, ConfirmWhen.always);
      await pressP(tester);
      expect(find.text('Toggle the shutter?'), findsOneWidget);
      expect(find.text(line), findsNothing);
      expect(fake.sentCommands, isEmpty);
      // The key that is still held is no second question and no answer.
      await tester.sendKeyRepeatEvent(LogicalKeyboardKey.keyP);
      await tester.pumpAndSettle();
      expect(dialog, findsOneWidget);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(fake.sentCommands, isEmpty);
    });

    testWidgets('asks for several by the choice, with what happens to '
        'each', (tester) async {
      await pumpSelected(tester, count: 5);
      ask(tester, ConfirmWhen.twoOrMore);
      await pressP(tester);
      expect(find.text('Toggle the shutter on 5 projectors?'), findsOneWidget);
      expect(find.text(line), findsOneWidget);
      expect(
        find.descendant(
          of: dialog,
          matching: find.byIcon(Icons.visibility_off_outlined),
        ),
        findsOneWidget,
      );
      final question = tester.widget<ConfirmDialog<bool>>(dialog);
      expect(question.destructive, isTrue);
      // Past the double-click lock of a fresh question.
      await tester.pump(const Duration(milliseconds: 600));
      await tester.tap(
        find.widgetWithText(FilledButton, 'Toggle shutter'),
        kind: PointerDeviceKind.mouse,
      );
      await tester.pumpAndSettle();
      expect(fake.sentCommands, [
        for (var i = 1; i <= 5; i++) ('10.0.0.$i', 'OSH'),
      ]);
      await tester.pump(const Duration(seconds: 1));
    });

    testWidgets('does not ask for one when the choice is 2 or more, nor for '
        'several when it is Never', (tester) async {
      await pumpSelected(tester);
      await pressP(tester);
      expect(dialog, findsNothing);
      expect(fake.sentCommands, hasLength(2));

      ask(tester, ConfirmWhen.twoOrMore);
      appContainer(tester).read(selectionProvider.notifier).set({'1'});
      await tester.pumpAndSettle();
      await pressP(tester);
      expect(dialog, findsNothing);
      expect(fake.sentCommands, hasLength(3));
    });
  });

  testWidgets('a custom command with the text OSH shows the state that was '
      'read', (tester) async {
    await pumpSelected(tester, count: 1);
    final c = appContainer(tester);
    c.read(customCommandsProvider.notifier).add('Blink', 'OSH');
    await tester.pumpAndSettle();
    final id = c.read(customCommandsProvider).single.id;
    final run = find.byKey(ValueKey('run-$id'));
    await tester.tap(find.text('Panel'), kind: PointerDeviceKind.mouse);
    await tester.pumpAndSettle();
    await tester.ensureVisible(run);
    await tester.tap(run, kind: PointerDeviceKind.mouse);
    await tester.pumpAndSettle();
    expect(fake.sentCommands, [('10.0.0.1', 'OSH')]);
    expect(
      c.read(workspaceProvider).single.shutterStatus,
      ShutterStatus.closed,
    );
  });
}
