/**
 * The panel's find bar rule, on the app's golden panel (`panel.json`): the
 * same cases as the Dart side's `panel_search_test.dart`.
 */
import { readFileSync } from 'node:fs';
import { resolve } from 'node:path';

import { describe, expect, test } from 'vitest';

import type { Panel } from '../src/lib/api/types';
import {
  markPieces,
  panelSearchCount,
  panelSearchCountLabel,
  panelSearchWords,
  searchPanel,
} from '../src/lib/logic/panelSearch';

const PANEL = JSON.parse(
  readFileSync(resolve(import.meta.dirname, '../../test/fixtures/api/panel.json'), 'utf8'),
) as Panel;

/** `card:item,item` per result, so a result reads in one line. */
const shape = (query: string, panel: Panel = PANEL) =>
  searchPanel(panel, query).map((r) => `${r.card.id}:${r.items.map((i) => i.id).join(',')}`);

describe('searchPanel', () => {
  test('finds items on every page, in page then card order', () => {
    const results = searchPanel(PANEL, 'setup');
    expect(shape('setup')).toEqual(['c-3:i-6', 'c-4:i-7,i-8,i-9', 'c-6:i-10,i-11,i-12,i-15,i-16']);
    expect(results[0]?.page.name).toBe('Show');
    expect(results[results.length - 1]?.page.name).toBe('Setup');
  });

  test('every word of the query has to be found', () => {
    expect(shape('lens memory')).toEqual(['c-2:i-4,i-5']);
    expect(shape('lens picture')).toEqual([]);
    expect(shape('lens zoom')).toEqual([]);
  });

  test('the words may be found in the item, the card and the page together', () => {
    expect(shape('show lens save')).toEqual(['c-2:i-5']);
    expect(shape('save lens show')).toEqual(['c-2:i-5']);
  });

  test('a card whose title and page name find the query shows all its items, also folded', () => {
    expect(shape('signal')).toEqual(['c-3:i-6']);
    expect(shape('show picture')).toEqual(['c-1:i-1,i-2,i-3']);
  });

  test('a page name that finds the query shows every card of the page', () => {
    expect(shape('display setup')).toEqual(['c-4:i-7,i-8,i-9']);
  });

  test('another card shows only the items that match', () => {
    expect(shape('save')).toEqual(['c-2:i-5']);
    expect(shape('status')).toEqual(['c-1:i-3']);
  });

  test('ignores case and the spaces around the words', () => {
    expect(shape('  LENS   Memory SAVE ')).toEqual(['c-2:i-5']);
  });

  test('a query of nothing or of spaces filters nothing', () => {
    expect(panelSearchWords('')).toEqual([]);
    expect(panelSearchWords('  \t ')).toEqual([]);
    for (const q of ['', '   ']) {
      expect(shape(q)).toEqual([
        'c-1:i-1,i-2,i-3',
        'c-2:i-4,i-5',
        'c-3:i-6',
        'c-4:i-7,i-8,i-9',
        'c-6:i-10,i-11,i-12,i-15,i-16',
      ]);
    }
  });

  test('a raw item is found by its name, never by its command', () => {
    expect(shape('house')).toEqual(['c-4:i-8']);
    expect(shape('LOPI2')).toEqual([]);
    expect(shape('vxx')).toEqual([]);
  });

  test('an item named on the panel is found by that name', () => {
    expect(shape('qpd')).toEqual(['c-1:i-2']);
    expect(shape('quad')).toEqual([]);
  });

  test('an item of an entry this version does not know is found by its saved name', () => {
    expect(shape('newer')).toEqual(['c-4:i-9']);
  });

  test('a card with no item is left out, whatever its title', () => {
    expect(shape('other')).toEqual([]);
  });

  test('an empty panel finds nothing', () => {
    expect(shape('lens', { ...PANEL, pages: [] })).toEqual([]);
  });
});

describe('the count', () => {
  test('counts the items shown, not the cards', () => {
    expect(panelSearchCount(searchPanel(PANEL, 'lens memory'))).toBe(2);
    expect(panelSearchCount(searchPanel(PANEL, 'setup'))).toBe(9);
    expect(panelSearchCount(searchPanel(PANEL, 'zoom'))).toBe(0);
  });

  test('is worded as the find bar shows it', () => {
    expect(panelSearchCountLabel(0)).toBe('No results');
    expect(panelSearchCountLabel(1)).toBe('1 result');
    expect(panelSearchCountLabel(2)).toBe('2 results');
    expect(panelSearchCountLabel(12)).toBe('12 results');
  });
});

describe('markPieces', () => {
  test('cuts a text at the matched words, ignoring case', () => {
    expect(markPieces('House look', ['house', 'l'])).toEqual([
      { text: 'House', marked: true },
      { text: ' ', marked: false },
      { text: 'l', marked: true },
      { text: 'ook', marked: false },
    ]);
  });

  test('merges overlapping matches and leaves an unmatched text whole', () => {
    expect(markPieces('Lens memory', ['lens', 'ens m'])).toEqual([
      { text: 'Lens m', marked: true },
      { text: 'emory', marked: false },
    ]);
    expect(markPieces('Lens', [])).toEqual([{ text: 'Lens', marked: false }]);
  });
});
