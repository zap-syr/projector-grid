import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:projector_grid/core/theme/app_theme.dart';
import 'package:projector_grid/features/workspace/domain/scheduled_commands.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/keyboard_shortcuts_dialog.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/scheduled_tasks/command_picker.dart';

import '../helpers/app_fonts.dart';

void main() {
  setUpAll(loadAppFonts);

  Future<void> pumpPicker(WidgetTester tester) async {
    tester.view.physicalSize = const Size(1000, 700);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.darkTheme,
        home: Scaffold(
          body: Align(
            alignment: Alignment.topLeft,
            child: SizedBox(
              width: 700,
              child: CommandPicker(
                catalog: builtInScheduledCommands,
                models: const [],
                selected: null,
                onlySupported: true,
                onOnlySupported: (_) {},
                onPick: (_) {},
                onCommandString: () {},
                onClose: () {},
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  final field = find.byKey(const ValueKey('command-search'));
  final clear = find.byTooltip('Clear search');

  /// The text's room: the editable's width.
  double room(WidgetTester tester) => tester
      .getSize(find.descendant(of: field, matching: find.byType(EditableText)))
      .width;

  testWidgets('the clear button shows only with text, field rect unchanged', (
    tester,
  ) async {
    await pumpPicker(tester);
    final rect = tester.getRect(field);
    final roomBefore = room(tester);
    final icon = tester.getRect(
      find.descendant(of: field, matching: find.byIcon(Icons.search)),
    );
    expect(clear, findsNothing);

    await tester.enterText(field, 'power');
    await tester.pump();
    expect(clear, findsOneWidget);
    expect(tester.getRect(field), rect);
    expect(room(tester), roomBefore, reason: 'the slot is kept while empty');
    expect(
      tester.getRect(
        find.descendant(of: field, matching: find.byIcon(Icons.search)),
      ),
      icon,
    );
    // Concentric with the pill's end: 20 px from it, as in the shortcuts
    // dialog (a 40 px pill, a 24 px face, 4 px suffix padding).
    expect(rect.right - tester.getCenter(clear).dx, 20);
    expect(tester.getSize(clear), const Size.square(24));
  });

  testWidgets('its distance from the pill end matches Keyboard Shortcuts', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1600, 1000);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.darkTheme,
        home: const Scaffold(body: KeyboardShortcutsDialog()),
      ),
    );
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'sel');
    await tester.pump();
    final shortcuts =
        tester.getRect(find.byType(TextField)).right -
        tester.getCenter(find.byTooltip('Clear search')).dx;

    await pumpPicker(tester);
    await tester.enterText(field, 'power');
    await tester.pump();
    expect(tester.getRect(field).right - tester.getCenter(clear).dx, shortcuts);
  });

  testWidgets('a click clears, keeps the focus in the field and the hint', (
    tester,
  ) async {
    await pumpPicker(tester);
    await tester.enterText(field, 'power');
    await tester.pump();
    final rect = tester.getRect(field);

    await tester.tap(clear);
    await tester.pump();
    expect(tester.widget<TextField>(field).controller!.text, isEmpty);
    expect(clear, findsNothing);
    expect(tester.getRect(field), rect);
    final focus = FocusManager.instance.primaryFocus!;
    expect(focus, tester.widget<TextField>(field).focusNode);
    expect(find.text('Search commands'), findsOneWidget);
  });

  testWidgets('Tab reaches the clear button, as in Keyboard Shortcuts', (
    tester,
  ) async {
    await pumpPicker(tester);
    await tester.enterText(field, 'power');
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pump();
    final focused = FocusManager.instance.primaryFocus!.context!;
    var inClear = false;
    focused.visitAncestorElements((e) {
      inClear = e == tester.element(clear);
      return !inClear;
    });
    expect(inClear || focused == tester.element(clear), isTrue);
  });

  testWidgets('the hint is not cut by the suffix', (tester) async {
    await pumpPicker(tester);
    final hint = tester.getRect(find.text('Search commands'));
    final editable = tester.getRect(
      find.descendant(of: field, matching: find.byType(EditableText)),
    );
    expect(hint.right, lessThanOrEqualTo(editable.right));
  });
}
