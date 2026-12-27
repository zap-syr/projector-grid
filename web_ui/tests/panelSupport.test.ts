/**
 * The panel's lines about the projectors an item skips: the rules of
 * `logic/panel` and what the Panel tab draws from them. The panel is the Dart
 * side's golden fixture: n1 and n2 are of series RQ35K, n3 of RZ970, n4 of a
 * model that isn't known.
 */
import { readFileSync } from 'node:fs';
import { resolve } from 'node:path';

import { cleanup, fireEvent, render, screen, waitFor } from '@testing-library/svelte';
import { flushSync } from 'svelte';
import { afterEach, beforeEach, describe, expect, test, vi } from 'vitest';

import { api } from '../src/lib/api/client';
import type { Config, Confirmations, Panel, PanelItem, Projector } from '../src/lib/api/types';
import ControlPanel from '../src/lib/components/control/ControlPanel.svelte';
import ConfirmDialog from '../src/lib/components/shell/ConfirmDialog.svelte';
import { panelItem, panelItemSupport, type PanelTarget, pressNotOn } from '../src/lib/logic/panel';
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

const config = {
  inputs: [],
  lensCalibrations: [],
  testPatterns: [],
} as unknown as Config;

const MODELS: Record<string, string> = {
  n1: 'PT-RQ35K',
  n2: 'PT-RQ35K',
  n3: 'PT-RZ970',
  n4: 'PJ-04',
};

const ip = (id: string) => `10.0.0.${id.slice(1)}`;

const base = fixture<Projector[]>('projectors')[1] as Projector;
const pj = (id: string): Projector => ({
  ...base,
  id,
  name: MODELS[id] as string,
  ip: ip(id),
  connection: 'connected',
  lensLocked: false,
});

/** The fixture's item [id], changed by [edit], in a copy of the panel. */
function edited(id: string, edit: (item: PanelItem) => void): Panel {
  const panel = structuredClone(PANEL);
  edit(panelItem(panel, id) as PanelItem);
  return panel;
}

const item = (id: string): PanelItem => panelItem(PANEL, id) as PanelItem;

const target = (id: string): PanelTarget => ({ id, model: MODELS[id] as string, ip: ip(id) });
const targets = (...ids: string[]) => ids.map(target);

const support = (it: PanelItem, ids: string[], picked = '') =>
  panelItemSupport(it, targets(...ids), PANEL.series, picked);

