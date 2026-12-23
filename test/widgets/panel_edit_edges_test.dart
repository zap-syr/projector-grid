import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:projector_grid/features/workspace/domain/command_panel.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/control_bar/panel_menu.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/control_bar/panel_tab.dart';

import '../helpers/app_fonts.dart';
import '../helpers/panel_edit_harness.dart';
import '../helpers/test_config_dir.dart';

/// Six cards of three commands: more than the short window below shows.
final _tallPanel = CommandPanel(
  page: 'p-1',
  pages: [
    PanelPage(
      id: 'p-1',
      name: 'Show',
      cards: [
        for (var c = 1; c <= 6; c++)
          PanelCard(
            id: 'c-$c',
            title: 'Card $c',
            icon: 'tune',
            items: [
              for (var i = 1; i <= 3; i++)
                PanelItem(
                  id: 'i-$c-$i',
                  entry: 'picture-mode',
                  osc: 'picture-mode-$c-$i',
                ),
            ],
          ),
      ],
    ),
  ],
);

const _longAction = 'Status screen with a name that is far too long';
const _longChoice =
    'Picture mode with a name that is far too long for the label above its '
    'dropdown';

/// One card with a command of each kind whose name can be cut.
const _namesPanel = CommandPanel(
  page: 'p-1',
  pages: [
    PanelPage(
      id: 'p-1',
      name: 'Show',
      cards: [
        PanelCard(
          id: 'c-1',
          title: 'Names',
          icon: 'tune',
          items: [
            PanelItem(id: 'i-1', entry: 'backup-auto-switch'),
            PanelItem(id: 'i-2', entry: 'status-key', label: _longAction),
            PanelItem(id: 'i-3', entry: 'picture-mode', label: _longChoice),
          ],
        ),
      ],
    ),
  ],
);

