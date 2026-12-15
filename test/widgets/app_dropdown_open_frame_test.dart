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
              const TextField(),
              const SizedBox(height: 200),
              const Text('body'),
            ],
          ),
        ),
      ),
    ),
  ),
);

bool _framed(WidgetTester tester) {
  final decorator = find.descendant(
    of: find.byType(AppDropdown<String>),
    matching: find.byType(InputDecorator),
  );
  final border =
      tester.widget<InputDecorator>(decorator).decoration.enabledBorder!
          as OutlineInputBorder;
  return border.borderSide.color == AppTheme.darkTheme.colorScheme.primary &&
      border.borderSide.width == 2;
}

Future<void> _openWithMouse(WidgetTester tester) async {
  await tester.tap(
    find.byType(AppDropdown<String>),
    kind: PointerDeviceKind.mouse,
  );
  await tester.pumpAndSettle();
}

void main() {
  useTempConfigDir();

  testWidgets('a list opened with the mouse frames its field', (tester) async {
    await _pump(tester);
    expect(_framed(tester), isFalse);
    await _openWithMouse(tester);
    expect(find.byType(MenuItemButton), findsNWidgets(2));
    expect(_framed(tester), isTrue);
  });

  testWidgets('a mouse pick leaves the field idle', (tester) async {
    await _pump(tester);
    await _openWithMouse(tester);
    await tester.tap(
      find.widgetWithText(MenuItemButton, 'Bravo'),
      kind: PointerDeviceKind.mouse,
    );
    await tester.pumpAndSettle();
    expect(find.byType(MenuItemButton), findsNothing);
    expect(_framed(tester), isFalse);
  });

  testWidgets('a click outside leaves the field idle', (tester) async {
    await _pump(tester);
    await _openWithMouse(tester);
    await tester.tap(find.text('body'), kind: PointerDeviceKind.mouse);
    await tester.pumpAndSettle();
    expect(find.byType(MenuItemButton), findsNothing);
    expect(_framed(tester), isFalse);
  });

  testWidgets('a list opened with the keyboard frames its field, and a '
      'keyboard close leaves the focus border', (tester) async {
    await _pump(tester);
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.space);
    await tester.pumpAndSettle();
    expect(find.byType(MenuItemButton), findsNWidgets(2));
    expect(_framed(tester), isTrue);

    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(find.byType(MenuItemButton), findsNothing);
    // The focus is on the arrow, which draws the border the same way.
    expect(_framed(tester), isTrue);

    // Tab on: the border goes.
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pumpAndSettle();
    expect(_framed(tester), isFalse);
  });
}