describe('the rules', () => {
  test('with no selection nothing is said and nothing is off', () => {
    expect(support(item('i-2'), [])).toEqual({
      note: null,
      disabled: false,
      deadOptions: new Set(),
    });
  });

  test('a part of the selection is skipped, the control stays on', () => {
    const s = support(item('i-2'), ['n1', 'n3']);
    expect(s.note).toEqual({
      line: 'Not supported by 1 of 2 projectors',
      heading: 'Sent to 1; skipped on:',
      names: ['RZ970 (10.0.0.3)'],
    });
    expect(s.disabled).toBe(false);
  });

  test('all of the selection skipped turns it off, one or several', () => {
    const one = support(item('i-2'), ['n3']);
    expect(one.note?.line).toBe('Not supported by the selected projector');
    expect(one.note?.heading).toBe('Skipped on:');
    expect(one.disabled).toBe(true);

    const series = { a: 'RZ970', b: 'RZ970' };
    const two = panelItemSupport(
      item('i-2'),
      [
        { id: 'a', model: 'PT-RZ970', ip: '1.1.1.1' },
        { id: 'b', model: 'RZ970', ip: '1.1.1.2' },
      ],
      series,
      '',
    );
    expect(two.note?.line).toBe('Not supported by the selected projectors');
    expect(two.note?.names).toEqual(['RZ970 (1.1.1.1)', 'RZ970 (1.1.1.2)']);
  });

  test('a series that is null or not there yet takes everything', () => {
    // n4 is of an unknown model; n9 was added after the panel was fetched.
    const s = panelItemSupport(
      item('i-2'),
      [target('n4'), { id: 'n9', model: 'PT-RZ970', ip: '10.0.0.9' }],
      PANEL.series,
      '',
    );
    expect(s.note).toBeNull();
    expect(s.disabled).toBe(false);
  });

  test('the list names ten and counts the rest', () => {
    const many = Array.from({ length: 17 }, (_, i) => ({
      id: `m${i}`,
      model: 'PT-RZ970',
      ip: `10.0.1.${i}`,
    }));
    const series = Object.fromEntries(many.map((t) => [t.id, 'RZ970']));
    const names = panelItemSupport(item('i-2'), many, series, '').note?.names ?? [];
    expect(names).toHaveLength(11);
    expect(names[9]).toBe('RZ970 (10.0.1.9)');
    expect(names[10]).toBe('and 7 more');
  });

  test('a dropdown speaks of the option it shows', () => {
    const mode = item('i-1');
    expect(support(mode, ['n1'], 'cinema').note).toBeNull();
    const rec = support(mode, ['n1', 'n3'], 'rec-709');
    expect(rec.note?.line).toBe('Not supported by 1 of 2 projectors');
    expect(rec.disabled).toBe(false);
    // Only those no selected projector takes are dead.
    expect([...rec.deadOptions]).toEqual([
      'digital-art',
      'rec-2020',
      'dci-p3',
      'black-board',
      'white-board',
    ]);
  });

  test('buttons some projectors miss a part of', () => {
    const some = panelItemSupport(
      panelItem(
        edited('i-4', (i) => {
          i.notOn = [];
          if (i.options[0]) i.options[0].notOn = [];
        }),
        'i-4',
      ) as PanelItem,
      targets('n1', 'n3'),
      PANEL.series,
      '',
    );
    expect(some.note).toEqual({
      line: 'Some options not on 1 of 2 projectors',
      heading: 'Some options skipped on:',
      names: ['RZ970 (10.0.0.3)'],
    });
    expect(some.disabled).toBe(false);
  });

  test('buttons every selected projector misses a part of', () => {
    const item = panelItem(
      edited('i-4', (i) => {
        i.notOn = [];
        // The other button stays: the item is not off.
        if (i.options[1]) i.options[1].notOn = [];
      }),
      'i-4',
    ) as PanelItem;
    const line = (...ids: string[]) =>
      panelItemSupport(item, targets(...ids), PANEL.series, '').note?.line;

    expect(line('n3', 'n3')).toBe('Some options not on the selected projectors');
    expect(line('n3')).toBe('Some options not on the selected projector');
  });

  test('buttons of which none works read as not supported', () => {
    // The entry is on every series here; no button left is on the RQ35K.
    const none = edited('i-4', (i) => {
      i.notOn = [];
      for (const o of i.options) o.notOn = ['RQ35K'];
    });
    const s = panelItemSupport(
      panelItem(none, 'i-4') as PanelItem,
      targets('n1', 'n2'),
      PANEL.series,
      '',
    );
    expect(s.note?.line).toBe('Not supported by the selected projectors');
    expect(s.note?.heading).toBe('Skipped on:');
    expect(s.disabled).toBe(true);
  });

  test('a dropdown of which no offered option works reads as not supported', () => {
    // The entry is on every series here; no option left is on the RQ35K.
    const none = edited('i-1', (i) => {
      i.notOn = [];
      for (const o of i.options) o.notOn = ['RQ35K'];
    });
    const mode = panelItem(none, 'i-1') as PanelItem;
    for (const picked of ['cinema', '']) {
      const s = panelItemSupport(mode, targets('n1', 'n2'), PANEL.series, picked);
      expect(s.note?.line).toBe('Not supported by the selected projectors');
      expect(s.note?.heading).toBe('Skipped on:');
      expect(s.disabled).toBe(true);
    }
    // With one option that works on one of them, nothing changes.
    const one = panelItemSupport(mode, targets('n1', 'n3'), PANEL.series, 'cinema');
    expect(one.disabled).toBe(false);
    expect(one.note?.line).toBe('Not supported by 1 of 2 projectors');
  });

  test('a press is checked by the option pressed, else by the item', () => {
    expect(pressNotOn(item('i-1'), 'rec-709')).toEqual(['RQ35K']);
    expect(pressNotOn(item('i-1'), 'cinema')).toEqual([]);
    expect(pressNotOn(item('i-2'), 'on')).toEqual(['RZ970']);
    expect(pressNotOn(item('i-12'), { step: '+' })).toEqual(['RQ35K', 'RZ970']);
  });
});

