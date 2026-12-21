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
import { buttonColumns, itemsText } from '../src/lib/logic/panel';
import { panelIconPath, PANEL_ICON_PATHS } from '../src/lib/logic/panelIconPaths';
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
  session.role = role;
  live.projectors = [pj('1'), pj('2'), pj('3')];
  selection.set(new Set(selected));
  confirmations.fromStream(policy());
  commandPanel.reset();
  commandPanel.restore();
  // A new spy each time: one test may open the page twice.
  vi.restoreAllMocks();
  const panelGet = vi.spyOn(api, 'panel').mockResolvedValue(structuredClone(panel));
  const actPost = vi.spyOn(api, 'act').mockResolvedValue(OK);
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
      pages: [{ id: 'p-1', name: 'Show', cards: [] }],
    };
    await openPanel(undefined, 'operator', empty);
    expect(screen.getByText('Your panel is empty')).toBeTruthy();
    expect(screen.getByText('Set it up in the Projector Grid app.')).toBeTruthy();
    expect(screen.queryByRole('button', { name: 'Run' })).toBeNull();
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
    ).toEqual(['Show 6 items', 'Setup 3 items']);
    await fireEvent.click(within(list).getByRole('button', { name: /Show/ }));
    expect(screen.queryByRole('listbox')).toBeNull();
    expect(screen.getByText('Picture')).toBeTruthy();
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
    const keys = `image light shutter blend geometry palette lens input tune star desktop
      visibility_off code settings power brightness contrast color text language audio mute video
      movie slideshow aspect crop zoom focus grid flip rotate sync link timer schedule lock build
      bolt eco view_3d pip cable cast sensors sun theater home`.split(/\s+/);
    expect(keys).toHaveLength(48);
    for (const key of keys) expect(PANEL_ICON_PATHS[key], key).toMatch(/^[Mm]/);
    expect(panelIconPath('no-such-icon')).toBe(PANEL_ICON_PATHS.tune);
    expect(panelIconPath('constructor')).toBe(PANEL_ICON_PATHS.tune);

    await openPanel();
    const unknown = document.querySelector('svg[data-icon="no-such-icon"] path');
    expect(unknown?.getAttribute('d')).toBe(PANEL_ICON_PATHS.tune);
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
    expect(buttons.map((b) => b.textContent)).toEqual(['Memory 1', 'Memory 2']);
    await fireEvent.click(screen.getByRole('button', { name: 'Memory 2' }));
    expect(sent(t)).toEqual([{ targets: ['1'], action: act.panel('i-4', 'memory-2') }]);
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

  test('with nothing selected every item waits and nothing is sent', async () => {
    const t = await openPanel('p-1', 'operator', PANEL, []);
    for (const name of ['Set', 'QPD On', 'QPD Off', 'Status screen']) {
      expect((screen.getByRole('button', { name }) as HTMLButtonElement).disabled, name).toBe(true);
    }
    await fireEvent.click(screen.getByRole('button', { name: 'Status screen' }));
    expect(t.actPost).not.toHaveBeenCalled();
  });

  test('the toast reads like the others, without a second colon', async () => {
    const t = await openPanel('p-1');
    t.actPost.mockResolvedValue({ ...OK, skipped: [{ id: '9', name: 'PJ-9' }], total: 2 });
    await fireEvent.click(screen.getByRole('button', { name: 'Set' }));
    await waitFor(() =>
      expect(t.control.toast?.text).toBe('Picture mode: Cinema - 1/2 OK, 1 skipped'),
    );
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

describe('the buttons row rule', () => {
  const labels = (n: number, text: (i: number) => string) =>
    Array.from({ length: n }, (_, i) => text(i + 1));

  test('up to 4 to a row', () => {
    expect(buttonColumns(labels(2, (i) => `Mem ${i}`))).toBe(2);
    expect(buttonColumns(labels(4, (i) => `Mem ${i}`))).toBe(4);
    // Five labels of four letters would leave one alone on a second row: 3 and 2.
    expect(buttonColumns(labels(5, (i) => `Mem${i}`))).toBe(3);
    expect(buttonColumns(labels(7, (i) => `Mem ${i}`))).toBe(4);
    expect(buttonColumns(labels(10, (i) => `Mem ${i}`))).toBe(4);
  });

  test('5 to a row when every label is one or two characters', () => {
    expect(buttonColumns(labels(10, (i) => String(i)))).toBe(5);
    expect(buttonColumns(labels(5, (i) => String(i)))).toBe(5);
    expect(buttonColumns(['1', '2', '3', '10'])).toBe(4);
    expect(buttonColumns(labels(10, (i) => `A${i % 10}`))).toBe(5);
    expect(buttonColumns(labels(6, (i) => `Mem${i}`))).toBe(3);
  });

  test('2 to a row when the longest label would not fit three', () => {
    expect(buttonColumns(['Front projection', 'Rear projection'])).toBe(2);
    expect(buttonColumns(['Front ceiling mount', 'Rear', 'Front desk', 'Rear desk'])).toBe(2);
  });

  test('the page draws them that way', async () => {
    await openPanel('p-1');
    const grid = screen.getByRole('group', { name: 'Lens memory load' }).querySelector('.grid');
    expect((grid as HTMLElement).style.getPropertyValue('--cols')).toBe('2');
  });

  test('item counts read like the page list', () => {
    expect(itemsText(1)).toBe('1 item');
    expect(itemsText(11)).toBe('11 items');
  });
});
