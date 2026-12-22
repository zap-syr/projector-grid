import 'package:flutter_test/flutter_test.dart';
import 'package:projector_grid/features/workspace/domain/command_panel.dart';
import 'package:projector_grid/features/workspace/domain/panel_search.dart';

import '../helpers/sample_panel.dart';

/// `card:item,item` per result, so a result reads in one line.
List<String> _shape(List<PanelSearchResult> results) => [
  for (final r in results)
    '${r.card.id}:${[for (final i in r.items) i.id].join(',')}',
];

void main() {
  group('searchPanel', () {
    test('finds items on every page, in page then card order', () {
      // `setup` is in the name of the Auto setup item (page Show, a folded
      // card) and in the name of the page Setup.
      final results = searchPanel(samplePanel, 'setup');
      expect(_shape(results), [
        'c-3:i-6',
        'c-4:i-7,i-8,i-9',
        'c-6:i-10,i-11,i-12',
      ]);
      expect(results.first.page.name, 'Show');
      expect(results.last.page.name, 'Setup');
    });

    test('every word of the query has to be found', () {
      expect(_shape(searchPanel(samplePanel, 'lens memory')), ['c-2:i-4,i-5']);
      expect(searchPanel(samplePanel, 'lens picture'), isEmpty);
      expect(searchPanel(samplePanel, 'lens zoom'), isEmpty);
    });

    test(
      'the words may be found in the item, the card and the page together',
      () {
        // `show` is the page, `lens` the card, `save` the item.
        expect(_shape(searchPanel(samplePanel, 'show lens save')), ['c-2:i-5']);
        expect(_shape(searchPanel(samplePanel, 'save lens show')), ['c-2:i-5']);
      },
    );

    test('a card whose title and page name find the query shows all its '
        'items, also folded', () {
      // Signal is folded and its item is called Auto setup.
      expect(_shape(searchPanel(samplePanel, 'signal')), ['c-3:i-6']);
      expect(_shape(searchPanel(samplePanel, 'show picture')), [
        'c-1:i-1,i-2,i-3',
      ]);
    });

    test('a page name that finds the query shows every card of the page', () {
      expect(_shape(searchPanel(samplePanel, 'display setup')), [
        'c-4:i-7,i-8,i-9',
      ]);
    });

    test('another card shows only the items that match', () {
      expect(_shape(searchPanel(samplePanel, 'save')), ['c-2:i-5']);
      expect(_shape(searchPanel(samplePanel, 'status')), ['c-1:i-3']);
    });

    test('ignores case and the spaces around the words', () {
      expect(_shape(searchPanel(samplePanel, '  LENS   Memory SAVE ')), [
        'c-2:i-5',
      ]);
    });

    test('a query of nothing or of spaces filters nothing', () {
      expect(panelSearchWords(''), isEmpty);
      expect(panelSearchWords('  \t '), isEmpty);
      // Every card that has an item, whole; the empty card has nothing to
      // show.
      for (final q in ['', '   ']) {
        expect(_shape(searchPanel(samplePanel, q)), [
          'c-1:i-1,i-2,i-3',
          'c-2:i-4,i-5',
          'c-3:i-6',
          'c-4:i-7,i-8,i-9',
          'c-6:i-10,i-11,i-12',
        ]);
      }
    });

    test('a raw item is found by its name, never by its command', () {
      expect(_shape(searchPanel(samplePanel, 'house')), ['c-4:i-8']);
      expect(searchPanel(samplePanel, 'LOPI2'), isEmpty);
      expect(searchPanel(samplePanel, 'vxx'), isEmpty);
    });

    test('an item named on the panel is found by that name, not the '
        "entry's", () {
      // i-2 is the Quad Pixel Drive entry labelled QPD.
      expect(_shape(searchPanel(samplePanel, 'qpd')), ['c-1:i-2']);
      expect(searchPanel(samplePanel, 'quad'), isEmpty);
    });

    test('an item of an entry this version does not know is found by its '
        'saved name', () {
      expect(_shape(searchPanel(samplePanel, 'newer')), ['c-4:i-9']);
      expect(searchPanel(samplePanel, 'secret'), isEmpty);
    });

    test('a card with no item is left out, whatever its title', () {
      expect(searchPanel(samplePanel, 'other'), isEmpty);
    });

    test('an empty panel finds nothing', () {
      expect(searchPanel(CommandPanel.empty(), 'lens'), isEmpty);
    });
  });

  group('the count', () {
    test('counts the items shown, not the cards', () {
      expect(panelSearchCount(searchPanel(samplePanel, 'lens memory')), 2);
      expect(panelSearchCount(searchPanel(samplePanel, 'setup')), 7);
      expect(panelSearchCount(searchPanel(samplePanel, 'zoom')), 0);
    });

    test('is worded as the find bar shows it', () {
      expect(panelSearchCountLabel(0), 'No results');
      expect(panelSearchCountLabel(1), '1 result');
      expect(panelSearchCountLabel(2), '2 results');
      expect(panelSearchCountLabel(12), '12 results');
    });
  });
}
