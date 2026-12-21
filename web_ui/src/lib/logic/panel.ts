import type { Panel, PanelItem, PanelOption, PanelPage } from '../api/types';

/** A choice is drawn as buttons only up to this many options, as the app does. */
export const MAX_BUTTONS = 10;

/** What a toggle's two buttons send; the server reads the same words. */
export const TOGGLE_ON = 'on';
export const TOGGLE_OFF = 'off';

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
 * Whether pressing [itemId] with [option] still means something on [panel]:
 * the item is there and not one of a newer version, a choice still has the
 * option, and a toggle, action or raw item is given what it takes. The open
 * confirm dialog asks this after the panel is fetched again.
 */
export function panelPressValid(panel: Panel, itemId: string, option: string | undefined): boolean {
  const item = panelItem(panel, itemId);
  if (!item || item.kind === 'unknown') return false;
  if (item.kind === 'choice') return item.options.some((o) => o.id === option);
  if (item.kind === 'toggle') return option === TOGGLE_ON || option === TOGGLE_OFF;
  return option === undefined;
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

/**
 * How a press is named in the toast, before the counts: `QPD On`,
 * `Picture mode Cinema`, `House look`. The app's event log names the command
 * in its own words; this is the page's, from the labels it shows.
 */
export function panelToastLabel(item: PanelItem, option: string | undefined): string {
  switch (item.kind) {
    case 'choice':
      return `${item.label} ${item.options.find((o) => o.id === option)?.label ?? ''}`.trimEnd();
    case 'toggle':
      return `${item.label} ${option === TOGGLE_ON ? 'On' : 'Off'}`;
    default:
      return item.label;
  }
}

/**
 * What one press sends, in words: `Picture mode: Cinema`, `Quad pixel drive: On`,
 * `House look`, and the confirm button's label. The command itself never
 * reaches the page.
 */
export function panelSendText(
  item: PanelItem,
  option: string | undefined,
): { what: string; confirmLabel: string } {
  switch (item.kind) {
    case 'choice': {
      const chosen = item.options.find((o) => o.id === option)?.label ?? '';
      return { what: `${item.label}: ${chosen}`, confirmLabel: item.sendLabel ?? 'Set' };
    }
    case 'toggle': {
      const on = option === TOGGLE_ON;
      return { what: `${item.label}: ${on ? 'On' : 'Off'}`, confirmLabel: on ? 'On' : 'Off' };
    }
    case 'raw':
      return { what: item.label, confirmLabel: 'Run' };
    default:
      return { what: item.label, confirmLabel: 'Send' };
  }
}
