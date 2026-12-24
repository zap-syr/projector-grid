/**
 * The Panel tab: the app's command panel on the operator's control panel.
 * The panel is the Dart side's golden fixture (`test/fixtures/api/panel.json`),
 * so what the page reads here is what the contract test already checks.
 */
import { readFileSync } from 'node:fs';
import { resolve } from 'node:path';

import { cleanup, fireEvent, render, screen, waitFor, within } from '@testing-library/svelte';
import { flushSync } from 'svelte';
import { afterEach, beforeEach, describe, expect, test, vi } from 'vitest';

import { api, ApiError } from '../src/lib/api/client';
import type {
  Config,
  Confirmations,
  DispatchResult,
  Panel,
  PanelItem,
  Projector,
} from '../src/lib/api/types';
import ControlPanel from '../src/lib/components/control/ControlPanel.svelte';
import ConfirmDialog from '../src/lib/components/shell/ConfirmDialog.svelte';
import { act, ASK_EVERYTHING, panelConfirmationFor } from '../src/lib/logic/actions';
import {
  buttonLabel,
  buttonOptions,
  buttonsPerRow,
  itemsText,
  MAX_BUTTONS,
  panelPressValid,
  panelToastLabel,
  showsAsButtons,
} from '../src/lib/logic/panel';
import { panelIconPath, PANEL_ICON_PATHS } from '../src/lib/logic/panelIconPaths';
import { commandPanel } from '../src/lib/state/commandPanel.svelte';
import { confirmations } from '../src/lib/state/confirmations.svelte';
import { control } from '../src/lib/state/control.svelte';
import { device } from '../src/lib/state/device.svelte';
import { live } from '../src/lib/state/live.svelte';
import { selection } from '../src/lib/state/selection.svelte';
import { session } from '../src/lib/state/session.svelte';
import { onPagePointerdown } from '../src/lib/state/shortcuts.svelte';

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
  command: 'i-1',
  label: 'Picture mode: Cinema',
  ok: 1,
  total: 1,
  failed: [],
  skipped: [],
  summary: '',
};

const policy = (over: Partial<Confirmations> = {}): Confirmations => ({ ...DEFAULTS, ...over });

type Role = 'viewer' | 'operator';

/** Set up what a test needs on the page after `open` has reset the stubs, before it renders. */
let beforeRender: (() => void) | undefined;

/**
 * A browser tab opening on the control panel: the tab's own choices (page,
 * folding) are read from sessionStorage, the panel is fetched from the stub.
 */
async function open(
  role: Role = 'operator',
  panel: Panel = PANEL,
  selected = ['1'],
  touch = false,
) {
  device.touch = touch;
  session.status = 'signedIn';
  session.role = role;
  live.projectors = [pj('1'), pj('2'), pj('3')];
  selection.set(new Set(selected));
  confirmations.fromStream(policy());
  commandPanel.reset();
  commandPanel.restore();
  // A new spy each time: one test may open the page twice.
  vi.restoreAllMocks();
  // bind:clientWidth needs one; jsdom has none (a test that measures brings its own).
  vi.stubGlobal(
    'ResizeObserver',
    class {
      observe() {}
      unobserve() {}
      disconnect() {}
    },
  );
  control.toast = null;
  const panelGet = vi.spyOn(api, 'panel').mockResolvedValue(structuredClone(panel));
  const actPost = vi.spyOn(api, 'act').mockResolvedValue(OK);
  beforeRender?.();
  beforeRender = undefined;
  render(ConfirmDialog);
  render(ControlPanel, { config, sheet: true, onclose: () => {} });
  return { ApiError, commandPanel, control, confirmations, live, panelGet, actPost };
}

/** The Panel tab, on [page] (the app shows `Setup`; this tab starts there too). */
async function openPanel(page?: string, ...rest: [Role?, Panel?, string[]?, boolean?]) {
  const t = await open(...rest);
  await fireEvent.click(screen.getByRole('button', { name: 'Panel' }));
  await waitFor(() => expect(t.commandPanel.data).not.toBeNull());
  if (page) {
    await fireEvent.change(screen.getByRole('combobox', { name: 'Page' }), {
      target: { value: page },
    });
  }
  return t;
}

/** What `EventSource` is to the page: the test pushes the app's events through it. */
class FakeSource {
  static last: FakeSource | null = null;
  #listeners = new Map<string, (e: MessageEvent<string>) => void>();
  constructor() {
    FakeSource.last = this;
  }
  addEventListener(name: string, fn: (e: MessageEvent<string>) => void) {
    this.#listeners.set(name, fn);
  }
  emit(name: string, data: unknown) {
    this.#listeners.get(name)?.({ data: JSON.stringify(data) } as MessageEvent<string>);
  }
  close() {}
}

const stored = () => JSON.parse(sessionStorage.getItem(KEY) ?? '{}') as Record<string, unknown>;

beforeEach(() => {
  sessionStorage.clear();
});

afterEach(() => {
  cleanup();
  control.cancel();
  selection.clear();
  live.disconnect();
  live.projectors = [];
  device.touch = false;
  confirmations.streamClosed();
  vi.restoreAllMocks();
  vi.unstubAllGlobals();
});

describe('the Control | Panel switch', () => {
  test('an operator has it; Panel shows the app panel, Control brings the buttons back', async () => {
    await open();
    const control = screen.getByRole('button', { name: 'Control' });
    const panel = screen.getByRole('button', { name: 'Panel' });
    expect(control.getAttribute('aria-pressed')).toBe('true');
    expect(screen.getByText('Standby')).toBeTruthy();

    await fireEvent.click(panel);
    expect(panel.getAttribute('aria-pressed')).toBe('true');
    expect(await screen.findByText('Projection method')).toBeTruthy();
    expect(screen.queryByText('Standby')).toBeNull();

    await fireEvent.click(control);
    expect(screen.getByText('Standby')).toBeTruthy();
    expect(screen.queryByText('Projection method')).toBeNull();
  });

  test('the tab is kept for this browser tab only', async () => {
    await open();
    await fireEvent.click(screen.getByRole('button', { name: 'Panel' }));
    expect(stored().tab).toBe('panel');

    cleanup();
    await open();
    expect(screen.getByRole('button', { name: 'Panel' }).getAttribute('aria-pressed')).toBe('true');

    sessionStorage.clear();
    cleanup();
    await open();
    expect(screen.getByRole('button', { name: 'Control' }).getAttribute('aria-pressed')).toBe(
      'true',
    );
  });

  test('a viewer has no switch and never asks for the panel', async () => {
    const { panelGet } = await open('viewer');
    expect(screen.queryByRole('button', { name: 'Panel' })).toBeNull();
    expect(screen.queryByRole('group', { name: 'Control view' })).toBeNull();
    expect(panelGet).not.toHaveBeenCalled();
  });

  test('a viewer who kept the Panel tab from an operator session still sees Control', async () => {
    sessionStorage.setItem(KEY, JSON.stringify({ tab: 'panel', page: null, folded: {} }));
    await open('viewer');
    expect(screen.getByText('Standby')).toBeTruthy();
    expect(screen.queryByText('Projection method')).toBeNull();
  });
});

