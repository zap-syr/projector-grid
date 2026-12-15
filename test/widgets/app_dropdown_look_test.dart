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

Future<void> _pump(WidgetTester tester, ThemeData theme) => tester.pumpWidget(
  MaterialApp(
    theme: theme,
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
              const Text('body'),
            ],
          ),
        ),
      ),
    ),
  ),
);

/// The border the field draws while it rests (it never takes focus itself).
OutlineInputBorder _border(WidgetTester tester) {
  final decorator = find.descendant(
    of: find.byType(AppDropdown<String>),
    matching: find.byType(InputDecorator),
  );
  return tester.widget<InputDecorator>(decorator).decoration.enabledBorder!
      as OutlineInputBorder;
}

void main() {
  useTempConfigDir();

  for (final theme in [AppTheme.darkTheme, AppTheme.lightTheme]) {
    group(theme.brightness.name, () {
      final primary = theme.colorScheme.primary;

      void expectRing(WidgetTester tester) {
        expect(_border(tester).borderSide.color, primary);
        expect(_border(tester).borderSide.width, 2);
      }

      void expectIdle(WidgetTester tester) {
        expect(_border(tester).borderSide.color, isNot(primary));
        expect(_border(tester).borderSide.width, 1);
      }

      testWidgets('Tab onto the arrow draws the focused border, no disc', (
        tester,
      ) async {
        await _pump(tester, theme);
        expectIdle(tester);

        await tester.sendKeyEvent(LogicalKeyboardKey.tab);
        await tester.pump();
        expectRing(tester);

        final arrow = find.descendant(
          of: find.byType(AppDropdown<String>),
          matching: find.byType(IconButton),
        );
        final overlay = IconButtonTheme.of(tester.element(arrow))
            .style!
            .overlayColor!;
        expect(overlay.resolve({WidgetState.focused}), Colors.transparent);

        // Tab on: idle again.
        await tester.sendKeyEvent(LogicalKeyboardKey.tab);
        await tester.pump();
        expectIdle(tester);
      });

      testWidgets('a pointer press hides it, a key press brings it back', (
        tester,
      ) async {
        await _pump(tester, theme);
        await tester.sendKeyEvent(LogicalKeyboardKey.tab);
        await tester.pump();
        expectRing(tester);

        await tester.tap(find.text('body'), kind: PointerDeviceKind.mouse);
        await tester.pump();
        expectIdle(tester);

        await tester.sendKeyEvent(LogicalKeyboardKey.shiftLeft);
        await tester.pump();
        expectRing(tester);
      });

      testWidgets('a mouse click on the field leaves no focused border', (
        tester,
      ) async {
        await _pump(tester, theme);
        await tester.tap(
          find.byType(AppDropdown<String>),
          kind: PointerDeviceKind.mouse,
        );
        await tester.pumpAndSettle();
        // The open list frames its field; the focus alone does not.
        expectRing(tester);

        await tester.tap(
          find.widgetWithText(MenuItemButton, 'Bravo'),
          kind: PointerDeviceKind.mouse,
        );
        await tester.pumpAndSettle();
        expect(find.byType(MenuItemButton), findsNothing);
        expectIdle(tester);
      });

      testWidgets('the list takes the theme menu style, rows are 36 px', (
        tester,
      ) async {
        await _pump(tester, theme);
        await tester.tap(find.byType(AppDropdown<String>));
        await tester.pumpAndSettle();

        final item = find.widgetWithText(MenuItemButton, 'Alpha');
        expect(tester.getSize(item).height, dropdownItemHeight);
        expect(
          tester.getSize(find.widgetWithText(MenuItemButton, 'Bravo')).height,
          dropdownItemHeight,
        );
        final menu = find
            .ancestor(of: item, matching: find.byType(Material))
            .first;
        final material = tester.widget<Material>(menu);
        expect(material.color, theme.colorScheme.surfaceContainerHigh);
        expect(
          (material.shape! as RoundedRectangleBorder).borderRadius,
          BorderRadius.circular(12),
        );
        expect(
          tester.getRect(item).left - tester.getRect(menu).left,
          AppTheme.menuInset,
        );
      });
    });
  }
}
