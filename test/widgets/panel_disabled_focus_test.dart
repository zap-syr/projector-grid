import 'dart:ui';

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:projector_grid/core/services/panasonic_protocol_service.dart';
import 'package:projector_grid/features/workspace/domain/command_panel.dart';
import 'package:projector_grid/features/workspace/domain/command_panel_edit.dart';
import 'package:projector_grid/features/workspace/domain/projector_node.dart';
import 'package:projector_grid/features/workspace/presentation/providers/command_panel_provider.dart';
import 'package:projector_grid/features/workspace/presentation/providers/selection_provider.dart';
import 'package:projector_grid/features/workspace/presentation/providers/workspace_provider.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/common/confirm_dialog.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/common/focus_ring.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/control_bar/control_bar_parts.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/projector_workspace.dart';

import '../helpers/app_fonts.dart';
import '../helpers/app_harness.dart';
import '../helpers/fake_protocol_service.dart';
import '../helpers/provider_harness.dart';
import '../helpers/test_config_dir.dart';

/// Projector 1 takes every item here but Auto setup; the RZ970 at 2 takes
/// Auto setup alone; the MZ670 at 3 has a shorter list of picture modes.
const _models = ['PT-RQ7', 'PT-RZ970', 'PT-MZ670'];

const _items = [
  PanelItem(id: 'a', entry: 'auto-setup', osc: 'auto-setup'),
  PanelItem(id: 't', entry: 'quad-pixel-drive', osc: 'qpd'),
  PanelItem(
    id: 'b',
    entry: 'lens-memory-load',
    show: PanelShow.buttons,
    options: ['memory-1', 'memory-2'],
    osc: 'load',
  ),
  PanelItem(id: 'd', entry: 'lens-memory-save', osc: 'save'),
  PanelItem(id: 'm', entry: 'picture-mode', osc: 'mode'),
  PanelItem(id: 'v', entry: 'hlg-system-gamma', value: 120, osc: 'hlg'),
  PanelItem(id: 's', entry: 'periphery-focus', osc: 'periphery'),
];

CommandPanel _panel(List<PanelItem> items) => CommandPanel(
  page: 'p-1',
  pages: [
    PanelPage(
      id: 'p-1',
      name: 'Show',
      cards: [PanelCard(id: 'c-1', title: 'Kinds', icon: 'tune', items: items)],
    ),
  ],
);

/// A control and the item it is in.
const _targets = {
  'panel-action-a': 'a',
  'panel-on-t': 't',
  'panel-off-t': 't',
  'panel-option-b-memory-1': 'b',
  'panel-choice-d': 'd',
  'panel-choice-d/send': 'd',
  'panel-value-minus-v': 'v',
  'panel-value-field-v': 'v',
  'panel-value-plus-v': 'v',
  'panel-value-set-v': 'v',
  'panel-step-minus-s': 's',
  'panel-step-plus-s': 's',
};