describe('pages', () => {
  test('the dropdown is there for two pages, starts on the app page, and lists them by name', async () => {
    await openPanel();
    const select = screen.getByRole('combobox', { name: 'Page' }) as HTMLSelectElement;
    expect([...select.options].map((o) => o.textContent)).toEqual(['Show', 'Setup']);
    expect(select.value).toBe('p-2');
    expect(screen.getByText('Display')).toBeTruthy();
  });

  test('one page: no dropdown at all', async () => {
    const one: Panel = { ...PANEL, pages: PANEL.pages.slice(1), page: 'p-2' };
    await openPanel(undefined, 'operator', one);
    expect(screen.queryByRole('combobox', { name: 'Page' })).toBeNull();
    expect(screen.getByText('Display')).toBeTruthy();
  });

  test('picking a page shows its cards and is kept for this tab, not written back', async () => {
    const { commandPanel } = await openPanel('p-1');
    expect(screen.getByText('Picture')).toBeTruthy();
    expect(screen.queryByText('Display')).toBeNull();
    expect(stored().page).toBe('p-1');
    expect(commandPanel.data?.page).toBe('p-2');
  });

  test('a page the app deleted falls back to the app page', async () => {
    sessionStorage.setItem(KEY, JSON.stringify({ tab: 'panel', page: 'p-gone', folded: {} }));
    await open();
    expect(await screen.findByText('Display')).toBeTruthy();
  });

  test('a panel with no cards says so, and offers nothing', async () => {
    const empty: Panel = {
      page: 'p-1',
      series: {},
      pages: [{ id: 'p-1', name: 'Show', cards: [] }],
    };
    await openPanel(undefined, 'operator', empty);
    expect(screen.getByText('Your panel is empty')).toBeTruthy();
    expect(screen.getByText('Set it up in the Projector Grid app.')).toBeTruthy();
    expect(screen.queryByRole('button', { name: 'Run' })).toBeNull();
    // The app's empty-state tile sits over the title, with no buttons.
    expect(document.querySelector('.empty .tile')).not.toBeNull();
    expect(
      within(document.querySelector('.empty') as HTMLElement).queryAllByRole('button'),
    ).toEqual([]);
  });

  test('an empty page among others says so, and the panel is not called empty', async () => {
    const some: Panel = {
      page: 'p-2',
      series: {},
      pages: [
        { id: 'p-1', name: 'Show', cards: PANEL.pages[0]?.cards ?? [] },
        { id: 'p-2', name: 'Spare', cards: [] },
      ],
    };
    await openPanel(undefined, 'operator', some);
    expect(screen.getByText('This page is empty')).toBeTruthy();
    expect(screen.queryByText('Your panel is empty')).toBeNull();
    expect(document.querySelector('.empty .tile')).not.toBeNull();

    await fireEvent.change(screen.getByRole('combobox', { name: 'Page' }), {
      target: { value: 'p-1' },
    });
    expect(screen.queryByText('This page is empty')).toBeNull();
  });

  test('pages with no card anywhere are an empty panel, with the dropdown still there', async () => {
    const none: Panel = {
      page: 'p-1',
      series: {},
      pages: [
        { id: 'p-1', name: 'Show', cards: [] },
        { id: 'p-2', name: 'Spare', cards: [] },
      ],
    };
    await openPanel(undefined, 'operator', none);
    expect(screen.getByText('Your panel is empty')).toBeTruthy();
    expect(screen.queryByText('This page is empty')).toBeNull();
    expect(screen.getByRole('combobox', { name: 'Page' })).toBeTruthy();
  });

  test('on a touch screen the pages open as a list with their item counts', async () => {
    await openPanel(undefined, 'operator', PANEL, ['1'], true);
    const pill = screen.getByRole('button', { name: /Page:/ });
    expect(pill.textContent).toContain('Setup');
    await fireEvent.click(pill);
    const list = screen.getByRole('listbox', { name: 'Page' });
    expect(
      within(list)
        .getAllByRole('option')
        .map((o) => o.textContent?.replace(/\s+/g, ' ').trim()),
    ).toEqual(['Show 6 items', 'Setup 8 items']);
    await fireEvent.click(within(list).getByRole('button', { name: /Show/ }));
    expect(screen.queryByRole('listbox')).toBeNull();
    expect(screen.getByText('Picture')).toBeTruthy();
  });

  describe('the page list on a touch screen', () => {
    const openList = async () => {
      await openPanel(undefined, 'operator', PANEL, ['1'], true);
      await fireEvent.click(screen.getByRole('button', { name: /Page:/ }));
      expect(screen.getByRole('listbox', { name: 'Page' })).toBeTruthy();
    };

    test('a press outside closes it, and the click that follows goes nowhere', async () => {
      await openList();
      const behind = vi.fn();
      document.body.addEventListener('click', behind);
      fireEvent.pointerDown(document.body);
      expect(screen.queryByRole('listbox')).toBeNull();
      await fireEvent.click(document.body);
      expect(behind).not.toHaveBeenCalled();
      document.body.removeEventListener('click', behind);
    });

    test('a press inside it does not close it', async () => {
      await openList();
      fireEvent.pointerDown(screen.getByRole('listbox', { name: 'Page' }));
      expect(screen.getByRole('listbox', { name: 'Page' })).toBeTruthy();
      fireEvent.pointerDown(screen.getByRole('button', { name: /Page:/ }));
      expect(screen.getByRole('listbox', { name: 'Page' })).toBeTruthy();
    });

    test('Esc closes the list and is taken, so the sheet around it stays open', async () => {
      await openList();
      const first = new KeyboardEvent('keydown', {
        key: 'Escape',
        bubbles: true,
        cancelable: true,
      });
      document.body.dispatchEvent(first);
      flushSync();
      expect(screen.queryByRole('listbox')).toBeNull();
      expect(first.defaultPrevented).toBe(true);

      // With the list shut, Esc is the sheet's again.
      const second = new KeyboardEvent('keydown', {
        key: 'Escape',
        bubbles: true,
        cancelable: true,
      });
      document.body.dispatchEvent(second);
      expect(second.defaultPrevented).toBe(false);
    });

    test('the chosen page has its check in a slot of its own, before the name', async () => {
      await openList();
      const rows = within(screen.getByRole('listbox', { name: 'Page' })).getAllByRole('button');
      expect(rows.map((r) => r.classList.contains('sel'))).toEqual([false, true]);
      for (const r of rows) expect(r.querySelector('.e')).not.toBeNull();
      expect(rows[1]?.querySelector('.e svg')).not.toBeNull();
      expect(rows[0]?.querySelector('.e svg')).toBeNull();
      expect(rows[1]?.children[0]?.classList.contains('e')).toBe(true);
    });
  });
});

describe('cards', () => {
  test('a card the app folded starts folded, with its item count; the header opens it', async () => {
    await openPanel('p-1');
    expect(screen.queryByText('Auto setup')).toBeNull();
    const header = screen.getByRole('button', { name: 'Signal, 1 item' });
    expect(header.getAttribute('aria-expanded')).toBe('false');
    expect(within(header).getByText('1 item')).toBeTruthy();

    await fireEvent.click(header);
    expect(screen.getByText('Auto setup')).toBeTruthy();
    expect(header.getAttribute('aria-expanded')).toBe('true');
  });

  test('folding is kept per browser tab, and the app is not told', async () => {
    const { commandPanel } = await openPanel('p-1');
    await fireEvent.click(screen.getByRole('button', { name: 'Signal, 1 item' }));
    await fireEvent.click(screen.getByRole('button', { name: 'Picture, 3 items' }));
    expect(screen.queryByText('Picture mode')).toBeNull();
    expect(stored().folded).toEqual({ 'c-3': false, 'c-1': true });
    // The app's own cards are as it sent them.
    expect(commandPanel.data?.pages[0]?.cards.map((c) => c.collapsed)).toEqual([
      false,
      false,
      true,
    ]);

    // The same tab reloaded keeps it; a new tab starts from the app.
    cleanup();
    await open();
    await fireEvent.change(await screen.findByRole('combobox', { name: 'Page' }), {
      target: { value: 'p-1' },
    });
    expect(screen.queryByText('Picture mode')).toBeNull();
    expect(screen.getByText('Auto setup')).toBeTruthy();

    sessionStorage.clear();
    cleanup();
    await open();
    await fireEvent.click(screen.getByRole('button', { name: 'Panel' }));
    await fireEvent.change(await screen.findByRole('combobox', { name: 'Page' }), {
      target: { value: 'p-1' },
    });
    expect(screen.getByText('Picture mode')).toBeTruthy();
    expect(screen.queryByText('Auto setup')).toBeNull();
  });

  test('every card icon key the app can store has a glyph, and an unknown key reads as tune', async () => {
    // The picker's 48 keys, in its order (`kPanelIcons`).
    const keys = `image palette brightness contrast blur filter tune blend grid crop aspect focus
      movie theater comedy festival stadium slideshow video star flag bookmark label music light
      bolt lens visible visibility_off flip timer schedule power settings build rotate input
      cable cast desktop lan wifi sync link audio mic home code`.split(/\s+/);
    expect(keys).toHaveLength(48);
    for (const key of keys) expect(PANEL_ICON_PATHS[key], key).toMatch(/^[Mm]/);
    // Every glyph is its own drawing.
    expect(new Set(keys.map((k) => PANEL_ICON_PATHS[k])).size).toBe(48);
    // Keys an older version stored keep drawing: on their own or as the key they became.
    const legacy = 'shutter text language mute zoom lock eco view_3d pip sensors'.split(' ');
    for (const key of legacy) expect(PANEL_ICON_PATHS[key], key).toMatch(/^[Mm]/);
    expect(panelIconPath('geometry')).toBe(PANEL_ICON_PATHS.grid);
    expect(panelIconPath('color')).toBe(PANEL_ICON_PATHS.palette);
    expect(panelIconPath('sun')).toBe(PANEL_ICON_PATHS.brightness);
    expect(panelIconPath('no-such-icon')).toBe(PANEL_ICON_PATHS.tune);
    expect(panelIconPath('constructor')).toBe(PANEL_ICON_PATHS.tune);

    await openPanel();
    const unknown = document.querySelector('svg[data-icon="no-such-icon"] path');
    expect(unknown?.getAttribute('d')).toBe(PANEL_ICON_PATHS.tune);
  });

  test('lens is a thin ring around a small one, apart from focus, and input is the plain input glyph', () => {
    // Lens is two sub-paths for the ring and one for the inner circle; focus is a ring
    // inside four corner brackets, which takes more.
    expect(PANEL_ICON_PATHS.lens?.match(/[Mm]/g)).toHaveLength(3);
    expect(PANEL_ICON_PATHS.focus?.match(/[Mm]/g)?.length).toBeGreaterThan(3);
    expect(PANEL_ICON_PATHS.lens).not.toBe(PANEL_ICON_PATHS.focus);
    expect(PANEL_ICON_PATHS.input).toBe(
      'M21 3.01H3c-1.1 0-2 .9-2 2V9h2V4.99h18v14.03H3V15H1v4.01c0 1.1.9 1.98 2 1.98h18c1.1 0 2-.88 2-1.98v-14a2 2 0 0 0-2-2zM11 16l4-4-4-4v3H1v2h10v3z',
    );
  });

  test('a card header is 16 px icon, title, count, chevron, and its title is the tooltip', async () => {
    await openPanel('p-1');
    const header = screen.getByRole('button', { name: 'Signal, 1 item' });
    expect(header.querySelector('svg[data-icon="input"]')?.getAttribute('width')).toBe('16');
    expect(header.querySelector('.t')?.getAttribute('title')).toBe('Signal');
  });

  test('a card with no item says so quietly instead of an empty body', async () => {
    await openPanel('p-2');
    const other = screen.getByRole('button', { name: 'Other, 0 items' });
    expect(other.getAttribute('aria-expanded')).toBe('true');
    const card = other.closest('section') as HTMLElement;
    expect(within(card).getByText('No commands')).toBeTruthy();
    // A card with items has no such line.
    const display = screen.getByRole('button', { name: /^Display/ }).closest('section');
    expect(within(display as HTMLElement).queryByText('No commands')).toBeNull();
  });

  // The header's 44 px on touch is the stylesheet's `.touch .ch`; the test
  // can only check the hook it hangs on (the 44 px itself is measured in a
  // browser).
  test('on a touch screen the panel is drawn in its touch form, else not', async () => {
    await openPanel(undefined, 'operator', PANEL, ['1'], true);
    expect(document.querySelector('.pv')?.classList.contains('touch')).toBe(true);
    cleanup();
    await openPanel();
    expect(document.querySelector('.pv')?.classList.contains('touch')).toBe(false);
  });
});

