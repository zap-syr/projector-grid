/**
 * The Panel tab's find bar: its button in the panel's header opens and closes
 * it in the place of the page field, it counts, shows the results as
 * `Page / Card` cards with live controls, and closes back to the page it left.
 * Also what else stands in that header: the name and the details button. The
 * panel is the app's golden fixture (`panel.json`).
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
import { onPageKeydown, onPagePointerdown } from '../src/lib/state/shortcuts.svelte';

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

const ONE_PAGE: Panel = { ...PANEL, pages: [PANEL.pages[0] as Panel['pages'][number]] };
const EMPTY: Panel = { ...PANEL, pages: PANEL.pages.map((p) => ({ ...p, cards: [] })) };

interface Setup {
  sheet?: boolean;
  /** The ids of the projectors that are selected. */
  selected?: string[];
}

async function openPanel(panel: Panel = PANEL, { sheet = true, selected = ['1'] }: Setup = {}) {
  device.touch = false;
  session.role = 'operator';
  live.projectors = [pj('1'), pj('2')];
  selection.set(new Set(selected));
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
  render(ControlPanel, { config, sheet, onclose: () => {} });
  await openTab('Panel');
  await waitFor(() => expect(commandPanel.data).not.toBeNull());
  return { actPost };
}

const tab = (name: 'Control' | 'Panel') => screen.getByRole('button', { name });
const openTab = (name: 'Control' | 'Panel') => fireEvent.click(tab(name));
/** The names of the header's buttons, in order. */
const headerButtons = () =>
  [...document.querySelectorAll('header button')].map((b) => b.getAttribute('aria-label'));
const open = () => document.querySelector('.find.open') !== null;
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

describe('the header', () => {
  const DETAILS = 'Details of 10.0.0.1';
  const NO_DETAILS = 'Details (select one projector)';

  test.each([
    ['several pages', PANEL],
    ['one page', ONE_PAGE],
    ['an empty panel', EMPTY],
  ])('the search button is first there, on the Panel tab only: %s', async (_, panel) => {
    await openPanel(panel, { sheet: false });
    expect(headerButtons()).toEqual(['Search panel', DETAILS, 'Hide control panel']);
    await openTab('Control');
    expect(headerButtons()).toEqual([DETAILS, 'Hide control panel']);
    await openTab('Panel');
    expect(headerButtons()).toEqual(['Search panel', DETAILS, 'Hide control panel']);
  });

  test('a sheet has it left of Close, and no details button', async () => {
    await openPanel();
    expect(headerButtons()).toEqual(['Search panel', 'Close']);
    await openTab('Control');
    expect(headerButtons()).toEqual(['Close']);
  });

  test.each([[[]], [['1', '2']]])('the details button is off with %j selected', async (ids) => {
    await openPanel(PANEL, { sheet: false, selected: ids });
    for (const name of ['Panel', 'Control'] as const) {
      await openTab(name);
      const info = screen.getByRole('button', { name: NO_DETAILS }) as HTMLButtonElement;
      expect(info.disabled).toBe(true);
      expect(info.title).toBe(NO_DETAILS);
      expect(info.classList.contains('hid')).toBe(false);
    }
    selection.set(new Set(['1']));
    await waitFor(() => expect(screen.getByRole('button', { name: DETAILS })).toBeTruthy());
    const info = screen.getByRole('button', { name: DETAILS }) as HTMLButtonElement;
    expect([info.disabled, info.title]).toEqual([false, 'Details']);
  });

  test('the focus stays in the header when its button is switched off', async () => {
    await openPanel(PANEL, { sheet: false });
    screen.getByRole('button', { name: DETAILS }).focus();
    selection.set(new Set(['1', '2']));
    const held = document.querySelector('header .acts');
    await waitFor(() => expect(document.activeElement).toBe(held));

    searchButton().focus();
    commandPanel.data = EMPTY;
    await waitFor(() => expect((searchButton() as HTMLButtonElement).disabled).toBe(true));
    await waitFor(() => expect(document.activeElement).toBe(held));
  });

  test('the name and the address are apart, so only the name is cut; both can be read', async () => {
    await openPanel(PANEL, { sheet: false });
    const line = document.querySelector('header small') as HTMLElement;
    expect(line.textContent).toBe('PJ-1 (10.0.0.1)');
    expect(line.title).toBe('PJ-1 (10.0.0.1)');
    expect([...line.children].map((c) => [c.className.split(' ')[0], c.textContent])).toEqual([
      ['nm', 'PJ-1'],
      ['ip', ' (10.0.0.1)'],
    ]);
  });
});