void main() {
  useTempConfigDir();
  setUpAll(loadAppFonts);

  late FakeProtocolService fake;
  late ProviderContainer container;

  /// The app with the three projectors, [select] of them selected, and the
  /// Panel tab open.
  Future<void> open(
    WidgetTester tester, {
    Set<String> select = const {'1'},
    List<PanelItem> items = _items,
    String? first,
  }) async {
    fake = FakeProtocolService()
      // Alignment mode reads the shutter and the test pattern before it takes a
      // projector.
      ..rawResponses.addAll({'QSH': '0', 'QTS': '00'})
      // The values the items show; nothing to read turns a Set off.
      ..rawResponses.addAll({
        'QVX:QPDI1': 'QPDI1=+00001',
        'QPM': 'STD',
        'QVX:HLGS1': 'HLGS1=1.20',
      });
    final models = [first ?? _models.first, ..._models.skip(1)];
    for (final (i, model) in models.indexed) {
      fake.pollResults['10.0.0.${i + 1}'] = (
        ProbeResult.online,
        telemetry(modelName: model),
      );
    }
    await pumpApp(tester, fake);
    container = appContainer(tester);
    container.read(workspaceProvider.notifier).setNodes([
      for (final (i, model) in models.indexed)
        node('${i + 1}', x: 40 + 340.0 * i).copyWith(
          name: model,
          connectionStatus: ConnectionStatus.connected,
          powerStatus: PowerStatus.on,
        ),
    ]);
    container.read(selectionProvider.notifier).set(select);
    container.read(commandPanelProvider.notifier).edit((_) => _panel(items));
    await tester.pumpAndSettle();
    await tester.tap(
      find.descendant(
        of: find.byKey(const ValueKey('control-bar-tabs')),
        matching: find.text('Panel'),
      ),
      kind: PointerDeviceKind.mouse,
    );
    await tester.pumpAndSettle();
  }

  /// What has the keyboard: the key of the panel control or item, with
  /// `/send` for the send button of a dropdown; else the focus node's name.
  String focused() {
    final node = FocusManager.instance.primaryFocus;
    final context = node?.context;
    if (context == null) return 'nothing';
    String? found;
    var button = false;
    context.visitAncestorElements((e) {
      if (e.widget is CommandButton) button = true;
      final key = e.widget.key;
      if (key is ValueKey<String> && key.value.startsWith('panel-')) {
        found = key.value;
        return false;
      }
      return true;
    });
    final key = found;
    if (key == null) return node!.debugLabel ?? node.toString();
    return key.startsWith('panel-choice-') && button ? '$key/send' : key;
  }

  Future<void> press(WidgetTester tester, LogicalKeyboardKey key) async {
    await tester.sendKeyEvent(key);
    await tester.pumpAndSettle();
  }

  Future<String> tab(WidgetTester tester, {bool back = false}) async {
    if (back) await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    await press(tester, LogicalKeyboardKey.tab);
    if (back) await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    await tester.pumpAndSettle();
    return focused();
  }

  Future<void> tabTo(WidgetTester tester, String target) async {
    final seen = <String>[];
    for (var i = 0; i < 150; i++) {
      final at = await tab(tester);
      if (at == target) return;
      seen.add(at);
    }
    fail('Tab never reached $target: $seen');
  }

  Future<void> chord(WidgetTester tester, LogicalKeyboardKey key) async {
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await press(tester, key);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pumpAndSettle();
  }

  Future<void> choose(WidgetTester tester, Set<String> ids) async {
    container.read(selectionProvider.notifier).set(ids);
    await tester.pumpAndSettle();
  }

  /// A poll that reads [model] at projector [i].
  Future<void> poll(WidgetTester tester, int i, String model) async {
    fake.pollResults['10.0.0.$i'] = (
      ProbeResult.online,
      telemetry(modelName: model),
    );
    // Not `refreshNode`: it drops a second call within 8 s.
    await container.read(workspaceProvider.notifier).refreshAll();
    await tester.pumpAndSettle();
  }

  CommandPanel panel() => container.read(commandPanelProvider);
  bool folded() => panel().pages.single.cards.single.collapsed;

  /// The controls sent since the panel was drawn, without the queries of
  /// Alignment mode and the polls.
  List<String> sent() => [
    for (final (_, command) in fake.sentCommands) command,
  ];

  Future<void> click(
    WidgetTester tester,
    Finder finder, {
    int buttons = kPrimaryButton,
  }) async {
    await tester.tap(finder, kind: PointerDeviceKind.mouse, buttons: buttons);
    await tester.pumpAndSettle();
  }

  Future<void> clickCanvas(WidgetTester tester) async {
    await tester.tapAt(
      tester.getCenter(find.byType(ProjectorWorkspace)) + const Offset(0, 250),
      kind: PointerDeviceKind.mouse,
    );
    await tester.pumpAndSettle();
  }

  Finder byKey(String key) => find.byKey(ValueKey(key));
  Finder question() => find.byType(ConfirmDialog<bool>);
  Finder rows() => find.byType(MenuItemButton);

  for (final how in ['Escape', 'the keyboard', 'the mouse']) {
    testWidgets('a button goes off behind its own question, closed by $how: '
        'the item takes over', (tester) async {
      await open(tester);
      await tabTo(tester, 'panel-choice-d/send');
      await press(tester, LogicalKeyboardKey.enter);
      expect(question(), findsOneWidget);
      fake.sentCommands.clear();

      await poll(tester, 1, 'PT-RZ970');
      switch (how) {
        case 'Escape':
          await press(tester, LogicalKeyboardKey.escape);
        case 'the keyboard':
          await press(tester, LogicalKeyboardKey.tab);
          await press(tester, LogicalKeyboardKey.enter);
        case 'the mouse':
          final dialog = tester.widget<ConfirmDialog<bool>>(question());
          await click(
            tester,
            find.descendant(
              of: question(),
              matching: find.text(dialog.actions.last.label),
            ),
          );
      }

      expect(question(), findsNothing);
      expect(focused(), 'panel-item-d');
      await press(tester, LogicalKeyboardKey.space);
      await press(tester, LogicalKeyboardKey.enter);
      expect(sent(), isEmpty);
      expect(question(), findsNothing);
    });
  }

  for (final offFirst in [false, true]) {
    testWidgets('a button that is on when its question closes gets the focus '
        'back${offFirst ? ', also after a time off' : ''}', (tester) async {
      await open(tester);
      await tabTo(tester, 'panel-choice-d/send');
      await press(tester, LogicalKeyboardKey.enter);

      if (offFirst) {
        await poll(tester, 1, 'PT-RZ970');
        await poll(tester, 1, 'PT-RQ7');
      }
      await press(tester, LogicalKeyboardKey.escape);

      expect(focused(), 'panel-choice-d/send');
    });
  }

  testWidgets('a button goes off behind a card\'s menu', (tester) async {
    await open(tester);
    await tabTo(tester, 'panel-on-t');
    await click(tester, find.text('10.0.0.1').first, buttons: kSecondaryButton);
    expect(rows(), findsWidgets);
    fake.sentCommands.clear();

    await poll(tester, 1, 'PT-RZ970');
    await press(tester, LogicalKeyboardKey.escape);

    expect(rows(), findsNothing);
    expect(focused(), 'panel-item-t');
    await press(tester, LogicalKeyboardKey.space);
    expect(sent(), isEmpty);
  });

  /// A toggle that an RZ970 lacks and a list it has as the RQ7 does.
  const withAspect = [
    PanelItem(id: 't', entry: 'quad-pixel-drive', osc: 'qpd'),
    PanelItem(id: 'x', entry: 'aspect', osc: 'aspect'),
  ];

  for (final how in ['a click outside it', 'Escape']) {
    testWidgets('a button goes off behind another item\'s list, closed by '
        '$how', (tester) async {
      await open(tester, items: withAspect);
      await tabTo(tester, 'panel-on-t');
      await click(tester, byKey('panel-choice-x'));
      expect(rows(), findsWidgets);

      await poll(tester, 1, 'PT-RZ970');
      expect(rows(), findsWidgets);
      if (how == 'Escape') {
        await press(tester, LogicalKeyboardKey.escape);
      } else {
        await click(tester, byKey('panel-card-c-1'));
      }

      expect(rows(), findsNothing);
      // A key leaves the focus on the list's own dropdown; a click gives it
      // back to the item it came from.
      expect(focused(), how == 'Escape' ? 'panel-choice-x' : 'panel-item-t');
    });
  }

  testWidgets('a click on the canvas that closes a list keeps the canvas, '
      'whatever went off behind the list', (tester) async {
    await open(tester, items: withAspect);
    await tabTo(tester, 'panel-on-t');
    await click(tester, byKey('panel-choice-x'));
    await poll(tester, 1, 'PT-RZ970');

    await clickCanvas(tester);

    expect(rows(), findsNothing);
    expect(focused(), 'canvas');
  });

  for (final arrows in [false, true]) {
    testWidgets(
      arrows
          ? 'arrow keys in a list the mouse opened make it a keyboard list: '
                'the item takes over'
          : 'a list opened by the mouse changes: the canvas keeps the keyboard',
      (tester) async {
        await open(tester);
        await clickCanvas(tester);
        await choose(tester, {'1'});
        final canvas = FocusManager.instance.primaryFocus;
        await click(tester, byKey('panel-choice-m'));
        expect(rows(), findsWidgets);
        if (arrows) await press(tester, LogicalKeyboardKey.arrowDown);

        await poll(tester, 1, 'PT-MZ670');

        if (arrows) {
          expect(focused(), 'panel-item-m');
          return;
        }
        expect(FocusManager.instance.primaryFocus, canvas);
        await chord(tester, LogicalKeyboardKey.keyA);
        expect(container.read(selectionProvider), {'1', '2', '3'});
      },
    );
  }

  testWidgets('a number field clicked with the mouse and left alone goes '
      'off: the canvas keeps the keyboard', (tester) async {
    await open(tester);
    await clickCanvas(tester);
    await choose(tester, {'1'});
    await click(tester, byKey('panel-value-field-v'));
    expect(focused(), 'panel-value-field-v');

    await poll(tester, 1, 'PT-RZ970');

    expect(focused(), 'canvas');
  });

  testWidgets('a number typed into a clicked field goes off: the item takes '
      'the keyboard', (tester) async {
    await open(tester);
    await click(tester, byKey('panel-value-field-v'));
    await press(tester, LogicalKeyboardKey.digit1);

    await poll(tester, 1, 'PT-RZ970');

    expect(focused(), 'panel-item-v');
  });

  /// What [ring] paints, from its own corner: the outer edge and the corner
  /// radius of its line.
  (Rect, double) painted(WidgetTester tester, Finder ring) {
    final paint = tester.widget<CustomPaint>(
      find.descendant(of: ring, matching: find.byType(CustomPaint)).first,
    );
    final canvas = TestRecordingCanvas();
    paint.foregroundPainter!.paint(canvas, tester.getSize(ring));
    final line =
        canvas.invocations.single.invocation.positionalArguments.first as RRect;
    return (line.outerRect.inflate(FocusRing.width / 2), line.tlRadiusX);
  }

  Finder firstRing(Finder of) =>
      find.descendant(of: of, matching: find.byType(FocusRing)).first;

  const ringItems = [
    PanelItem(id: 't', entry: 'quad-pixel-drive', osc: 'qpd'),
    PanelItem(id: 'a', entry: 'auto-setup', osc: 'auto-setup'),
    PanelItem(id: 'u', entry: 'quad-pixel-drive', osc: 'qpd-2'),
  ];

  for (final found in [false, true]) {
    testWidgets('the ring around a switched-off item stays in its card'
        '${found ? ', in a find result' : ''}', (tester) async {
      await open(tester, items: ringItems);
      final card = found ? 'panel-found-card-c-1' : 'panel-card-c-1';
      if (found) {
        await click(tester, byKey('panel-menu'));
        await click(tester, byKey('panel-menu-search'));
        await tester.enterText(byKey('panel-find-field'), 'quad');
        await tester.pumpAndSettle();
      }

      // The first and the last item of the card.
      for (final id in ['t', 'u']) {
        await choose(tester, {'1'});
        await tabTo(tester, 'panel-on-$id');
        await choose(tester, {'2'});
        expect(focused(), 'panel-item-$id');

        final item = find.descendant(
          of: byKey(card),
          matching: byKey('panel-item-$id'),
        );
        final ring = firstRing(item);
        final box = tester.getRect(ring);
        final (local, radius) = painted(tester, ring);
        // 2 px away and 2 px wide, 3 px more at the two ends.
        expect(local, Rect.fromLTRB(-7, -4, box.width + 7, box.height + 4));
        expect(radius, 8 + 3);
        final line = local.shift(box.topLeft);
        final around = tester.getRect(byKey(card));
        // The card's box includes its 1 px border: 5 px stay inside it.
        expect(line.left - around.left, 6);
        expect(around.right - line.right, 6);
        expect(line.bottom, lessThan(around.bottom));
      }
    });
  }

  testWidgets('the ring around a switched-off Action is the button\'s own', (
    tester,
  ) async {
    await open(tester, select: {'2'}, items: ringItems);
    await tabTo(tester, 'panel-action-a');
    final own = painted(tester, firstRing(byKey('panel-action-a')));

    await choose(tester, {'1'});

    expect(focused(), 'panel-item-a');
    expect(painted(tester, firstRing(byKey('panel-item-a'))), own);
    expect(own.$2, commandButtonRadius + 3);
  });

  for (final MapEntry(key: target, value: id) in _targets.entries) {
    testWidgets('$target goes off under the focus: the item keeps it, and '
        'nothing is pressed', (tester) async {
      // Auto setup is the one item the RQ7 lacks.
      final takes = id == 'a' ? '2' : '1';
      final lacks = id == 'a' ? '1' : '2';
      await open(tester, select: {takes});
      await tabTo(tester, target);
      fake.sentCommands.clear();

      await choose(tester, {lacks});

      expect(focused(), 'panel-item-$id');
      await press(tester, LogicalKeyboardKey.enter);
      await press(tester, LogicalKeyboardKey.space);
      expect(sent(), isEmpty);
      expect(folded(), isFalse);

      // Back in order, nothing goes out by itself and the focus has stayed.
      await choose(tester, {takes});
      expect(focused(), 'panel-item-$id');
      expect(sent(), isEmpty);
    });
  }

  testWidgets('Tab and Shift+Tab go on from the item', (tester) async {
    await open(tester);
    await tabTo(tester, 'panel-on-t');
    await choose(tester, {'2'});
    expect(focused(), 'panel-item-t');

    // Every control after it but Auto setup's is off too, and Shift+Tab gets
    // to that one, which is before it.
    expect(await tab(tester, back: true), 'panel-action-a');

    await choose(tester, {'1'});
    await tabTo(tester, 'panel-on-t');
    await choose(tester, {'2'});
    await choose(tester, {'1'});
    // Working again, Tab goes into the item.
    expect(await tab(tester), 'panel-on-t');
  });

  for (final (name, key) in [
    ('Enter', LogicalKeyboardKey.enter),
    ('Space', LogicalKeyboardKey.space),
  ]) {
    testWidgets('a held $name presses nothing once its button is off', (
      tester,
    ) async {
      await open(tester);
      await tabTo(tester, 'panel-on-t');
      fake.sentCommands.clear();

      await tester.sendKeyDownEvent(key);
      await tester.pumpAndSettle();
      await poll(tester, 1, 'PT-RZ970');
      for (var i = 0; i < 4; i++) {
        await tester.sendKeyRepeatEvent(key);
        await tester.pump(const Duration(milliseconds: 30));
      }
      await tester.sendKeyUpEvent(key);
      await tester.pumpAndSettle();

      expect(focused(), 'panel-item-t');
      expect(sent(), ['VXX:QPDI1=+00001'], reason: 'the press itself, once');
      expect(folded(), isFalse);
    });
  }

  testWidgets('Alignment mode started from the Set of a dangerous item leaves '
      'the focus on that item', (tester) async {
    // Nothing selected, so every control is on; Ctrl+L selects the first
    // projector, which has no lens memories.
    await open(
      tester,
      select: const {},
      items: const [
        PanelItem(id: 'd', entry: 'lens-memory-save', osc: 'save'),
        PanelItem(id: 'a', entry: 'auto-setup', osc: 'auto-setup'),
      ],
    );
    await poll(tester, 1, 'PT-RZ970');
    await tabTo(tester, 'panel-choice-d/send');
    fake.sentCommands.clear();

    await chord(tester, LogicalKeyboardKey.keyL);

    expect(container.read(selectionProvider), {'1'});
    expect(focused(), 'panel-item-d');
    await press(tester, LogicalKeyboardKey.space);
    expect(sent().where((c) => c.startsWith('VXX:')), isEmpty);
    await chord(tester, LogicalKeyboardKey.keyL);
  });

  testWidgets('a dropdown whose list changes under the focus', (tester) async {
    await open(tester);
    await tabTo(tester, 'panel-choice-m');

    await poll(tester, 1, 'PT-MZ670');

    expect(focused(), 'panel-item-m');
    await press(tester, LogicalKeyboardKey.enter);
    expect(find.byType(MenuItemButton), findsNothing);
    // Tab goes on into the item.
    expect(await tab(tester), 'panel-choice-m');
  });

  testWidgets('an open list whose items change', (tester) async {
    await open(tester);
    await tabTo(tester, 'panel-choice-m');
    await press(tester, LogicalKeyboardKey.enter);
    await press(tester, LogicalKeyboardKey.arrowDown);
    expect(find.byType(MenuItemButton), findsWidgets);
    fake.sentCommands.clear();

    await poll(tester, 1, 'PT-MZ670');

    expect(tester.takeException(), isNull);
    expect(focused(), 'panel-item-m');
    await press(tester, LogicalKeyboardKey.enter);
    expect(findPanelItem(panel(), 'm')!.pick, isNull);
    expect(sent(), isEmpty);
  });

  testWidgets('a pick from the list leaves the focus on the dropdown', (
    tester,
  ) async {
    // A stored pick the RQ7 lacks, so the pick also takes an item off the
    // list.
    await open(
      tester,
      items: const [
        PanelItem(id: 'm', entry: 'picture-mode', pick: 'user', osc: 'mode'),
      ],
    );
    await poll(tester, 1, 'PT-RZ570');
    await tabTo(tester, 'panel-choice-m');
    await press(tester, LogicalKeyboardKey.enter);
    await press(tester, LogicalKeyboardKey.arrowDown);
    await press(tester, LogicalKeyboardKey.enter);

    expect(findPanelItem(panel(), 'm')!.pick, isNot('user'));
    expect(focused(), 'panel-choice-m');
  });

  testWidgets('one button of a group goes off, the others stay', (
    tester,
  ) async {
    // An RZ770 has both modes.
    await open(
      tester,
      first: 'PT-RZ770',
      items: const [
        PanelItem(
          id: 'm',
          entry: 'picture-mode',
          show: PanelShow.buttons,
          options: ['rec-709', 'user'],
          osc: 'mode',
        ),
      ],
    );
    // By way of the other button, which would else take the focus back and
    // send on the next press.
    await tabTo(tester, 'panel-option-m-rec-709');
    await tabTo(tester, 'panel-option-m-user');
    fake.sentCommands.clear();

    await poll(tester, 1, 'PT-RZ570');

    expect(focused(), 'panel-item-m');
    await press(tester, LogicalKeyboardKey.enter);
    await press(tester, LogicalKeyboardKey.space);
    expect(sent(), isEmpty);
  });

  testWidgets('a number changed elsewhere turns + off under the focus', (
    tester,
  ) async {
    // Two projectors: the number is the one the panel remembers.
    await open(tester, select: {'1', '3'});
    await tabTo(tester, 'panel-value-plus-v');
    fake.sentCommands.clear();

    // The top of its range.
    container.read(commandPanelProvider.notifier).setValue('v', 162);
    await tester.pumpAndSettle();

    expect(focused(), 'panel-item-v');
    await press(tester, LogicalKeyboardKey.space);
    expect(findPanelItem(panel(), 'v')!.value, 162);
    expect(sent(), isEmpty);
  });

  testWidgets('a find result keeps the focus the same way', (tester) async {
    await open(tester);
    Future<void> tap(String key) async {
      await tester.tap(
        find.byKey(ValueKey(key)),
        kind: PointerDeviceKind.mouse,
      );
      await tester.pumpAndSettle();
    }

    await tap('panel-menu');
    await tap('panel-menu-search');
    await tester.enterText(
      find.byKey(const ValueKey('panel-find-field')),
      'quad',
    );
    await tester.pumpAndSettle();
    await tabTo(tester, 'panel-on-t');
    fake.sentCommands.clear();

    await choose(tester, {'2'});

    expect(focused(), 'panel-item-t');
    await press(tester, LogicalKeyboardKey.enter);
    expect(sent(), isEmpty);
  });

  for (final how in ['Escape', 'its close button']) {
    for (final inResults in [false, true]) {
      testWidgets(
        'the find bar closed by $how after the control that opened it went '
        'off${inResults ? ', with the keyboard on its result' : ''}: the item '
        'takes over',
        (tester) async {
          await open(tester);
          await tabTo(tester, 'panel-on-t');
          await chord(tester, LogicalKeyboardKey.keyF);
          if (inResults) {
            await tester.enterText(byKey('panel-find-field'), 'quad');
            await tester.pumpAndSettle();
            await tabTo(tester, 'panel-on-t');
          }
          fake.sentCommands.clear();

          await poll(tester, 1, 'PT-RZ970');
          if (how == 'Escape') {
            await press(tester, LogicalKeyboardKey.escape);
          } else {
            await click(tester, byKey('panel-find-close'));
          }

          expect(byKey('panel-found-card-c-1'), findsNothing);
          expect(focused(), 'panel-item-t');
          await press(tester, LogicalKeyboardKey.space);
          await press(tester, LogicalKeyboardKey.enter);
          expect(sent(), isEmpty);
        },
      );
    }
  }

  testWidgets('the find bar closed after what opened it was removed gives the '
      'focus to the panel menu', (tester) async {
    await open(tester);
    await tabTo(tester, 'panel-on-t');
    await chord(tester, LogicalKeyboardKey.keyF);
    container
        .read(commandPanelProvider.notifier)
        .edit((p) => removeItem(p, 't'));
    await tester.pumpAndSettle();

    await press(tester, LogicalKeyboardKey.escape);

    expect(focused(), 'panel-menu');
  });

  // The focus manager follows the app's state on a desktop only.
  Future<void> openOnDesktop(WidgetTester tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.windows;
    FocusManager.instance
        // ignore: invalid_use_of_visible_for_testing_member
        .listenToApplicationLifecycleChangesIfSupported();
    debugDefaultTargetPlatformOverride = null;
    await open(tester);
  }

  Future<void> appState(WidgetTester tester, AppLifecycleState state) async {
    tester.binding.handleAppLifecycleStateChanged(state);
    await tester.pumpAndSettle();
  }

  // A window may report its own focus too, on either side of the app's state.
  for (final view in [null, 'before', 'after']) {
    testWidgets('a control goes off while the app is inactive'
        '${view == null ? '' : ', the view focus told $view the state'}: the '
        'item takes over when it is back', (tester) async {
      await openOnDesktop(tester);
      await tabTo(tester, 'panel-on-t');
      fake.sentCommands.clear();

      Future<void> turn(AppLifecycleState state, ViewFocusState focus) async {
        void tellView() => tester.binding.handleViewFocusChanged(
          ViewFocusEvent(
            viewId: tester.view.viewId,
            state: focus,
            direction: ViewFocusDirection.undefined,
          ),
        );
        if (view == 'before') tellView();
        tester.binding.handleAppLifecycleStateChanged(state);
        if (view == 'after') tellView();
        await tester.pumpAndSettle();
      }

      await turn(AppLifecycleState.inactive, ViewFocusState.unfocused);
      await poll(tester, 1, 'PT-RZ970');
      await turn(AppLifecycleState.resumed, ViewFocusState.focused);

      expect(focused(), 'panel-item-t');
      await press(tester, LogicalKeyboardKey.space);
      expect(sent(), isEmpty);
      expect(await tab(tester), isNot('panel-item-t'));
    });
  }

  testWidgets('a control that is off only while the app is inactive gets the '
      'focus back', (tester) async {
    await openOnDesktop(tester);
    await tabTo(tester, 'panel-on-t');

    await appState(tester, AppLifecycleState.inactive);
    await poll(tester, 1, 'PT-RZ970');
    await poll(tester, 1, 'PT-RQ7');
    await appState(tester, AppLifecycleState.resumed);

    expect(focused(), 'panel-on-t');
  });
}