describe('what each kind sends', () => {
  const sent = (t: Awaited<ReturnType<typeof open>>) => t.actPost.mock.calls.map((c) => c[0]);

  test('a dropdown choice starts on the app pick, then sends the one the operator chose', async () => {
    const t = await openPanel('p-1');
    const select = screen.getByRole('combobox', { name: 'Picture mode' }) as HTMLSelectElement;
    expect(select.value).toBe('cinema');
    await fireEvent.click(screen.getByRole('button', { name: 'Set' }));
    await fireEvent.change(select, { target: { value: 'standard' } });
    await fireEvent.click(screen.getByRole('button', { name: 'Set' }));

    expect(sent(t)).toEqual([
      { targets: ['1'], action: act.panel('i-1', 'cinema') },
      { targets: ['1'], action: act.panel('i-1', 'standard') },
    ]);
  });

  test('the dropdown choice of this tab survives the panel being fetched again', async () => {
    const t = await openPanel('p-1');
    const select = screen.getByRole('combobox', { name: 'Picture mode' }) as HTMLSelectElement;
    await fireEvent.change(select, { target: { value: 'dynamic' } });
    await t.commandPanel.refresh();
    flushSync();
    expect(
      (screen.getByRole('combobox', { name: 'Picture mode' }) as HTMLSelectElement).value,
    ).toBe('dynamic');
  });

  test('a toggle sends on and off', async () => {
    const t = await openPanel('p-1');
    await fireEvent.click(screen.getByRole('button', { name: 'QPD On' }));
    await fireEvent.click(screen.getByRole('button', { name: 'QPD Off' }));
    expect(sent(t).map((r) => r.action)).toEqual([act.panel('i-2', 'on'), act.panel('i-2', 'off')]);
  });

  test('an action is one button and sends the item alone', async () => {
    const t = await openPanel('p-1');
    await fireEvent.click(screen.getByRole('button', { name: 'Status screen' }));
    expect(sent(t)).toEqual([{ targets: ['1'], action: { panel: { item: 'i-3' } } }]);
  });

  test('buttons are the stored subset, one press sends that option', async () => {
    const t = await openPanel('p-1');
    t.confirmations.fromStream(policy({ lensHome: 'never' }));
    const group = screen.getByRole('group', { name: 'Lens memory load' });
    const buttons = within(group).getAllByRole('button');
    // The number alone: the word is the item's, and the full label stays the name and the tooltip.
    expect(buttons.map((b) => b.textContent)).toEqual(['1', '2']);
    expect(buttons.map((b) => b.getAttribute('title'))).toEqual(['Memory 1', 'Memory 2']);
    await fireEvent.click(screen.getByRole('button', { name: 'Memory 2' }));
    expect(sent(t)).toEqual([{ targets: ['1'], action: act.panel('i-4', 'memory-2') }]);
  });

  test('ten lens memories are the numbers 1 to 10, five to a row in two rows', async () => {
    const ten = structuredClone(PANEL);
    const [load, save] = ten.pages[0]?.cards[1]?.items ?? [];
    expect(save?.options).toHaveLength(10);
    (load as PanelItem).options = (save as PanelItem).options;
    await openPanel('p-1', 'operator', ten);
    const group = screen.getByRole('group', { name: 'Lens memory load' });
    expect(
      within(group)
        .getAllByRole('button')
        .map((b) => b.textContent),
    ).toEqual(Array.from({ length: 10 }, (_, i) => String(i + 1)));
    const grid = group.querySelector('.grid') as HTMLElement;
    expect(grid.style.getPropertyValue('--cols')).toBe('5');
  });

  test('buttons with eleven options draw the dropdown with all eleven, not ten buttons', async () => {
    const many = structuredClone(PANEL);
    const [load, save] = many.pages[0]?.cards[1]?.items ?? [];
    const options = [
      ...((save as PanelItem).options ?? []),
      { id: 'memory-11', label: 'Memory 11', notOn: [] },
    ];
    expect(options).toHaveLength(11);
    // An older app sends the stored `buttons` with every option.
    (load as PanelItem).options = options;
    (load as PanelItem).show = 'buttons';
    await openPanel('p-1', 'operator', many);
    expect(screen.queryByRole('group', { name: 'Lens memory load' })).toBeNull();
    const select = screen.getByRole('combobox', { name: 'Lens memory load' });
    expect(within(select).getAllByRole('option')).toHaveLength(11);
  });

  // The send button's 64 px is the stylesheet's `.panel .btn`; the test checks
  // the dropdowns are the panel's form of the row (the Control tab's are not).
  test('every dropdown of the panel is the panel form of the row, the Control tab is not', async () => {
    await openPanel('p-1');
    for (const label of ['Picture mode', 'Lens memory save']) {
      const wrap = screen.getByRole('combobox', { name: label }).closest('.wrap');
      expect(wrap?.classList.contains('panel'), label).toBe(true);
    }
    await fireEvent.click(screen.getByRole('button', { name: 'Control' }));
    expect(document.querySelector('.wrap')).not.toBeNull();
    expect(document.querySelector('.wrap.panel')).toBeNull();
  });

  test('a button that sends cancels the repeats of a held Enter or Space', async () => {
    await openPanel('p-1');
    const set = () => screen.getAllByRole('button', { name: 'Set' });
    const sends = [
      // The dropdown's Set, the toggle pair, the action and an option button.
      ...set().slice(0, 1),
      screen.getByRole('button', { name: 'QPD On' }),
      screen.getByRole('button', { name: 'QPD Off' }),
      screen.getByRole('button', { name: 'Status screen' }),
      screen.getByRole('button', { name: 'Memory 1' }),
    ];
    const held = async (button: HTMLElement) => {
      for (const key of ['Enter', ' ']) {
        // The first press clicks; its repeats must not.
        expect(await fireEvent.keyDown(button, { key }), button.textContent).toBe(true);
        expect(await fireEvent.keyDown(button, { key, repeat: true }), button.textContent).toBe(
          false,
        );
      }
      // A held Tab goes on moving the focus.
      expect(await fireEvent.keyDown(button, { key: 'Tab', repeat: true })).toBe(true);
    };
    for (const button of sends) await held(button);

    await fireEvent.change(screen.getByRole('combobox', { name: 'Page' }), {
      target: { value: 'p-2' },
    });
    const value = screen.getByRole('textbox', { name: 'Contrast' }).parentElement as HTMLElement;
    await held(within(value).getByRole('button', { name: 'Set' }));
    await held(screen.getByRole('button', { name: 'Run' }));
    await held(screen.getByRole('button', { name: 'Periphery focus: Near' }));
  });

  test('a raw item shows its label and Run, never its command, and sends the item alone', async () => {
    const t = await openPanel('p-2');
    expect(screen.getByText('House look')).toBeTruthy();
    await fireEvent.click(screen.getByRole('button', { name: 'Run' }));
    expect(sent(t)).toEqual([{ targets: ['1'], action: { panel: { item: 'i-8' } } }]);
    expect(document.body.textContent).not.toContain('LOPI2');
  });

  test('an item of a newer version is a line that says so, with nothing to press', async () => {
    const t = await openPanel('p-2');
    expect(screen.getByText('Newer thing')).toBeTruthy();
    expect(screen.getByText('Not available in this version')).toBeTruthy();
    expect(screen.queryByRole('button', { name: /Newer thing/ })).toBeNull();
    expect(document.body.textContent).not.toContain('ZZZ');
    expect(t.actPost).not.toHaveBeenCalled();
  });

  test('long names are cut on one line, with the whole text as the tooltip', async () => {
    const long = structuredClone(PANEL);
    const items = long.pages[0]?.cards[0]?.items ?? [];
    for (const item of items) item.label = `${item.label} for the balcony and the stage wing`;
    await openPanel('p-1', 'operator', long);

    const toggle = screen.getByText('QPD for the balcony and the stage wing');
    expect(toggle.getAttribute('title')).toBe('QPD for the balcony and the stage wing');
    // Its column is the stylesheet's `.l` (120 px, one line, ellipsis).
    expect(toggle.className).toContain('l');
    expect(toggle.classList.contains('wide')).toBe(false);

    const action = screen.getByRole('button', {
      name: 'Status screen for the balcony and the stage wing',
    });
    expect(action.getAttribute('title')).toBe('Status screen for the balcony and the stage wing');
  });

  test('an item of a newer version uses the whole line for its name', async () => {
    await openPanel('p-2');
    const name = screen.getByText('Newer thing');
    expect(name.getAttribute('title')).toBe('Newer thing');
    // `.wide` lifts the 120 px column.
    expect(name.classList.contains('wide')).toBe(true);
  });

  test('with nothing selected the items stay enabled, as the Control tab does, and send nothing', async () => {
    const t = await openPanel('p-1', 'operator', PANEL, []);
    for (const name of ['Set', 'QPD On', 'QPD Off', 'Status screen', 'Save', 'Memory 1']) {
      const b = screen.getByRole('button', { name }) as HTMLButtonElement;
      expect(b.disabled, name).toBe(false);
      await fireEvent.click(b);
    }
    expect(t.actPost).not.toHaveBeenCalled();
    expect(screen.queryByRole('alertdialog')).toBeNull();
    expect(t.control.toast).toBeNull();

    // The Control tab's own buttons do the same.
    await fireEvent.click(screen.getByRole('button', { name: 'Control' }));
    const standby = screen.getByRole('button', { name: 'Standby' }) as HTMLButtonElement;
    expect(standby.disabled).toBe(false);
    await fireEvent.click(standby);
    expect(t.actPost).not.toHaveBeenCalled();
    expect(t.control.toast).toBeNull();
  });

  test('the toast reads like the Control tab: the item and choice, then the counts', async () => {
    const t = await openPanel('p-1');
    // The result names the press as the app's event log does; the page words its own toast.
    t.actPost.mockResolvedValue({
      ...OK,
      label: 'Picture mode: Cinema',
      skipped: [{ id: '9', name: 'PJ-9' }],
      total: 2,
    });
    await fireEvent.click(screen.getByRole('button', { name: 'Set' }));
    await waitFor(() =>
      expect(t.control.toast?.text).toBe('Picture mode Cinema: 1/2 OK, 1 skipped'),
    );

    t.actPost.mockResolvedValue({ ...OK, label: 'QPD: On', ok: 21, total: 21 });
    await fireEvent.click(screen.getByRole('button', { name: 'QPD On' }));
    await waitFor(() => expect(t.control.toast?.text).toBe('QPD On: 21/21 OK'));
    expect(t.control.toast?.ok).toBe(true);
  });

  test('a failed or lens-locked send keeps the Control tab words', async () => {
    const t = await openPanel('p-1');
    t.actPost.mockResolvedValue({
      ...OK,
      label: 'QPD: Off',
      ok: 1,
      total: 3,
      failed: [{ id: '2', name: 'PJ-2' }],
      skipped: [{ id: '3', name: 'PJ-3' }],
    });
    await fireEvent.click(screen.getByRole('button', { name: 'QPD Off' }));
    await waitFor(() => expect(t.control.toast?.text).toBe('QPD Off: 1/3 OK, 1 failed, 1 skipped'));
    expect(t.control.toast?.ok).toBe(false);
  });
});

