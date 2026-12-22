/**
 * The Panel tab's find bar: it opens under the header, counts, shows the
 * results as `Page / Card` cards with live controls, and closes back to the
 * page it left. The panel is the app's golden fixture (`panel.json`).
 */
import { readFileSync } from 'node:fs';
import { resolve } from 'node:path';

import { cleanup, fireEvent, render, screen, waitFor, within } from '@testing-library/svelte';
import { afterEach, beforeEach, describe, expect, test, vi } from 'vitest';

import { api } from '../src/lib/api/client';
import type { Config, Confirmations, DispatchResult, Panel, Projector } from '../src/lib/api/types';
import ControlPanel from '../src/lib/components/control/ControlPanel.svelte';
import ConfirmDialog from '../src/lib/components/shell/ConfirmDialog.svelte';
import { commandPanel } from '../src/lib/state/commandPanel.svelte';
import { confirmations } from '../src/lib/state/confirmations.svelte';
import { control } from '../src/lib/state/control.svelte';
import { device } from '../src/lib/state/device.svelte';
import { live } from '../src/lib/state/live.svelte';
import { selection } from '../src/lib/state/selection.svelte';
import { session } from '../src/lib/state/session.svelte';

const fixture = <T>(name: string): T =>
  JSON.parse(
    readFileSync(resolve(import.meta.dirname, `../../test/fixtures/api/${name}.json`), 'utf8'),
  ) as T;

const PANEL = fixture<Panel>('panel');
const DEFAULTS = fixture<Config>('config').confirmations;
const KEY = 'pg.commandPanel.v1';

const config = {
  inputs: [],
  lensCalibrations: [],
  lensTypes: [],
  testPatterns: [],
} as unknown as Config;

const base = fixture<Projector[]>('projectors')[1] as Projector;
const pj = (id: string): Projector => ({
  ...base,
  id,
  name: `PJ-${id}`,
  ip: `10.0.0.${id}`,
  connection: 'connected',
  lensLocked: false,
});

const OK: DispatchResult = {
  command: 'i-3',
  label: 'Status screen',
  ok: 1,
  total: 1,
  failed: [],
  skipped: [],
  summary: '',
};

const policy = (over: Partial<Confirmations> = {}): Confirmations => ({ ...DEFAULTS, ...over });

async function openPanel(panel: Panel = PANEL) {
  device.touch = false;
  session.role = 'operator';
  live.projectors = [pj('1')];
  selection.set(new Set(['1']));
  confirmations.fromStream(policy({ panel: false } as Partial<Confirmations>));
  commandPanel.reset();
  commandPanel.restore();
  vi.restoreAllMocks();
  vi.stubGlobal(
    'ResizeObserver',
    class {
      observe() {}
      unobserve() {}
      disconnect() {}
    },
  );
  control.toast = null;
  vi.spyOn(api, 'panel').mockResolvedValue(structuredClone(panel));
  const actPost = vi.spyOn(api, 'act').mockResolvedValue(OK);
  render(ConfirmDialog);
  render(ControlPanel, { config, sheet: true, onclose: () => {} });
  await fireEvent.click(screen.getByRole('button', { name: 'Panel' }));
  await waitFor(() => expect(commandPanel.data).not.toBeNull());
  return { actPost };
}

const searchButton = () => screen.getByRole('button', { name: 'Search panel' });
const field = () => screen.getByRole('textbox', { name: 'Search all pages' }) as HTMLInputElement;
const close = () => screen.getByRole('button', { name: 'Close search' });
const status = () => screen.getByRole('status').querySelector('b')?.textContent;
const type = (text: string) => fireEvent.input(field(), { target: { value: text } });
/** The text of the result card headers: `Page / Card`. */
const headers = () => [...document.querySelectorAll('.rh')].map((h) => h.textContent?.trim());

beforeEach(() => {
  sessionStorage.clear();
});

afterEach(() => {
  cleanup();
  control.cancel();
  selection.clear();
  live.disconnect();
  live.projectors = [];
  confirmations.streamClosed();
  vi.restoreAllMocks();
  vi.unstubAllGlobals();
});

