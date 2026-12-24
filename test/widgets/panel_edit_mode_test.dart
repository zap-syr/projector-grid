import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/common/app_dropdown.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/control_bar/control_bar_tab_row.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/control_bar/panel_item_view.dart';

import '../helpers/app_fonts.dart';
import '../helpers/panel_edit_harness.dart';
import '../helpers/test_config_dir.dart';

void main() {
  final configDir = useTempConfigDir();
  setUpAll(loadAppFonts);
  late PanelEditHarness h;
  setUp(() => h = PanelEditHarness(configDir));

  Finder key(String k) => find.byKey(ValueKey(k));

  group('entering and leaving Edit mode', () {
    testWidgets('Edit Panel starts it, and the same row, Done Editing, ends '
        'it', (tester) async {
      await h.pump(tester);
      (String?, IconData?) row() {
        final inRow = key('panel-menu-edit');
        return (
          tester
              .widget<Text>(
                find.descendant(of: inRow, matching: find.byType(Text)),
              )
              .data,
          tester
              .widget<Icon>(
                find.descendant(of: inRow, matching: find.byType(Icon)),
              )
              .icon,
        );
      }

      await h.menu(tester, 'panel-menu');
      expect(row(), ('Edit Panel', Icons.edit_note));
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();

      await h.edit(tester);
      expect(key('panel-card-handle-c-1'), findsOneWidget);
      await h.menu(tester, 'panel-menu');
      expect(row(), ('Done Editing', Icons.check));
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();

      await h.endEdit(tester);
      expect(key('panel-card-handle-c-1'), findsNothing);
    });

    testWidgets('Edit Panel on General opens the Panel in Edit mode', (
      tester,
    ) async {
      await h.pump(tester, openPanelTab: false);
      expect(key('panel-card-c-1'), findsNothing, reason: 'General is shown');
      await h.edit(tester);
      expect(key('panel-card-c-1'), findsOneWidget, reason: 'Panel is shown');
      expect(key('panel-card-handle-c-1'), findsOneWidget);
    });

    testWidgets('Edit mode is not saved: a fresh bar opens outside it', (
      tester,
    ) async {
      await h.pump(tester);
      await h.edit(tester);
      expect(h.saved().containsKey('editing'), isFalse);
      await tester.pumpWidget(const SizedBox());
      await h.pump(tester);
      expect(key('panel-card-handle-c-1'), findsNothing);
    });

    testWidgets('the tab row keeps its place and size in Edit mode', (
      tester,
    ) async {
      await h.pump(tester, openPanelTab: false);
      final row = find.byType(ControlBarTabRow);
      List<Rect> places() => [
        for (final f in [row, key('control-bar-tabs'), key('panel-menu')])
          tester.getRect(f),
        // The label of the shown tab is bolder, so only its middle stays.
        for (final tab in ['General', 'Panel'])
          Rect.fromCircle(
            center: Offset(
              tester
                  .getCenter(find.descendant(of: row, matching: find.text(tab)))
                  .dx
                  .roundToDouble(),
              0,
            ),
            radius: 1,
          ),
      ];
      final normal = places();
      // The gutters and the 1 px border of the 344 px bar, 8 px between.
      expect(normal[1].size, const Size(279, 40));
      expect(normal[2].size, const Size.square(32));
      expect(normal[2].left - normal[1].right, 8);

      await h.tap(tester, find.text('Panel'));
      expect(places(), normal, reason: 'Panel');
      await h.edit(tester);
      expect(places(), normal, reason: 'Panel, Edit mode');
      await h.tap(tester, find.text('General'));
      expect(places(), normal, reason: 'General, which ended Edit mode');
      await h.edit(tester);
      expect(places(), normal, reason: 'Edit mode, started from General');
      await h.endEdit(tester);
      expect(places(), normal, reason: 'Panel, Edit mode left');
    });

    testWidgets('Done, Escape and the General tab each end Edit mode', (
      tester,
    ) async {
      await h.pump(tester);
      Future<void> inEdit() async {
        await h.edit(tester);
        expect(key('panel-card-handle-c-1'), findsOneWidget);
      }

      await inEdit();
      await h.tap(tester, panelEditDone);
      expect(key('panel-card-handle-c-1'), findsNothing, reason: 'Done');
      expect(panelEditDone, findsNothing);

      await inEdit();
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(key('panel-card-handle-c-1'), findsNothing, reason: 'Escape');

      await inEdit();
      await h.tap(tester, find.text('General'));
      await h.tap(tester, find.text('Panel'));
      expect(
        key('panel-card-handle-c-1'),
        findsNothing,
        reason: 'the General tab',
      );
    });

    testWidgets('Escape in a name field only puts the name back', (
      tester,
    ) async {
      await h.pump(tester);
      await h.edit(tester);
      await h.tap(tester, key('panel-card-title-c-1'));
      await tester.enterText(key('panel-card-title-c-1'), 'Changed');
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(key('panel-card-handle-c-1'), findsOneWidget);
      expect(h.panel.pages.first.cards.first.title, 'Picture');
    });

    testWidgets('Escape in an open menu only closes the menu', (tester) async {
      await h.pump(tester);
      await h.edit(tester);
      await h.tap(tester, key('panel-card-menu-c-1'));
      expect(key('panel-card-menu-c-1-rename'), findsOneWidget);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(key('panel-card-menu-c-1-rename'), findsNothing);
      expect(key('panel-card-handle-c-1'), findsOneWidget);
    });

    testWidgets('a held Escape closes a dialog of the panel menu, no more', (
      tester,
    ) async {
      await h.pump(tester);
      for (final (opener, open) in [
        (() => h.edit(tester), 'panel-card-handle-c-1'),
        (() => h.menu(tester, 'panel-menu', 'search'), 'panel-find-field'),
      ]) {
        await opener();
        await h.menu(tester, 'panel-menu', 'new-page');
        await tester.sendKeyDownEvent(LogicalKeyboardKey.escape);
        await tester.pumpAndSettle();
        expect(find.byType(Dialog), findsNothing);
        for (var i = 0; i < 3; i++) {
          await tester.sendKeyRepeatEvent(LogicalKeyboardKey.escape);
          await tester.pumpAndSettle();
        }
        expect(key(open), findsOneWidget);
        await tester.sendKeyUpEvent(LogicalKeyboardKey.escape);
        // A press of its own does what it always did.
        await tester.sendKeyEvent(LogicalKeyboardKey.escape);
        await tester.pumpAndSettle();
        expect(key(open), findsNothing);
      }
    });
  });

  group('the commands are inert in Edit mode', () {
    Future<void> pressEverything(WidgetTester tester) async {
      for (final k in [
        'panel-action-i-4',
        'panel-on-i-2',
        'panel-off-i-2',
        'panel-option-i-3-memory-1',
        'run-1734',
      ]) {
        await h.tapInert(tester, key(k));
      }
      // The dropdown does not even open.
      await h.tapInert(
        tester,
        find.descendant(
          of: key('panel-choice-i-1'),
          matching: find.byType(AppDropdown<String>),
        ),
      );
      expect(find.byType(MenuItemButton), findsNothing);
      await h.tapInert(
        tester,
        find.descendant(
          of: key('panel-choice-i-1'),
          matching: find.widgetWithText(FilledButton, 'Set'),
        ),
      );
    }

    testWidgets('nothing sends in Edit mode, and Done brings sending back', (
      tester,
    ) async {
      await h.pump(tester);
      await h.edit(tester);
      await pressEverything(tester);
      expect(h.sent(), isEmpty);

      // Not by the keyboard either.
      for (var i = 0; i < 40; i++) {
        await tester.sendKeyEvent(LogicalKeyboardKey.tab);
        final primary = FocusManager.instance.primaryFocus?.context;
        expect(
          primary?.findAncestorWidgetOfExactType<PanelItemView>(),
          isNull,
          reason: 'Tab stop $i is in an item',
        );
      }

      await h.endEdit(tester);
      await h.tap(tester, key('panel-action-i-4'));
      expect(h.sent(), isNotEmpty);
    });

    testWidgets('the control sits at 72 percent opacity', (tester) async {
      await h.pump(tester);
      await h.edit(tester);
      final opacity = tester.widget<Opacity>(
        find
            .ancestor(
              of: key('panel-action-i-4'),
              matching: find.byType(Opacity),
            )
            .first,
      );
      expect(opacity.opacity, 0.72);
    });

    testWidgets(
      'an item has its handle at the left and its menu at the right',
      (tester) async {
        await h.pump(tester);
        await h.edit(tester);
        for (final id in ['i-1', 'i-2', 'i-3', 'i-4', 'i-5']) {
          final item = tester.getRect(key('panel-item-$id'));
          final handle = tester.getRect(key('panel-item-handle-$id'));
          final more = tester.getRect(key('panel-item-menu-$id'));
          expect(handle.left, item.left, reason: id);
          expect(handle.width, 24, reason: id);
          expect(more.right, item.right, reason: id);
          expect(more.width, 32, reason: id);
          final control = tester.getRect(
            find
                .descendant(
                  of: key('panel-item-$id'),
                  // The inert control, not the item's own drag dimming.
                  matching: find.byWidgetPredicate(
                    (w) => w is Opacity && w.opacity == 0.72,
                  ),
                )
                .first,
          );
          expect(control.left, greaterThan(handle.right), reason: id);
          expect(control.right, lessThan(more.left), reason: id);
        }
      },
    );
  });

  group('the card header', () {
    testWidgets('holds the handle, icon, title, chevron and menu', (
      tester,
    ) async {
      await h.pump(tester);
      await h.edit(tester);
      final card = tester.getRect(key('panel-card-c-1'));
      final handle = tester.getRect(key('panel-card-handle-c-1'));
      final tile = tester.getRect(key('panel-card-icon-c-1'));
      final title = tester.getRect(key('panel-card-title-c-1'));
      final chevron = tester.getRect(key('panel-chevron-c-1'));
      final more = tester.getRect(key('panel-card-menu-c-1'));
      expect(handle.width, 24);
      expect(tile.size, const Size(30, 30));
      expect(title.height, 32);
      expect(chevron.size, const Size(32, 32));
      expect(more.size, const Size(32, 32));
      expect(handle.right, lessThanOrEqualTo(tile.left));
      expect(tile.right, lessThan(title.left));
      expect(title.right, lessThan(chevron.left));
      expect(chevron.right, lessThan(more.left));
      expect(more.right, lessThan(card.right));
    });

    testWidgets('the chevron still folds the card', (tester) async {
      await h.pump(tester);
      await h.edit(tester);
      await h.tap(tester, key('panel-chevron-c-1'));
      expect(h.panel.currentPage.cards.first.collapsed, isTrue);
      expect(key('panel-item-i-1'), findsNothing);
    });
  });
}