describe('the panel changed under the page', () => {
  test('a stale item or option (409) sends nothing more, says so, and fetches the panel again', async () => {
    const t = await openPanel('p-1');
    expect(t.panelGet).toHaveBeenCalledTimes(1);
    t.actPost.mockRejectedValue(new t.ApiError(409, { error: 'conflict' }));
    await fireEvent.click(screen.getByRole('button', { name: 'Status screen' }));

    await waitFor(() => expect(t.control.toast?.text).toBe('Not sent, the panel has changed'));
    expect(t.control.toast?.ok).toBe(false);
    await waitFor(() => expect(t.panelGet).toHaveBeenCalledTimes(2));
  });

  describe('a confirm dialog that is open when the panel is fetched again', () => {
    const askTwo = async (page: string, name: string) => {
      const t = await openPanel(page, 'operator', PANEL, ['1', '2']);
      t.confirmations.fromStream(policy({ customCommands: 'always', lensHome: 'always' }));
      await fireEvent.click(screen.getByRole('button', { name }));
      expect(screen.getByRole('alertdialog')).toBeTruthy();
      return t;
    };
    const fetchWith = async (t: Awaited<ReturnType<typeof open>>, edit: (p: Panel) => void) => {
      const next = structuredClone(PANEL);
      edit(next);
      t.panelGet.mockResolvedValue(next);
      await t.commandPanel.refresh();
      flushSync();
    };
    const allItems = (p: Panel) => p.pages.flatMap((pg) => pg.cards).flatMap((c) => c.items);

    test('closes, and says so, when its item is gone', async () => {
      const t = await askTwo('p-1', 'Status screen');
      await fetchWith(t, (p) => {
        for (const c of p.pages.flatMap((pg) => pg.cards)) {
          c.items = c.items.filter((i) => i.id !== 'i-3');
        }
      });
      expect(screen.queryByRole('alertdialog')).toBeNull();
      expect(t.control.pending).toBeNull();
      expect(t.control.toast).toEqual({ text: 'Not sent, the panel has changed', ok: false });
      expect(t.actPost).not.toHaveBeenCalled();
    });

    test('closes when the option it asks about is gone', async () => {
      const t = await askTwo('p-1', 'Memory 2');
      await fetchWith(t, (p) => {
        const item = allItems(p).find((i) => i.id === 'i-4') as PanelItem;
        item.options = item.options.filter((o) => o.id !== 'memory-2');
      });
      expect(screen.queryByRole('alertdialog')).toBeNull();
      expect(t.control.toast?.text).toBe('Not sent, the panel has changed');
    });

    test('closes when the item became one this version cannot send', async () => {
      const t = await askTwo('p-1', 'Status screen');
      await fetchWith(t, (p) => {
        (allItems(p).find((i) => i.id === 'i-3') as PanelItem).kind = 'unknown';
      });
      expect(screen.queryByRole('alertdialog')).toBeNull();
      expect(t.control.toast?.text).toBe('Not sent, the panel has changed');
    });

    test('stays open, with no toast, when the item and option are still there', async () => {
      const t = await askTwo('p-1', 'Memory 2');
      await fetchWith(t, (p) => {
        (allItems(p).find((i) => i.id === 'i-1') as PanelItem).label = 'Picture';
      });
      expect(screen.getByRole('alertdialog')).toBeTruthy();
      expect(t.control.toast).toBeNull();
      t.control.confirm();
      await waitFor(() => expect(t.actPost).toHaveBeenCalledTimes(1));
    });

    test('a dialog for a Control tab command is left alone', async () => {
      const t = await open('operator', PANEL, ['1', '2']);
      t.confirmations.fromStream(policy({ power: 'always' }));
      await fireEvent.click(screen.getByRole('button', { name: 'Standby' }));
      expect(screen.getByRole('alertdialog')).toBeTruthy();
      await fireEvent.click(screen.getByRole('button', { name: 'Panel' }));
      await waitFor(() => expect(t.commandPanel.data).not.toBeNull());
      await t.commandPanel.refresh();
      expect(screen.getByRole('alertdialog')).toBeTruthy();
      expect(t.control.toast).toBeNull();
    });
  });

  test('the panel event fetches it again for an operator', async () => {
    vi.stubGlobal('EventSource', FakeSource);
    const t = await openPanel('p-1');
    t.live.connect();
    const before = t.panelGet.mock.calls.length;

    t.panelGet.mockResolvedValue({
      ...PANEL,
      pages: PANEL.pages.map((p) => ({ ...p, name: `${p.name} 2` })),
    });
    FakeSource.last?.emit('panel', {});
    await waitFor(() => expect(t.panelGet.mock.calls.length).toBe(before + 1));
    expect(await screen.findByRole('option', { name: 'Show 2' })).toBeTruthy();
    t.live.disconnect();
  });

  test('a viewer ignores the panel event', async () => {
    vi.stubGlobal('EventSource', FakeSource);
    const t = await open('viewer');
    t.live.connect();
    FakeSource.last?.emit('panel', {});
    await Promise.resolve();
    expect(t.panelGet).not.toHaveBeenCalled();
    t.live.disconnect();
  });
});

