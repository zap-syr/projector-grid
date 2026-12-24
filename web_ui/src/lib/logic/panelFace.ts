import type { PanelItem, PanelValue } from '../api/types';
import { formatNumber } from './panelValue';

/**
 * What the control of a panel item shows while one projector is selected: the
 * projector's value or this tab's own pick for it, and the words beside the
 * item's name. The app has the same rules (`panel_item_face.dart`); its test
 * writes `test/fixtures/panel_faces.json`, which this is checked against.
 */

/** An option's id, `on` / `off`, or a number. */
export type PanelReading = string | number;

/** The pick of a number field that was emptied: a choice, of no number yet. */
export const EMPTIED = '';

/** How what is shown stands with the projector. */
export type PanelFaceState =
  /** The first answer is awaited: nothing is shown yet, and nothing said. */
  | 'awaited'
  /** Shown is what the projector has. */
  | 'current'
  /** Shown is the pick, which is not sent. */
  | 'notSent'
  /** The pick was sent, the answer is awaited. */
  | 'sent'
  /** The pick was sent and the projector has something else. */
  | 'notTaken'
  /** The pick was sent and the projector does not say its value now. */
  | 'sentNotReadable'
  /** The projector does not say its value now. */
  | 'notReadable'
  /** The projector said something that is none of the item's values. */
  | 'unknown';

/** The dot before the words: filled for the projector's value, open for the pick. */
export type PanelFaceDot = 'none' | 'filled' | 'open';

const LOOKS: Record<PanelFaceState, { words: string; dot: PanelFaceDot }> = {
  awaited: { words: '', dot: 'none' },
  current: { words: 'Current', dot: 'filled' },
  notSent: { words: 'Not sent', dot: 'open' },
  sent: { words: '', dot: 'none' },
  notTaken: { words: 'Not taken', dot: 'open' },
  sentNotReadable: { words: 'Sent, not readable now', dot: 'none' },
  notReadable: { words: 'Not readable now', dot: 'none' },
  unknown: { words: 'Unknown value', dot: 'none' },
};

export interface PanelFace {
  state: PanelFaceState;
  /** The option or number on the control; null leaves it empty. */
  shown: PanelReading | null;
  /** Empty when there is nothing to say. */
  words: string;
  dot: PanelFaceDot;
  /**
   * Whether the send button looks on. While the first answer is awaited it
   * does, so it does not blink, and sends nothing.
   */
  sendLooksOn: boolean;
}

/** The option or number of an answer, or of what was sent. */
const readingOf = (v: { option: string | null; number: number | null }): PanelReading | null =>
  v.option ?? v.number;

/** What the projector has now, if it says so. */
const known = (value: PanelValue | undefined): PanelReading | null =>
  value?.state === 'known' ? readingOf(value) : null;

/** A command went out after the last answer, which says nothing any more. */
const overtaken = (value: PanelValue | undefined): boolean => value?.sent?.outcome === 'awaited';

/** What the projector has while [face] shows something else: the `now` of its words. */
export const readingNow = (face: PanelFace, value: PanelValue | undefined): PanelReading | null =>
  face.state === 'current' || overtaken(value) ? null : known(value);

/** Whether the projector has [pick] already. */
export const isCurrent = (value: PanelValue | undefined, pick: PanelReading): boolean =>
  known(value) === pick && !overtaken(value);

/** What came of [pick] once it was sent; undefined while it was not. */
export function sentOutcome(
  value: PanelValue | undefined,
  pick: PanelReading,
): 'awaited' | 'notTaken' | 'notReadable' | undefined {
  const sent = value?.sent;
  return sent && readingOf(sent) === pick ? sent.outcome : undefined;
}

function readingText(item: PanelItem, reading: PanelReading): string {
  if (typeof reading === 'number') {
    return item.range ? formatNumber(item.range, reading) : String(reading);
  }
  return item.options.find((o) => o.id === reading)?.label ?? '';
}

function face(state: PanelFaceState, shown: PanelReading | null, now = ''): PanelFace {
  const { words, dot } = LOOKS[state];
  return {
    state,
    shown,
    words: now === '' ? words : `${words}, now ${now}`,
    dot,
    sendLooksOn: shown !== null || state === 'awaited',
  };
}

/** [shown] without a word: it is on its way to the projector, or about to be. */
export const quietFace = (shown: PanelReading | null): PanelFace => face('sent', shown);

/** What [item] shows of the projector's [value] and this tab's [pick] for it. */
export function panelItemFace(
  item: PanelItem,
  value: PanelValue | undefined,
  pick: PanelReading | null,
): PanelFace {
  const reading = known(value);
  if (pick === null) {
    if (reading !== null) return face('current', reading);
    return face(
      value?.state === 'notReadable' || value?.state === 'unknown' ? value.state : 'awaited',
      null,
    );
  }
  const now = reading === null ? '' : readingText(item, reading);
  switch (sentOutcome(value, pick)) {
    case 'awaited':
      return face('sent', pick);
    case 'notTaken':
      return face('notTaken', pick, now);
    case 'notReadable':
      return face('sentNotReadable', pick);
    default:
      if (isCurrent(value, pick)) return face('current', pick);
      return face('notSent', pick, overtaken(value) ? '' : now);
  }
}

/** The mark of one button of an item. */
export type PanelButtonMark =
  | 'none'
  /** The projector has this one now. */
  | 'current'
  /** The projector does not say which one it has. */
  | 'unreadable'
  /** It has one the app does not know. */
  | 'unknown';

/** What a mark says: the button's tooltip, and after its name to a screen reader. */
export const MARK_WORDS: Record<PanelButtonMark, string> = {
  none: '',
  current: 'Current value',
  unreadable: LOOKS.notReadable.words,
  unknown: LOOKS.unknown.words,
};

/** The mark of the button that sets [option]; none before the first answer. */
export function panelButtonMark(value: PanelValue | undefined, option: string): PanelButtonMark {
  if (value?.state === 'notReadable') return 'unreadable';
  if (value?.state === 'unknown') return 'unknown';
  return known(value) === option ? 'current' : 'none';
}

/** [name] and [words] as a screen reader says them: `On, current value`. */
export const spoken = (name: string, words: string): string =>
  words === '' ? name : `${name}, ${words.charAt(0).toLowerCase()}${words.slice(1)}`;