describe('opening and closing', () => {
  test('the bar starts closed, with the page field in its place', async () => {
    await openPanel();
    expect(searchButton().getAttribute('title')).toBe('Search panel');
    expect(screen.getByRole('combobox', { name: 'Page' })).toBeTruthy();
    expect(searchButton().getAttribute('aria-pressed')).toBe('false');
    expect(open()).toBe(false);
    expect(document.querySelector('.pick.gone')).toBeNull();
    expect(document.querySelector('.field.gone')).not.toBeNull();
  });

  test('with one page there is no row until the bar opens', async () => {
    await openPanel(ONE_PAGE);
    expect(screen.queryByRole('combobox', { name: 'Page' })).toBeNull();
    expect(document.querySelector('.find.several')).toBeNull();
    // Not hidden: it is seen while the row closes.
    expect(document.querySelector('.field.gone')).toBeNull();
    await fireEvent.click(searchButton());
    expect(open()).toBe(true);
  });

  test.each([
    ['several pages', PANEL],
    ['one page', ONE_PAGE],
  ])('a second press closes it, and the button keeps the focus: %s', async (_, panel) => {
    await openPanel(panel);
    searchButton().focus();
    await fireEvent.click(searchButton());
    await waitFor(() => expect(document.activeElement).toBe(field()));
    expect(searchButton().getAttribute('aria-pressed')).toBe('true');
    await type('lens');
    await fireEvent.click(searchButton());
    expect(open()).toBe(false);
    expect(searchButton().getAttribute('aria-pressed')).toBe('false');
    expect(field().value).toBe('');
    await waitFor(() => expect(document.activeElement).toBe(searchButton()));
  });

  test('a held Enter or Space, and a double click, toggle once', async () => {
    await openPanel();
    for (const key of ['Enter', ' ']) {
      expect(await fireEvent.keyDown(searchButton(), { key })).toBe(true);
      expect(await fireEvent.keyDown(searchButton(), { key, repeat: true })).toBe(false);
    }
    await fireEvent.click(searchButton(), { detail: 1 });
    // The press itself takes the focus to the button.
    searchButton().focus();
    await fireEvent.click(searchButton(), { detail: 2 });
    expect(open()).toBe(true);
    expect(document.activeElement).toBe(field());
  });

  test('Escape on the search button closes it too, and nothing else', async () => {
    await openPanel();
    await fireEvent.click(searchButton());
    await waitFor(() => expect(document.activeElement).toBe(field()));
    searchButton().focus();
    const behind = vi.fn();
    window.addEventListener('keydown', behind);
    await fireEvent.keyDown(searchButton(), { key: 'Escape' });
    window.removeEventListener('keydown', behind);
    expect(behind).not.toHaveBeenCalled();
    expect(open()).toBe(false);
    expect(document.activeElement).toBe(searchButton());
  });

  test('another tab closes it', async () => {
    await openPanel();
    await fireEvent.click(searchButton());
    await type('lens');
    await openTab('Control');
    await openTab('Panel');
    expect(open()).toBe(false);
    expect(searchButton().getAttribute('aria-pressed')).toBe('false');
    expect(field().value).toBe('');
  });

  test.each([
    ['is emptied', EMPTY],
    ['is taken away', null],
  ])('it closes when the panel %s, and the tab gets the focus', async (_, next) => {
    await openPanel();
    for (const at of [
      () => field(),
      () => close(),
      () => screen.getByRole('button', { name: /Status screen/ }),
    ]) {
      commandPanel.data = PANEL;
      await waitFor(() => expect((searchButton() as HTMLButtonElement).disabled).toBe(false));
      await fireEvent.click(searchButton());
      await type('status');
      at().focus();
      commandPanel.data = next;
      await waitFor(() => expect(document.activeElement).toBe(tab('Panel')));
      expect(open()).toBe(false);
      expect(searchButton().getAttribute('aria-pressed')).toBe('false');
      expect((searchButton() as HTMLButtonElement).disabled).toBe(true);
    }
  });

  test('an arrow typed on after that is not a lens step', async () => {
    const { actPost } = await openPanel();
    window.addEventListener('keydown', onPageKeydown);
    window.addEventListener('pointerdown', onPagePointerdown, true);
    try {
      // The tab was opened with the mouse.
      await fireEvent.pointerDown(tab('Panel'));
      await fireEvent.click(searchButton());
      await waitFor(() => expect(document.activeElement).toBe(field()));
      commandPanel.data = EMPTY;
      await waitFor(() => expect(document.activeElement).toBe(tab('Panel')));
      await fireEvent.keyDown(tab('Panel'), { key: 'ArrowLeft', code: 'ArrowLeft' });
      expect(actPost).not.toHaveBeenCalled();
      expect(control.pending).toBeNull();
    } finally {
      window.removeEventListener('keydown', onPageKeydown);
      window.removeEventListener('pointerdown', onPagePointerdown, true);
    }
  });

  test('with the focus elsewhere an emptied panel leaves it there', async () => {
    await openPanel();
    await fireEvent.click(searchButton());
    await waitFor(() => expect(document.activeElement).toBe(field()));
    tab('Control').focus();
    commandPanel.data = EMPTY;
    await waitFor(() => expect(open()).toBe(false));
    expect(document.activeElement).toBe(tab('Control'));
  });

  test('locked while it is open: closed again after the next unlock', async () => {
    await openPanel();
    await fireEvent.click(searchButton());
    session.role = 'viewer';
    await waitFor(() => expect(screen.queryByRole('button', { name: 'Search panel' })).toBeNull());
    session.role = 'operator';
    await waitFor(() => expect(searchButton().getAttribute('aria-pressed')).toBe('false'));
    expect(open()).toBe(false);
  });

  test('it stays open, with its text, when a page goes or comes in the app', async () => {
    await openPanel();
    await fireEvent.click(searchButton());
    await type('lens');
    const input = field();
    for (const panel of [ONE_PAGE, PANEL]) {
      commandPanel.data = panel;
      await waitFor(() =>
        expect(document.querySelector('.find.several') !== null).toBe(panel === PANEL),
      );
      expect(open()).toBe(true);
      expect(searchButton().getAttribute('aria-pressed')).toBe('true');
      expect(field()).toBe(input);
      expect(input.value).toBe('lens');
      expect(document.activeElement).toBe(input);
    }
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
    await openPanel(EMPTY);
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
    expect(status()).toBe('9 results');
  });

  test('the page field is away from the moment the bar opens, and back on close', async () => {
    await openPanel();
    await fireEvent.click(searchButton());
    expect(document.querySelector('.pick.gone')).not.toBeNull();
    expect(document.querySelector('.field.gone')).toBeNull();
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
