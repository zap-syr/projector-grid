/**
 * What a panel item shows of the projector's value and of the pick made here,
 * against what the app itself says of every such pair: the Dart side writes
 * them (`test/unit/panel_faces_fixture_test.dart`).
 */
import { readFileSync } from 'node:fs';
import { resolve } from 'node:path';

import { describe, expect, test } from 'vitest';

import type { PanelItem, PanelValue } from '../src/lib/api/types';
import {
  MARK_WORDS,
  panelButtonMark,
  type PanelFace,
  panelItemFace,
  type PanelReading,
  spoken,
} from '../src/lib/logic/panelFace';

const FACES = JSON.parse(
  readFileSync(resolve(import.meta.dirname, '../../test/fixtures/panel_faces.json'), 'utf8'),
) as {
  items: PanelItem[];
  faces: {
    item: string;
    value: PanelValue | null;
    slow?: true;
    pick: PanelReading | null;
    face: PanelFace;
  }[];
  marks: {
    value: PanelValue | null;
    slow?: true;
    option: string;
    mark: string;
    words: string | null;
  }[];
};

describe('the page says what the app says', () => {
  test('every state is among the pairs', () => {
    expect([...new Set(FACES.faces.map((f) => f.face.state))].sort()).toEqual([
      'awaited',
      'current',
      'notReadable',
      'notSent',
      'notTaken',
      'reading',
      'sent',
      'sentNotReadable',
      'unknown',
    ]);
    expect([...new Set(FACES.marks.map((m) => m.mark))].sort()).toEqual([
      'current',
      'none',
      'reading',
      'unknown',
      'unreadable',
    ]);
  });

  test('of what the control shows, and the words beside its name', () => {
    for (const { item: id, value, slow, pick, face } of FACES.faces) {
      const item = FACES.items.find((i) => i.id === id) as PanelItem;
      expect(
        panelItemFace(item, value ?? undefined, pick, slow ? 'reading' : null),
        JSON.stringify({ id, value, slow, pick }),
      ).toEqual(face);
    }
  });

  test('of the mark on each button', () => {
    for (const { value, slow, option, mark, words } of FACES.marks) {
      const mine = panelButtonMark(value ?? undefined, option, slow ? 'reading' : null);
      expect(mine, JSON.stringify({ value, slow, option })).toBe(mark);
      expect(MARK_WORDS[mine]).toBe(words ?? '');
    }
  });
});

test('a screen reader hears the words after the name', () => {
  expect(spoken('Contrast', 'Not sent, now 40')).toBe('Contrast, not sent, now 40');
  expect(spoken('Contrast', '')).toBe('Contrast');
});
