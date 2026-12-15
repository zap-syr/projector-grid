import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:projector_grid/core/theme/app_theme.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/common/app_dropdown.dart';

import '../helpers/test_config_dir.dart';

const _items = [
  AppDropdownItem(value: 'a', label: 'Alpha'),
  AppDropdownItem(value: 'b', label: 'Bravo'),
  AppDropdownItem(value: 'c', label: 'Charlie'),
];

Future<void> _pump(WidgetTester tester) => tester.pumpWidget(
  MaterialApp(
    theme: AppTheme.darkTheme,
    home: Scaffold(
      body: Align(
        alignment: Alignment.topLeft,
        child: SizedBox(
          width: 300,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              AppDropdown<String>(items: _items, value: 'a', onChanged: (_) {}),
              const SizedBox(height: 200),
              const Text('body'),
            ],
          ),
        ),
      ),
    ),
  ),
);

String _fieldText(WidgetTester tester) => tester
    .widget<TextField>(
      find.descendant(
        of: find.byType(AppDropdown<String>),
        matching: find.byType(TextField),
      ),
    )
    .controller!
    .text;

void main() {
  useTempConfigDir();

  testWidgets('Escape after an arrow key puts the real value back at once', (
    tester,
  ) async {
    await _pump(tester);
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.sendKeyEvent(LogicalKeyboardKey.space);
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.pumpAndSettle();
    expect(_fieldText(tester), 'Bravo');

    // One frame after the key: no frame with the wrong text.
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    expect(_fieldText(tester), 'Alpha');
  });

  testWidgets('a click outside after an arrow key puts the real value back', (
    tester,
  ) async {
    await _pump(tester);
    await tester.tap(
      find.byType(AppDropdown<String>),
      kind: PointerDeviceKind.mouse,
    );
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.pumpAndSettle();
    expect(_fieldText(tester), 'Bravo');

    await tester.tap(find.text('body'), kind: PointerDeviceKind.mouse);
    await tester.pump();
    expect(_fieldText(tester), 'Alpha');
  });
}