void main() {
  final configDir = useTempConfigDir();
  setUpAll(loadAppFonts);
  late PanelEditHarness h;
  setUp(() => h = PanelEditHarness(configDir));

  Finder key(String k) => find.byKey(ValueKey(k));

  final body = find.descendant(
    of: find.byType(PanelTab),
    matching: find.byType(SingleChildScrollView),
  );

  Future<ScrollController> shortWindow(
    WidgetTester tester, {
    double height = 560,
  }) async {
    await h.pump(tester, panel: _tallPanel);
    tester.view.physicalSize = Size(1280, height);
    await tester.pumpAndSettle();
    return tester.widget<SingleChildScrollView>(body).controller!;
  }

  group('an item menu on a low item', () {
    testWidgets('keeps the window margin and opens upward without room', (
      tester,
    ) async {
      // High enough for the menu on one side of any button.
      const height = 600.0;
      final scroll = await shortWindow(tester, height: height);
      await h.edit(tester);
      scroll.jumpTo(scroll.position.maxScrollExtent);
      await tester.pumpAndSettle();

      /// Opens the menu of [item]; the menu's rect and the button's.
      Future<(Rect, Rect)> openMenu(String item) async {
        await tester.tap(
          key('panel-item-menu-$item'),
          kind: PointerDeviceKind.mouse,
        );
        await tester.pumpAndSettle();
        final panel = find
            .ancestor(
              of: key('panel-item-menu-$item-remove'),
              matching: find.byType(Material),
            )
            .evaluate()
            .map((e) => e.renderObject! as RenderBox)
            .firstWhere((b) => b.size.height > 150);
        final menu = panel.localToGlobal(Offset.zero) & panel.size;
        return (menu, tester.getRect(key('panel-item-menu-$item')));
      }

      Future<void> closeMenu() async {
        await tester.sendKeyEvent(LogicalKeyboardKey.escape);
        await tester.pumpAndSettle();
      }

      // The last item: no room below its button for the menu, so it opens
      // upward.
      final (last, lastButton) = await openMenu('i-6-3');
      expect(last.bottom, lessThanOrEqualTo(height - 12));
      expect(last.bottom, lessThanOrEqualTo(lastButton.top));
      await closeMenu();

      // An item a little higher: scrolled until the menu would end 10 px above
      // the window's bottom, inside the framework's own 8 px and outside the
      // 12 px the popovers keep. It still goes above.
      final (down, button) = await openMenu('i-5-3');
      expect(down.top, greaterThan(button.bottom), reason: 'room below');
      // The height the menu works its direction out from: six rows, two
      // dividers and the theme's inset.
      expect(down.height, 6 * PanelMenu.rowHeight + 2 * 13 + 2 * 6);
      await closeMenu();
      final gap = height - button.bottom;
      scroll.jumpTo(
        scroll.position.maxScrollExtent - (gap - (4 + down.height + 10)),
      );
      await tester.pumpAndSettle();
      final (near, nearButton) = await openMenu('i-5-3');
      expect(near.bottom, lessThanOrEqualTo(height - 12));
      expect(
        near.bottom,
        lessThanOrEqualTo(nearButton.top),
        reason: 'it flipped, it did not squeeze under the margin',
      );
    });
  });

  group('the Options list', () {
    testWidgets('paints the hover of its rows inside its own scroll view', (
      tester,
    ) async {
      await h.pump(
        tester,
        panel: const CommandPanel(
          page: 'p-1',
          pages: [
            PanelPage(
              id: 'p-1',
              name: 'Show',
              cards: [
                PanelCard(
                  id: 'c-1',
                  title: 'Choices',
                  icon: 'tune',
                  items: [PanelItem(id: 'i-1', entry: 'lens-memory-load')],
                ),
              ],
            ),
          ],
        ),
      );
      await h.edit(tester);
      await h.menu(tester, 'panel-item-menu-i-1', 'options');
      await tester.pumpAndSettle();
      final row = key('panel-options-tick-i-1-memory-1');
      // The ink of a row goes on the nearest Material: it has to be one that
      // scrolls and clips with the list, or the highlight of a row scrolled
      // out of view is drawn over the labels above the list.
      final nearest = find
          .ancestor(of: row, matching: find.byType(Material))
          .evaluate()
          .first
          .widget;
      final list = find
          .ancestor(of: row, matching: find.byType(SingleChildScrollView))
          .first;
      expect(
        find.descendant(of: list, matching: find.byWidget(nearest)),
        findsOneWidget,
      );
    });
  });

  group('the icon picker', () {
    testWidgets('closing it with Escape does not scroll the list', (
      tester,
    ) async {
      final scroll = await shortWindow(tester);
      await h.edit(tester);
      scroll.jumpTo(300);
      await tester.pumpAndSettle();
      // The tile 4 px under the top edge: closer than the margin the focus
      // scroll keeps clear of the fade.
      final tile = key('panel-card-icon-c-3');
      final lift = tester.getTopLeft(tile).dy - tester.getTopLeft(body).dy - 4;
      scroll.jumpTo(scroll.offset + lift);
      await tester.pumpAndSettle();
      final at = scroll.offset;

      await tester.tap(tile, kind: PointerDeviceKind.mouse);
      await tester.pumpAndSettle();
      expect(find.text('Card icon'), findsOneWidget);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(find.text('Card icon'), findsNothing);
      expect(scroll.offset, at);
    });
  });

  group('dragging in the list', () {
    testWidgets('scrolls from 30 px inside the bottom edge and carries a '
        'label that stays on the window', (tester) async {
      final scroll = await shortWindow(tester);
      await h.edit(tester);
      final bottom = tester.getBottomLeft(body).dy;
      final from = tester.getCenter(key('panel-card-handle-c-1'));
      final gesture = await tester.startGesture(
        from,
        kind: PointerDeviceKind.mouse,
      );
      await tester.pump(const Duration(milliseconds: 50));
      await gesture.moveBy(const Offset(0, 10));
      await tester.pump(const Duration(milliseconds: 50));
      final to = Offset(from.dx, bottom - 30);
      await gesture.moveTo(to);
      await tester.pump(const Duration(milliseconds: 50));

      final pill = find
          .ancestor(of: find.text('Card 1'), matching: find.byType(Material))
          .evaluate()
          .map((e) => e.widget as Material)
          .firstWhere((m) => m.elevation == 4);
      final pillRect = tester.getRect(find.byWidget(pill));
      expect(pillRect.center.dy, closeTo(to.dy, 1));
      expect(pillRect.left, greaterThan(to.dx));
      expect(pillRect.bottom, lessThanOrEqualTo(560));

      for (var i = 0; i < 6; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      expect(scroll.offset, greaterThan(0));
      await gesture.up();
      await tester.pumpAndSettle();
    });
  });

  group('a name that is cut', () {
    Future<void> hover(WidgetTester tester, Finder at) async {
      // The mouse is already on the screen from the clicks that set the test
      // up.
      final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
      await mouse.moveTo(tester.getCenter(at));
      await tester.pump(const Duration(seconds: 1));
    }

    // A Toggle's name, an Action's button, a Choice's name above its dropdown.
    final cases = <String, (String, Finder Function())>{
      'a Toggle': (
        'Backup automatic switching',
        () => find.text('Backup automatic switching'),
      ),
      'an Action': (_longAction, () => key('panel-action-i-2')),
      'a Choice': (_longChoice, () => find.text(_longChoice)),
    };
    for (final editing in [false, true]) {
      for (final MapEntry(key: kind, value: (name, at)) in cases.entries) {
        testWidgets('$kind says its name in a tooltip '
            '${editing ? 'in Edit mode' : 'in the card'}', (tester) async {
          await h.pump(tester, panel: _namesPanel);
          if (editing) await h.edit(tester);
          expect(find.text(name), findsOneWidget);
          await hover(tester, at());
          // The cut name and the tooltip's.
          expect(find.text(name), findsNWidgets(2));
        });
      }
    }
  });
}
