import 'dart:math';

import 'package:clock/clock.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:projector_grid/features/workspace/domain/command_library/library_catalog.dart';
import 'package:projector_grid/features/workspace/domain/command_library/library_entry.dart';
import 'package:projector_grid/features/workspace/domain/command_panel.dart';
import 'package:projector_grid/features/workspace/domain/command_panel_edit.dart'
    hide addEntryItem, addRawItem;
import 'package:projector_grid/features/workspace/domain/command_panel_edit.dart'
    as edit;
import 'package:projector_grid/features/workspace/domain/custom_command.dart';

/// Two pages: `Show` (cards `Picture` and `Display`) and `Rehearsal` (card
/// `Other`).
CommandPanel _panel() {
  var panel = CommandPanel.empty();
  panel = renamePage(panel, 'p-1', 'Show');
  panel = addCard(panel, 'p-1', 'Picture', icon: 'image', id: 'c-1');
  panel = addCard(panel, 'p-1', 'Display', id: 'c-2');
  panel = addPage(panel, 'Rehearsal', id: 'p-2');
  panel = addCard(panel, 'p-2', 'Other', id: 'c-3');
  return showPage(panel, 'p-1');
}

/// The items of these tests are `i-1`, `i-2` and so on, one more than the
/// highest there is.
String _nextItem(CommandPanel panel) {
  final numbers = [for (final i in panel.items) int.parse(i.id.substring(2))];
  return 'i-${numbers.fold(0, max) + 1}';
}

CommandPanel addEntryItem(
  CommandPanel panel,
  String cardId,
  LibraryEntry entry, {
  PanelShow show = PanelShow.dropdown,
  String? label,
  int? index,
}) => edit.addEntryItem(
  panel,
  cardId,
  entry,
  show: show,
  label: label,
  index: index,
  id: _nextItem(panel),
);

CommandPanel? addRawItem(
  CommandPanel panel,
  String cardId,
  String name,
  String command, {
  required String rawId,
}) => edit.addRawItem(
  panel,
  cardId,
  name,
  command,
  rawId: rawId,
  id: _nextItem(panel),
);

PanelCard _card(CommandPanel panel, String id) =>
    [for (final p in panel.pages) ...p.cards].firstWhere((c) => c.id == id);

List<String> _itemIds(CommandPanel panel, String cardId) => [
  for (final i in _card(panel, cardId).items) i.id,
];

PanelItem _item(CommandPanel panel, String id) => [
  for (final p in panel.pages)
    for (final c in p.cards) ...c.items,
].firstWhere((i) => i.id == id);

