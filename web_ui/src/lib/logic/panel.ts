import type { Panel, PanelItem, PanelOption, PanelPage } from '../api/types';

/** A choice drawn as buttons shows at most this many, as the app does. */
export const MAX_BUTTONS = 10;

/** What a toggle's two buttons send; the server reads the same words. */
export const TOGGLE_ON = 'on';
export const TOGGLE_OFF = 'off';

/** The options a choice item shows as buttons, in the order the app stored them. */
export const buttonOptions = (item: PanelItem): readonly PanelOption[] =>
  item.options.slice(0, MAX_BUTTONS);

/**
 * What a button reads: the number alone for `Memory 3`, so the ten lens
 * memories fit in two rows of five; the option's own label otherwise.
 */
export function buttonLabel(optionLabel: string): string {
  return /^Memory (\d+)$/.exec(optionLabel)?.[1] ?? optionLabel;
}

/**
 * Whether pressing [itemId] with [option] still means something on [panel]:
 * the item is there and not one of a newer version, a choice still has the
 * option, and a toggle, action or raw item is given what it takes. The open
 * confirm dialog asks this after the panel is fetched again.
 */
export function panelPressValid(panel: Panel, itemId: string, option: string | undefined): boolean {
  const item = panel.pages
    .flatMap((p) => p.cards)
    .flatMap((c) => c.items)
    .find((i) => i.id === itemId);
  if (!item || item.kind === 'unknown') return false;
  if (item.kind === 'choice') return item.options.some((o) => o.id === option);
  if (item.kind === 'toggle') return option === TOGGLE_ON || option === TOGGLE_OFF;
  return option === undefined;
}

/**
 * How many buttons of a row: up to 4, 5 when every label is one or two
 * characters, and 2 when the longest label would not fit three in the panel's
 * width. Rows share the buttons out evenly (7 buttons: 4 and 3, not 4 and 1).
 */
export function buttonColumns(labels: readonly string[]): number {
  const n = labels.length;
  if (n === 0) return 1;
  const longest = Math.max(...labels.map((l) => l.length));
  const most = longest <= 2 ? 5 : longest <= 8 ? 4 : longest <= 12 ? 3 : 2;
  const rows = Math.ceil(n / most);
  return Math.ceil(n / rows);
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
