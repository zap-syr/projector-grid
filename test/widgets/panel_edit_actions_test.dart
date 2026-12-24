import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:projector_grid/features/workspace/domain/command_panel.dart';
import 'package:projector_grid/features/workspace/domain/custom_command.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/common/confirm_dialog.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/control_bar/panel_dashed_button.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/custom_command_dialog.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/panel/panel_icon_grid.dart';

import '../helpers/app_fonts.dart';
import '../helpers/panel_edit_harness.dart';
import '../helpers/test_config_dir.dart';

void main() {
  final configDir = useTempConfigDir();
  setUpAll(loadAppFonts);
  late PanelEditHarness h;
  setUp(() => h = PanelEditHarness(configDir));

  Finder key(String k) => find.byKey(ValueKey(k));

  List<String> cardIds() => [for (final c in h.panel.currentPage.cards) c.id];
  List<String> itemIds(String card) => [
    for (final c in h.panel.pages.expand((p) => p.cards))
      if (c.id == card)
        for (final i in c.items) i.id,
  ];

  Future<void> editing(WidgetTester tester) async {
    await h.pump(tester);
    await h.edit(tester);
  }

  Map<String, dynamic> savedItem(String id) => {
    for (final p in h.saved()['pages'])
      for (final c in p['cards'])
        for (final i in c['items'])
          i['id'] as String: i as Map<String, dynamic>,
  }[id]!;

  group('the card menu', () {
    testWidgets('lists Rename, Move to Page, a divider and a red Delete Card', (
      tester,
    ) async {
      await editing(tester);
      await h.tap(tester, key('panel-card-menu-c-1'));
      for (final row in ['rename', 'move', 'delete']) {
        expect(key('panel-card-menu-c-1-$row'), findsOneWidget, reason: row);
      }
      expect(find.text('Rename'), findsOneWidget);
      expect(find.text('Move to Page'), findsOneWidget);
      expect(find.text('Delete Card'), findsOneWidget);
      expect(find.byType(Divider), findsOneWidget);
      final delete = tester.widget<Text>(find.text('Delete Card'));
      expect(
        delete.style!.color,
        Theme.of(tester.element(find.text('Delete Card'))).colorScheme.error,
      );
    });

    testWidgets('Move to Page moves the card to the end of the other page', (
      tester,
    ) async {
      await editing(tester);
      await h.tap(tester, key('panel-card-menu-c-1'));
      await h.tap(tester, key('panel-card-menu-c-1-move'));
      await h.tap(tester, key('panel-card-menu-c-1-move-p-2'));
      expect(cardIds(), ['c-2', 'c-5']);
      expect([for (final c in h.panel.pages[1].cards) c.id], ['c-3', 'c-1']);
      expect(
        [for (final c in h.saved()['pages'][1]['cards']) c['id']],
        ['c-3', 'c-1'],
      );
    });

    testWidgets('Move to Page is off with one page', (tester) async {
      await h.pump(
        tester,
        panel: CommandPanel(page: 'p-1', pages: [editPanel.pages.first]),
      );
      await h.edit(tester);
      await h.tap(tester, key('panel-card-menu-c-1'));
      final move = tester.widget<MenuItemButton>(
        find.descendant(
          of: key('panel-card-menu-c-1-move'),
          matching: find.byType(MenuItemButton),
        ),
      );
      expect(move.onPressed, isNull);
    });

    testWidgets('Delete Card asks when the card holds commands', (
      tester,
    ) async {
      await editing(tester);
      await h.menu(tester, 'panel-card-menu-c-1', 'delete');
      expect(find.byType(ConfirmDialog<bool>), findsOneWidget);
      expect(find.text('Delete "Picture"?'), findsOneWidget);
      expect(find.text('3 commands will be deleted.'), findsOneWidget);
      // Cancel keeps it.
      await h.tap(tester, find.text('Cancel'));
      expect(cardIds(), contains('c-1'));

      await h.menu(tester, 'panel-card-menu-c-1', 'delete');
      await h.tap(tester, find.widgetWithText(FilledButton, 'Delete'));
      expect(cardIds(), ['c-2', 'c-5']);
      expect(
        [for (final c in h.saved()['pages'][0]['cards']) c['id']],
        ['c-2', 'c-5'],
      );
    });

    testWidgets('Delete Card asks nothing for an empty card', (tester) async {
      await editing(tester);
      await h.menu(tester, 'panel-card-menu-c-5', 'delete');
      expect(find.byType(ConfirmDialog<bool>), findsNothing);
      expect(cardIds(), ['c-1', 'c-2']);
    });

    testWidgets('Delete Card names the OSC address of every command', (
      tester,
    ) async {
      await editing(tester);
      await h.menu(tester, 'panel-card-menu-c-2', 'delete');
      Finder address(String a) => find.textContaining(a, findRichText: true);
      expect(address('/pgrid/all/panel/status-screen'), findsOneWidget);
      expect(address('/pgrid/all/custom/house-look'), findsOneWidget);
      expect(
        tester.getTopLeft(address('/pgrid/all/panel/status-screen')).dy,
        lessThan(tester.getTopLeft(address('/pgrid/all/custom/house-look')).dy),
      );
      // One lead line, each address on a row of its own.
      expect(find.text('These OSC addresses stop answering'), findsOneWidget);
      expect(find.text('This OSC address stops answering'), findsNothing);
      expect(
        tester
            .getSize(
              find.textContaining(
                '/pgrid/all/custom/house-look',
                findRichText: true,
              ),
            )
            .height,
        lessThan(24),
        reason: 'one line',
      );
    });

    testWidgets('Delete Card with two raw commands says the plural', (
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
                  title: 'Looks',
                  icon: 'tune',
                  items: [
                    PanelItem(
                      id: 'i-1',
                      raw: CustomCommand(
                        id: '1734',
                        name: 'House look',
                        command: 'VXX:LOPI2=+00500',
                      ),
                    ),
                    PanelItem(
                      id: 'i-2',
                      raw: CustomCommand(
                        id: '1735',
                        name: 'Show look',
                        command: 'VXX:LOPI2=+00600',
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ],
        ),
      );
      await h.edit(tester);
      await h.menu(tester, 'panel-card-menu-c-1', 'delete');
      expect(find.text('These OSC addresses stop answering'), findsOneWidget);
      expect(find.text('This OSC address stops answering'), findsNothing);
    });
  });

  group('renaming a card', () {
    testWidgets('Enter keeps the new title and saves', (tester) async {
      await editing(tester);
      await tester.tap(key('panel-card-title-c-1'));
      await tester.pumpAndSettle();
      await tester.enterText(key('panel-card-title-c-1'), 'Look');
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      expect(h.panel.currentPage.cards.first.title, 'Look');
      expect(h.saved()['pages'][0]['cards'][0]['title'], 'Look');
    });

    testWidgets('Escape puts the old title back', (tester) async {
      await editing(tester);
      await tester.tap(key('panel-card-title-c-1'));
      await tester.pumpAndSettle();
      await tester.enterText(key('panel-card-title-c-1'), 'Look');
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(h.panel.currentPage.cards.first.title, 'Picture');
      expect(find.text('Look'), findsNothing);
      expect(find.text('Picture'), findsOneWidget);
      // Escape inside the field did not leave Edit mode.
      expect(key('panel-card-handle-c-1'), findsOneWidget);
    });

    testWidgets('losing the focus keeps the new title', (tester) async {
      await editing(tester);
      await tester.tap(key('panel-card-title-c-1'));
      await tester.pumpAndSettle();
      await tester.enterText(key('panel-card-title-c-1'), 'Look');
      await tester.tap(key('panel-card-title-c-2'));
      await tester.pumpAndSettle();
      expect(h.panel.currentPage.cards.first.title, 'Look');
    });

    testWidgets('an empty title puts the old one back', (tester) async {
      await editing(tester);
      await tester.tap(key('panel-card-title-c-1'));
      await tester.pumpAndSettle();
      await tester.enterText(key('panel-card-title-c-1'), '   ');
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      expect(h.panel.currentPage.cards.first.title, 'Picture');
      expect(find.text('Picture'), findsOneWidget);
    });

    testWidgets('Rename in the card menu focuses the title field', (
      tester,
    ) async {
      await editing(tester);
      await h.menu(tester, 'panel-card-menu-c-1', 'rename');
      await tester.pumpAndSettle();
      final field = tester.widget<EditableText>(
        find.descendant(
          of: key('panel-card-title-c-1'),
          matching: find.byType(EditableText),
        ),
      );
      expect(field.focusNode.hasFocus, isTrue);
    });
  });

  group('the card icon', () {
    testWidgets('the tile opens the picker beside it and a pick sets and '
        'saves the icon', (tester) async {
      await editing(tester);
      await h.tap(tester, key('panel-card-icon-c-1'));
      expect(find.text('Card icon'), findsWidgets);
      expect(find.text('48 icons'), findsOneWidget);
      expect(find.byType(PanelIconGrid), findsOneWidget);
      final grid = tester.getRect(find.byType(PanelIconGrid));
      final tile = tester.getRect(key('panel-card-icon-c-1'));
      expect(grid.right, lessThan(tile.left), reason: 'left of the tile');
      expect(grid.size, const Size(260, 8 * 40 + 7 * 4), reason: '6 x 8');

      await h.tap(tester, key('panel-icon-lens'));
      expect(h.panel.currentPage.cards.first.icon, 'lens');
      expect(h.saved()['pages'][0]['cards'][0]['icon'], 'lens');
      expect(find.byType(PanelIconGrid), findsNothing, reason: 'closed');
    });
  });

  group('a new card', () {
    testWidgets('New card makes a card at the end of the shown page', (
      tester,
    ) async {
      await editing(tester);
      await h.tap(tester, key('panel-new-card'));
      expect(
        tester.getSize(find.byType(PanelIconGrid)),
        Size(tester.getSize(key('new-card-name')).width, 6 * 40 + 5 * 4),
        reason: '8 x 6 over the form',
      );
      await tester.enterText(key('new-card-name'), 'Fresh');
      await h.tap(tester, key('panel-icon-lens'));
      await h.tap(tester, key('dialog-footer-action'));
      expect(cardIds().length, 4);
      final made = h.panel.currentPage.cards.last;
      expect((made.title, made.icon), ('Fresh', 'lens'));
      expect(h.saved()['pages'][0]['cards'].last['title'], 'Fresh');
      expect(h.panel.pages[1].cards.length, 1);
    });

    testWidgets('Create card is off while the name is empty', (tester) async {
      await editing(tester);
      await h.tap(tester, key('panel-new-card'));
      expect(
        tester.widget<FilledButton>(key('dialog-footer-action')).onPressed,
        isNull,
      );
      await tester.enterText(key('new-card-name'), 'x');
      await tester.pump();
      expect(
        tester.widget<FilledButton>(key('dialog-footer-action')).onPressed,
        isNotNull,
      );
    });

    testWidgets('the empty state makes a card too', (tester) async {
      await h.pump(
        tester,
        panel: const CommandPanel(
          page: 'p-1',
          pages: [PanelPage(id: 'p-1', name: 'Show')],
        ),
      );
      await h.tap(tester, key('panel-new-card'));
      await tester.enterText(key('new-card-name'), 'First');
      await h.tap(tester, key('dialog-footer-action'));
      expect(h.panel.currentPage.cards.single.title, 'First');
      expect(key('panel-empty'), findsNothing);
    });

    testWidgets('Add command is there at the end of every open card', (
      tester,
    ) async {
      await editing(tester);
      for (final id in ['c-1', 'c-2', 'c-5']) {
        final add = key('panel-add-command-$id');
        expect(add, findsOneWidget, reason: id);
        expect(tester.widget<PanelDashedButton>(add).onPressed, isNotNull);
        expect(tester.getSize(add).height, 36);
      }
      await h.tap(tester, key('panel-chevron-c-1'));
      expect(key('panel-add-command-c-1'), findsNothing);
    });
  });

  group('the item menu', () {
    testWidgets('a Library item: Rename, Options, Move to Card, Remove', (
      tester,
    ) async {
      await editing(tester);
      await h.tap(tester, key('panel-item-menu-i-1'));
      for (final row in ['rename', 'options', 'move', 'remove']) {
        expect(key('panel-item-menu-i-1-$row'), findsOneWidget, reason: row);
      }
      expect(key('panel-item-menu-i-1-edit'), findsNothing);
      final remove = tester.widget<Text>(find.text('Remove'));
      expect(remove.style!.color, isNotNull);
    });

    testWidgets('Options is off for an item that is not a Choice', (
      tester,
    ) async {
      await editing(tester);
      await h.tap(tester, key('panel-item-menu-i-2'));
      expect(
        tester
            .widget<MenuItemButton>(
              find.descendant(
                of: key('panel-item-menu-i-2-options'),
                matching: find.byType(MenuItemButton),
              ),
            )
            .onPressed,
        isNull,
      );
    });

    testWidgets('a raw item: Edit..., Move to Card, Remove', (tester) async {
      await editing(tester);
      await h.tap(tester, key('panel-item-menu-i-5'));
      expect(key('panel-item-menu-i-5-edit'), findsOneWidget);
      expect(key('panel-item-menu-i-5-move'), findsOneWidget);
      expect(key('panel-item-menu-i-5-remove'), findsOneWidget);
      expect(key('panel-item-menu-i-5-rename'), findsNothing);
      expect(key('panel-item-menu-i-5-options'), findsNothing);
    });

    testWidgets('Edit... opens the custom command dialog and saves through '
        'the existing facade', (tester) async {
      await editing(tester);
      await h.menu(tester, 'panel-item-menu-i-5', 'edit');
      expect(find.byType(CustomCommandDialog), findsOneWidget);
      final fields = find.descendant(
        of: find.byType(CustomCommandDialog),
        matching: find.byType(TextField),
      );
      await tester.enterText(fields.first, 'Warm look');
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, 'Save'));
      await tester.pumpAndSettle();
      expect(h.panel.currentPage.cards[1].items.last.raw!.name, 'Warm look');
      expect(h.panel.currentPage.cards[1].items.last.raw!.id, '1734');
      expect(
        savedItem('i-5')['name'] ?? savedItem('i-5')['raw']['name'],
        'Warm look',
      );
    });

    testWidgets('Remove on a Library item asks nothing and removes it', (
      tester,
    ) async {
      await editing(tester);
      await h.menu(tester, 'panel-item-menu-i-2', 'remove');
      expect(find.byType(ConfirmDialog<bool>), findsNothing);
      expect(itemIds('c-1'), ['i-1', 'i-3']);
      expect(
        [for (final i in h.saved()['pages'][0]['cards'][0]['items']) i['id']],
        ['i-1', 'i-3'],
      );
    });

    testWidgets('Remove on a raw item asks and names its OSC address', (
      tester,
    ) async {
      await editing(tester);
      await h.menu(tester, 'panel-item-menu-i-5', 'remove');
      expect(find.byType(ConfirmDialog<bool>), findsOneWidget);
      expect(
        find.textContaining('/pgrid/all/custom/house-look', findRichText: true),
        findsOneWidget,
      );
      await h.tap(tester, find.text('Cancel'));
      expect(itemIds('c-2'), ['i-4', 'i-5']);
      await h.menu(tester, 'panel-item-menu-i-5', 'remove');
      await h.tap(tester, find.widgetWithText(FilledButton, 'Remove'));
      expect(itemIds('c-2'), ['i-4']);
    });

    testWidgets('Move to Card lists the cards of every page by page and '
        'moves the item to the end of the one picked', (tester) async {
      await editing(tester);
      await h.tap(tester, key('panel-item-menu-i-1'));
      await h.tap(tester, key('panel-item-menu-i-1-move'));
      // Both pages are named, the item's own card is not listed.
      expect(key('panel-item-menu-i-1-move-c-1'), findsNothing);
      // Page by page: Show's cards, the heading Stage, then Stage's card.
      final y = [
        for (final k in [
          'panel-item-menu-i-1-move-c-2',
          'panel-item-menu-i-1-move-c-5',
          'panel-item-menu-i-1-move-c-3',
        ])
          tester.getTopLeft(key(k)).dy,
      ];
      expect(y[0], lessThan(y[1]));
      expect(y[1], lessThan(y[2]));
      final heading = tester.getTopLeft(find.text('Stage').last).dy;
      expect(heading, inExclusiveRange(y[1], y[2]));
      await h.tap(tester, key('panel-item-menu-i-1-move-c-3'));
      expect(itemIds('c-1'), ['i-2', 'i-3']);
      expect(itemIds('c-3'), ['i-6', 'i-1']);
      expect(
        [for (final i in h.saved()['pages'][1]['cards'][0]['items']) i['id']],
        ['i-6', 'i-1'],
      );
    });
  });

  group('renaming an item', () {
    testWidgets('Rename edits the label in place, never the OSC name', (
      tester,
    ) async {
      await editing(tester);
      await h.menu(tester, 'panel-item-menu-i-2', 'rename');
      await tester.enterText(key('panel-rename-i-2'), 'QPD mode');
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      final item = h.panel.currentPage.cards.first.items[1];
      expect(item.label, 'QPD mode');
      expect(item.osc, 'qpd');
      expect(savedItem('i-2')['label'], 'QPD mode');
      expect(savedItem('i-2')['osc'], 'qpd');
      expect(find.text('QPD mode'), findsOneWidget);
      expect(key('panel-rename-i-2'), findsNothing);
    });

    testWidgets('Escape restores and an empty label means the entry name', (
      tester,
    ) async {
      await editing(tester);
      await h.menu(tester, 'panel-item-menu-i-2', 'rename');
      await tester.enterText(key('panel-rename-i-2'), 'Gone');
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(h.panel.currentPage.cards.first.items[1].label, isNull);
      expect(key('panel-rename-i-2'), findsNothing);

      await h.menu(tester, 'panel-item-menu-i-2', 'rename');
      await tester.enterText(key('panel-rename-i-2'), 'Mine');
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      expect(h.panel.currentPage.cards.first.items[1].label, 'Mine');

      await h.menu(tester, 'panel-item-menu-i-2', 'rename');
      await tester.enterText(key('panel-rename-i-2'), '');
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      expect(h.panel.currentPage.cards.first.items[1].label, isNull);
      expect(find.text('Quad Pixel Drive'), findsWidgets);
    });
  });
}