beforeEach(() => {
  sessionStorage.clear();
});

afterEach(() => {
  cleanup();
  control.cancel();
  selection.clear();
  live.projectors = [];
  device.touch = false;
  confirmations.streamClosed();
  vi.restoreAllMocks();
  vi.unstubAllGlobals();
});

/** The Panel tab on [page], with [selected] of the four projectors. */
async function open(
  page: 'p-1' | 'p-2',
  selected: string[],
  panel: Panel = PANEL,
  policy: Partial<Confirmations> = {},
) {
  session.status = 'signedIn';
  session.role = 'operator';
  live.projectors = Object.keys(MODELS).map(pj);
  selection.set(new Set(selected));
  confirmations.fromStream({ ...DEFAULTS, ...policy });
  commandPanel.reset();
  commandPanel.restore();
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
  const actPost = vi.spyOn(api, 'act').mockResolvedValue({
    command: 'i-1',
    label: 'x',
    ok: 1,
    total: 1,
    failed: [],
    skipped: [],
    summary: '',
  });
  render(ConfirmDialog);
  render(ControlPanel, { config, sheet: true, onclose: () => {} });
  await fireEvent.click(screen.getByRole('button', { name: 'Panel' }));
  await waitFor(() => expect(commandPanel.data).not.toBeNull());
  await fireEvent.change(screen.getByRole('combobox', { name: 'Page' }), {
    target: { value: page },
  });
  return { panelGet, actPost };
}

const button = (name: string) => screen.getByRole('button', { name }) as HTMLButtonElement;
/** The dropdown of an item; `:disabled` also sees a disabled fieldset around it. */
const dropdown = (name: string) => screen.getByRole('combobox', { name }) as HTMLSelectElement;
const off = (el: Element) => el.matches(':disabled');
const lines = () => [...document.querySelectorAll('.nsl .nt')].map((l) => l.textContent);
/** The line under the item whose control is [el]. */
const lineBy = (el: Element) => el.closest('.item')?.querySelector('.nsl') ?? null;
const lineText = (el: Element) => lineBy(el)?.querySelector('.nt')?.textContent ?? null;
const optionsOf = (name: string) => [...dropdown(name).options].map((o) => o.value);

function select(...ids: string[]) {
  selection.set(new Set(ids));
  flushSync();
}

