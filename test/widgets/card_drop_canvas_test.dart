import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:projector_grid/core/theme/app_theme.dart';
import 'package:projector_grid/features/workspace/domain/projector_node.dart';
import 'package:projector_grid/features/workspace/presentation/providers/alignment_provider.dart';
import 'package:projector_grid/features/workspace/presentation/providers/project_provider.dart';
import 'package:projector_grid/features/workspace/presentation/providers/protocol_service_provider.dart';
import 'package:projector_grid/features/workspace/presentation/providers/selection_provider.dart';
import 'package:projector_grid/features/workspace/presentation/providers/workspace_provider.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/projector_card.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/projector_workspace.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/quick_status_popover.dart';

import '../helpers/fake_protocol_service.dart';
import '../helpers/provider_harness.dart';
import '../helpers/test_config_dir.dart';

class _FakeAlignment extends AlignmentNotifier {
  void show() =>
      state = state.copyWith(active: true, scope: {'1', '2'}, focusedId: '1');

  @override
  Future<void> exit() async => state = state.copyWith(active: false);
}

void main() {
  useTempConfigDir();

  late ProviderContainer container;

  Future<void> pumpCanvas(
    WidgetTester tester, {
    ThemeData? theme,
    bool alignment = false,
    TextEditingController? field,
    List<ProjectorNode>? nodes,
  }) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          protocolServiceProvider.overrideWithValue(FakeProtocolService()),
          if (alignment) alignmentProvider.overrideWith(_FakeAlignment.new),
        ],
        child: MaterialApp(
          theme: theme ?? AppTheme.darkTheme,
          home: Scaffold(
            body: field == null
                ? const ProjectorWorkspace()
                : Column(
                    children: [
                      // Stands for any field outside the canvas, like the
                      // control bar's.
                      TextField(
                        key: const ValueKey('outside'),
                        controller: field,
                      ),
                      const Expanded(child: ProjectorWorkspace()),
                    ],
                  ),
          ),
        ),
      ),
    );
    container = ProviderScope.containerOf(
      tester.element(find.byType(ProjectorWorkspace)),
    );
    container
        .read(workspaceProvider.notifier)
        .setNodes(nodes ?? [node('1', x: 40, y: 40), node('2', x: 400, y: 40)]);
    if (alignment) {
      (container.read(alignmentProvider.notifier) as _FakeAlignment).show();
    }
    await tester.pumpAndSettle();
  }

  Offset origin(WidgetTester tester) =>
      tester.getTopLeft(find.byType(ProjectorWorkspace));

  Offset cardTopLeft(WidgetTester tester, String id) =>
      tester.getTopLeft(find.byKey(ValueKey(id))) - origin(tester);

  Offset stored(String id) {
    final n = container.read(workspaceProvider).firstWhere((n) => n.id == id);
    return Offset(n.x, n.y);
  }

  /// Presses card [id] at [grab] (inside the card) and moves past the drag
  /// slop; the card then follows the pointer one to one.
  Future<TestGesture> startDrag(
    WidgetTester tester, {
    String id = '1',
    Offset grab = const Offset(70, 50),
  }) async {
    final gesture = await tester.startGesture(
      tester.getTopLeft(find.byKey(ValueKey(id))) + grab,
      kind: PointerDeviceKind.mouse,
    );
    await gesture.moveBy(const Offset(30, 0));
    await tester.pump();
    // The first update after the slop is the first move of the drag.
    await gesture.moveBy(const Offset(2, 0));
    await tester.pump();
    return gesture;
  }

  /// Moves the dragged card [id] to [target] (workspace coordinates).
  Future<void> dragTo(
    WidgetTester tester,
    TestGesture gesture,
    Offset target, {
    String id = '1',
  }) async {
    for (var i = 0; i < 40; i++) {
      final live = cardTopLeft(tester, id);
      final step = target - live;
      if (step.distance < 0.5) break;
      await gesture.moveBy(step * 0.5);
      await tester.pump();
    }
    await gesture.moveBy(target - cardTopLeft(tester, id));
    await tester.pump();
  }

  List<String> paintOrder(WidgetTester tester) => [
    for (final c in tester.widgetList<ProjectorCard>(
      find.byType(ProjectorCard),
    ))
      c.node.id,
  ];

  BoxShadow? raisedShadow(WidgetTester tester, String id) {
    final boxes = find.descendant(
      of: find.byKey(ValueKey(id)),
      matching: find.byWidgetPredicate((w) {
        if (w is! DecoratedBox) return false;
        final d = w.decoration;
        return d is BoxDecoration &&
            (d.boxShadow?.any((s) => s.blurRadius == 32) ?? false);
      }),
    );
    if (boxes.evaluate().isEmpty) return null;
    final d = tester.widget<DecoratedBox>(boxes.first).decoration;
    return (d as BoxDecoration).boxShadow!.firstWhere(
      (s) => s.blurRadius == 32,
    );
  }

  testWidgets('dragging a card onto another settles it beside it on release', (
    tester,
  ) async {
    await pumpCanvas(tester);
    final gesture = await startDrag(tester);
    await dragTo(tester, gesture, const Offset(400, 40));
    expect(cardTopLeft(tester, '1'), const Offset(400, 40));

    await gesture.up();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 65));
    final mid = cardTopLeft(tester, '1');
    expect(mid.dy, greaterThan(40), reason: 'sliding, not jumping');
    expect(mid.dy, lessThan(160));

    await tester.pumpAndSettle();
    expect(cardTopLeft(tester, '1'), const Offset(400, 160));
    expect(stored('1'), const Offset(400, 160));
    expect(stored('2'), const Offset(400, 40));
    final a = tester.getRect(find.byKey(const ValueKey('1')));
    final b = tester.getRect(find.byKey(const ValueKey('2')));
    expect(a.overlaps(b), isFalse);
    expect(container.read(workspaceProvider.notifier).canUndo, isTrue);
    container.read(workspaceProvider.notifier).undo();
    expect(stored('1'), const Offset(40, 40));
    expect(container.read(workspaceProvider.notifier).canUndo, isFalse);
  });

  testWidgets('no landing or start outline is drawn while dragging', (
    tester,
  ) async {
    await pumpCanvas(tester);
    final gesture = await startDrag(tester);
    Map<Type, int> census() {
      final counts = <Type, int>{};
      for (final w in tester.allWidgets) {
        counts[w.runtimeType] = (counts[w.runtimeType] ?? 0) + 1;
      }
      return counts;
    }

    final before = census();
    await dragTo(tester, gesture, const Offset(400, 40));
    // Over the other card and still pressed: the same widgets as one step
    // into the drag, only the card itself has moved.
    expect(census(), before);
    await gesture.up();
    await tester.pumpAndSettle();
  });

  for (final dark in [true, false]) {
    testWidgets('a dragged card is painted above later cards with the deeper '
        'shadow until the settle ends (${dark ? 'dark' : 'light'})', (
      tester,
    ) async {
      await pumpCanvas(
        tester,
        theme: dark ? AppTheme.darkTheme : AppTheme.lightTheme,
      );
      expect(paintOrder(tester), ['1', '2']);
      expect(raisedShadow(tester, '1'), isNull);

      final gesture = await startDrag(tester);
      final shadow = raisedShadow(tester, '1');
      expect(shadow, isNotNull, reason: 'raised from the first move');
      expect(shadow!.offset, const Offset(0, 16));
      expect(shadow.blurRadius, 32);
      final scheme = Theme.of(tester.element(find.byKey(const ValueKey('1'))))
          .colorScheme;
      expect(shadow.color, scheme.shadow.withValues(alpha: dark ? 0.55 : 0.22));
      expect(raisedShadow(tester, '2'), isNull);
      expect(paintOrder(tester), ['2', '1'], reason: 'above the later card');

      await dragTo(tester, gesture, const Offset(400, 40));
      expect(paintOrder(tester), ['2', '1']);

      await gesture.up();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 65));
      expect(raisedShadow(tester, '1'), isNotNull, reason: 'still sliding');
      expect(paintOrder(tester), ['2', '1']);

      await tester.pump(const Duration(milliseconds: 100));
      expect(raisedShadow(tester, '1'), isNull, reason: 'slide ended');
      expect(paintOrder(tester), [
        '2',
        '1',
      ], reason: 'selected, so it stays above the unselected card');
      await tester.pumpAndSettle();
      expect(cardTopLeft(tester, '1'), const Offset(400, 160));
    });
  }

  testWidgets('a selected card paints above an unselected later card at rest', (
    tester,
  ) async {
    await pumpCanvas(tester);
    expect(paintOrder(tester), ['1', '2']);

    container.read(selectionProvider.notifier).selectOnly('1');
    await tester.pump();
    expect(paintOrder(tester), ['2', '1']);

    container.read(selectionProvider.notifier).set({'1', '2'});
    await tester.pump();
    expect(paintOrder(tester), ['1', '2'], reason: 'list order within a layer');

    container.read(selectionProvider.notifier).clear();
    await tester.pump();
    expect(paintOrder(tester), ['1', '2']);
  });

  testWidgets('a dropped card touching a later card keeps the same paint '
      'order when the raise ends', (tester) async {
    await pumpCanvas(tester);
    final gesture = await startDrag(tester);
    await dragTo(tester, gesture, const Offset(400, 160));
    await gesture.up();
    await tester.pump();

    Rect ring() => tester.getRect(
      find.descendant(
        of: find.byKey(const ValueKey('1')),
        matching: find.byKey(const ValueKey('selection-ring')),
      ),
    );

    await tester.pump(const Duration(milliseconds: 130));
    final orderBefore = paintOrder(tester);
    final ringBefore = ring();
    await tester.pump(const Duration(milliseconds: 16));
    expect(raisedShadow(tester, '1'), isNull, reason: 'raise has ended');
    expect(paintOrder(tester), orderBefore);
    expect(ring(), ringBefore);
    expect(orderBefore, ['2', '1']);
    await tester.pumpAndSettle();
  });

  testWidgets('an unselected card dragged alone is raised while dragging and '
      'back in list order after the slide', (tester) async {
    await pumpCanvas(tester);
    final gesture = await startDrag(tester);
    // The press selected it; deselecting mid-drag leaves it unselected.
    container.read(selectionProvider.notifier).clear();
    await tester.pump();
    expect(paintOrder(tester), ['2', '1'], reason: 'raised while dragging');

    await dragTo(tester, gesture, const Offset(400, 40));
    await gesture.up();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 65));
    expect(paintOrder(tester), ['2', '1'], reason: 'raised while sliding');

    await tester.pumpAndSettle();
    expect(paintOrder(tester), ['1', '2']);
  });

  testWidgets('clicking a card in an old overlapping pair brings it above the '
      'other', (tester) async {
    await pumpCanvas(
      tester,
      nodes: [node('1', x: 40, y: 40), node('2', x: 100, y: 60)],
    );
    expect(paintOrder(tester), ['1', '2']);

    await tester.tapAt(
      tester.getTopLeft(find.byKey(const ValueKey('1'))) + const Offset(10, 10),
      kind: PointerDeviceKind.mouse,
    );
    await tester.pumpAndSettle();
    expect(container.read(selectionProvider), {'1'});
    expect(paintOrder(tester), ['2', '1']);
  });

  testWidgets('Escape during a drag puts the cards back and leaves no undo '
      'step', (tester) async {
    await pumpCanvas(tester);
    final gesture = await startDrag(tester);
    await dragTo(tester, gesture, const Offset(400, 40));

    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 65));
    final mid = cardTopLeft(tester, '1');
    expect(mid.dx, lessThan(400));
    expect(mid.dx, greaterThan(40), reason: 'slides back, not a jump');

    // The rest of the gesture is ignored.
    await gesture.moveBy(const Offset(60, 40));
    await tester.pump();
    await gesture.up();
    await tester.pumpAndSettle();

    expect(cardTopLeft(tester, '1'), const Offset(40, 40));
    expect(stored('1'), const Offset(40, 40));
    expect(container.read(workspaceProvider.notifier).canUndo, isFalse);
    expect(raisedShadow(tester, '1'), isNull);
    expect(paintOrder(tester), ['2', '1'], reason: 'selected card above');

    // The next drag works as usual.
    final again = await startDrag(tester);
    await dragTo(tester, again, const Offset(200, 40));
    await again.up();
    await tester.pumpAndSettle();
    expect(stored('1'), const Offset(200, 40));
  });

  testWidgets('Escape cancels a drag that started while a text field had '
      'focus', (tester) async {
    final field = TextEditingController();
    addTearDown(field.dispose);
    await pumpCanvas(tester, field: field);
    await tester.tap(
      find.byKey(const ValueKey('outside')),
      kind: PointerDeviceKind.mouse,
    );
    await tester.enterText(find.byKey(const ValueKey('outside')), 'kept');
    await tester.pump();

    final gesture = await startDrag(tester);
    await dragTo(tester, gesture, const Offset(400, 40));
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pump();
    await gesture.up();
    await tester.pumpAndSettle();

    expect(cardTopLeft(tester, '1'), const Offset(40, 40));
    expect(stored('1'), const Offset(40, 40));
    expect(container.read(workspaceProvider.notifier).canUndo, isFalse);
    expect(field.text, 'kept');
  });

  testWidgets('a click on a card takes the focus back to the canvas', (
    tester,
  ) async {
    final field = TextEditingController();
    addTearDown(field.dispose);
    await pumpCanvas(tester, field: field);
    await tester.tap(
      find.byKey(const ValueKey('outside')),
      kind: PointerDeviceKind.mouse,
    );
    await tester.pump();
    expect(FocusManager.instance.primaryFocus?.debugLabel, isNot('canvas'));

    final gesture = await tester.startGesture(
      origin(tester) + const Offset(110, 90),
      kind: PointerDeviceKind.mouse,
    );
    await gesture.up();
    await tester.pumpAndSettle();

    expect(FocusManager.instance.primaryFocus?.debugLabel, 'canvas');
  });

  testWidgets('Space after Shift+Tab and a card click opens the quick status '
      'and presses no control bar button', (tester) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    final fake = FakeProtocolService();
    var pressed = 0;
    await tester.pumpWidget(
      ProviderScope(
        overrides: [protocolServiceProvider.overrideWithValue(fake)],
        child: MaterialApp(
          theme: AppTheme.darkTheme,
          home: Scaffold(
            body: Column(
              children: [
                // Stands for a control bar button that sends a command.
                TextButton(
                  key: const ValueKey('bar-button'),
                  onPressed: () {
                    pressed++;
                    fake.sendCommand('10.0.0.1', 1024, 'u', 'p', 'OTS:01');
                  },
                  child: const Text('Test pattern'),
                ),
                const Expanded(child: ProjectorWorkspace()),
              ],
            ),
          ),
        ),
      ),
    );
    container = ProviderScope.containerOf(
      tester.element(find.byType(ProjectorWorkspace)),
    );
    container.read(workspaceProvider.notifier).setNodes([
      node('1', x: 40, y: 40),
    ]);
    await tester.pumpAndSettle();

    // Focus on the canvas first, then Shift+Tab into the bar.
    await tester.tapAt(
      origin(tester) + const Offset(110, 90),
      kind: PointerDeviceKind.mouse,
    );
    await tester.pumpAndSettle();
    await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    await tester.pump();
    expect(
      FocusManager.instance.primaryFocus?.debugLabel,
      isNot('canvas'),
      reason: 'Shift+Tab left the canvas',
    );

    await tester.tapAt(
      origin(tester) + const Offset(110, 90),
      kind: PointerDeviceKind.mouse,
    );
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.space);
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('quick-status')), findsOneWidget);
    expect(pressed, 0);
    expect(fake.sentCommands, isEmpty);
  });

  testWidgets('Escape during a drag does not leave Alignment mode', (
    tester,
  ) async {
    await pumpCanvas(tester, alignment: true);
    bool active() => container.read(alignmentProvider).active;
    final gesture = await startDrag(tester);
    await dragTo(tester, gesture, const Offset(400, 40));

    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pump();
    expect(active(), isTrue);
    expect(container.read(selectionProvider), {'1'});

    await gesture.up();
    await tester.pumpAndSettle();
    expect(active(), isTrue);
    expect(stored('1'), const Offset(40, 40));

    // Outside a drag Escape keeps leaving the mode.
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pump();
    expect(active(), isFalse);
  });

  testWidgets('a held Escape after a cancelled drag does nothing more', (
    tester,
  ) async {
    await pumpCanvas(tester, alignment: true);
    bool active() => container.read(alignmentProvider).active;
    final gesture = await startDrag(tester);
    await dragTo(tester, gesture, const Offset(400, 40));

    await tester.sendKeyDownEvent(LogicalKeyboardKey.escape);
    await tester.pump();
    await gesture.up();
    await tester.pumpAndSettle();
    expect(stored('1'), const Offset(40, 40));

    // The drag is over, the key is still down and repeating.
    for (var i = 0; i < 3; i++) {
      await tester.sendKeyRepeatEvent(LogicalKeyboardKey.escape);
      await tester.pump();
    }
    expect(active(), isTrue, reason: 'repeats of the cancelling press');

    await tester.sendKeyUpEvent(LogicalKeyboardKey.escape);
    await tester.pump();
    expect(active(), isTrue);

    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pump();
    expect(active(), isFalse, reason: 'a new press works as before');
  });

  group('ties go to the side the card was held on', () {
    testWidgets('a card held near its top and dropped onto another settles '
        'above it', (tester) async {
      await pumpCanvas(
        tester,
        nodes: [node('1', x: 400, y: 40), node('2', x: 400, y: 400)],
      );
      final gesture = await startDrag(tester, grab: const Offset(40, 10));
      await dragTo(tester, gesture, const Offset(400, 400));
      await gesture.up();
      await tester.pumpAndSettle();
      // Above (y 280) and below (y 520) are both 120 px away.
      expect(stored('1'), const Offset(400, 280));
    });

    testWidgets('a card held near its left edge and dropped onto another '
        'settles left of it', (tester) async {
      await pumpCanvas(
        tester,
        nodes: [
          node('1', x: 40, y: 400),
          node('2', x: 400, y: 400),
          node('3', x: 400, y: 280),
          node('4', x: 400, y: 520),
        ],
      );
      final gesture = await startDrag(tester, grab: const Offset(10, 50));
      await dragTo(tester, gesture, const Offset(400, 400));
      await gesture.up();
      await tester.pumpAndSettle();
      // Left (x 240) and right (x 560) are both 160 px away.
      expect(stored('1'), const Offset(240, 400));
    });
  });

  group('a drag whose card leaves the project', () {
    List<String> raisedIds(WidgetTester tester) => [
      for (final c in tester.widgetList<ProjectorCard>(
        find.byType(ProjectorCard),
      ))
        if (c.raised) c.node.id,
    ];

    Future<void> ctrlZ(WidgetTester tester) async {
      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.keyZ);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await tester.pump();
    }

    /// Drags a just added card and card 2 down by 200 px, then undoes the
    /// add: the dragged card is gone, button still down. Returns the gesture.
    Future<TestGesture> dragThenUndoTheAdd(WidgetTester tester) async {
      container.read(workspaceProvider.notifier).addProjectors([
        {'ip': '10.0.0.9', 'status': 'online'},
      ]);
      await tester.pumpAndSettle();
      final added = container
          .read(workspaceProvider)
          .firstWhere((n) => n.ipAddress == '10.0.0.9')
          .id;
      container.read(selectionProvider.notifier).set({added, '2'});
      await tester.pump();
      final gesture = await startDrag(tester, id: added);
      await dragTo(tester, gesture, const Offset(200, 240), id: added);
      expect(cardTopLeft(tester, '2'), const Offset(400, 240));
      await ctrlZ(tester);
      expect(
        container.read(workspaceProvider).any((n) => n.id == added),
        isFalse,
        reason: 'the undo removed the dragged card',
      );
      return gesture;
    }

    testWidgets('Ctrl+Z mid-drag that removes the dragged card leaves no drag '
        'behind', (tester) async {
      await pumpCanvas(tester);
      final gesture = await dragThenUndoTheAdd(tester);
      await gesture.moveBy(const Offset(0, 40));
      await tester.pump();
      await gesture.up();
      await tester.pumpAndSettle();

      expect(
        cardTopLeft(tester, '2'),
        stored('2'),
        reason: 'painted where it is stored, not at a live offset',
      );
      await tester.pump(const Duration(milliseconds: 200));
      expect(raisedIds(tester), isEmpty, reason: 'no card left raised');

      // The next drag moves the card under the pointer, and only it.
      final next = await startDrag(tester);
      await dragTo(tester, next, const Offset(40, 400));
      await next.up();
      await tester.pumpAndSettle();
      expect(stored('1'), const Offset(40, 400));
      expect(stored('2'), const Offset(400, 40));
    });

    testWidgets('a card of the block removed mid-drag cancels it, the release '
        'writes nothing', (tester) async {
      await pumpCanvas(tester);
      container.read(selectionProvider.notifier).set({'1', '2'});
      await tester.pump();
      final gesture = await startDrag(tester);
      await dragTo(tester, gesture, const Offset(200, 300));
      // Card 2 goes (a delete), card 1 is still under the pointer.
      container.read(workspaceProvider.notifier).deleteNode('2');
      await tester.pump();
      await gesture.moveBy(const Offset(0, 40));
      await tester.pump();
      await gesture.up();
      await tester.pumpAndSettle();

      expect(stored('1'), const Offset(40, 40));
      expect(cardTopLeft(tester, '1'), const Offset(40, 40));
      await tester.pump(const Duration(milliseconds: 200));
      expect(raisedIds(tester), isEmpty);
    });

    testWidgets('a new project opened mid-drag leaves the next drag working', (
      tester,
    ) async {
      await pumpCanvas(tester);
      final gesture = await startDrag(tester);
      await dragTo(tester, gesture, const Offset(200, 300));
      container.read(projectStateProvider.notifier).newProject();
      await tester.pump();
      await gesture.up();
      await tester.pumpAndSettle();

      container.read(workspaceProvider.notifier).setNodes([
        node('5', x: 40, y: 40),
      ]);
      await tester.pumpAndSettle();
      final next = await startDrag(tester, id: '5');
      await dragTo(tester, next, const Offset(400, 400), id: '5');
      await next.up();
      await tester.pumpAndSettle();
      expect(stored('5'), const Offset(400, 400));
    });

    testWidgets('after a removal mid-drag the first Escape works as normal', (
      tester,
    ) async {
      await pumpCanvas(tester);
      final gesture = await dragThenUndoTheAdd(tester);
      await gesture.up();
      await tester.pumpAndSettle();

      // Space opens the quick status of the one selected card, Escape
      // closes it: not swallowed by the dead drag.
      container.read(selectionProvider.notifier).selectOnly('2');
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.space);
      await tester.pump();
      expect(find.byType(QuickStatusPopover), findsOneWidget);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(find.byType(QuickStatusPopover), findsNothing);
    });
  });

  group('Escape and the drag, whatever has focus', () {
    testWidgets('Escape cancels a drag after Shift+Tab moved the focus off '
        'the canvas', (tester) async {
      final field = TextEditingController();
      addTearDown(field.dispose);
      await pumpCanvas(tester, field: field);
      final gesture = await startDrag(tester);
      await dragTo(tester, gesture, const Offset(400, 40));
      await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
      await tester.pump();
      expect(FocusManager.instance.primaryFocus?.debugLabel, isNot('canvas'));

      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pump();
      await gesture.up();
      await tester.pumpAndSettle();
      expect(stored('1'), const Offset(40, 40), reason: 'cancelled');
      expect(container.read(workspaceProvider.notifier).canUndo, isFalse);
    });

    testWidgets('the repeats of an Escape held from before a drag do not '
        'cancel it', (tester) async {
      await pumpCanvas(tester);
      // Escape went down before the drag and is held.
      await tester.sendKeyDownEvent(LogicalKeyboardKey.escape);
      await tester.pump();
      final gesture = await startDrag(tester);
      await dragTo(tester, gesture, const Offset(200, 300));
      await tester.sendKeyRepeatEvent(LogicalKeyboardKey.escape);
      await tester.pump();
      await tester.sendKeyUpEvent(LogicalKeyboardKey.escape);
      await gesture.up();
      await tester.pumpAndSettle();
      expect(stored('1'), const Offset(200, 300), reason: 'dropped');
    });
  });
}