describe('asking first', () => {
  const dialog = () => screen.getByRole('alertdialog');
  const question = () => dialog().querySelector('h4')?.textContent;

  test('the panel group follows the app: one projector goes, two ask, by default', async () => {
    const t = await openPanel('p-1');
    await fireEvent.click(screen.getByRole('button', { name: 'Set' }));
    expect(screen.queryByRole('alertdialog')).toBeNull();
    expect(t.actPost).toHaveBeenCalledTimes(1);

    cleanup();
    const two = await openPanel('p-1', 'operator', PANEL, ['1', '2']);
    await fireEvent.click(screen.getByRole('button', { name: 'Set' }));
    expect(question()).toBe('Picture mode: Cinema on 2 projectors?');
    expect(two.actPost).not.toHaveBeenCalled();
    expect(within(dialog()).getByRole('button', { name: 'Set' })).toBeTruthy();
    two.control.confirm();
    expect(two.actPost).toHaveBeenCalledTimes(1);
  });

  test('the app can set the group to never, or always', async () => {
    const t = await openPanel('p-1', 'operator', PANEL, ['1', '2']);
    t.confirmations.fromStream(policy({ customCommands: 'never' }));
    await fireEvent.click(screen.getByRole('button', { name: 'Status screen' }));
    expect(screen.queryByRole('alertdialog')).toBeNull();

    t.confirmations.fromStream(policy({ customCommands: 'always' }));
    await fireEvent.click(screen.getByRole('button', { name: 'Status screen' }));
    expect(question()).toBe('Status screen on 2 projectors?');
    // An action has no word of its own to confirm with.
    expect(within(dialog()).getByRole('button', { name: 'Send' })).toBeTruthy();
  });

  test('a raw item confirms with Run', async () => {
    const t = await openPanel('p-2', 'operator', PANEL, ['1', '2']);
    t.confirmations.fromStream(policy({ customCommands: 'always' }));
    await fireEvent.click(screen.getByRole('button', { name: 'Run' }));
    expect(within(dialog()).getByRole('button', { name: 'Run' })).toBeTruthy();
  });

  test('an item of a group of its own asks by that group', async () => {
    const t = await openPanel('p-1', 'operator', PANEL, ['1']);
    t.confirmations.fromStream(policy({ lensHome: 'always', customCommands: 'never' }));
    await fireEvent.click(screen.getByRole('button', { name: 'Memory 1' }));
    expect(question()).toBe('Lens memory load: Memory 1?');
    expect(screen.getByText('The lens will move.')).toBeTruthy();
    expect(within(dialog()).getByRole('button', { name: 'Load' })).toBeTruthy();
  });

  test('a dangerous item always asks, red, even for one projector and a group set to never', async () => {
    const t = await openPanel('p-1');
    t.confirmations.fromStream(policy({ customCommands: 'never', askWhenHidden: false }));
    await fireEvent.change(screen.getByRole('combobox', { name: 'Lens memory save' }), {
      target: { value: 'memory-10' },
    });
    await fireEvent.click(screen.getByRole('button', { name: 'Save' }));

    expect(question()).toBe('Lens memory save: Memory 10?');
    expect(t.actPost).not.toHaveBeenCalled();
    const confirm = within(dialog()).getByRole('button', { name: 'Save' });
    expect(confirm.className).toContain('danger');

    t.control.confirm();
    await waitFor(() => expect(t.actPost).toHaveBeenCalledTimes(1));
    expect(t.actPost.mock.calls[0]?.[0]).toEqual({
      targets: ['1'],
      action: act.panel('i-5', 'memory-10'),
    });
  });

  test('the wording names the item and the choice', () => {
    const item = (id: string) =>
      PANEL.pages
        .flatMap((p) => p.cards.flatMap((c) => c.items))
        .find((i) => i.id === id) as PanelItem;
    const ask = (id: string, option: string | undefined, n: number) =>
      panelConfirmationFor(item(id), option, n, [], ASK_EVERYTHING);
    expect(ask('i-1', 'cinema', 12)?.question).toBe('Picture mode: Cinema on 12 projectors?');
    expect(ask('i-1', 'cinema', 1)?.question).toBe('Picture mode: Cinema?');
    expect(ask('i-1', 'cinema', 1)?.confirmLabel).toBe('Set');
    expect(ask('i-2', 'on', 3)?.question).toBe('QPD: On on 3 projectors?');
    expect(ask('i-2', 'off', 1)?.confirmLabel).toBe('Off');
    expect(ask('i-3', undefined, 2)?.question).toBe('Status screen on 2 projectors?');
    expect(ask('i-8', undefined, 2)?.confirmLabel).toBe('Run');
    expect(ask('i-5', 'memory-9', 1)?.danger).toBe(true);
    expect(ask('i-1', 'cinema', 0)).toBeNull();
  });

  test("the panel group is the app's own choice, as sent in the config", () => {
    const item = PANEL.pages
      .flatMap((p) => p.cards.flatMap((c) => c.items))
      .find((i) => i.id === 'i-3') as PanelItem;
    expect(DEFAULTS.customCommands).toBe('twoOrMore');
    expect(panelConfirmationFor(item, undefined, 1, [], DEFAULTS)).toBeNull();
    expect(panelConfirmationFor(item, undefined, 2, [], DEFAULTS)).not.toBeNull();
    expect(
      panelConfirmationFor(item, undefined, 1, [], { ...DEFAULTS, customCommands: 'always' }),
    ).not.toBeNull();
  });
});

/** An item of the fixture panel, or of [panel]. */
const itemOf = (id: string, panel: Panel = PANEL) =>
  panel.pages
    .flatMap((p) => p.cards)
    .flatMap((c) => c.items)
    .find((i) => i.id === id) as PanelItem;

