import type { Panel, PanelCard, PanelItem, PanelPage } from '../api/types';

/** The matches inside one card of one page. */
export interface PanelSearchResult {
  page: PanelPage;
  card: PanelCard;
  /** All of the card's items when its title with its page's name finds the query alone, else the matching ones. Never empty. */
  items: PanelItem[];
}

/** The words of a find bar query: lower case, split on white space. Empty while it holds only spaces. */
export const panelSearchWords = (query: string): string[] =>
  query
    .toLowerCase()
    .split(/\s+/)
    .filter((w) => w !== '');

/**
 * The results of [query], in page order then card order, each card with the
 * items it shows. An item matches when every word of the query is found in
 * its name, its card's title or its page's name taken together, so a card that
 * the title and the page name find alone shows all its items, folded or not,
 * and any other card only the items that match. A card with no matching item,
 * or with no items at all, is left out. A query of spaces filters nothing.
 * The same rule as the app's.
 */
export function searchPanel(panel: Panel, query: string): PanelSearchResult[] {
  const words = panelSearchWords(query);
  const results: PanelSearchResult[] = [];
  for (const page of panel.pages) {
    for (const card of page.cards) {
      const cardText = `${page.name} ${card.title}`.toLowerCase();
      const wholeCard = words.every((w) => cardText.includes(w));
      const items = card.items.filter(
        (item) =>
          wholeCard || words.every((w) => `${item.label} ${cardText}`.toLowerCase().includes(w)),
      );
      if (items.length > 0) results.push({ page, card, items });
    }
  }
  return results;
}

/** How many items [results] show: the number the find bar counts. */
export const panelSearchCount = (results: readonly PanelSearchResult[]): number =>
  results.reduce((n, r) => n + r.items.length, 0);

/** `1 result`, `4 results`, `No results`: the count inside the find bar. */
export const panelSearchCountLabel = (count: number): string =>
  count === 0 ? 'No results' : count === 1 ? '1 result' : `${count} results`;

/**
 * [text] cut into pieces, each saying whether it is a match of one of
 * [words]: the find bar tints the matched ones. Overlapping and touching
 * matches merge into one piece.
 */
export function markPieces(
  text: string,
  words: readonly string[],
): { text: string; marked: boolean }[] {
  const lower = text.toLowerCase();
  const spans: [number, number][] = [];
  for (const w of words) {
    for (let at = lower.indexOf(w); w !== '' && at >= 0; at = lower.indexOf(w, at + w.length)) {
      spans.push([at, at + w.length]);
    }
  }
  spans.sort((a, b) => a[0] - b[0]);
  const merged: [number, number][] = [];
  for (const s of spans) {
    const last = merged[merged.length - 1];
    if (last && s[0] <= last[1]) last[1] = Math.max(last[1], s[1]);
    else merged.push([s[0], s[1]]);
  }
  const pieces: { text: string; marked: boolean }[] = [];
  let from = 0;
  for (const [a, b] of merged) {
    if (a > from) pieces.push({ text: text.slice(from, a), marked: false });
    pieces.push({ text: text.slice(a, b), marked: true });
    from = b;
  }
  if (from < text.length) pieces.push({ text: text.slice(from), marked: false });
  return pieces;
}