describe('the Panel tab', () => {
  test('no selection: no line, nothing off', async () => {
    await open('p-1', []);
    expect(lines()).toEqual([]);
    expect(off(button('QPD On'))).toBe(false);
  });

  test('the line, its list in the tooltip and for a screen reader', async () => {
    await open('p-1', ['n1', 'n3']);
    const line = lineBy(button('QPD On')) as HTMLElement;
    expect(line.getAttribute('title')).toBe('Sent to 1; skipped on:\nRZ970 (10.0.0.3)');
    expect(line.querySelector('.nt')?.getAttribute('aria-hidden')).toBe('true');
    expect(line.querySelector('.sr')?.textContent).toBe(
      'Not supported by 1 of 2 projectors. Sent to 1; skipped on: RZ970 (10.0.0.3)',
    );
    expect(off(button('QPD On'))).toBe(false);
    expect(off(button('QPD Off'))).toBe(false);
    // An item every projector takes has none.
    expect(lineBy(button('Status screen'))).toBeNull();
  });

  test('all skipped: the control is off and its name dims', async () => {
    await open('p-1', ['n3']);
    expect(off(button('QPD On'))).toBe(true);
    expect(off(button('QPD Off'))).toBe(true);
    expect(lineText(button('QPD On'))).toBe('Not supported by the selected projector');
    expect(screen.getByText('QPD', { selector: '.l' }).classList.contains('off')).toBe(true);
    for (const name of ['1', '2']) {
      expect(off(button(`Memory ${name}`))).toBe(true);
    }
    expect(
      screen.getByText('Lens memory load', { selector: '.cap' }).classList.contains('off'),
    ).toBe(true);
    // A dropdown whose entry fits none is off as a whole.
    expect(off(dropdown('Lens memory save'))).toBe(true);
    expect(off(button('Save'))).toBe(true);
    // And one that fits keeps its list.
    expect(off(dropdown('Picture mode'))).toBe(false);
  });

  test('a dropdown none of whose options works is off, list and button', async () => {
    const panel = edited('i-1', (i) => {
      i.notOn = [];
      for (const o of i.options) o.notOn = ['RQ35K'];
    });
    await open('p-1', ['n1'], panel);
    expect(off(dropdown('Picture mode'))).toBe(true);
    const send = dropdown('Picture mode').closest('.item')?.querySelector('.btn') as Element;
    expect(off(send)).toBe(true);
    expect(lineText(dropdown('Picture mode'))).toBe('Not supported by the selected projector');
  });

  test('an action all of the selection skips is off', async () => {
    const panel = edited('i-3', (i) => {
      i.notOn = ['RQ35K'];
    });
    await open('p-1', ['n1'], panel);
    expect(off(button('Status screen'))).toBe(true);
    expect(lineText(button('Status screen'))).toBe('Not supported by the selected projector');
  });

  test('buttons: a dead one is off, the others work', async () => {
    const panel = edited('i-4', (i) => {
      i.notOn = [];
      if (i.options[0]) i.options[0].notOn = [];
      if (i.options[1]) i.options[1].notOn = ['RZ970'];
    });
    await open('p-1', ['n3'], panel);
    expect(off(button('Memory 1'))).toBe(false);
    expect(off(button('Memory 2'))).toBe(true);
    expect(lineText(button('Memory 1'))).toBe('Some options not on the selected projector');
    expect(
      screen.getByText('Lens memory load', { selector: '.cap' }).classList.contains('off'),
    ).toBe(false);
  });

  test('a dropdown leaves out what none takes, and keeps the picked one', async () => {
    const t = await open('p-1', ['n1']);
    expect(optionsOf('Picture mode')).not.toContain('rec-709');
    expect(optionsOf('Picture mode')).toContain('user');
    expect(off(button('Set'))).toBe(false);
    expect(lineBy(dropdown('Picture mode'))).toBeNull();

    // Picked on a selection that takes it, then the selection changes.
    select('n3');
    await fireEvent.change(dropdown('Picture mode'), { target: { value: 'rec-709' } });
    select('n1');
    expect(dropdown('Picture mode').value).toBe('rec-709');
    expect(optionsOf('Picture mode')).toContain('rec-709');
    expect(off(button('Set'))).toBe(true);
    expect(off(dropdown('Picture mode'))).toBe(false);
    expect(lineText(button('Set'))).toBe('Not supported by the selected projector');
    // `click()` leaves a disabled button alone, as a person's press does.
    button('Set').click();
    expect(t.actPost).not.toHaveBeenCalled();
    // The pick is not rewritten: the other selection has it again.
    select('n3');
    expect(dropdown('Picture mode').value).toBe('rec-709');
    expect(off(button('Set'))).toBe(false);
  });

  test('a dropdown with no pick shows the first option some projector takes', async () => {
    const panel = edited('i-7', (i) => {
      i.pick = null;
      if (i.options[0]) i.options[0].notOn = ['RQ35K'];
    });
    await open('p-2', ['n1'], panel);
    expect(dropdown('Projection method').value).toBe(panelItem(panel, 'i-7')?.options[1]?.id);
  });

  test('a value row and a step none takes are off', async () => {
    await open('p-2', ['n3']);
    const gamma = 'HDR HLG system gamma';
    expect(off(screen.getByRole('textbox', { name: gamma }))).toBe(true);
    expect(off(button(`${gamma}: Decrease`))).toBe(true);
    expect(off(button(`${gamma}: Increase`))).toBe(true);
    expect(screen.getByText(gamma, { selector: '.cap' }).classList.contains('off')).toBe(true);
    expect(off(button('Periphery focus: Near'))).toBe(true);
    expect(off(button('Periphery focus: Far'))).toBe(true);
    // Contrast is on every series.
    expect(off(screen.getByRole('textbox', { name: 'Contrast' }))).toBe(false);
  });

  test('a typed number stays when the line comes and goes', async () => {
    await open('p-2', ['n1']);
    const field = () =>
      screen.getByRole('textbox', { name: 'HDR HLG system gamma' }) as HTMLInputElement;
    const before = field();
    before.focus();
    await fireEvent.input(before, { target: { value: '1.3' } });
    select('n1', 'n3');
    expect(lineText(field())).toBe('Not supported by 1 of 2 projectors');
    expect(field()).toBe(before);
    expect(document.activeElement).toBe(before);
    expect(before.value).toBe('1.3');
    select('n1');
    expect(lineBy(field())).toBeNull();
    expect(before.value).toBe('1.3');
  });

  test('the find results carry the line', async () => {
    await open('p-1', ['n3']);
    await fireEvent.click(button('Search panel'));
    await fireEvent.input(screen.getByRole('textbox', { name: 'Search all pages' }), {
      target: { value: 'QPD' },
    });
    expect(lines()).toEqual(['Not supported by the selected projector']);
  });

  test('a panel fetched again changes the lines', async () => {
    const t = await open('p-1', ['n4']);
    expect(lineBy(button('QPD On'))).toBeNull();
    // The model of n4 is known now.
    const known = structuredClone(PANEL);
    known.series.n4 = 'RZ970';
    t.panelGet.mockResolvedValue(known);
    await commandPanel.refresh();
    flushSync();
    expect(off(button('QPD On'))).toBe(true);
  });
});

