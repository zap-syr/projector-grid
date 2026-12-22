import 'package:flutter_test/flutter_test.dart';
import 'package:projector_grid/features/workspace/domain/command_library/library_catalog.dart';
import 'package:projector_grid/features/workspace/domain/command_library/library_entry.dart';
import 'package:projector_grid/features/workspace/domain/command_panel.dart';
import 'package:projector_grid/features/workspace/domain/custom_command.dart';
import 'package:projector_grid/features/workspace/domain/panel_edit_rules.dart';

import '../helpers/panel_edit_harness.dart';

void main() {
  group('panelButtonsHint', () {
    test('up to six options are never held back', () {
      for (var perRow = 2; perRow <= 5; perRow++) {
        expect(panelButtonsHint(6, perRow), PanelButtonsHint.none);
      }
    });

    test('more than six need three in a row', () {
      expect(panelButtonsHint(7, 2), PanelButtonsHint.twoPerRow);
      expect(panelButtonsHint(7, 1), PanelButtonsHint.onePerRow);
      expect(panelButtonsHint(7, 3), PanelButtonsHint.none);
      expect(panelButtonsHint(10, 5), PanelButtonsHint.none);
      expect(panelButtonsHint(10, 2), PanelButtonsHint.twoPerRow);
    });

    test('more than ten are too many whatever the row holds', () {
      expect(panelButtonsHint(11, 5), PanelButtonsHint.tooMany);
      expect(panelButtonsHint(12, 2), PanelButtonsHint.tooMany);
    });

    test('the lines say what to do', () {
      expect(panelButtonsHintText(PanelButtonsHint.none), isNull);
      expect(
        panelButtonsHintText(PanelButtonsHint.tooMany),
        'At most 10 buttons.',
      );
      expect(
        panelButtonsHintText(PanelButtonsHint.twoPerRow),
        'Fits 2 per row: pick 6 or fewer.',
      );
      expect(
        panelButtonsHintText(PanelButtonsHint.onePerRow),
        'Fits 1 per row: pick 6 or fewer.',
      );
    });

    test('shown as Buttons, the hint speaks for the ticks that are off', () {
      PanelButtonsHint hint(List<PanelButtonsHint> would) => panelOptionsHint(
        buttonsShown: true,
        ticked: PanelButtonsHint.none,
        wouldBreak: would,
      );
      expect(hint([]), PanelButtonsHint.none);
      expect(hint([PanelButtonsHint.none]), PanelButtonsHint.none);
      expect(hint([PanelButtonsHint.onePerRow]), PanelButtonsHint.onePerRow);
      expect(
        hint([PanelButtonsHint.onePerRow, PanelButtonsHint.twoPerRow]),
        PanelButtonsHint.twoPerRow,
      );
      expect(
        hint([PanelButtonsHint.twoPerRow, PanelButtonsHint.tooMany]),
        PanelButtonsHint.tooMany,
      );
    });

    test('shown as a Dropdown, the hint is about the ticked options', () {
      expect(
        panelOptionsHint(
          buttonsShown: false,
          ticked: PanelButtonsHint.onePerRow,
          wouldBreak: const [],
        ),
        PanelButtonsHint.onePerRow,
      );
    });
  });

  group('tickButtonOption', () {
    final kind = libraryEntryById('lens-memory-load')!.kind as ChoiceKind;
    const item = PanelItem(id: 'i-1', entry: 'lens-memory-load');
    List<String> ids(int n) => [for (final o in kind.options.take(n)) o.id];

    test('unticking from all stores the rest, in the entry order', () {
      final subset = tickButtonOption(item, kind, 'memory-3', false)!;
      expect(subset, hasLength(9));
      expect(subset, isNot(contains('memory-3')));
      expect(subset.first, 'memory-1');
    });

    test('ticking the last missing option stores no subset', () {
      final nine = item.copyWith(options: ids(9));
      expect(tickButtonOption(nine, kind, kind.options.last.id, true), isNull);
    });

    test('a ticked option goes back in its place, not at the end', () {
      final partial = item.copyWith(options: ['memory-1', 'memory-3']);
      expect(tickButtonOption(partial, kind, 'memory-2', true), [
        'memory-1',
        'memory-2',
        'memory-3',
      ]);
    });

    test('the last ticked option stays ticked', () {
      final one = item.copyWith(options: ['memory-2']);
      expect(tickButtonOption(one, kind, 'memory-2', false), ['memory-2']);
    });
  });

  group('delete questions', () {
    const raw = PanelItem(
      id: 'i-9',
      raw: CustomCommand(id: '1', name: 'House look', command: 'X'),
    );
    const entry = PanelItem(id: 'i-1', entry: 'picture-mode');

    test('a card without commands asks nothing', () {
      expect(
        deleteCardQuestion(const PanelCard(id: 'c-1', title: 'T')),
        isNull,
      );
    });

    test('a card with commands asks and counts them', () {
      final q = deleteCardQuestion(
        const PanelCard(id: 'c-1', title: 'Look', items: [entry, entry]),
      )!;
      expect(q.title, 'Delete "Look"?');
      expect(q.subtitle, '2 commands will be deleted.');
      expect(q.addresses, isEmpty);
    });

    test('a card with one command says command, not commands', () {
      final q = deleteCardQuestion(
        const PanelCard(id: 'c-1', title: 'Look', items: [entry]),
      )!;
      expect(q.subtitle, contains('1 command '));
    });

    test('raw commands name their OSC address', () {
      final q = deleteCardQuestion(
        const PanelCard(id: 'c-1', title: 'T', items: [entry, raw]),
      )!;
      expect(q.addresses, ['/pgrid/all/custom/house-look']);
    });

    test('a page asks only when it holds cards', () {
      expect(deletePageQuestion(const PanelPage(id: 'p', name: 'A')), isNull);
      final q = deletePageQuestion(
        const PanelPage(
          id: 'p',
          name: 'A',
          cards: [
            PanelCard(id: 'c-1', title: 'T', items: [raw]),
          ],
        ),
      )!;
      expect(q.title, 'Delete "A"?');
      expect(q.addresses, ['/pgrid/all/custom/house-look']);
    });

    test('a page names the cards it takes with it, four at most', () {
      PanelCard card(String n) => PanelCard(id: n, title: n, items: [entry]);
      String subtitle(List<PanelCard> cards) =>
          deletePageQuestion(PanelPage(id: 'p', name: 'A', cards: cards))!
              .subtitle;
      expect(subtitle([card('One')]), endsWith('Cards: "One".'));
      expect(
        subtitle([card('One'), card('Two'), card('Three')]),
        endsWith('Cards: "One", "Two" and "Three".'),
      );
      expect(
        subtitle([
          for (final n in ['a', 'b', 'c', 'd', 'e', 'f']) card(n),
        ]),
        endsWith('Cards: "a", "b", "c", "d" and 2 more.'),
      );
    });

    test('removing a raw item always asks', () {
      final q = removeRawQuestion(raw);
      expect(q.title, 'Remove "House look"?');
      expect(q.addresses, ['/pgrid/all/custom/house-look']);
    });
  });

  group('where things can move', () {
    test('an item can go to every other card of every page', () {
      final targets = cardMoveTargets(editPanel, exceptCardId: 'c-1');
      expect([for (final t in targets) t.card.id], ['c-2', 'c-5', 'c-3']);
      expect([for (final t in targets) t.page.id], ['p-1', 'p-1', 'p-2']);
    });

    test('a card can go to every other page', () {
      expect(
        [for (final p in pageMoveTargets(editPanel, 'p-1')) p.id],
        ['p-2'],
      );
      expect(
        pageMoveTargets(
          CommandPanel(page: 'p-1', pages: [editPanel.pages[0]]),
          'p-1',
        ),
        isEmpty,
      );
    });

    test('a page says what it holds', () {
      expect(pageCountsText(editPanel.pages[0]), '3 cards, 5 items');
      expect(pageCountsText(editPanel.pages[1]), '1 card, 1 item');
      expect(
        pageCountsText(const PanelPage(id: 'p', name: 'A')),
        '0 cards, 0 items',
      );
    });
  });
}