void main() {
  final picture = libraryEntryById('picture-mode')!;
  final gamma = libraryEntryById('gamma')!;

  group('ids', () {
    test('the id of something deleted is not given again', () {
      withClock(Clock.fixed(DateTime(2026, 3, 4)), () {
        var panel = _panel();
        final seen = <String>{};
        for (var i = 0; i < 3; i++) {
          panel = addPage(panel, 'Page');
          final page = panel.pages.last.id;
          panel = addCard(panel, page, 'Card');
          final card = panel.pages.last.cards.single.id;
          panel = edit.addEntryItem(panel, card, picture);
          final item = panel.pages.last.items.single.id;
          expect(page, startsWith('p-'));
          expect(card, startsWith('c-'));
          expect(item, startsWith('i-'));
          expect([page, card, item].map(seen.add), everyElement(isTrue));
          panel = deletePage(panel, page);
        }
      });
    });

    test('a new id is above every number in the panel, whatever the clock', () {
      // The clock of the PC was years ahead when this page was made.
      final ahead = DateTime(2099).microsecondsSinceEpoch;
      final panel = addPage(_panel(), 'Page', id: 'p-$ahead');
      final next = int.parse(nextPanelId(panel, 'p').substring(2));
      expect(next, greaterThan(ahead));
    });
  });

  group('pages', () {
    test('adding a page shows it', () {
      final panel = addPage(_panel(), ' Soundcheck ');
      expect(panel.pages.last.name, 'Soundcheck');
      expect(panel.page, panel.pages.last.id);
    });

    test('renames a page', () {
      final panel = renamePage(_panel(), 'p-2', 'Doors');
      expect(panel.pages[1].name, 'Doors');
      expect(panel.pages[0].name, 'Show');
    });

    test('deleting a page removes its cards', () {
      final panel = deletePage(_panel(), 'p-2');
      expect(panel.pages.map((p) => p.id), ['p-1']);
      expect(panel.page, 'p-1');
    });

    test('the last page cannot be deleted', () {
      final panel = deletePage(deletePage(_panel(), 'p-2'), 'p-1');
      expect(panel.pages.single.id, 'p-1');
    });

    test('deleting the page shown shows the one before it', () {
      var panel = addPage(_panel(), 'Three', id: 'p-3');
      panel = showPage(panel, 'p-3');
      expect(deletePage(panel, 'p-3').page, 'p-2');
      panel = showPage(panel, 'p-1');
      expect(deletePage(panel, 'p-1').page, 'p-2');
    });

    test('deleting another page keeps the page shown', () {
      expect(deletePage(_panel(), 'p-2').page, 'p-1');
    });

    test('moves a page', () {
      final panel = movePage(_panel(), 0, 1);
      expect(panel.pages.map((p) => p.id), ['p-2', 'p-1']);
    });

    test('shows a page, and not one that is not there', () {
      expect(showPage(_panel(), 'p-2').page, 'p-2');
      expect(showPage(_panel(), 'p-9').page, 'p-1');
    });

    test('leaves the panel it was given as it was', () {
      final before = _panel();
      final json = before.toJsonString();
      addPage(before, 'x');
      deletePage(before, 'p-2');
      movePage(before, 0, 1);
      renamePage(before, 'p-1', 'y');
      expect(before.toJsonString(), json);
    });
  });

  group('cards', () {
    test('adds a card at the end of a page with a trimmed title', () {
      final panel = addCard(_panel(), 'p-2', '  New  ', icon: 'star');
      final card = panel.pages[1].cards.last;
      expect(card.title, 'New');
      expect(card.icon, 'star');
      expect(card.collapsed, isFalse);
    });

    test('a new card has the default icon', () {
      final panel = addCard(_panel(), 'p-1', 'X');
      expect(panel.pages.first.cards.last.icon, 'tune');
    });

    test('renames, sets the icon and folds a card', () {
      var panel = renameCard(_panel(), 'c-1', 'Look');
      panel = setCardIcon(panel, 'c-1', 'palette');
      panel = setCardCollapsed(panel, 'c-1', true);
      final card = _card(panel, 'c-1');
      expect(card.title, 'Look');
      expect(card.icon, 'palette');
      expect(card.collapsed, isTrue);
    });

    test('deletes a card with its items', () {
      var panel = addEntryItem(_panel(), 'c-1', picture);
      panel = deleteCard(panel, 'c-1');
      expect(panel.pages[0].cards.map((c) => c.id), ['c-2']);
      expect([
        for (final p in panel.pages) ...p.cards.expand((c) => c.items),
      ], isEmpty);
    });

    test('moves a card inside a page', () {
      final panel = moveCard(_panel(), 'c-1', 'p-1', 1);
      expect(panel.pages[0].cards.map((c) => c.id), ['c-2', 'c-1']);
    });

    test('moves a card to another page, with its items', () {
      var panel = addEntryItem(_panel(), 'c-1', picture);
      panel = moveCard(panel, 'c-1', 'p-2', 0);
      expect(panel.pages[0].cards.map((c) => c.id), ['c-2']);
      expect(panel.pages[1].cards.map((c) => c.id), ['c-1', 'c-3']);
      expect(_itemIds(panel, 'c-1'), ['i-1']);
    });

    test('a move to a page or of a card that is not there changes nothing', () {
      final before = _panel();
      expect(
        moveCard(before, 'c-1', 'p-9', 0).toJsonString(),
        before.toJsonString(),
      );
      expect(
        moveCard(before, 'c-9', 'p-1', 0).toJsonString(),
        before.toJsonString(),
      );
    });

    test('collapses and expands every card of a page only', () {
      var panel = setAllCollapsed(_panel(), 'p-1', true);
      expect(_card(panel, 'c-1').collapsed, isTrue);
      expect(_card(panel, 'c-2').collapsed, isTrue);
      expect(_card(panel, 'c-3').collapsed, isFalse);
      panel = setAllCollapsed(panel, 'p-1', false);
      expect(_card(panel, 'c-1').collapsed, isFalse);
    });
  });

  group('items', () {
    test('adds an entry at the end of a card, and at an index', () {
      var panel = addEntryItem(_panel(), 'c-1', picture);
      panel = addEntryItem(panel, 'c-1', gamma);
      panel = addEntryItem(panel, 'c-1', picture, index: 0);
      expect(_itemIds(panel, 'c-1'), ['i-3', 'i-1', 'i-2']);
      expect(_item(panel, 'i-1').entry, 'picture-mode');
      expect(_item(panel, 'i-1').show, PanelShow.dropdown);
      expect(_item(panel, 'i-1').pick, isNull);
    });

    test('adds a Choice entry shown as buttons', () {
      final panel = addEntryItem(
        _panel(),
        'c-1',
        picture,
        show: PanelShow.buttons,
      );
      expect(_item(panel, 'i-1').show, PanelShow.buttons);
      expect(_item(panel, 'i-1').options, isNull);
    });

    test('renames an item, and an empty label puts the entry name back', () {
      var panel = addEntryItem(_panel(), 'c-1', picture);
      panel = renameItem(panel, 'i-1', '  Look  ');
      expect(_item(panel, 'i-1').label, 'Look');
      panel = renameItem(panel, 'i-1', ' ');
      expect(_item(panel, 'i-1').label, isNull);
      panel = renameItem(panel, 'i-1', 'Again');
      panel = renameItem(panel, 'i-1', null);
      expect(_item(panel, 'i-1').label, isNull);
    });

    test('removes an item', () {
      var panel = addEntryItem(_panel(), 'c-1', picture);
      panel = addEntryItem(panel, 'c-1', gamma);
      panel = removeItem(panel, 'i-1');
      expect(_itemIds(panel, 'c-1'), ['i-2']);
    });

    test(
      'moves an item inside a card, to another card and to another page',
      () {
        var panel = addEntryItem(_panel(), 'c-1', picture);
        panel = addEntryItem(panel, 'c-1', gamma);
        panel = addEntryItem(panel, 'c-1', picture);
        panel = moveItem(panel, 'i-3', 'c-1', 0);
        expect(_itemIds(panel, 'c-1'), ['i-3', 'i-1', 'i-2']);
        panel = moveItem(panel, 'i-1', 'c-2', 0);
        expect(_itemIds(panel, 'c-1'), ['i-3', 'i-2']);
        expect(_itemIds(panel, 'c-2'), ['i-1']);
        panel = moveItem(panel, 'i-2', 'c-3', 5);
        expect(_itemIds(panel, 'c-3'), ['i-2']);
        expect(_itemIds(panel, 'c-1'), ['i-3']);
      },
    );

    test('a move to a card that is not there loses nothing', () {
      var panel = addEntryItem(_panel(), 'c-1', picture);
      panel = moveItem(panel, 'i-1', 'c-9', 0);
      expect(_itemIds(panel, 'c-1'), ['i-1']);
    });

    test('sets how a Choice shows, its buttons and its pick', () {
      var panel = addEntryItem(_panel(), 'c-1', picture);
      panel = setItemShow(panel, 'i-1', PanelShow.buttons);
      panel = setItemOptions(panel, 'i-1', ['standard', 'cinema']);
      panel = setItemPick(panel, 'i-1', 'cinema');
      final item = _item(panel, 'i-1');
      expect(item.show, PanelShow.buttons);
      expect(item.options, ['standard', 'cinema']);
      expect(item.pick, 'cinema');
      panel = setItemOptions(panel, 'i-1', null);
      panel = setItemPick(panel, 'i-1', null);
      expect(_item(panel, 'i-1').options, isNull);
      expect(_item(panel, 'i-1').pick, isNull);
    });

    test('leaves an unknown entry as it is', () {
      final unknown = CommandPanel(
        page: 'p-1',
        pages: [
          PanelPage(
            id: 'p-1',
            name: 'Panel',
            cards: [
              PanelCard(
                id: 'c-1',
                title: 'A',
                items: const [
                  PanelItem(
                    id: 'i-1',
                    entry: 'later',
                    unknownJson: {'id': 'i-1', 'entry': 'later', 'x': 1},
                  ),
                ],
              ),
              const PanelCard(id: 'c-2', title: 'B'),
            ],
          ),
        ],
      );
      var panel = renameItem(unknown, 'i-1', 'New');
      panel = setItemPick(panel, 'i-1', 'x');
      panel = setItemShow(panel, 'i-1', PanelShow.buttons);
      panel = setItemOptions(panel, 'i-1', ['a']);
      expect(panel.toJsonString(), unknown.toJsonString());
      panel = moveItem(panel, 'i-1', 'c-2', 0);
      expect(_item(panel, 'i-1').toJson(), {
        'id': 'i-1',
        'entry': 'later',
        'x': 1,
      });
    });
  });

  group('the OSC name of an item', () {
    test('is made from the entry name when the item is added', () {
      final panel = addEntryItem(_panel(), 'c-1', picture);
      expect(_item(panel, 'i-1').osc, 'picture-mode');
    });

    test('is made from the label when one is given', () {
      final panel = addEntryItem(
        _panel(),
        'c-1',
        picture,
        label: 'House Look!',
      );
      expect(_item(panel, 'i-1').osc, 'house-look');
      expect(_item(panel, 'i-1').label, 'House Look!');
    });

    test('a label without a letter a to z gives way to the entry name', () {
      // `Yarkost 2` and `Rezhim` in Cyrillic, an accent alone, a number.
      for (final label in [
        '\u042f\u0440\u043a\u043e\u0441\u0442\u044c 2',
        '\u0420\u0435\u0436\u0438\u043c',
        '\u00c9',
        '16:9',
        '',
      ]) {
        final panel = addEntryItem(_panel(), 'c-1', picture, label: label);
        expect(_item(panel, 'i-1').osc, 'picture-mode', reason: label);
        expect(_item(panel, 'i-1').label, label);
      }
      // One Latin letter is a name of its own.
      final panel = addEntryItem(
        _panel(),
        'c-1',
        picture,
        label: '\u0421\u0446\u0435\u043d\u0430 B 2',
      );
      expect(_item(panel, 'i-1').osc, 'b-2');
    });

    test('takes -2, then -3, when the name is taken', () {
      var panel = addEntryItem(_panel(), 'c-1', picture);
      panel = addEntryItem(panel, 'c-2', picture);
      panel = addEntryItem(panel, 'c-3', picture);
      expect(
        [
          for (final id in ['i-1', 'i-2', 'i-3']) _item(panel, id).osc,
        ],
        ['picture-mode', 'picture-mode-2', 'picture-mode-3'],
      );
    });

    test('a name that was freed by a delete is made again', () {
      var panel = addEntryItem(_panel(), 'c-1', picture);
      panel = addEntryItem(panel, 'c-1', picture);
      panel = removeItem(panel, 'i-1');
      panel = addEntryItem(panel, 'c-1', picture);
      expect(_item(panel, 'i-3').osc, 'picture-mode');
    });

    test('is not changed by a rename of the label', () {
      var panel = addEntryItem(_panel(), 'c-1', picture);
      panel = renameItem(panel, 'i-1', 'Something else');
      expect(_item(panel, 'i-1').osc, 'picture-mode');
      panel = renameItem(panel, 'i-1', null);
      expect(_item(panel, 'i-1').osc, 'picture-mode');
    });

    test('is not changed by a move to another card or page', () {
      var panel = addEntryItem(_panel(), 'c-1', picture);
      panel = moveItem(panel, 'i-1', 'c-2', 0);
      expect(_item(panel, 'i-1').osc, 'picture-mode');
      panel = moveItem(panel, 'i-1', 'c-3', 0);
      expect(_item(panel, 'i-1').osc, 'picture-mode');
      panel = moveCard(panel, 'c-3', 'p-1', 0);
      expect(_item(panel, 'i-1').osc, 'picture-mode');
    });

    test('is not changed by a pick, a show or an options change', () {
      var panel = addEntryItem(_panel(), 'c-1', picture);
      panel = setItemPick(panel, 'i-1', 'cinema');
      panel = setItemShow(panel, 'i-1', PanelShow.buttons);
      panel = setItemOptions(panel, 'i-1', ['cinema']);
      expect(_item(panel, 'i-1').osc, 'picture-mode');
    });

    test('setItemOsc changes it on purpose', () {
      var panel = addEntryItem(_panel(), 'c-1', picture);
      panel = setItemOsc(panel, 'i-1', 'main-look')!;
      expect(_item(panel, 'i-1').osc, 'main-look');
    });

    test('setItemOsc rejects the name of another item', () {
      var panel = addEntryItem(_panel(), 'c-1', picture);
      panel = addEntryItem(panel, 'c-2', gamma);
      expect(setItemOsc(panel, 'i-2', 'picture-mode'), isNull);
      expect(_item(panel, 'i-2').osc, 'gamma');
    });

    test('setItemOsc accepts the name the item already has', () {
      final panel = addEntryItem(_panel(), 'c-1', picture);
      final again = setItemOsc(panel, 'i-1', 'picture-mode');
      expect(again, isNotNull);
      expect(_item(again!, 'i-1').osc, 'picture-mode');
    });

    test('setItemOsc rejects a name that is not a slug', () {
      final panel = addEntryItem(_panel(), 'c-1', picture);
      expect(setItemOsc(panel, 'i-1', ''), isNull);
      expect(setItemOsc(panel, 'i-1', 'Main Look'), isNull);
      expect(setItemOsc(panel, 'i-1', 'main_look'), isNull);
      expect(setItemOsc(panel, 'i-1', '-x'), isNull);
    });

    test('oscNameIssue says why a name cannot be used, and setItemOsc takes '
        'exactly the others', () {
      var panel = addEntryItem(_panel(), 'c-1', picture);
      panel = addEntryItem(panel, 'c-3', gamma);
      for (final (name, problem) in <(String, OscNameProblem?)>[
        ('main-look', null),
        ('2', null),
        ('a-1-b', null),
        ('picture-mode', null), // its own
        ('Main', OscNameProblem.character),
        ('main look', OscNameProblem.character),
        ('main_look', OscNameProblem.character),
        ('main/look', OscNameProblem.character),
        ('\u0441\u0446\u0435\u043d\u0430', OscNameProblem.character),
        (' ', OscNameProblem.character),
        ('-A', OscNameProblem.character),
        ('a--b', OscNameProblem.doubleHyphen),
        ('--', OscNameProblem.doubleHyphen),
        ('gamma', OscNameProblem.taken),
        ('', OscNameProblem.empty),
        ('-', OscNameProblem.edgeHyphen),
        ('-main', OscNameProblem.edgeHyphen),
        ('main-', OscNameProblem.edgeHyphen),
      ]) {
        expect(
          oscNameIssue(panel, 'i-1', name)?.problem,
          problem,
          reason: '"$name"',
        );
        expect(
          setItemOsc(panel, 'i-1', name) == null,
          problem != null,
          reason: '"$name"',
        );
      }
      final taken = oscNameIssue(panel, 'i-1', 'gamma')!;
      expect((taken.item!.id, taken.page!.name), ('i-2', 'Rehearsal'));
    });

    test('the rule is the one a stored name is read back with', () {
      final panel = addEntryItem(_panel(), 'c-1', picture);
      // Every text of up to four of these.
      var texts = [''];
      final all = [''];
      for (var i = 0; i < 4; i++) {
        texts = [
          for (final t in texts)
            for (final c in ['a', '7', '-', 'A', '_']) '$t$c',
        ];
        all.addAll(texts);
      }
      for (final name in all) {
        expect(
          oscNameIssue(panel, 'i-1', name) == null,
          name.isNotEmpty && CustomCommand.slugOf(name) == name,
          reason: '"$name"',
        );
      }
    });

    test('only an unfinished name waits for Enter to be told', () {
      expect(
        [
          for (final p in OscNameProblem.values)
            if (p.unfinished) p,
        ],
        [OscNameProblem.empty, OscNameProblem.edgeHyphen],
      );
    });

    test('setItemOsc rejects an item that is not there and a raw item', () {
      var panel = addEntryItem(_panel(), 'c-1', picture);
      expect(setItemOsc(panel, 'i-9', 'x'), isNull);
      panel = addRawItem(panel, 'c-1', 'Cmd', 'OSH:1', rawId: '7')!;
      expect(setItemOsc(panel, 'i-2', 'x'), isNull);
    });

    test('a name freed by setItemOsc can be taken by the next item', () {
      var panel = addEntryItem(_panel(), 'c-1', picture);
      panel = setItemOsc(panel, 'i-1', 'main-look')!;
      panel = addEntryItem(panel, 'c-1', picture);
      expect(_item(panel, 'i-2').osc, 'picture-mode');
    });

    test('a raw item has none', () {
      final panel = addRawItem(_panel(), 'c-1', 'House', 'OSH:1', rawId: '1')!;
      expect(_item(panel, 'i-1').osc, isNull);
    });

    test('takenOscNames lists every Library item of every page', () {
      var panel = addEntryItem(_panel(), 'c-1', picture);
      panel = addEntryItem(panel, 'c-3', gamma);
      expect(takenOscNames(panel), {'picture-mode', 'gamma'});
    });
  });

  group('raw commands', () {
    test('adds one to the end of a card', () {
      final panel = addRawItem(
        _panel(),
        'c-1',
        '  House look ',
        ' OSH:1 ',
        rawId: '1734',
      )!;
      final raw = _item(panel, 'i-1').raw!;
      expect(raw.id, '1734');
      expect(raw.name, 'House look');
      expect(raw.command, 'OSH:1');
    });

    test('refuses a name whose slug is taken on another page', () {
      var panel = addRawItem(
        _panel(),
        'c-1',
        'Dynamic Contrast',
        'A',
        rawId: '1',
      )!;
      expect(
        addRawItem(panel, 'c-3', 'dynamic contrast!', 'B', rawId: '2'),
        isNull,
      );
      expect(
        addRawItem(panel, 'c-3', 'Dynamic-Contrast', 'B', rawId: '2'),
        isNull,
      );
      panel = addRawItem(panel, 'c-3', 'Dynamic Contrast 2', 'B', rawId: '2')!;
      expect(panel.rawCommands, hasLength(2));
    });

    test(
      'the slug of a raw command does not clash with a Library item name',
      () {
        var panel = addEntryItem(_panel(), 'c-1', picture);
        panel = addRawItem(panel, 'c-1', 'Picture mode', 'OSH:1', rawId: '1')!;
        expect(panel.rawCommands, hasLength(1));
      },
    );

    test('updates a raw command and may keep its own slug', () {
      var panel = addRawItem(_panel(), 'c-1', 'Alpha', 'A', rawId: '1')!;
      panel = addRawItem(panel, 'c-3', 'Beta', 'B', rawId: '2')!;
      final renamed = updateRawItem(panel, '1', 'ALPHA', 'A2')!;
      expect(renamed.rawCommands.first.command, 'A2');
      expect(renamed.rawCommands.first.name, 'ALPHA');
      expect(updateRawItem(panel, '1', 'beta', 'A3'), isNull);
    });

    test('updating keeps the item where it is', () {
      var panel = addRawItem(_panel(), 'c-1', 'Alpha', 'A', rawId: '1')!;
      panel = updateRawItem(panel, '1', 'Gamma', 'G')!;
      expect(_itemIds(panel, 'c-1'), ['i-1']);
    });

    test('removes a raw command', () {
      var panel = addRawItem(_panel(), 'c-1', 'Alpha', 'A', rawId: '1')!;
      panel = addRawItem(panel, 'c-3', 'Beta', 'B', rawId: '2')!;
      panel = removeRawItem(panel, '1');
      expect([for (final c in panel.rawCommands) c.id], ['2']);
    });

    test('rawSlugExists sees every page', () {
      final panel = addRawItem(_panel(), 'c-3', 'Beta', 'B', rawId: '2')!;
      expect(rawSlugExists(panel, 'beta'), isTrue);
      expect(rawSlugExists(panel, 'beta', exceptRawId: '2'), isFalse);
      expect(rawSlugExists(panel, 'alpha'), isFalse);
    });

    test('adding to the Custom card makes it at the end of the first page', () {
      final panel = addRawToCustomCard(_panel(), 'House', 'OSH:1', rawId: '1')!;
      final card = panel.pages.first.cards.last;
      expect(card.title, kCustomCardTitle);
      expect(card.icon, 'code');
      expect(card.items.single.raw!.name, 'House');
    });

    test(
      'adding to the Custom card uses the one that is there, on any page',
      () {
        var panel = addCard(_panel(), 'p-2', kCustomCardTitle);
        panel = addRawToCustomCard(panel, 'A', 'a', rawId: '1')!;
        panel = addRawToCustomCard(panel, 'B', 'b', rawId: '2')!;
        final custom = panel.pages[1].cards.last;
        expect(custom.title, kCustomCardTitle);
        expect(custom.items.map((i) => i.raw!.id), ['1', '2']);
        expect(
          [for (final c in panel.pages.first.cards) c.title],
          ['Picture', 'Display'],
        );
      },
    );

    test('adding to the Custom card refuses a clash', () {
      final panel = addRawToCustomCard(_panel(), 'A', 'a', rawId: '1')!;
      expect(addRawToCustomCard(panel, 'a', 'b', rawId: '2'), isNull);
    });

    group('moving in the flat list', () {
      CommandPanel withThree() {
        var panel = addRawItem(_panel(), 'c-1', 'One', '1', rawId: '1')!;
        panel = addEntryItem(panel, 'c-1', picture);
        panel = addRawItem(panel, 'c-2', 'Two', '2', rawId: '2')!;
        panel = addRawItem(panel, 'c-3', 'Three', '3', rawId: '3')!;
        return panel;
      }

      List<String> flat(CommandPanel p) => [
        for (final c in p.rawCommands) c.id,
      ];

      test('to the front', () {
        final panel = moveRawToIndex(withThree(), '3', 0);
        expect(flat(panel), ['3', '1', '2']);
        expect(_itemIds(panel, 'c-3'), isEmpty);
      });

      test('to the middle goes into the card of the command it precedes', () {
        final panel = moveRawToIndex(withThree(), '3', 1);
        expect(flat(panel), ['1', '3', '2']);
        expect(_itemIds(panel, 'c-2'), ['i-4', 'i-3']);
      });

      test('to the end goes right after the last command', () {
        final panel = moveRawToIndex(withThree(), '1', 2);
        expect(flat(panel), ['2', '3', '1']);
        expect(_itemIds(panel, 'c-3'), ['i-4', 'i-1']);
      });

      test('keeps the entry items where they are', () {
        final panel = moveRawToIndex(withThree(), '1', 2);
        expect(_item(panel, 'i-2').entry, 'picture-mode');
        expect(_itemIds(panel, 'c-1'), ['i-2']);
      });

      test('a move to its own place changes nothing', () {
        final before = withThree();
        expect(
          moveRawToIndex(before, '2', 1).toJsonString(),
          before.toJsonString(),
        );
      });

      test('a command that is not there changes nothing', () {
        final before = withThree();
        expect(
          moveRawToIndex(before, '9', 0).toJsonString(),
          before.toJsonString(),
        );
      });

      test('a single command stays', () {
        final before = addRawItem(_panel(), 'c-1', 'One', '1', rawId: '1')!;
        expect(
          moveRawToIndex(before, '1', 0).toJsonString(),
          before.toJsonString(),
        );
      });
    });
  });
}