// The fixture's Levels card, on the page the app shows: Contrast (1 to 63, the
// app has 40), HDR HLG system gamma (1.00 to 1.62, no number) and Periphery
// focus (a step).
describe('a value item', () => {
  const field = (name = 'Contrast') => screen.getByRole('textbox', { name }) as HTMLInputElement;
  const button = (name: string) => screen.getByRole('button', { name }) as HTMLButtonElement;
  const minus = (name = 'Contrast') => button(`${name}: Decrease`);
  const plus = (name = 'Contrast') => button(`${name}: Increase`);
  const gamma = 'HDR HLG system gamma';
  /** The Set of the row whose field is [name]: a dropdown on the page has one too. */
  const set = (name = 'Contrast') =>
    within(field(name).parentElement as HTMLElement).getByRole('button', {
      name: 'Set',
    }) as HTMLButtonElement;
  const type = async (input: HTMLInputElement, value: string) => {
    input.focus();
    await fireEvent.input(input, { target: { value } });
  };

  test('starts on the app number; only Set sends it', async () => {
    const t = await openPanel();
    expect(field().value).toBe('40');
    await fireEvent.click(plus());
    await fireEvent.click(plus());
    await fireEvent.click(minus());
    expect(field().value).toBe('41');
    expect(t.actPost).not.toHaveBeenCalled();

    t.actPost.mockResolvedValue({ ...OK, label: 'Contrast: 41', ok: 1, total: 1 });
    await fireEvent.click(set());
    expect(t.actPost.mock.calls.map((c) => c[0])).toEqual([
      { targets: ['1'], action: { panel: { item: 'i-10', value: 41 } } },
    ]);
    await waitFor(() => expect(t.control.toast?.text).toBe('Contrast 41: 1/1 OK'));
  });

  test('without a number: the range as placeholder, Set off, - or + gives the start', async () => {
    await openPanel();
    for (const press of [plus, minus]) {
      commandPanel.reset();
      await commandPanel.refresh();
      flushSync();
      expect(field(gamma).value).toBe('');
      expect(field(gamma).placeholder).toBe('1.00 to 1.62');
      expect(set(gamma).disabled).toBe(true);
      await fireEvent.click(press(gamma));
      expect(field(gamma).value).toBe('1.20');
      expect(set(gamma).disabled).toBe(false);
    }
  });

  test('a step of hundredths stays exact and stops at the limit', async () => {
    const t = await openPanel();
    await type(field(gamma), '1.02');
    await fireEvent.click(minus(gamma));
    expect(field(gamma).value).toBe('1.01');
    await fireEvent.click(minus(gamma));
    expect(field(gamma).value).toBe('1.00');
    expect(minus(gamma).disabled).toBe(true);
    await fireEvent.click(set(gamma));
    expect(t.actPost.mock.calls[0]?.[0].action).toEqual(act.panel('i-11', { value: 1 }));
  });

  test('takes digits, a comma for a point, and holds the number to the range', async () => {
    const t = await openPanel();
    // Contrast has no minus sign and no decimals.
    for (const refused of ['4a', '-1', '4.5', '400']) {
      await type(field(), refused);
      expect(field().value, refused).toBe('40');
    }
    await type(field(gamma), '1,5');
    await fireEvent.blur(field(gamma));
    expect(field(gamma).value).toBe('1.50');

    await type(field(), '99');
    await fireEvent.click(set());
    expect(field().value).toBe('63');
    expect(t.actPost.mock.calls[0]?.[0].action).toEqual(act.panel('i-10', { value: 63 }));
  });

  test('text that is no number brings the last one back; without one it stays empty', async () => {
    await openPanel();
    await type(field(), '');
    expect(set().disabled).toBe(true);
    await fireEvent.blur(field());
    expect(field().value).toBe('40');

    await type(field(gamma), '1.');
    await type(field(gamma), '');
    await fireEvent.blur(field(gamma));
    expect(field(gamma).value).toBe('');
  });

  test('Up and Down step, Enter keeps and sends nothing', async () => {
    const t = await openPanel();
    field().focus();
    // Handled here: the arrows must not reach the page's lens keys.
    expect(await fireEvent.keyDown(field(), { key: 'ArrowUp' })).toBe(false);
    await fireEvent.keyDown(field(), { key: 'ArrowUp', repeat: true });
    await fireEvent.keyDown(field(), { key: 'ArrowDown' });
    expect(field().value).toBe('41');
    await type(field(), '12');
    await fireEvent.keyDown(field(), { key: 'Enter' });
    await fireEvent.keyDown(field(), { key: 'Escape' });
    expect(field().value).toBe('12');
    expect(t.actPost).not.toHaveBeenCalled();
  });

  test('Escape brings back the number the edit started with and leaves the field only', async () => {
    const t = await openPanel();
    field().focus();
    await fireEvent.keyDown(field(), { key: 'ArrowUp' });
    await fireEvent.input(field(), { target: { value: '7' } });
    // The sheet or drawer around the panel closes on an Escape that reaches the window.
    const around = vi.fn();
    window.addEventListener('keydown', around);
    expect(await fireEvent.keyDown(field(), { key: 'Escape' })).toBe(false);
    window.removeEventListener('keydown', around);
    expect(around).not.toHaveBeenCalled();
    expect(field().value).toBe('40');
    expect(document.activeElement).not.toBe(field());
    // The tab follows the app again.
    const next = structuredClone(PANEL);
    (itemOf('i-10', next).range as { value: number }).value = 50;
    t.panelGet.mockResolvedValue(next);
    await t.commandPanel.refresh();
    flushSync();
    expect(field().value).toBe('50');
  });

  test('a held - or + repeats after 400 ms until it is let go, and sends nothing', async () => {
    const t = await openPanel();
    vi.useFakeTimers();
    try {
      await fireEvent.pointerDown(plus(), { button: 0 });
      expect(field().value).toBe('41');
      await vi.advanceTimersByTimeAsync(399);
      expect(field().value).toBe('41');
      await vi.advanceTimersByTimeAsync(151);
      expect(field().value).toBe('44');
      await fireEvent.pointerUp(plus(), { button: 0 });
      // The click that follows a press of the pointer adds nothing.
      await fireEvent.click(plus(), { detail: 1 });
      await vi.advanceTimersByTimeAsync(1000);
      expect(field().value).toBe('44');

      await fireEvent.pointerDown(plus(), { button: 0 });
      await vi.advanceTimersByTimeAsync(5000);
      expect(field().value).toBe('63');
      expect(plus().disabled).toBe(true);
    } finally {
      vi.useRealTimers();
    }
    expect(t.actPost).not.toHaveBeenCalled();
  });

  test('Escape ends a held step and leaves the number of the start', async () => {
    await openPanel();
    field().focus();
    vi.useFakeTimers();
    try {
      await fireEvent.pointerDown(plus(), { button: 0 });
      await vi.advanceTimersByTimeAsync(600);
      await fireEvent.keyDown(field(), { key: 'Escape' });
      await vi.advanceTimersByTimeAsync(500);
      expect(field().value).toBe('40');
    } finally {
      vi.useRealTimers();
    }
  });

  /** The app's Contrast number changes and the page fetches the panel again. */
  const appNumber = async (t: Awaited<ReturnType<typeof open>>, value: number) => {
    const next = structuredClone(PANEL);
    (itemOf('i-10', next).range as { value: number }).value = value;
    t.panelGet.mockResolvedValue(next);
    await t.commandPanel.refresh();
    flushSync();
  };

  test('a new app number never replaces text being typed, which Set sends', async () => {
    const t = await openPanel();
    await type(field(), '12');
    await appNumber(t, 41);
    expect(field().value).toBe('12');
    await fireEvent.click(set());
    expect(t.actPost.mock.calls[0]?.[0].action).toEqual(act.panel('i-10', { value: 12 }));
  });

  test('a new app number that came while typing is what Escape brings back', async () => {
    const t = await openPanel();
    await type(field(), '12');
    await appNumber(t, 41);
    await fireEvent.keyDown(field(), { key: 'Escape' });
    expect(field().value).toBe('41');
  });

  test('with nothing typed a focused field follows the app number', async () => {
    const t = await openPanel();
    field().focus();
    await appNumber(t, 41);
    expect(field().value).toBe('41');
    await fireEvent.blur(field());
    await appNumber(t, 42);
    expect(field().value).toBe('42');
  });

  const selected = () => [field().selectionStart, field().selectionEnd];

  test('a new app number in a focused field is selected, so typing replaces it', async () => {
    const t = await openPanel();
    field().focus();
    await appNumber(t, 41);
    expect(field().value).toBe('41');
    expect(selected()).toEqual([0, 2]);
  });

  test('a new app number leaves the caret in typed text and in a field without focus', async () => {
    const t = await openPanel();
    await type(field(), '12');
    field().setSelectionRange(1, 1);
    await appNumber(t, 41);
    expect(selected()).toEqual([1, 1]);

    await fireEvent.keyDown(field(), { key: 'Escape' });
    expect(document.activeElement).not.toBe(field());
    await appNumber(t, 42);
    expect(field().value).toBe('42');
    expect(selected()).toEqual([2, 2]);
  });

  /** A press of a button that has the keyboard focus: a click with no click count. */
  const pressFocused = async (b: HTMLButtonElement) => {
    b.focus();
    await fireEvent.click(b, { detail: 0 });
    flushSync();
  };

  test('a focused - or + that reaches its limit hands the focus to the field', async () => {
    const t = await openPanel();
    for (const [from, press, limit] of [
      ['62', plus, '63'],
      ['2', minus, '1'],
    ] as const) {
      await type(field(), from);
      field().blur();
      await pressFocused(press());
      expect(press().disabled).toBe(true);
      expect(document.activeElement).toBe(field());
      expect(field().value).toBe(limit);
      expect(selected()).toEqual([0, limit.length]);

      // What the field then gets of the same or a further press.
      for (const init of [{ key: 'Enter', repeat: true }, { key: 'Enter' }, { key: ' ' }]) {
        expect(await fireEvent.keyDown(field(), init), init.key).toBe(false);
      }
      expect(field().value).toBe(limit);
    }
    expect(t.actPost).not.toHaveBeenCalled();
  });

  test('the repeats of a held Enter leave what Escape brings back', async () => {
    await openPanel();
    field().focus();
    await fireEvent.keyDown(field(), { key: 'ArrowUp' });
    await fireEvent.keyDown(field(), { key: 'Enter', repeat: true });
    await fireEvent.keyDown(field(), { key: 'Escape' });
    expect(field().value).toBe('40');
  });

  test('a press that was not on a focused button leaves the focus alone', async () => {
    await openPanel();
    await type(field(), '62');
    field().blur();
    // A mouse or a finger: the focus would open a phone's keyboard.
    window.addEventListener('pointerdown', onPagePointerdown, { capture: true, once: true });
    plus().focus();
    await fireEvent.pointerDown(plus(), { button: 0 });
    await fireEvent.pointerUp(plus(), { button: 0 });
    await fireEvent.click(plus(), { detail: 1 });
    flushSync();
    expect(plus().disabled).toBe(true);
    expect(document.activeElement).not.toBe(field());

    // A click that was not made from the button's own focus.
    await type(field(), '62');
    field().blur();
    await fireEvent.click(plus(), { detail: 0 });
    flushSync();
    expect(field().value).toBe('63');
    expect(document.activeElement).not.toBe(field());
  });

  test('a number typed and not taken is not kept once signed out', async () => {
    await openPanel();
    await type(field(), '55');
    vi.spyOn(api, 'logout').mockResolvedValue(undefined as never);
    await session.logout();
    // The signed-out page takes the rows down.
    cleanup();
    expect(commandPanel.ownNumber(itemOf('i-10'))).toBeNull();
  });

  test('a window that loses focus ends a held step', async () => {
    await openPanel();
    vi.useFakeTimers();
    try {
      await fireEvent.pointerDown(plus(), { button: 0 });
      await fireEvent.blur(window);
      await vi.advanceTimersByTimeAsync(2000);
      expect(field().value).toBe('41');
    } finally {
      vi.useRealTimers();
    }
  });

  test('the number is this tab own: it outlives a page change and a new app number', async () => {
    const t = await openPanel();
    await fireEvent.click(plus());
    // Typed and not taken yet when the page changes under the field.
    await type(field(gamma), '1.3');
    const pageSelect = screen.getByRole('combobox', { name: 'Page' });
    await fireEvent.change(pageSelect, { target: { value: 'p-1' } });
    expect(screen.queryByRole('textbox', { name: 'Contrast' })).toBeNull();
    await fireEvent.change(pageSelect, { target: { value: 'p-2' } });
    expect(field().value).toBe('41');
    expect(field(gamma).value).toBe('1.30');

    const next = structuredClone(PANEL);
    (itemOf('i-10', next).range as { value: number }).value = 5;
    t.panelGet.mockResolvedValue(next);
    await t.commandPanel.refresh();
    flushSync();
    expect(field().value).toBe('41');
    expect(t.actPost).not.toHaveBeenCalled();

    // Signing out forgets it.
    commandPanel.reset();
    await commandPanel.refresh();
    flushSync();
    expect(field().value).toBe('5');
  });

  test('a tab that only looked goes on following the app', async () => {
    const t = await openPanel();
    field().focus();
    await fireEvent.blur(field());
    const next = structuredClone(PANEL);
    (itemOf('i-10', next).range as { value: number }).value = 5;
    t.panelGet.mockResolvedValue(next);
    await t.commandPanel.refresh();
    flushSync();
    expect(field().value).toBe('5');
  });

  test('a panel fetched again leaves a number being typed alone', async () => {
    const t = await openPanel();
    await type(field(), '12');
    await t.commandPanel.refresh();
    flushSync();
    expect(field().value).toBe('12');
    await fireEvent.blur(field());
    expect(field().value).toBe('12');
  });

  test('asks with the number, on Set', async () => {
    const t = await openPanel(undefined, 'operator', PANEL, ['1', '2']);
    await fireEvent.click(set());
    const dialog = screen.getByRole('alertdialog');
    expect(dialog.querySelector('h4')?.textContent).toBe('Contrast: 40 on 2 projectors?');
    expect(within(dialog).getByRole('button', { name: 'Set' })).toBeTruthy();
    expect(t.actPost).not.toHaveBeenCalled();
  });

  test('a find result sends too, and Escape there is the field first', async () => {
    const t = await openPanel('p-1');
    await fireEvent.click(screen.getByRole('button', { name: 'Search panel' }));
    await fireEvent.input(screen.getByRole('textbox', { name: 'Search all pages' }), {
      target: { value: 'contrast' },
    });
    field().focus();
    await fireEvent.keyDown(field(), { key: 'Escape' });
    expect(screen.getByRole('button', { name: 'Close search' })).toBeTruthy();
    expect(field().value).toBe('40');
    await fireEvent.click(set());
    expect(t.actPost.mock.calls[0]?.[0].action).toEqual(act.panel('i-10', { value: 40 }));
  });
});

