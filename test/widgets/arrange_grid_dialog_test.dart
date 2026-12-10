import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart' show RenderParagraph;
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:projector_grid/core/theme/app_theme.dart';
import 'package:projector_grid/features/workspace/domain/card_arrange.dart';
import 'package:projector_grid/features/workspace/presentation/providers/arrange_grid_settings_provider.dart';
import 'package:projector_grid/features/workspace/presentation/providers/protocol_service_provider.dart';
import 'package:projector_grid/features/workspace/presentation/providers/selection_provider.dart';
import 'package:projector_grid/features/workspace/presentation/providers/workspace_provider.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/arrange/arrange_grid_dialog.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/common/app_dropdown.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/common/stepper_number_field.dart';

import '../helpers/app_fonts.dart';
import '../helpers/fake_protocol_service.dart';
import '../helpers/provider_harness.dart';
import '../helpers/test_config_dir.dart';

const _box = ValueKey('arrange-dialog-box');
const _rows = ValueKey('arrange-rows');
const _columns = ValueKey('arrange-columns');
const _hGap = ValueKey('arrange-horizontal-gap');
const _frame = ValueKey('arrange-preview-frame');
const _caption = ValueKey('arrange-preview-caption');
const _action = ValueKey('dialog-footer-action');

void main() {
  setUpAll(loadAppFonts);
  useTempConfigDir();

  late ProviderContainer container;

  /// Six projectors apart from each other, or [count] of them in a loose
  /// layout, with [selected] of them selected and the dialog open.
  Future<void> open(
    WidgetTester tester, {
    int count = 6,
    ThemeData? theme,
    Size size = const Size(1200, 900),

    /// False pumps just the opening, so little fake time has passed (the
    /// settle runs long enough for the double click interval to be over).
    bool settle = true,
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    final nodes = [
      for (var i = 0; i < count; i++)
        node(
          '${i + 1}',
          ip: '192.168.0.${21 + i}',
          x: 40.0 + (i % 5) * 190 + (i % 3) * 7,
          y: 40.0 + (i ~/ 5) * 150 + (i % 2) * 11,
        ),
    ];
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          protocolServiceProvider.overrideWithValue(FakeProtocolService()),
        ],
        child: MaterialApp(
          theme: theme ?? AppTheme.darkTheme,
          home: Scaffold(
            body: Consumer(
              builder: (context, ref, _) => TextButton(
                onPressed: () =>
                    showArrangeGridDialog(context, ref.read(selectionProvider)),
                child: const Text('open'),
              ),
            ),
          ),
        ),
      ),
    );
    container = ProviderScope.containerOf(tester.element(find.text('open')));
    container.read(workspaceProvider.notifier).setNodes(nodes);
    container.read(selectionProvider.notifier).set({
      for (final n in nodes) n.id,
    });
    await tester.tap(find.text('open'), kind: PointerDeviceKind.mouse);
    if (settle) {
      await tester.pumpAndSettle();
    } else {
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
    }
  }

  TextField field(WidgetTester tester, ValueKey<String> key) =>
      tester.widget<TextField>(
        find.descendant(of: find.byKey(key), matching: find.byType(TextField)),
      );

  Future<void> type(
    WidgetTester tester,
    ValueKey<String> key,
    String text,
  ) async {
    await tester.enterText(
      find.descendant(of: find.byKey(key), matching: find.byType(TextField)),
      text,
    );
    await tester.pump();
  }

  Rect rect(WidgetTester tester, Finder f) => tester.getRect(f);

  Offset at(String id) {
    final n = container.read(workspaceProvider).firstWhere((n) => n.id == id);
    return Offset(n.x, n.y);
  }

  Future<void> pickOrder(WidgetTester tester, String label) async {
    await tester.tap(
      find.byType(AppDropdown<GridOrder>),
      kind: PointerDeviceKind.mouse,
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text(label).last, kind: PointerDeviceKind.mouse);
    await tester.pumpAndSettle();
  }

  testWidgets('arrange in grid dialog opens with defaults from the count and '
      'focus in rows', (tester) async {
    await open(tester);

    expect(find.text('Arrange in Grid'), findsOneWidget);
    expect(find.text('6 selected projectors'), findsOneWidget);
    expect(field(tester, _rows).controller!.text, '2');
    expect(field(tester, _columns).controller!.text, '3');
    expect(field(tester, _hGap).controller!.text, '20');
    expect(find.text('6 projectors in 2 rows of 3'), findsOneWidget);
    expect(
      find.text('Alignment mode neighbours: 60 px at most'),
      findsOneWidget,
    );
    expect(
      find.text('Left to right, then top to bottom, as now'),
      findsOneWidget,
    );
    expect(find.text('On-screen order'), findsOneWidget);
    expect(
      find.text(
        'Starts at the top left of the selection. Other '
        'projectors stay where they are.',
      ),
      findsOneWidget,
    );
    expect(field(tester, _rows).focusNode!.hasFocus, isTrue);
    expect(tester.widget<Text>(find.byKey(_caption)).data, '2 x 3');
    // The preview shows the order number and the last address part.
    expect(find.text('.21'), findsOneWidget);
    expect(find.text('.26'), findsOneWidget);
  });

  testWidgets('arrange in grid dialog keeps its frame and preview size from 2 '
      'to 99 x 99', (tester) async {
    await open(tester, count: 120);
    final dialog = rect(tester, find.byKey(_box));
    final frame = rect(tester, find.byKey(_frame));
    final button = rect(tester, find.byKey(_action));
    final cancel = rect(tester, find.text('Cancel'));
    final left = rect(tester, find.byKey(_rows));

    expect(dialog.size, const Size(680, 490));
    expect(frame.size, const Size(250, 210));
    expect(tester.widget<Text>(find.byKey(_caption)).data, '11 x 11');

    for (final (r, c) in [(1, 1), (99, 99), (5, 7), (99, 1)]) {
      await type(tester, _rows, '$r');
      await type(tester, _columns, '$c');
      expect(rect(tester, find.byKey(_box)), dialog, reason: '$r x $c');
      expect(rect(tester, find.byKey(_frame)), frame, reason: '$r x $c');
      expect(rect(tester, find.byKey(_action)), button, reason: '$r x $c');
      expect(rect(tester, find.text('Cancel')), cancel, reason: '$r x $c');
      expect(rect(tester, find.byKey(_rows)), left, reason: '$r x $c');
      expect(tester.takeException(), isNull, reason: '$r x $c');
    }
    expect(
      tester.widget<Text>(find.byKey(_caption)).data,
      '99 x 1, 99 of 120 fit',
    );
  });

  testWidgets(
    'the preview is as large as it can be and never above half size',
    (tester) async {
      await open(tester, count: 2);
      // 2 projectors: 1 row of 2, drawn at half size: 140 x 100 -> 70 x 50.
      final first = tester.getSize(
        find
            .descendant(
              of: find.byKey(_frame),
              matching: find.byType(DecoratedBox),
            )
            .at(1),
      );
      expect(first, const Size(70, 50));
    },
  );

  testWidgets('too small grid replaces the help line and disables arrange '
      'with its width kept', (tester) async {
    await open(tester);
    final before = rect(tester, find.byKey(_action));
    expect(
      tester.widget<FilledButton>(find.byKey(_action)).onPressed,
      isNotNull,
    );

    await type(tester, _columns, '2');

    expect(find.text('2 x 2 holds 4 of 6 projectors'), findsOneWidget);
    expect(find.text('6 projectors in 2 rows of 3'), findsNothing);
    expect(tester.widget<Text>(find.byKey(_caption)).data, '2 x 2, 4 of 6 fit');
    expect(tester.widget<FilledButton>(find.byKey(_action)).onPressed, isNull);
    expect(rect(tester, find.byKey(_action)), before);
    // Only the first four are drawn.
    expect(find.text('.24'), findsOneWidget);
    expect(find.text('.25'), findsNothing);
  });

  testWidgets('a grid wider or taller than the canvas is refused in the same '
      'place', (tester) async {
    await open(tester, count: 40);
    final before = rect(tester, find.byKey(_action));
    await type(tester, _rows, '2');
    await type(tester, _columns, '20');
    await type(tester, _hGap, '200');
    // 20 * 140 + 19 * 200 = 6600.
    expect(
      find.text('Too wide for the canvas: 6600 of 3000 px'),
      findsOneWidget,
    );
    expect(tester.widget<FilledButton>(find.byKey(_action)).onPressed, isNull);
    expect(tester.widget<Text>(find.byKey(_caption)).data, '2 x 20');
    expect(rect(tester, find.byKey(_action)), before);

    await type(tester, _hGap, '20');
    await type(tester, _rows, '40');
    await type(tester, _columns, '1');
    // 40 * 100 + 39 * 40 = 5560.
    expect(
      find.text('Too tall for the canvas: 5560 of 3000 px'),
      findsOneWidget,
    );
    expect(tester.widget<FilledButton>(find.byKey(_action)).onPressed, isNull);
    expect(tester.widget<Text>(find.byKey(_caption)).data, '40 x 1');
  });

  testWidgets('a gap over 60 px shows the neighbours warning', (tester) async {
    await open(tester);
    final before = rect(tester, find.byKey(_hGap));

    await type(tester, _hGap, '80');

    expect(
      find.text('Over 60 px: no neighbours in Alignment mode'),
      findsOneWidget,
    );
    expect(find.text('Alignment mode neighbours: 60 px at most'), findsNothing);
    expect(
      tester.widget<FilledButton>(find.byKey(_action)).onPressed,
      isNotNull,
      reason: 'a warning, not an error',
    );
    expect(rect(tester, find.byKey(_hGap)), before);

    await type(tester, _hGap, '60');
    expect(
      find.text('Alignment mode neighbours: 60 px at most'),
      findsOneWidget,
    );
  });

  testWidgets('the steps change the number and stay in range', (tester) async {
    await open(tester);
    final up = find.descendant(
      of: find.byKey(_columns),
      matching: find.byIcon(Icons.keyboard_arrow_up),
    );
    await tester.tap(up, kind: PointerDeviceKind.mouse);
    await tester.pump(const Duration(milliseconds: 500));
    expect(field(tester, _columns).controller!.text, '4');
    expect(
      find.text('6 projectors in 2 rows of 4, last row 2'),
      findsOneWidget,
    );

    await type(tester, _columns, '99');
    await tester.tap(up, kind: PointerDeviceKind.mouse);
    await tester.pump(const Duration(milliseconds: 500));
    expect(field(tester, _columns).controller!.text, '99');
  });

  testWidgets('text that is not a number goes back when the field is left', (
    tester,
  ) async {
    await open(tester);
    // Empty: nothing is judged while it is typed, the last number stands.
    await type(tester, _columns, '');
    expect(find.text('6 projectors in 2 rows of 3'), findsOneWidget);
    expect(
      tester.widget<FilledButton>(find.byKey(_action)).onPressed,
      isNotNull,
    );
    FocusManager.instance.primaryFocus!.unfocus();
    await tester.pump();
    expect(field(tester, _columns).controller!.text, '3');

    // Out of range: held to the largest number when the field is left.
    await type(tester, _hGap, '999');
    expect(
      find.text('Alignment mode neighbours: 60 px at most'),
      findsOneWidget,
    );
    FocusManager.instance.primaryFocus!.unfocus();
    await tester.pump();
    expect(field(tester, _hGap).controller!.text, '200');
    expect(
      find.text('Over 60 px: no neighbours in Alignment mode'),
      findsOneWidget,
    );

    // Zero rows: at least one.
    await type(tester, _rows, '0');
    FocusManager.instance.primaryFocus!.unfocus();
    await tester.pump();
    expect(field(tester, _rows).controller!.text, '1');
  });

  testWidgets('arrange in grid moves the cards and closes', (tester) async {
    await open(tester, count: 4);
    await type(tester, _rows, '2');
    await type(tester, _columns, '2');
    final ws = container.read(workspaceProvider.notifier);

    await tester.tap(find.byKey(_action), kind: PointerDeviceKind.mouse);
    await tester.pumpAndSettle();

    expect(find.byType(ArrangeGridDialog), findsNothing);
    final x0 = at('1').dx;
    final y0 = at('1').dy;
    expect(at('2'), Offset(x0 + 160, y0));
    expect(at('3'), Offset(x0, y0 + 140));
    expect(at('4'), Offset(x0 + 160, y0 + 140));
    expect(ws.canUndo, isTrue);
    ws.undo();
    expect(ws.canUndo, isFalse, reason: 'one undo step');
  });

  testWidgets('escape and cancel change nothing', (tester) async {
    await open(tester, count: 4);
    final before = [
      for (final id in ['1', '2', '3', '4']) at(id),
    ];
    final ws = container.read(workspaceProvider.notifier);

    // Past the double click interval of the opening click.
    await tester.pump(const Duration(milliseconds: 600));
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(find.byType(ArrangeGridDialog), findsNothing);

    await tester.tap(find.text('open'), kind: PointerDeviceKind.mouse);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Cancel'), kind: PointerDeviceKind.mouse);
    await tester.pumpAndSettle();
    expect(find.byType(ArrangeGridDialog), findsNothing);

    expect([
      for (final id in ['1', '2', '3', '4']) at(id),
    ], before);
    expect(ws.canUndo, isFalse);
  });

  testWidgets('escape and the barrier work after a click took the focus off '
      'the field', (tester) async {
    await open(tester, count: 4);
    await tester.pump(const Duration(milliseconds: 600));
    // A click on the dialog's own text leaves the field.
    await tester.tap(find.text('Preview'), kind: PointerDeviceKind.mouse);
    await tester.pump();
    expect(field(tester, _rows).focusNode!.hasFocus, isFalse);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(find.byType(ArrangeGridDialog), findsNothing);

    await tester.tap(find.text('open'), kind: PointerDeviceKind.mouse);
    await tester.pumpAndSettle();
    await tester.pump(const Duration(milliseconds: 600));
    await tester.tapAt(const Offset(20, 20), kind: PointerDeviceKind.mouse);
    await tester.pumpAndSettle();
    expect(find.byType(ArrangeGridDialog), findsNothing, reason: 'barrier');
  });

  testWidgets('a click on the barrier right after opening keeps the dialog '
      '(the second click of a double click)', (tester) async {
    await open(tester, count: 4, settle: false);
    await tester.tapAt(const Offset(20, 20), kind: PointerDeviceKind.mouse);
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.byType(ArrangeGridDialog), findsOneWidget);
    // The interval over, the same click closes it.
    await tester.pump(const Duration(milliseconds: 600));
    await tester.tapAt(const Offset(20, 20), kind: PointerDeviceKind.mouse);
    await tester.pumpAndSettle();
    expect(find.byType(ArrangeGridDialog), findsNothing);
  });

  testWidgets('a double click on arrange acts once', (tester) async {
    await open(tester, count: 4);
    await type(tester, _rows, '2');
    await type(tester, _columns, '2');
    final ws = container.read(workspaceProvider.notifier);
    final start = at('4');

    final button = find.byKey(_action);
    await tester.tap(button, kind: PointerDeviceKind.mouse);
    await tester.pump(const Duration(milliseconds: 400));
    await tester.tap(
      button,
      kind: PointerDeviceKind.mouse,
      warnIfMissed: false,
    );
    await tester.pumpAndSettle();

    expect(ws.canUndo, isTrue);
    ws.undo();
    expect(ws.canUndo, isFalse, reason: 'one command, one step');
    expect(at('4'), start);
  });

  testWidgets('a held enter arranges once', (tester) async {
    await open(tester, count: 4);
    await type(tester, _rows, '2');
    await type(tester, _columns, '2');
    final ws = container.read(workspaceProvider.notifier);
    final start = at('4');

    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.sendKeyRepeatEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();

    expect(find.byType(ArrangeGridDialog), findsNothing);
    expect(ws.canUndo, isTrue);
    ws.undo();
    expect(ws.canUndo, isFalse);
    expect(at('4'), start);
  });

  testWidgets('enter in a field does nothing while arrange is disabled', (
    tester,
  ) async {
    await open(tester);
    await type(tester, _columns, '2');

    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pump();

    expect(find.byType(ArrangeGridDialog), findsOneWidget);
    expect(field(tester, _columns).focusNode!.hasFocus, isTrue);
  });

  for (final dark in [true, false]) {
    testWidgets('the dialog fits at 800 x 600 in ${dark ? 'dark' : 'light'}', (
      tester,
    ) async {
      await open(
        tester,
        count: 120,
        theme: dark ? AppTheme.darkTheme : AppTheme.lightTheme,
        size: const Size(800, 600),
      );
      expect(tester.takeException(), isNull);
      final dialog = rect(tester, find.byKey(_box));
      expect(dialog.size, const Size(680, 490));
      expect(
        const Rect.fromLTWH(0, 0, 800, 600).contains(dialog.topLeft) &&
            const Rect.fromLTWH(0, 0, 800, 600).contains(dialog.bottomRight),
        isTrue,
      );
      expect(find.text('120 selected projectors'), findsOneWidget);
      // The widest states: the error line and the warning line.
      await type(tester, _rows, '3');
      await type(tester, _columns, '3');
      await type(tester, _hGap, '90');
      expect(tester.takeException(), isNull);
      for (final f in [
        find.text('3 x 3 holds 9 of 120 projectors'),
        find.text('Over 60 px: no neighbours in Alignment mode'),
      ]) {
        // Painted whole, with the app font: not cut and not wrapped.
        final paragraph = tester.renderObject<RenderParagraph>(f);
        expect(paragraph.didExceedMaxLines, isFalse, reason: '$f');
        expect(paragraph.size.height, lessThan(20), reason: '$f one line');
        expect(tester.getRect(f).right, lessThanOrEqualTo(dialog.right));
      }
      await tester.tap(
        find.byType(AppDropdown<GridOrder>),
        kind: PointerDeviceKind.mouse,
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('last gaps and order are kept for the session', (tester) async {
    await open(tester, count: 4);
    await type(tester, _hGap, '80');
    await pickOrder(tester, 'IP address');
    expect(find.text('Lowest address first'), findsOneWidget);
    await tester.tap(find.byKey(_action), kind: PointerDeviceKind.mouse);
    await tester.pumpAndSettle();
    expect(
      container.read(arrangeGridSettingsProvider).order,
      GridOrder.ipAddress,
    );

    await tester.tap(find.text('open'), kind: PointerDeviceKind.mouse);
    await tester.pumpAndSettle();

    expect(field(tester, _hGap).controller!.text, '80');
    expect(find.text('IP address'), findsOneWidget);
    expect(find.text('Lowest address first'), findsOneWidget);
    // Rows and columns start from the count again.
    expect(field(tester, _rows).controller!.text, '2');
    expect(field(tester, _columns).controller!.text, '2');
  });

  testWidgets('cancel does not remember the gaps', (tester) async {
    await open(tester, count: 4);
    await type(tester, _hGap, '80');
    await tester.pump(const Duration(milliseconds: 600));
    await tester.tap(find.text('Cancel'), kind: PointerDeviceKind.mouse);
    await tester.pumpAndSettle();

    await tester.tap(find.text('open'), kind: PointerDeviceKind.mouse);
    await tester.pumpAndSettle();
    expect(field(tester, _hGap).controller!.text, '20');
  });

  testWidgets('the number fields are 40 px high', (tester) async {
    await open(tester);
    for (final key in [_rows, _columns, _hGap]) {
      expect(rect(tester, find.byKey(key)).height, 40, reason: '$key');
    }
    expect(find.byType(StepperNumberField), findsNWidgets(4));
  });
}
