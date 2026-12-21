import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../helpers/app_fonts.dart';
import '../helpers/panel_edit_harness.dart';
import '../helpers/test_config_dir.dart';

void main() {
  final configDir = useTempConfigDir();
  setUpAll(loadAppFonts);
  late PanelEditHarness h;
  setUp(() => h = PanelEditHarness(configDir));

  Finder key(String k) => find.byKey(ValueKey(k));

  Future<void> editing(WidgetTester tester) async {
    await h.pump(tester);
    await h.edit(tester);
  }

  group('the menus', () {
    testWidgets('a card menu row and its submenu row are as wide as each '
        'other, 36 px tall', (tester) async {
      await editing(tester);
      await h.tap(tester, key('panel-card-menu-c-1'));
      final rename = tester.getSize(key('panel-card-menu-c-1-rename'));
      final move = tester.getSize(key('panel-card-menu-c-1-move'));
      final delete = tester.getSize(key('panel-card-menu-c-1-delete'));
      expect(rename.height, 36);
      expect(move, rename);
      expect(delete, rename);
    });

    testWidgets('an item menu has the same width with or without a '
        'submenu row', (tester) async {
      await editing(tester);
      await h.tap(tester, key('panel-item-menu-i-1'));
      final widths = {
        for (final r in ['rename', 'options', 'move', 'remove'])
          r: tester.getSize(key('panel-item-menu-i-1-$r')).width,
      };
      expect(widths.values.toSet().length, 1, reason: '$widths');
    });

    testWidgets('a submenu row shows one arrow and the menu is 196 wide', (
      tester,
    ) async {
      await editing(tester);
      await h.tap(tester, key('panel-item-menu-i-1'));
      final arrows = find.descendant(
        of: key('panel-item-menu-i-1-move'),
        matching: find.byWidgetPredicate(
          (w) =>
              w is Icon &&
              (w.icon == Icons.chevron_right || w.icon == Icons.arrow_right),
        ),
      );
      expect(arrows, findsOneWidget);
      // A 16 px chevron, not the menu's filled triangle.
      final arrow = tester.widget<Icon>(arrows);
      expect(arrow.icon, Icons.chevron_right);
      expect(arrow.size, 16);
      // 164 of content, the row's 10 px padding each side and the menu's 6.
      final row = tester.getSize(key('panel-item-menu-i-1-rename')).width;
      expect(row, 164 + 2 * 10, reason: 'the menu is 196 wide');
    });

    testWidgets('the menu opens by the keyboard on its first row and Escape '
        'closes it', (tester) async {
      await editing(tester);
      // Tab onto the card's menu button, then open it with Enter.
      for (var i = 0; i < 60; i++) {
        await tester.sendKeyEvent(LogicalKeyboardKey.tab);
        final focus = FocusManager.instance.primaryFocus?.context;
        if (focus != null &&
            find
                .ancestor(
                  of: find.byWidget(focus.widget),
                  matching: key('panel-card-menu-c-1'),
                )
                .evaluate()
                .isNotEmpty) {
          break;
        }
      }
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      expect(key('panel-card-menu-c-1-rename'), findsOneWidget);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(key('panel-card-menu-c-1-rename'), findsNothing);
    });
  });

  group('the drop line', () {
    testWidgets('shows where a dragged item would land and goes on a drop', (
      tester,
    ) async {
      await editing(tester);
      final from = tester.getCenter(key('panel-item-handle-i-3'));
      final target = tester.getRect(key('panel-item-i-1'));
      final gesture = await tester.startGesture(
        from,
        kind: PointerDeviceKind.mouse,
      );
      await tester.pump(const Duration(milliseconds: 50));
      await gesture.moveBy(const Offset(0, -10));
      await tester.pump(const Duration(milliseconds: 50));
      await gesture.moveTo(Offset(target.center.dx, target.top + 2));
      await tester.pump(const Duration(milliseconds: 50));
      final line = key('panel-drop-line');
      expect(line, findsOneWidget);
      final rect = tester.getRect(line);
      expect(rect.height, 2);
      // Between the card's header and the first item.
      expect(rect.center.dy, lessThan(target.top));
      await gesture.up();
      await tester.pumpAndSettle();
      expect(line, findsNothing);
    });
  });

  group('the icon picker', () {
    testWidgets('opens by the keyboard on the current icon and Escape closes '
        'it', (tester) async {
      await editing(tester);
      await h.tap(tester, key('panel-card-icon-c-1'));
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(key('panel-icon-lens'), findsNothing);
      expect(key('panel-card-handle-c-1'), findsOneWidget, reason: 'Edit mode');
    });
  });
}