describe('a step item', () => {
  const near = () => screen.getByRole('button', { name: 'Periphery focus: Near' });
  const far = () => screen.getByRole('button', { name: 'Periphery focus: Far' });
  const actions = (t: Awaited<ReturnType<typeof open>>) =>
    t.actPost.mock.calls.map((c) => c[0].action);

  test('two icon buttons without words, each naming its direction', async () => {
    await openPanel();
    expect([near(), far()].map((b) => b.textContent?.trim())).toEqual(['', '']);
    expect([near(), far()].map((b) => b.getAttribute('title'))).toEqual(['Near', 'Far']);
    expect([near(), far()].map((b) => b.querySelector('svg')?.getAttribute('width'))).toEqual([
      '18',
      '18',
    ]);
  });

  test('one press is one command, and a held key does not repeat it', async () => {
    const t = await openPanel();
    await fireEvent.click(near());
    await fireEvent.click(far());
    expect(actions(t)).toEqual([
      { panel: { item: 'i-12', step: '-' } },
      { panel: { item: 'i-12', step: '+' } },
    ]);
    // A browser clicks again for every repeat of Enter unless the key is cancelled.
    expect(await fireEvent.keyDown(near(), { key: 'Enter' })).toBe(true);
    expect(await fireEvent.keyDown(near(), { key: 'Enter', repeat: true })).toBe(false);
  });

  /** The answer of a press handled, whatever it then says. */
  const answered = () => new Promise((done) => setTimeout(done));

  test('a step that went well says nothing; a press dropped everywhere neither', async () => {
    const t = await openPanel();
    t.actPost.mockResolvedValue({ ...OK, label: 'Periphery focus: Near', ok: 12, total: 12 });
    await fireEvent.click(near());
    await answered();
    expect(t.control.toast).toBeNull();

    t.actPost.mockResolvedValue({ ...OK, label: 'Periphery focus: Far', ok: 0, total: 0 });
    await fireEvent.click(far());
    await answered();
    expect(t.control.toast).toBeNull();
    expect(t.actPost).toHaveBeenCalledTimes(2);
  });

  const ref = (id: string) => ({ id, name: `PJ-${id}` });
  const problems = [
    {
      name: 'a failed send',
      result: { ok: 0, total: 1, failed: [ref('1')] },
      text: 'Periphery focus Near: 0/1 OK, 1 failed',
    },
    {
      name: 'a partly failed send',
      result: { ok: 1, total: 2, failed: [ref('2')] },
      text: 'Periphery focus Near: 1/2 OK, 1 failed',
    },
    {
      name: 'an offline projector',
      result: { ok: 1, total: 2, skipped: [ref('2')] },
      text: 'Periphery focus Near: 1/2 OK, 1 skipped',
    },
    {
      name: 'a locked lens',
      result: { ok: 1, total: 2, skipped: [ref('1')], lensLocked: ['1'] },
      text: 'Periphery focus Near: 1/2 OK, 1 lens locked',
    },
  ];

  for (const p of problems) {
    test(`${p.name} of a step is still said`, async () => {
      const t = await openPanel();
      t.actPost.mockResolvedValue({ ...OK, label: 'Periphery focus: Near', ...p.result });
      await fireEvent.click(near());
      await answered();
      expect(t.control.toast).toEqual({ text: p.text, ok: false });
    });
  }

  for (const [status, text] of [
    [403, 'Not sent, control is locked'],
    [409, 'Not sent, the panel has changed'],
  ] as const) {
    test(`a step the server refuses with ${status} is still said`, async () => {
      const t = await openPanel();
      t.actPost.mockRejectedValue(new t.ApiError(status, { error: 'conflict' }));
      await fireEvent.click(near());
      await answered();
      expect(t.control.toast).toEqual({ text, ok: false });
    });
  }

  test('a lens step item asks by the lens group, once for a set of targets', async () => {
    const t = await openPanel(undefined, 'operator', PANEL, ['1', '2']);
    t.confirmations.fromStream(policy({ lensSteps: 'always' }));
    await fireEvent.click(near());
    const dialog = screen.getByRole('alertdialog');
    expect(dialog.querySelector('h4')?.textContent).toBe('Periphery focus: Near on 2 projectors?');
    expect(within(dialog).getByText('The lens will move.')).toBeTruthy();
    expect(within(dialog).getByRole('button', { name: 'Near' })).toBeTruthy();
    t.control.confirm();
    flushSync();

    await fireEvent.click(far());
    expect(screen.queryByRole('alertdialog')).toBeNull();
    expect(actions(t)).toEqual([
      act.panel('i-12', { step: '-' }),
      act.panel('i-12', { step: '+' }),
    ]);

    selection.set(new Set(['1']));
    await fireEvent.click(far());
    expect(screen.getByRole('alertdialog')).toBeTruthy();
  });
});

describe('when a choice is drawn as buttons', () => {
  const choice = (show: 'buttons' | 'dropdown', count: number): PanelItem =>
    ({
      id: 'i',
      kind: 'choice',
      label: 'Choice',
      show,
      options: Array.from({ length: count }, (_, i) => ({ id: `o${i}`, label: `Option ${i}` })),
    }) as unknown as PanelItem;

  test('up to ten options, only when stored as buttons', () => {
    expect(MAX_BUTTONS).toBe(10);
    expect(showsAsButtons(choice('buttons', 1))).toBe(true);
    expect(showsAsButtons(choice('buttons', 10))).toBe(true);
    expect(showsAsButtons(choice('dropdown', 4))).toBe(false);
  });

  test('more than ten options are a dropdown', () => {
    expect(showsAsButtons(choice('buttons', 11))).toBe(false);
  });

  test('no option is dropped', () => {
    expect(buttonOptions(choice('buttons', 11))).toHaveLength(11);
  });
});

describe('the buttons row rule', () => {
  /** A fit rule where a label of [chars] characters or fewer fits when [perRow] share the row. */
  const fitsBy =
    (charsPerRow: Record<number, number>) =>
    (label: string, perRow: number): boolean =>
      label.length <= (charsPerRow[perRow] ?? 0);
  const always = () => true;
  const never = () => false;

  test('three labels that fit share one row', () => {
    expect(buttonsPerRow(['Off', 'Low', 'High'], always)).toBe(3);
  });

  test('four or more labels that fit take four a row', () => {
    const labels = Array.from({ length: 7 }, (_, i) => `Mode ${i + 1}`);
    expect(buttonsPerRow(labels, always)).toBe(4);
  });

  test('Back color steps down to two when Default logo does not fit', () => {
    const fits = fitsBy({ 4: 5, 3: 9, 2: 20 });
    expect(buttonsPerRow(['Blue', 'Black', 'Default logo'], fits)).toBe(2);
  });

  test('it steps down one at a time and stops at the first that fits', () => {
    const fits = fitsBy({ 4: 4, 3: 9, 2: 20 });
    expect(buttonsPerRow(['Dynamic', 'Natural', 'Standard', 'Cinema', 'Graphic'], fits)).toBe(3);
  });

  test('a label that does not fit two a row gives every button its own row', () => {
    const fits = fitsBy({ 2: 10, 1: 30 });
    expect(buttonsPerRow(['Short', 'A much longer label'], fits)).toBe(1);
    expect(buttonsPerRow(['Short', 'Tiny'], fits)).toBe(2);
    expect(buttonsPerRow(['A long label', 'Another one'], never)).toBe(1);
    expect(buttonsPerRow(['Only'], never)).toBe(1);
  });

  test('ten one or two character labels take five a row, fewer share what they have', () => {
    const memories = Array.from({ length: 10 }, (_, i) => buttonLabel(`Memory ${i + 1}`));
    expect(memories).toEqual(['1', '2', '3', '4', '5', '6', '7', '8', '9', '10']);
    expect(buttonsPerRow(memories, always)).toBe(5);
    expect(buttonsPerRow(['1', '2', '3'], always)).toBe(3);
    expect(buttonsPerRow(['1', '2', '3', '4', '100'], always)).toBe(4);
  });

  describe('as the page draws them', () => {
    /**
     * Every label is [char] px a character in a 294 px block, as a stand-in for a measured font,
     * drawn with [spacing] between the characters.
     */
    const measured = (char = 7, spacing = 'normal') => {
      beforeRender = () => {
        vi.stubGlobal(
          'ResizeObserver',
          class {
            constructor(private cb: () => void) {}
            observe() {
              this.cb();
            }
            unobserve() {}
            disconnect() {}
          },
        );
        vi.spyOn(HTMLElement.prototype, 'clientWidth', 'get').mockReturnValue(294);
        vi.spyOn(HTMLCanvasElement.prototype, 'getContext').mockReturnValue({
          font: '',
          measureText: (t: string) => ({ width: t.length * char }),
        } as unknown as CanvasRenderingContext2D);
        const real = window.getComputedStyle.bind(window);
        vi.spyOn(window, 'getComputedStyle').mockImplementation((el, pseudo) => {
          const style = real(el, pseudo);
          if (el.matches('.ob')) style.letterSpacing = spacing;
          return style;
        });
      };
    };
    const withButtons = (labels: string[]): Panel => {
      const p = structuredClone(PANEL);
      const load = p.pages[0]?.cards[1]?.items[0] as PanelItem;
      load.options = labels.map((l, i) => ({ id: `o-${i}`, label: l, notOn: [] }));
      return p;
    };
    const cols = () =>
      (
        screen
          .getByRole('group', { name: 'Lens memory load' })
          .querySelector('.grid') as HTMLElement
      ).style.getPropertyValue('--cols');

    test('before the block has a width, the labels alone decide', async () => {
      await openPanel('p-1');
      expect(cols()).toBe('2');
      cleanup();
      await openPanel('p-1', 'operator', withButtons(['Off', 'Low', 'High']));
      expect(cols()).toBe('3');
    });

    test('Back color, measured, goes two a row when Default logo does not fit three', async () => {
      measured();
      await openPanel('p-1', 'operator', withButtons(['Blue', 'Black', 'Default logo']));
      expect(cols()).toBe('2');
    });

    test('short words that fit three share one row', async () => {
      measured();
      await openPanel('p-1', 'operator', withButtons(['Blue', 'Black', 'Green']));
      expect(cols()).toBe('3');
    });

    test('the ten lens memories are two rows of five', async () => {
      measured();
      const memories = Array.from({ length: 10 }, (_, i) => `Memory ${i + 1}`);
      await openPanel('p-1', 'operator', withButtons(memories));
      expect(cols()).toBe('5');
    });

    test('a label that does not fit steps the row down, one at a time', async () => {
      measured();
      // 4 labels of 7 characters: 4 a row needs (294 - 24) / 4 = 67 px, a label takes 49 + 26 = 75.
      await openPanel('p-1', 'operator', withButtons(['Dynamic', 'Natural', 'Cinema', 'Graphic']));
      expect(cols()).toBe('3');
    });

    test.each([
      // 3 a row gives (294 - 16) / 3 = 92.67 px. 10 characters take 66 + 26 = 92.
      ['fits to the last pixel', 6.6, 'normal', '3'],
      // 68 + 24 would fit, but the button has a border of 1 px on each side too.
      ['lacks the room of the border', 6.8, 'normal', '2'],
      // And 0.14 px more for each character make it 93.4.
      ['lacks the space between its characters', 6.6, '0.14px', '2'],
    ])('a label that %s', async (_, char, spacing, perRow) => {
      measured(char, spacing);
      await openPanel('p-1', 'operator', withButtons(['Blue', 'Black', 'Front/Desk']));
      expect(cols()).toBe(perRow);
    });

    test('a label that does not fit two a row puts every button on its own row', async () => {
      measured();
      // 2 a row gives (294 - 8) / 2 = 143 px; 20 characters take 140 + 26.
      await openPanel('p-1', 'operator', withButtons(['Short', 'Twenty characters ok']));
      expect(cols()).toBe('1');
    });
  });

  test('item counts read like the page list', () => {
    expect(itemsText(1)).toBe('1 item');
    expect(itemsText(11)).toBe('11 items');
  });

  test('a lens memory reads as its number on a button, and nothing else is shortened', () => {
    expect(buttonLabel('Memory 3')).toBe('3');
    expect(buttonLabel('Memory 10')).toBe('10');
    expect(buttonLabel('Memory')).toBe('Memory');
    expect(buttonLabel('Memory 3 left')).toBe('Memory 3 left');
    expect(buttonLabel('Standard')).toBe('Standard');
    expect(buttonLabel('1.0 s')).toBe('1.0 s');
  });
});

