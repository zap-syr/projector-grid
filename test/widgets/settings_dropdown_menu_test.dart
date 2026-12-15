import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:projector_grid/core/theme/app_theme.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/settings_dropdown.dart';

void main() {
  const entries = [
    SettingsDropdownEntry(value: 'a', label: 'Alpha', detail: 'Eth'),
    SettingsDropdownEntry(value: 'b', label: 'Bravo'),
  ];

  Future<void> open(
    WidgetTester tester,
    ThemeData theme, {
    PointerDeviceKind kind = PointerDeviceKind.touch,
  }) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: theme,
        home: Scaffold(
          body: Align(
            alignment: Alignment.topLeft,
            child: SettingsDropdown<String>(
              value: 'a',
              entries: entries,
              onSelected: (_) {},
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.byType(SettingsDropdown<String>), kind: kind);
    await tester.pumpAndSettle();
  }

  for (final theme in [AppTheme.darkTheme, AppTheme.lightTheme]) {
    group(theme.brightness.name, () {
      testWidgets('the open menu takes the theme menu style', (tester) async {
        await open(tester, theme);
        final item = find.widgetWithText(MenuItemButton, 'Alpha');
        final menu = find
            .ancestor(of: item, matching: find.byType(Material))
            .first;
        final material = tester.widget<Material>(menu);
        final cs = theme.colorScheme;
        expect(material.color, cs.surfaceContainerHigh);
        final shape = material.shape! as RoundedRectangleBorder;
        expect(shape.borderRadius, BorderRadius.circular(12));
        expect(shape.side.color, cs.outlineVariant);

        // The inset: the item sits menuInset in from the menu's edge.
        final menuRect = tester.getRect(menu);
        final itemRect = tester.getRect(item);
        expect(itemRect.left - menuRect.left, AppTheme.menuInset);
        expect(menuRect.top - itemRect.top, -AppTheme.menuInset);
        expect(menuRect.width, greaterThanOrEqualTo(240));
      });

      testWidgets('an item is 36 px high', (tester) async {
        await open(tester, theme);
        for (final label in ['Alpha', 'Bravo']) {
          expect(
            tester.getSize(find.widgetWithText(MenuItemButton, label)).height,
            36,
          );
        }
      });
    });
  }

  testWidgets(
    'opened with a mouse, Escape closes it and the cell keeps focus',
    (tester) async {
      await open(tester, AppTheme.darkTheme, kind: PointerDeviceKind.mouse);
      expect(find.byType(MenuItemButton), findsNWidgets(2));
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(find.byType(MenuItemButton), findsNothing);
      // The cell has the focus again: an arrow key opens the menu.
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.pumpAndSettle();
      expect(find.byType(MenuItemButton), findsNWidgets(2));
    },
  );

  testWidgets('a long label keeps the rows 36 px high', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.darkTheme,
        home: Scaffold(
          body: Align(
            alignment: Alignment.topLeft,
            child: SettingsDropdown<String>(
              value: 'a',
              entries: const [
                SettingsDropdownEntry(
                  value: 'a',
                  label: '192.168.100.200 and a very long interface name',
                  detail: 'Ethernet adapter number twelve',
                ),
              ],
              onSelected: (_) {},
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.byType(SettingsDropdown<String>));
    await tester.pumpAndSettle();
    final item = find.byType(MenuItemButton);
    expect(tester.getSize(item).height, 36);
    expect(tester.takeException(), isNull);
  });

  testWidgets('arrows move the highlight, Enter picks, Escape closes', (
    tester,
  ) async {
    final picked = <String>[];
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.darkTheme,
        home: Scaffold(
          body: Align(
            alignment: Alignment.topLeft,
            child: SettingsDropdown<String>(
              value: 'a',
              entries: entries,
              onSelected: picked.add,
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.byType(SettingsDropdown<String>));
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(picked, ['b']);
    expect(find.byType(MenuItemButton), findsNothing);

    await tester.tap(find.byType(SettingsDropdown<String>));
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(find.byType(MenuItemButton), findsNothing);
  });
}