describe('the question', () => {
  test('counts only the projectors the press reaches, and names them in the send', async () => {
    const t = await open('p-1', ['n1', 'n2', 'n3']);
    await fireEvent.click(button('QPD On'));
    expect(screen.getByRole('heading', { name: 'QPD: On on 2 projectors?' })).toBeTruthy();
    control.confirm();
    // All three stay targets, so the app can log the one left out.
    expect(t.actPost).toHaveBeenCalledWith({
      targets: ['n1', 'n2', 'n3'],
      action: { panel: { item: 'i-2', option: 'on' } },
      named: ['n1', 'n2'],
    });
  });

  test('a question about every target names nobody apart', async () => {
    const t = await open('p-1', ['n1', 'n2']);
    await fireEvent.click(button('QPD On'));
    control.confirm();
    expect(t.actPost).toHaveBeenCalledWith({
      targets: ['n1', 'n2'],
      action: { panel: { item: 'i-2', option: 'on' } },
    });
  });

  test('one reached of several is not asked about as several', async () => {
    const t = await open('p-1', ['n1', 'n3']);
    await fireEvent.click(button('QPD On'));
    expect(control.pending).toBeNull();
    expect(t.actPost).toHaveBeenCalledWith({
      targets: ['n1', 'n3'],
      action: { panel: { item: 'i-2', option: 'on' } },
    });
  });

  test('the one reached is named in the dialog', async () => {
    await open('p-1', ['n1', 'n3'], PANEL, { customCommands: 'always' });
    await fireEvent.click(button('QPD On'));
    expect(screen.getByRole('heading', { name: 'QPD: On?' })).toBeTruthy();
    expect(screen.getByText('PT-RQ35K (10.0.0.1)')).toBeTruthy();
  });

  test('a dropdown is counted by the option sent', async () => {
    await open('p-1', ['n1', 'n3'], PANEL, { customCommands: 'always' });
    await fireEvent.change(dropdown('Picture mode'), { target: { value: 'rec-709' } });
    await fireEvent.click(button('Set'));
    expect(screen.getByText('PT-RZ970 (10.0.0.3)')).toBeTruthy();
  });
});