describe('how a press is named in the toast', () => {
  const find = (id: string) =>
    PANEL.pages
      .flatMap((p) => p.cards)
      .flatMap((c) => c.items)
      .find((i) => i.id === id) as PanelItem;

  test('the item and what was chosen, with a space between', () => {
    expect(panelToastLabel(find('i-1'), 'cinema')).toBe('Picture mode Cinema');
    expect(panelToastLabel(find('i-2'), 'on')).toBe('QPD On');
    expect(panelToastLabel(find('i-2'), 'off')).toBe('QPD Off');
    expect(panelToastLabel(find('i-4'), 'memory-2')).toBe('Lens memory load Memory 2');
  });

  test('an action or a raw item is its label alone', () => {
    expect(panelToastLabel(find('i-3'), undefined)).toBe('Status screen');
    expect(panelToastLabel(find('i-8'), undefined)).toBe('House look');
  });

  test('a value with its number, a step with the word of its direction', () => {
    expect(panelToastLabel(find('i-10'), { value: 40 })).toBe('Contrast 40');
    expect(panelToastLabel(find('i-11'), { value: 1.2 })).toBe('HDR HLG system gamma 1.20');
    expect(panelToastLabel(find('i-12'), { step: '-' })).toBe('Periphery focus Near');
    expect(panelToastLabel(find('i-12'), { step: '+' })).toBe('Periphery focus Far');
  });
});

describe('does a press still mean something on this panel', () => {
  const find = (id: string) =>
    PANEL.pages
      .flatMap((p) => p.cards)
      .flatMap((c) => c.items)
      .find((i) => i.id === id) as PanelItem;

  test('a choice needs its option, a toggle its word, the rest nothing', () => {
    expect(panelPressValid(PANEL, 'i-1', 'cinema')).toBe(true);
    expect(panelPressValid(PANEL, 'i-1', 'gone')).toBe(false);
    expect(panelPressValid(PANEL, 'i-2', 'on')).toBe(true);
    expect(panelPressValid(PANEL, 'i-2', 'off')).toBe(true);
    expect(panelPressValid(PANEL, 'i-2', undefined)).toBe(false);
    expect(panelPressValid(PANEL, 'i-3', undefined)).toBe(true);
    expect(panelPressValid(PANEL, 'i-8', undefined)).toBe(true);
  });

  test('a value needs a number of its range, a step a direction', () => {
    expect(panelPressValid(PANEL, 'i-10', { value: 63 })).toBe(true);
    expect(panelPressValid(PANEL, 'i-10', { value: 64 })).toBe(false);
    expect(panelPressValid(PANEL, 'i-10', { value: 1.5 })).toBe(false);
    expect(panelPressValid(PANEL, 'i-11', { value: 1.01 })).toBe(true);
    expect(panelPressValid(PANEL, 'i-12', { step: '+' })).toBe(true);
  });

  test('an item whose kind changed does not', () => {
    // Each press against an item of another kind.
    expect(panelPressValid(PANEL, 'i-10', 'cinema')).toBe(false);
    expect(panelPressValid(PANEL, 'i-10', undefined)).toBe(false);
    expect(panelPressValid(PANEL, 'i-12', undefined)).toBe(false);
    expect(panelPressValid(PANEL, 'i-12', { value: 1 })).toBe(false);
    expect(panelPressValid(PANEL, 'i-1', { value: 1 })).toBe(false);
    expect(panelPressValid(PANEL, 'i-2', { step: '+' })).toBe(false);
    expect(panelPressValid(PANEL, 'i-3', { step: '+' })).toBe(false);
    expect(panelPressValid(PANEL, 'i-8', { value: 1 })).toBe(false);
  });

  test('an item that is gone, or is one this version cannot send, does not', () => {
    expect(find('i-9').kind).toBe('unknown');
    expect(panelPressValid(PANEL, 'i-9', undefined)).toBe(false);
    expect(panelPressValid(PANEL, 'i-404', undefined)).toBe(false);
  });
});

// The sizes (40 px track, 14 px tabs at 500 and 600, 18 px chevron, 12.5 px
// captions over a 6 px gap) are the stylesheet's and are measured in a
// browser: jsdom does not load a component's styles.
describe('the page field and the item captions', () => {
  test('the page field draws its chevron at 18 px', async () => {
    await openPanel('p-1');
    const pill = document.querySelector('.pill') as HTMLElement;
    expect(pill.querySelector('svg')?.getAttribute('width')).toBe('18');
  });

  test('the switch marks the tab in use', async () => {
    await open();
    const track = screen.getByRole('group', { name: 'Control view' });
    const [control, panel] = within(track).getAllByRole('button');
    expect(control?.getAttribute('aria-pressed')).toBe('true');
    expect(panel?.getAttribute('aria-pressed')).toBe('false');
    await fireEvent.click(panel as HTMLElement);
    expect(control?.getAttribute('aria-pressed')).toBe('false');
    expect(panel?.getAttribute('aria-pressed')).toBe('true');
  });
});

describe('the soft fades at the list edges', () => {
  const sizes = (scrollHeight: number, clientHeight: number) => {
    vi.spyOn(HTMLElement.prototype, 'scrollHeight', 'get').mockReturnValue(scrollHeight);
    vi.spyOn(HTMLElement.prototype, 'clientHeight', 'get').mockReturnValue(clientHeight);
  };

  test('a list that fits has none', async () => {
    await openPanel('p-1');
    expect(document.querySelector('.fade')).toBeNull();
  });

  test('a long list shows the bottom one, then both once scrolled, then only the top', async () => {
    const t = await open();
    sizes(900, 400);
    await fireEvent.click(screen.getByRole('button', { name: 'Panel' }));
    await waitFor(() => expect(t.commandPanel.data).not.toBeNull());
    await waitFor(() => expect(document.querySelector('.fade-bottom')).not.toBeNull());
    expect(document.querySelector('.fade-top')).toBeNull();

    const list = document.querySelector('.pv .scroll') as HTMLElement;
    list.scrollTop = 120;
    await fireEvent.scroll(list);
    expect(document.querySelector('.fade-top')).not.toBeNull();
    expect(document.querySelector('.fade-bottom')).not.toBeNull();

    list.scrollTop = 500;
    await fireEvent.scroll(list);
    expect(document.querySelector('.fade-top')).not.toBeNull();
    expect(document.querySelector('.fade-bottom')).toBeNull();
  });
});
