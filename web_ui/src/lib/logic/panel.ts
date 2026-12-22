import type { Panel, PanelItem, PanelOption, PanelPage } from '../api/types';
import { formatNumber, rangeHolds } from './panelValue';

/** The two directions of a step item; the server reads the same signs. */
export type PanelStep = '-' | '+';

/**
 * What a press gives its item: the option id of a choice or `on` / `off` of a
 * toggle, a value's number, a step's direction, or nothing for an action or a
 * raw item.
 */
export type PanelPress = string | { value: number } | { step: PanelStep } | undefined;

/** The word of a step item's direction: `Near`, `Up`. */
export const stepWord = (item: PanelItem, step: PanelStep): string =>
  item.steps?.[step === '-' ? 'minus' : 'plus'] ?? '';

/** A choice is drawn as buttons only up to this many options, as the app does. */
export const MAX_BUTTONS = 10;

/** What a toggle's two buttons send; the server reads the same words. */
export const TOGGLE_ON = 'on';
export const TOGGLE_OFF = 'off';

/**
 * The `keydown` of a button that sends: a browser clicks again with every
 * repeat of a held Enter or Space unless the key is cancelled, and one press
 * is one send.
 */
export function noRepeat(e: KeyboardEvent): void {
  if (e.repeat && (e.key === 'Enter' || e.key === ' ')) e.preventDefault();
}

/** The options a choice item shows as buttons, in the order the app stored them. */
export const buttonOptions = (item: PanelItem): readonly PanelOption[] => item.options;

/**
 * Whether a choice item is drawn as buttons. The app sends `dropdown` for a
 * choice stored as buttons with more than ten options; a page that gets
 * `buttons` for more than that (an older app) draws the dropdown too, instead
 * of dropping the options past ten.
 */
export const showsAsButtons = (item: PanelItem): boolean =>
  item.show === 'buttons' && item.options.length <= MAX_BUTTONS;

/**
 * What a button reads: the number alone for `Memory 3`, so the ten lens
 * memories fit in two rows of five; the option's own label otherwise.
 */
export function buttonLabel(optionLabel: string): string {
  return /^Memory (\d+)$/.exec(optionLabel)?.[1] ?? optionLabel;
}

/** The item [itemId] on any page of [panel], if it is still there. */
export const panelItem = (panel: Panel, itemId: string): PanelItem | undefined =>
  panel.pages
    .flatMap((p) => p.cards)
    .flatMap((c) => c.items)
    .find((i) => i.id === itemId);

/**
 * Whether pressing [itemId] with [press] still means something on [panel]:
 * the item is there and not one of a newer version, a choice still has the
 * option, a value still takes the number, and every other kind is given what
 * it takes. The open confirm dialog asks this after the panel is fetched
 * again.
 */
export function panelPressValid(panel: Panel, itemId: string, press: PanelPress): boolean {
  const item = panelItem(panel, itemId);
  if (!item || item.kind === 'unknown') return false;
  if (item.kind === 'value') {
    return (
      typeof press === 'object' &&
      'value' in press &&
      item.range !== null &&
      rangeHolds(item.range, press.value)
    );
  }
  if (item.kind === 'step') return typeof press === 'object' && 'step' in press;
  if (item.kind === 'choice') return item.options.some((o) => o.id === press);
  if (item.kind === 'toggle') return press === TOGGLE_ON || press === TOGGLE_OFF;
  return press === undefined;
}

/** The most buttons in a row for labels of word length, and for numbers (1 to 10). */
const WORDS_PER_ROW = 4;
const SHORT_PER_ROW = 5;

/** What a button's face takes besides its label: 12 px of air on each side. */
export const BUTTON_FACE_EXTRA = 24;

/** The gap between two buttons, across and down. */
export const BUTTON_GAP = 8;

/**
 * How many equal-width buttons stand in a row of [labels]: up to four, up to
 * five when every label is one or two characters, fewer when a label does not
 * fit its button, never fewer than two (one only for a single button). A
 * button never stands alone in a wider row than there are buttons: three
 * buttons share three columns, not four. [fits] says whether a label fits a
 * button when [perRow] share the row; the caller measures it in the real font
 * and width. The same rule as the app's.
 */
export function buttonsPerRow(
  labels: readonly string[],
  fits: (label: string, perRow: number) => boolean,
): number {
  if (labels.length <= 1) return 1;
  const most = labels.every((l) => l.length <= 2) ? SHORT_PER_ROW : WORDS_PER_ROW;
  let perRow = Math.min(labels.length, most);
  while (perRow > 2 && !labels.every((l) => fits(l, perRow))) perRow--;
  return perRow;
}

/**
 * The page the operator sees: the one picked on this tab if the panel still
 * has it, else the one the app shows, else the first.
 */
export function pageToShow(panel: Panel, picked: string | null): PanelPage | null {
  const find = (id: string | null) => panel.pages.find((p) => p.id === id);
  return find(picked) ?? find(panel.page) ?? panel.pages[0] ?? null;
}

/** The number of items on [page], for the page list. */
export const itemCount = (page: PanelPage): number =>
  page.cards.reduce((n, c) => n + c.items.length, 0);

/** "1 item" / "3 items". */
export const itemsText = (n: number): string => `${n} item${n === 1 ? '' : 's'}`;

/** The words of what a press gives its item (`Cinema`, `On`, `40`, `Near`); empty for nothing. */
function pressWords(item: PanelItem, press: PanelPress): string {
  if (typeof press === 'object') {
    if ('step' in press) return stepWord(item, press.step);
    return item.range ? formatNumber(item.range, press.value) : String(press.value);
  }
  if (item.kind === 'choice') return item.options.find((o) => o.id === press)?.label ?? '';
  if (item.kind === 'toggle') return press === TOGGLE_ON ? 'On' : 'Off';
  return '';
}

/**
 * How a press is named in the toast, before the counts: `QPD On`,
 * `Picture mode Cinema`, `Contrast 40`, `House look`. The app's event log
 * names the command in its own words; this is the page's, from the labels it
 * shows.
 */
export const panelToastLabel = (item: PanelItem, press: PanelPress): string =>
  `${item.label} ${pressWords(item, press)}`.trimEnd();

/**
 * What one press sends, in words: `Picture mode: Cinema`, `Quad pixel drive: On`,
 * `Contrast: 40`, `House look`, and the confirm button's label. The command
 * itself never reaches the page.
 */
export function panelSendText(
  item: PanelItem,
  press: PanelPress,
): { what: string; confirmLabel: string } {
  const words = pressWords(item, press);
  if (words === '') {
    return { what: item.label, confirmLabel: item.kind === 'raw' ? 'Run' : 'Send' };
  }
  // A choice and a value confirm with their send button's word, a toggle and
  // a step with the word of what was pressed.
  return { what: `${item.label}: ${words}`, confirmLabel: item.sendLabel ?? words };
}