describe('opening and closing', () => {
  test('a search button sits beside the page field, and the bar starts closed', async () => {
    await openPanel();
    expect(searchButton().getAttribute('title')).toBe('Search panel');
    expect(screen.getByRole('combobox', { name: 'Page' })).toBeTruthy();
    expect(searchButton().getAttribute('aria-expanded')).toBe('false');
    expect(document.querySelector('.find.open')).toBeNull();
  });

  test('it is there with one page too', async () => {
    const one: Panel = { ...PANEL, pages: [PANEL.pages[0] as Panel['pages'][number]] };
    await openPanel(one);
    expect(screen.queryByRole('combobox', { name: 'Page' })).toBeNull();
    expect(searchButton()).toBeTruthy();
  });

  test('opening puts the focus in the field, which has the placeholder', async () => {
    await openPanel();
    await fireEvent.click(searchButton());
    await waitFor(() => expect(document.activeElement).toBe(field()));
    expect(field().placeholder).toBe('Search all pages');
    expect(document.querySelector('.find.open')).not.toBeNull();
  });

  test('the glyphs are 18 px: the search slot, the close button and the header button', async () => {
    await openPanel();
    const side = (el: Element | null) => el?.querySelector('svg')?.getAttribute('width');
    expect(side(searchButton())).toBe('18');
    expect(side(document.querySelector('.field .si'))).toBe('18');
    expect(side(close())).toBe('18');
  });

  test('a panel with no card has the button off', async () => {
    const bare: Panel = {
      ...PANEL,
      pages: PANEL.pages.map((p) => ({ ...p, cards: [] })),
    };
    await openPanel(bare);
    expect((searchButton() as HTMLButtonElement).disabled).toBe(true);
  });

  test('just opened, it filters nothing and counts nothing', async () => {
    await openPanel();
    await fireEvent.click(searchButton());
    expect(screen.getByText('Projection method')).toBeTruthy();
    expect(status()).toBe('');
    await type('   ');
    expect(screen.getByText('Projection method')).toBeTruthy();
    expect(status()).toBe('');
  });

  test('the close button, and Escape in the field, close it and clear the query', async () => {
    await openPanel();
    await fireEvent.click(searchButton());
    await type('lens');
    await fireEvent.click(close());
    expect(document.querySelector('.find.open')).toBeNull();
    expect(field().value).toBe('');

    await fireEvent.click(searchButton());
    await type('lens');
    await fireEvent.keyDown(field(), { key: 'Escape' });
    await waitFor(() => expect(document.querySelector('.find.open')).toBeNull());
    expect(field().value).toBe('');
    await waitFor(() => expect(document.activeElement).toBe(searchButton()));
  });

  test('Escape in a result control closes it too', async () => {
    await openPanel();
    await fireEvent.click(searchButton());
    await type('status');
    await fireEvent.keyDown(screen.getByRole('button', { name: /Status screen/ }), {
      key: 'Escape',
    });
    await waitFor(() => expect(document.querySelector('.find.open')).toBeNull());
  });

  test('the bar is kept apart from what the tab remembers', async () => {
    await openPanel();
    await fireEvent.click(searchButton());
    await type('lens');
    expect(JSON.parse(sessionStorage.getItem(KEY) ?? '{}').page).toBeNull();
    expect(commandPanel.page?.id).toBe('p-2');
  });
});

describe('the results', () => {
  test('are cards of every page, as Page / Card, in page then card order', async () => {
    await openPanel();
    await fireEvent.click(searchButton());
    await type('setup');
    expect(headers()).toEqual(['Show / Signal', 'Setup / Display', 'Setup / Levels']);
    expect(status()).toBe('7 results');
  });

  test('hide the page field while there are results, and bring it back on close', async () => {
    await openPanel();
    await fireEvent.click(searchButton());
    await type('lens memory');
    expect(document.querySelector('.pick.gone')).not.toBeNull();
    expect(headers()).toEqual(['Show / Lens']);
    await fireEvent.click(close());
    expect(document.querySelector('.pick.gone')).toBeNull();
    expect(commandPanel.page?.id).toBe('p-2');
    expect(screen.getByText('Projection method')).toBeTruthy();
  });

  test('count: one result, several, none', async () => {
    await openPanel();
    await fireEvent.click(searchButton());
    await type('save');
    expect(status()).toBe('1 result');
    await type('lens memory');
    expect(status()).toBe('2 results');
    await type('zoom');
    expect(status()).toBe('No results');
  });

  test('a folded card shows its items when it is found, and the matched text is tinted', async () => {
    await openPanel();
    await fireEvent.click(searchButton());
    await type('signal');
    const card = document.querySelector('.card') as HTMLElement;
    expect(within(card).getByRole('button', { name: 'Auto setup' })).toBeTruthy();
    expect([...card.querySelectorAll('mark')].map((m) => m.textContent)).toEqual(['Signal']);
    expect(card.querySelector('.chev')).toBeNull();
  });

  test('no results says so, with the query, and has no library button', async () => {
    await openPanel();
    await fireEvent.click(searchButton());
    await type('  zoom ');
    expect(screen.getByText('No commands match "zoom"')).toBeTruthy();
    expect(
      screen.getByText(
        'The search looks at command, card and page names on every page of the panel.',
      ),
    ).toBeTruthy();
    expect(screen.queryByText(/command library/i)).toBeNull();
  });

  test('the controls are live: a press sends the item and leaves the bar open', async () => {
    const { actPost } = await openPanel();
    await fireEvent.click(searchButton());
    await type('status');
    await fireEvent.click(screen.getByRole('button', { name: 'Status screen' }));
    await waitFor(() => expect(actPost).toHaveBeenCalledTimes(1));
    expect(document.querySelector('.find.open')).not.toBeNull();
    expect(field().value).toBe('status');
  });

  test('a changed panel updates them live', async () => {
    await openPanel();
    await fireEvent.click(searchButton());
    await type('lens memory');
    expect(status()).toBe('2 results');
    const next = structuredClone(PANEL);
    next.pages
      .find((p) => p.id === 'p-1')
      ?.cards.find((c) => c.id === 'c-2')
      ?.items.pop();
    commandPanel.data = next;
    await waitFor(() => expect(status()).toBe('1 result'));
  });
});

describe('closing puts the page back', () => {
  test('the page, the folds and the scroll offset', async () => {
    await openPanel();
    const scroller = document.querySelector('.scroll') as HTMLElement;
    scroller.scrollTop = 37;
    const display = PANEL.pages.flatMap((p) => p.cards).filter((c) => c.id === 'c-3');
    const folded = display.map((c) => commandPanel.collapsed(c));
    expect(folded).toEqual([true]);
    await fireEvent.click(searchButton());
    await type('lens');
    scroller.scrollTop = 0;
    await fireEvent.click(close());
    await waitFor(() => expect(scroller.scrollTop).toBe(37));
    expect(commandPanel.page?.id).toBe('p-2');
    expect(display.map((c) => commandPanel.collapsed(c))).toEqual(folded);
  });
});
