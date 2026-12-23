import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:projector_grid/core/services/panasonic_protocol_service.dart';
import 'package:projector_grid/features/workspace/domain/command_panel.dart';
import 'package:projector_grid/features/workspace/presentation/providers/command_panel_provider.dart';
import 'package:projector_grid/features/workspace/presentation/providers/selection_provider.dart';
import 'package:projector_grid/features/workspace/presentation/providers/workspace_provider.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/common/focus_hold.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/common/ring_focus.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/control_bar/control_bar_parts.dart';

import '../helpers/app_fonts.dart';
import '../helpers/app_harness.dart';
import '../helpers/desktop_input.dart';
import '../helpers/fake_protocol_service.dart';
import '../helpers/provider_harness.dart';
import '../helpers/test_config_dir.dart';
import '../helpers/workspace_button_ring.dart';

void main() {
  useTempConfigDir();
  setUpAll(loadAppFonts);

  final button = find.byType(OutlinedButton);

  /// A lone button in a hold, on or off, in a tab that is [shown] or not.
  Future<void> pumpHold(
    WidgetTester tester, {
    required bool on,
    bool shown = true,
  }) => tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: IndexedStack(
          index: shown ? 0 : 1,
          children: [
            FocusHold(
              change: on,
              radius: RingFocus.buttonRadius,
              child: OutlinedButton(
                onPressed: on ? () {} : null,
                child: const Text('Send'),
              ),
            ),
            const SizedBox(),
          ],
        ),
      ),
    ),
  );

  testWidgets('a panel item keeps the keyboard when its Set goes off', (
    tester,
  ) async {
    final fake = FakeProtocolService();
    void model(String name) => fake.pollResults['10.0.0.1'] = (
      ProbeResult.online,
      telemetry(modelName: name),
    );
    model('PT-RQ7');
    await pumpApp(tester, fake);
    final container = appContainer(tester);
    container.read(workspaceProvider.notifier).setNodes([
      node('1').copyWith(name: 'PT-RQ7'),
    ]);
    container.read(selectionProvider.notifier).set({'1'});
    container
        .read(commandPanelProvider.notifier)
        .edit(
          (_) => const CommandPanel(
            page: 'p-1',
            pages: [
              PanelPage(
                id: 'p-1',
                name: 'Show',
                cards: [
                  PanelCard(
                    id: 'c-1',
                    title: 'Kinds',
                    items: [
                      PanelItem(id: 'x', entry: 'aspect'),
                      PanelItem(id: 'd', entry: 'lens-memory-save'),
                    ],
                  ),
                ],
              ),
            ],
          ),
        );
    await tester.pumpAndSettle();
    await tester.tap(
      find.descendant(
        of: find.byKey(const ValueKey('control-bar-tabs')),
        matching: find.text('Panel'),
      ),
      kind: PointerDeviceKind.mouse,
    );
    await tester.pumpAndSettle();
    Future<void> poll(String name) {
      model(name);
      return container.read(workspaceProvider.notifier).refreshAll();
    }

    await expectHeldWhenOff(
      tester,
      control: find.descendant(
        of: find.byKey(const ValueKey('panel-choice-d')),
        matching: find.byType(CommandButton),
      ),
      // An RZ970 has no lens memories.
      turnOff: () => poll('PT-RZ970'),
      turnOn: () => poll('PT-RQ7'),
      list: find.byKey(const ValueKey('panel-choice-x')),
      // The name above the list. The card's title is a button, its fold.
      blank: find.text('Aspect'),
      traces: () => [
        ...fake.sentCommands,
        container.read(commandPanelProvider),
      ],
    );
  });

  testWidgets('a screen reader meets the hold only while it has the focus', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    final focused = find.semantics.byPredicate(
      (node) => node.flagsCollection.isFocused == Tristate.isTrue,
    );
    final stops = find.semantics.byAction(SemanticsAction.focus);

    await pumpHold(tester, on: true);
    expect(stops.evaluate().single.label, 'Send');

    expect(await tabOnto(tester, button), isTrue);
    await tester.pumpAndSettle();
    expect(focused.evaluate().single.label, 'Send');

    await pumpHold(tester, on: false);
    await tester.pumpAndSettle();
    expect(isHeldAt(tester, button), isTrue);
    expect(focused, findsOne);
    semantics.dispose();
  });

  testWidgets('the focus goes back to the control, else to its hold, else '
      'nowhere', (tester) async {
    await pumpHold(tester, on: true);
    expect(await tabOnto(tester, button), isTrue);
    final node = FocusManager.instance.primaryFocus!;
    expect(FocusHold.returnTarget(node), node);

    await pumpHold(tester, on: false);
    await tester.pumpAndSettle();
    expect(FocusHold.returnTarget(node), FocusManager.instance.primaryFocus);
    expect(isHeldAt(tester, button), isTrue);

    // On a tab that is not shown neither can take it.
    await pumpHold(tester, on: false, shown: false);
    await tester.pumpAndSettle();
    expect(FocusHold.returnTarget(node), isNull);

    await tester.pumpWidget(const SizedBox());
    expect(FocusHold.returnTarget(node), isNull);
  });
}
