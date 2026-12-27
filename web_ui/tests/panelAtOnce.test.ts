/**
 * Numbers of the panel without a send button: which requests go out, when,
 * and to whom. Nothing is sent but by a finished press, and never to another
 * projector than it was pressed for.
 */
import { readFileSync } from 'node:fs';
import { resolve } from 'node:path';

import { cleanup, fireEvent, render, screen, within } from '@testing-library/svelte';
import { flushSync } from 'svelte';
import { afterEach, beforeEach, describe, expect, type MockInstance, test, vi } from 'vitest';

import { api, ApiError, Unreachable } from '../src/lib/api/client';
import type {
  ActionRequest,
  Config,
  Confirmations,
  ConfirmWhen,
  DispatchResult,
  Panel,
  PanelItem,
  PanelValue,
  Projector,
} from '../src/lib/api/types';
import ControlPanel from '../src/lib/components/control/ControlPanel.svelte';
import ConfirmDialog from '../src/lib/components/shell/ConfirmDialog.svelte';
import { act } from '../src/lib/logic/actions';
import { panelItem, sendsAtOnce } from '../src/lib/logic/panel';
import { fractionOf } from '../src/lib/logic/panelValue';
import { commandPanel } from '../src/lib/state/commandPanel.svelte';
import { confirmations } from '../src/lib/state/confirmations.svelte';
import { control } from '../src/lib/state/control.svelte';
import { device } from '../src/lib/state/device.svelte';
import { live } from '../src/lib/state/live.svelte';
import { panelValues } from '../src/lib/state/panelValues.svelte';
import { selection } from '../src/lib/state/selection.svelte';
import { session } from '../src/lib/state/session.svelte';
import { onPageKeydown, onPagePointerdown } from '../src/lib/state/shortcuts.svelte';
import { view } from '../src/lib/state/view.svelte';
import { FakeSource, known, notReadable, settle, ValuesApp } from './valuesApp';

const fixture = <T>(name: string): T =>
  JSON.parse(
    readFileSync(resolve(import.meta.dirname, `../../test/fixtures/api/${name}.json`), 'utf8'),
  ) as T;

const SAMPLE = fixture<Panel>('panel');
const DEFAULTS = fixture<Config>('config').confirmations;
const config = { inputs: [], lensCalibrations: [], testPatterns: [] } as unknown as Config;

const item = (id: string): PanelItem => panelItem(SAMPLE, id) as PanelItem;
const CONTRAST: PanelItem = { ...item('i-10'), send: 'atOnce', entry: 'contrast' };
const SLIDER: PanelItem = { ...CONTRAST, show: 'slider' };
/** The same command once more on the panel. */
const TWIN: PanelItem = { ...CONTRAST, id: 'i-20', label: 'Twin' };
const BRIGHTNESS: PanelItem = {
  ...item('i-15'),
  show: null,
  send: 'atOnce',
  entry: 'brightness',
};

const panelOf = (...items: PanelItem[]): Panel => ({
  page: 'p-1',
  series: { 1: 'RQ35K', 2: 'RQ35K', 3: 'RZ970', 4: 'RZ970' },
  pages: [
    {
      id: 'p-1',
      name: 'Show',
      cards: [{ id: 'c-1', title: 'Picture', icon: 'image', collapsed: false, items }],
    },
    {
      id: 'p-2',
      name: 'Setup',
      cards: [{ id: 'c-2', title: 'Other', icon: 'image', collapsed: false, items: [item('i-3')] }],
    },
  ],
});

const base = fixture<Projector[]>('projectors')[1] as Projector;
const pj = (id: string, ip = `10.0.0.${id}`): Projector => ({
  ...base,
  id,
  name: `PJ-${id}`,
  ip,
  connection: 'connected',
  lensLocked: false,
});
const ALL = ['1', '2', '3', '4'].map((id) => pj(id));
const got = (more: Partial<DispatchResult> = {}): DispatchResult => ({
  command: 'i-10',
  label: '',
  ok: 1,
  total: 1,
  failed: [],
  skipped: [],
  summary: '',
  ...more,
});

/** A request that waits for the test to answer it. */
interface Out {
  request: ActionRequest;
  answer: (result?: DispatchResult) => Promise<void>;
  refuse: (e: Error) => Promise<void>;
}

let app: ValuesApp;
let panel: Panel;
let actPost: MockInstance<typeof api.act>;
/** While set, requests are answered by hand. */
let slow = false;
let outs: Out[];
const requests = () => actPost.mock.calls.map((c) => c[0]);
/** The numbers sent, in order, each with its projectors. */
const sent = () =>
  requests().map((r) => [
    'panel' in r.action ? r.action.panel.value : r.action,
    (r.targets as string[]).join(' '),
  ]);

const select = (...ids: string[]) => {
  selection.set(new Set(ids));
  return settle();
};

const edit = async (next: Panel) => {
  panel = next;
  await commandPanel.refresh();
  await settle();
};

const ask = (when: ConfirmWhen) =>
  confirmations.fromStream({ ...DEFAULTS, customCommands: when } as Confirmations);

const MANY = ['1', '2'];

async function open({
  has = { 'i-10': known(40), 'i-15': known(20), 'i-20': known(40) } as Record<string, PanelValue>,
  touch = false,
  ids = ['1'],
  when = 'never' as ConfirmWhen,
} = {}) {
  ask(when);
  device.touch = touch;
  commandPanel.setTab('panel');
  app.has = { 1: has, 2: { 'i-10': known(20) }, 3: { 'i-10': known(30) }, 4: {} };
  await app.connect(ALL);
  render(ConfirmDialog);
  render(ControlPanel, { config, sheet: true, onclose: () => {} });
  await select(...ids);
  await vi.waitFor(() => expect(commandPanel.data).not.toBeNull());
  await settle();
  vi.useFakeTimers({
    toFake: ['setTimeout', 'clearTimeout', 'setInterval', 'clearInterval', 'performance'],
  });
}

const LEFT = 100;
const WIDTH = 124;
const xOf = (n: number) =>
  LEFT + fractionOf(CONTRAST.range as NonNullable<PanelItem['range']>, n) * WIDTH;

beforeEach(() => {
  sessionStorage.clear();
  commandPanel.reset();
  commandPanel.restore();
  slow = false;
  outs = [];
  panel = panelOf(CONTRAST, BRIGHTNESS, TWIN);
  app = new ValuesApp();
  vi.stubGlobal(
    'ResizeObserver',
    class {
      observe() {}
      unobserve() {}
      disconnect() {}
    },
  );
  vi.stubGlobal(
    'fetch',
    vi.fn(() => Promise.reject(new TypeError('no network'))),
  );
  vi.spyOn(Element.prototype, 'getBoundingClientRect').mockImplementation(
    () => new DOMRect(LEFT, 200, WIDTH, 36),
  );
  vi.spyOn(api, 'panel').mockImplementation(() => Promise.resolve(structuredClone(panel)));
  actPost = vi.spyOn(api, 'act').mockImplementation((request, signal?: AbortSignal) => {
    if (!slow) return Promise.resolve(got({ total: (request.targets as string[]).length }));
    return new Promise((resolve, reject) => {
      signal?.addEventListener('abort', () => reject(new DOMException('', 'AbortError')));
      outs.push({
        request,
        answer: (result = got()) => (resolve(result), settle()),
        refuse: (e) => (reject(e), settle()),
      });
    });
  });
  session.status = 'signedIn';
  session.role = 'operator';
  session.projectName = 'Hall';
  control.toast = null;
  window.addEventListener('keydown', onPageKeydown);
  window.addEventListener('pointerdown', onPagePointerdown);
});

afterEach(async () => {
  for (const o of outs) await o.answer();
  window.removeEventListener('keydown', onPageKeydown);
  window.removeEventListener('pointerdown', onPagePointerdown);
  cleanup();
  control.reset();
  selection.clear();
  live.disconnect();
  panelValues.reset();
  live.projectors = [];
  view.search = '';
  device.touch = false;
  await settle();
  vi.useRealTimers();
  vi.restoreAllMocks();
  vi.unstubAllGlobals();
});

type Name = 'Contrast' | 'Twin' | 'Brightness';
const button = (word: 'Increase' | 'Decrease', name: Name = 'Contrast') =>
  screen.getByRole('button', { name: `${name}: ${word}` }) as HTMLButtonElement;
const plus = (name?: Name) => button('Increase', name);
const minus = (name?: Name) => button('Decrease', name);
const field = (name: Name = 'Contrast') =>
  screen.getByRole('textbox', { name: new RegExp(`^${name}`) }) as HTMLInputElement;
const slider = () => screen.getByRole('slider', { name: /^Contrast/ });
const row = (name: Name = 'Contrast') =>
  document.querySelector(`[data-hold-focus="${name}"]`) as HTMLElement;
/** The number on the row, or the range while there is none. */
const shown = (name?: Name) => {
  const input = row(name).querySelector('input');
  if (input) return input.value || input.placeholder;
  return (row(name).querySelector('output') ?? row(name).querySelector('.num'))?.textContent.trim();
};
const words = (name?: Name) => row(name).querySelector('.fw')?.textContent.trim() ?? '';
const asked = () => screen.queryByRole('alertdialog');

type Kind = 'mouse' | 'touch';
const at = (x = 110, y = 210, pointerType: Kind = 'mouse', pointerId = 1) => ({
  clientX: x,
  clientY: y,
  pointerType,
  pointerId,
  button: 0,
});
const down = (el: Element, more = at()) => fireEvent.pointerDown(el, more);
const up = (el: Element, more = at()) => fireEvent.pointerUp(el, more);
/** An event of the pointer without the drawing that [fireEvent] does around it. */
const atOnce = (el: Element, name: 'pointerdown' | 'pointerup') =>
  el.dispatchEvent(new PointerEvent(name, { bubbles: true, ...at() }));
/** A short press of a pointer, with the click that a browser makes of it. */
async function press(el: Element, more = at()) {
  await down(el, more);
  await up(el, more);
  await fireEvent.click(el, { detail: 1 });
  await settle();
}
const pass = async (ms: number) => {
  await vi.advanceTimersByTimeAsync(ms);
  await settle();
};
/** Held for [steps] steps after the first, and still down. */
async function hold(el: Element, steps: number, more = at()) {
  await down(el, more);
  await pass(400 + steps * 50 + 10);
}
const key = (el: Element | Window, name: string, more = {}) =>
  fireEvent.keyDown(el, { key: name, ...more });
const keyUp = (el: Element | Window, name: string) => fireEvent.keyUp(el, { key: name });
const type = async (text: string, name?: Name) => {
  field(name).focus();
  await fireEvent.input(field(name), { target: { value: text } });
};
/** The app says that projector 1 took a command with [n], which it has not confirmed yet. */
const gotThrough = (n: number) =>
  app.say('1', {
    'i-10': { ...known(40), sent: { option: null, number: n, outcome: 'awaited' } },
  });
/** Answers the question, and lets the time of a double click go by. */
async function answer(yes: boolean) {
  await pass(600);
  await fireEvent.click(
    within(asked() as HTMLElement).getByRole('button', { name: yes ? 'Set' : 'Cancel' }),
  );
  await settle();
  await pass(600);
}

describe('the way of sending', () => {
  test('is the app decision: anything but its word has the button', async () => {
    expect(sendsAtOnce(CONTRAST)).toBe(true);
    for (const send of [undefined, null, 'withSet', 'later']) {
      expect(sendsAtOnce({ ...CONTRAST, send } as PanelItem)).toBe(false);
    }
    panel = panelOf({ ...CONTRAST, send: 'later' } as unknown as PanelItem);
    await open();
    await press(plus());
    expect(shown()).toBe('41');
    expect(requests()).toEqual([]);
    expect(within(row()).getByRole('button', { name: 'Set' })).toBeTruthy();
  });

  test('there is no button, and no field on a touch screen', async () => {
    panel = panelOf(CONTRAST, { ...SLIDER, id: 'i-20', label: 'Twin' });
    await open();
    expect(screen.queryByRole('button', { name: 'Set' })).toBeNull();
    expect(field().value).toBe('40');
    // On a computer the slider has the field, and no - and +.
    expect(field('Twin').value).toBe('40');
    expect(screen.queryByRole('button', { name: 'Twin: Increase' })).toBeNull();
    device.touch = true;
    await settle();
    expect(screen.queryByRole('textbox', { name: /^(Contrast|Twin)/ })).toBeNull();
    expect([shown(), shown('Twin')]).toEqual(['40', '40']);
    expect(plus('Twin')).toBeTruthy();
    expect(row('Twin').querySelector('.num')?.textContent).toBe('40');
  });
});

/** The ways to send 41, 42 or 51 from 40. Each ends with a finished press. */
interface Way {
  name: string;
  show: 'slider' | null;
  touch: boolean;
  /** One finished press, from [from]; what it leads to. */
  run: (from: number) => Promise<number>;
}
const WAYS: Way[] = [
  {
    name: '+ with a mouse',
    show: null,
    touch: false,
    run: async (from) => {
      await press(plus());
      return from + 1;
    },
  },
  {
    name: '+ held',
    show: null,
    touch: true,
    run: async (from) => {
      await hold(plus(), 3, at(110, 210, 'touch'));
      await up(plus(), at(110, 210, 'touch'));
      await settle();
      return from + 4;
    },
  },
  {
    name: '- beside a slider',
    show: 'slider',
    touch: true,
    run: async (from) => {
      await press(minus(), at(110, 210, 'touch'));
      return from - 1;
    },
  },
  {
    name: 'an arrow key in the field',
    show: null,
    touch: false,
    run: async (from) => {
      field().focus();
      await key(field(), 'ArrowUp');
      await key(field(), 'ArrowUp', { repeat: true });
      await keyUp(field(), 'ArrowUp');
      await settle();
      return from + 2;
    },
  },
  {
    name: 'an arrow key on the slider',
    show: 'slider',
    touch: false,
    run: async (from) => {
      slider().focus();
      await key(slider(), 'ArrowLeft');
      await keyUp(slider(), 'ArrowLeft');
      await settle();
      return from - 1;
    },
  },
  {
    name: 'Enter on +',
    show: null,
    touch: false,
    run: async (from) => {
      plus().focus();
      await key(plus(), 'Enter');
      await keyUp(plus(), 'Enter');
      await settle();
      return from + 1;
    },
  },
  {
    name: 'a drag with a mouse',
    show: 'slider',
    touch: false,
    run: async (from) => {
      await down(slider(), at(xOf(from)));
      await fireEvent.pointerMove(slider(), at(xOf(from + 5)));
      await fireEvent.pointerMove(slider(), at(xOf(from + 11)));
      await up(slider(), at(xOf(from + 11)));
      await settle();
      return from + 11;
    },
  },
  {
    name: 'a drag with a finger',
    show: 'slider',
    touch: true,
    run: async (from) => {
      await down(slider(), at(xOf(from), 210, 'touch'));
      await fireEvent.pointerMove(slider(), at(xOf(from) + 10, 210, 'touch'));
      await fireEvent.pointerMove(slider(), at(xOf(from + 11) + 10, 210, 'touch'));
      await up(slider(), at(xOf(from + 11) + 10, 210, 'touch'));
      await settle();
      return from + 11;
    },
  },
  {
    name: 'a typed number and Enter',
    show: null,
    touch: false,
    run: async () => {
      await type('55');
      await key(field(), 'Enter');
      await keyUp(field(), 'Enter');
      await settle();
      return 55;
    },
  },
];

describe('what goes out', () => {
  const GROUPS = [['1'], ['1', '2'], ['1', '2', '3']];
  for (const way of WAYS) {
    for (const ids of GROUPS) {
      for (const when of ['never', 'twoOrMore', 'always'] as const) {
        test(`${way.name}, ${ids.length} selected, asking ${when}`, async () => {
          panel = panelOf({ ...CONTRAST, show: way.show });
          await open({ ids, when, touch: way.touch });
          let from = 40;
          if (ids.length > 1) {
            // No number stands for several: the range, then the panel's number.
            expect([shown(), words()]).toEqual(['1 to 63', '']);
            if (way.show === null) await press(plus(), at(110, 210, way.touch ? 'touch' : 'mouse'));
            else await press(slider(), at(150, 210, way.touch ? 'touch' : 'mouse'));
            expect([shown(), words()]).toEqual(['40', 'Not sent']);
          }
          expect(requests()).toEqual([]);
          expect(asked()).toBeNull();

          const first = await way.run(from);
          const asks = when === 'always' || (when === 'twoOrMore' && ids.length > 1);
          expect(asked() !== null).toBe(asks);
          if (asks) {
            expect(requests()).toEqual([]);
            expect(asked()?.textContent).toContain(`Contrast: ${first}`);
            await answer(true);
          }
          const to = (value: number) => ({ targets: ids, action: act.panel('i-10', { value }) });
          expect(requests()).toEqual([to(first)]);
          expect(shown()).toBe(String(first));

          // The same projectors are not asked about again.
          if (way.name.startsWith('a typed')) return;
          from = first;
          const second = await way.run(from);
          expect(asked()).toBeNull();
          expect(requests()).toEqual([to(first), to(second)]);
        });
      }
    }
  }

  test('a projector that does not take the item is left out by name, without a toast', async () => {
    panel = panelOf({ ...CONTRAST, notOn: ['RZ970'] });
    await open({ ids: ['1', '2', '3'] });
    await press(plus());
    actPost.mockResolvedValue(got({ ok: 2, total: 3, skipped: [{ id: '3', name: 'PJ-3' }] }));
    await press(plus());
    expect(requests()).toEqual([
      { targets: ['1', '2', '3'], action: act.panel('i-10', { value: 41 }), named: ['1', '2'] },
    ]);
    expect(control.toast).toBeNull();
    expect([shown(), words()]).toEqual(['41', '']);
  });

  test('a press says nothing when all went well, and the problem when not', async () => {
    await open();
    await press(plus());
    expect(control.toast).toBeNull();
    actPost.mockResolvedValue(got({ ok: 0, failed: [{ id: '1', name: 'PJ-1' }] }));
    await press(plus());
    expect(control.toast).toEqual({ text: 'Contrast 42: 0/1 OK, 1 failed', ok: false });
  });
});

describe('a held press', () => {
  test('runs and says what it is, and sends once when let go', async () => {
    await open();
    await down(plus());
    // A short press says nothing.
    expect([shown(), words()]).toEqual(['41', '']);
    await pass(400 + 3 * 50 + 10);
    expect([shown(), words()]).toEqual(['44', 'Not sent, now 40']);
    expect(requests()).toEqual([]);
    await up(plus());
    await settle();
    expect(sent()).toEqual([[44, '1']]);
    await gotThrough(44);
    await pass(2000);
    expect(shown()).toBe('44');
    expect(requests()).toHaveLength(1);
  });

  test('stops at the end of the range, stays on until it is let go, and sends the end', async () => {
    await open({ has: { 'i-10': known(61) } });
    await hold(plus(), 10);
    expect(shown()).toBe('63');
    expect(plus().disabled).toBe(false);
    await up(plus());
    await settle();
    expect(sent()).toEqual([[63, '1']]);
    expect(plus().disabled).toBe(true);
    await press(plus());
    expect(requests()).toHaveLength(1);
  });

  test('a value that comes meanwhile does not take the place of the number', async () => {
    await open();
    await down(plus());
    await app.say('1', { 'i-10': known(10) });
    expect(shown()).toBe('41');
    await pass(400 + 60);
    expect(shown()).toBe('42');
    await app.say('1', { 'i-10': known(12) });
    await up(plus());
    await settle();
    expect(sent()).toEqual([[42, '1']]);
  });

  test('nor under the thumb, also before it moves', async () => {
    panel = panelOf(SLIDER);
    await open();
    await down(slider(), at(xOf(40)));
    await app.say('1', { 'i-10': known(10) });
    expect(shown()).toBe('40');
    await fireEvent.pointerMove(slider(), at(xOf(45)));
    await app.say('1', { 'i-10': known(12) });
    expect(shown()).toBe('45');
    await up(slider(), at(xOf(45)));
    await settle();
    expect(sent()).toEqual([[45, '1']]);
  });

  test('a number of the app does not either', async () => {
    await open({ ids: MANY });
    await press(plus());
    await down(plus());
    const range = { ...(CONTRAST.range as NonNullable<PanelItem['range']>), value: 7 };
    await edit(panelOf({ ...CONTRAST, range }, BRIGHTNESS, TWIN));
    expect(shown()).toBe('41');
    await up(plus());
    await settle();
    expect(sent()).toEqual([[41, '1 2']]);
  });
});

/** Everything that takes a press away before it is let go. */
const BREAKS: [string, (el: () => Element) => Promise<unknown>][] = [
  ['the pointer is cancelled', (el) => fireEvent.pointerCancel(el(), at())],
  ['the capture is lost', (el) => fireEvent.lostPointerCapture(el(), at())],
  ['another window comes to the front', () => fireEvent.blur(window)],
  [
    'the tab is hidden',
    async () => {
      const state = vi.spyOn(document, 'visibilityState', 'get').mockReturnValue('hidden');
      await fireEvent(document, new Event('visibilitychange'));
      await settle();
      state.mockRestore();
      await fireEvent(document, new Event('visibilitychange'));
      await settle();
    },
  ],
  ['the panel is scrolled', () => fireEvent.scroll(document.querySelector('.scroll') as Element)],
  ['the page is scrolled', () => fireEvent.scroll(document)],
  ['Escape, wherever the focus is', () => key(document.body, 'Escape')],
  [
    'the search opens',
    async () => {
      await fireEvent.click(screen.getByRole('button', { name: 'Search panel' }));
      await settle();
    },
  ],
  [
    'the tab Control opens',
    async () => {
      commandPanel.setTab('control');
      await settle();
      commandPanel.setTab('panel');
      await settle();
    },
  ],
  [
    'another page of the panel opens',
    async () => {
      commandPanel.selectPage('p-2');
      await settle();
      commandPanel.selectPage('p-1');
      await settle();
    },
  ],
  [
    'the card is folded',
    async () => {
      const card = commandPanel.page?.cards[0] as NonNullable<Panel['pages'][0]>['cards'][0];
      commandPanel.toggleCard(card);
      await settle();
      commandPanel.toggleCard(card);
      await settle();
    },
  ],
  [
    'the item gets its button back',
    async () => {
      const before = panel;
      await edit(panelOf(BRIGHTNESS, { ...TWIN, send: undefined }, { ...SLIDER, send: undefined }));
      await edit(before);
    },
  ],
  [
    'the item gets another range',
    async () => {
      const before = panel;
      const range = { ...(CONTRAST.range as NonNullable<PanelItem['range']>), max: 50 };
      await edit(panelOf({ ...(before.pages[0]?.cards[0]?.items[0] as PanelItem), range }));
      await edit(before);
    },
  ],
  [
    'the item is removed',
    async () => {
      const before = panel;
      await edit(panelOf(BRIGHTNESS));
      await edit(before);
    },
  ],
  [
    'no selected projector takes it any more',
    async () => {
      const before = panel;
      const it = before.pages[0]?.cards[0]?.items[0] as PanelItem;
      await edit(panelOf({ ...it, notOn: ['RQ35K'] }));
      await edit(before);
    },
  ],
  [
    'the connection is lost',
    async () => {
      await app.drop();
      await app.begin(ALL, 's2');
    },
  ],
  [
    'control is locked',
    async () => {
      const access = { controlAllowed: true };
      FakeSource.last.emit('access', { ...access, role: 'viewer' });
      await settle();
      FakeSource.last.emit('access', { ...access, role: 'operator' });
      await settle();
    },
  ],
  [
    'a question opens',
    async () => {
      ask('always');
      control.requestPanel(item('i-3'));
      await settle();
      control.cancel();
      ask('never');
      await settle();
    },
  ],
  [
    'another control takes the focus',
    async () => {
      screen.getByRole('button', { name: 'Close' }).focus();
      await settle();
    },
  ],
];

describe('a press that is broken off sends nothing', () => {
  for (const [name, breakOff] of BREAKS) {
    for (const ids of [['1'], MANY]) {
      test(`${name}, + held, ${ids.length} selected`, async () => {
        await open({ ids });
        if (ids.length > 1) await press(plus());
        const el = plus();
        await hold(el, 3);
        expect(shown()).toBe('44');
        await breakOff(() => el);
        // The pointer is still down, and is let go later.
        await pass(1000);
        await up(el);
        await fireEvent.click(el, { detail: 1 });
        await settle();
        await pass(1000);
        expect(requests()).toEqual([]);
        expect(asked()).toBeNull();
        if (ids.length > 1) expect(['40', '1 to 63']).toContain(shown());
        else expect([shown(), words()]).toEqual(['40', 'Current']);
      });

      test(`${name}, the thumb dragged, ${ids.length} selected`, async () => {
        panel = panelOf(SLIDER, BRIGHTNESS);
        await open({ ids });
        if (ids.length > 1) await press(slider(), at(150));
        const el = slider();
        await down(el, at(xOf(40)));
        await fireEvent.pointerMove(el, at(xOf(51)));
        expect(shown()).toBe('51');
        await breakOff(() => el);
        await fireEvent.pointerMove(el, at(xOf(55)));
        await up(el, at(xOf(55)));
        await settle();
        expect(requests()).toEqual([]);
        if (ids.length > 1) expect(['40', '1 to 63']).toContain(shown());
        else expect([shown(), words()]).toEqual(['40', 'Current']);
      });
    }

    test(`${name}, an arrow key held: the lens does not hear of it either`, async () => {
      panel = panelOf(SLIDER, BRIGHTNESS);
      await open({ ids: MANY });
      await press(slider(), at(150));
      const el = slider();
      el.focus();
      await key(el, 'ArrowUp');
      await key(el, 'ArrowUp', { repeat: true });
      expect(shown()).toBe('42');
      await breakOff(() => window as unknown as Element);
      if (name.startsWith('the pointer') || name.startsWith('the capture')) {
        // Not this press's.
        expect(shown()).toBe('42');
        return;
      }
      // The browser goes on repeating it, wherever the focus is by now.
      if (!name.startsWith('another window')) {
        if (el.isConnected) await key(el, 'ArrowUp', { repeat: true });
        await key(document.body, 'ArrowUp', { repeat: true });
      }
      await keyUp(document.body, 'ArrowUp');
      await settle();
      expect(requests()).toEqual([]);
    });
  }

  // On a Mac the release of a key is not told while Cmd is down.
  for (const name of ['pressed', 'let go'] as const) {
    test(`Cmd is ${name} while an arrow key is held`, async () => {
      await open();
      field().focus();
      await key(field(), 'ArrowUp');
      expect(shown()).toBe('41');
      await (name === 'pressed' ? key(field(), 'Meta') : keyUp(field(), 'Meta'));
      expect([shown(), words()]).toEqual(['40', 'Current']);
      expect(requests()).toEqual([]);
      // The next one is a press again.
      await key(field(), 'ArrowUp');
      await keyUp(field(), 'ArrowUp');
      await settle();
      expect(sent()).toEqual([[41, '1']]);
    });
  }

  test('typing in the search that is open already, with + held', async () => {
    await open();
    await fireEvent.click(screen.getByRole('button', { name: 'Search panel' }));
    const search = screen.getByRole('textbox', { name: 'Search all pages' });
    await fireEvent.input(search, { target: { value: 'con' } });
    await settle();
    search.focus();
    await hold(plus(), 2);
    expect(shown()).toBe('43');
    await fireEvent.input(search, { target: { value: 'cont' } });
    await settle();
    expect(shown()).toBe('40');
    await up(plus());
    await settle();
    expect(requests()).toEqual([]);
  });

  test('a finger that goes away from + means to scroll', async () => {
    await open({ touch: true });
    await down(plus(), at(110, 210, 'touch'));
    await fireEvent.pointerMove(plus(), at(112, 220, 'touch'));
    expect(shown()).toBe('41');
    await fireEvent.pointerMove(plus(), at(112, 230, 'touch'));
    expect(shown()).toBe('40');
    await up(plus(), at(112, 215, 'touch'));
    await settle();
    expect(requests()).toEqual([]);
  });

  test('a mouse let go outside of + takes its press back, a finger does not go that far', async () => {
    await open();
    await down(plus());
    await up(plus(), at(300, 210));
    await settle();
    expect(requests()).toEqual([]);
    expect([shown(), words()]).toEqual(['40', 'Current']);
  });

  test('- and + leave up and down to the scroll, and have no menu', async () => {
    await open({ touch: true });
    expect(plus().classList).toContain('scrolls');
    const menu = new MouseEvent('contextmenu', { bubbles: true, cancelable: true });
    plus().dispatchEvent(menu);
    expect(menu.defaultPrevented).toBe(true);
    const css = readFileSync(
      resolve(import.meta.dirname, '../src/lib/components/control/PanelStepButton.svelte'),
      'utf8',
    );
    expect(css).toMatch(/\.scrolls \{\s*touch-action: pan-y;/);
    expect(css).toMatch(/-webkit-user-select: none;/);
  });

  test('a second pointer does not end the press of the first', async () => {
    await open({ touch: true });
    await down(plus(), at(110, 210, 'touch', 1));
    await down(plus(), at(110, 210, 'touch', 2));
    await up(plus(), at(110, 210, 'touch', 2));
    await settle();
    expect(requests()).toEqual([]);
    expect(shown()).toBe('41');
    await fireEvent.pointerCancel(plus(), at(110, 210, 'touch', 2));
    expect(shown()).toBe('41');
    await up(plus(), at(110, 210, 'touch', 1));
    await settle();
    expect(sent()).toEqual([[41, '1']]);
  });

  test('a finger on the thumb that has not moved yet is no drag for the next selection', async () => {
    panel = panelOf(SLIDER);
    await open({ ids: MANY, touch: true });
    await press(plus());
    const el = slider();
    await down(el, at(xOf(40), 210, 'touch'));
    await select('1', '3');
    await press(plus());
    expect(shown()).toBe('40');
    await fireEvent.pointerMove(el, at(xOf(40) + 10, 210, 'touch'));
    await fireEvent.pointerMove(el, at(xOf(60), 210, 'touch'));
    await up(el, at(xOf(60), 210, 'touch'));
    await settle();
    expect(shown()).toBe('40');
    expect(requests()).toEqual([]);
  });
});

describe('another selection', () => {
  const CHANGES: [string, string[], string[]][] = [
    ['one to another', ['1'], ['2']],
    ['one to several', ['1'], ['1', '2']],
    ['several to others', ['1', '2'], ['1', '3']],
    ['several to one of them', ['1', '2'], ['1']],
    ['to none', ['1', '2'], []],
  ];
  /** [flush]: the page is drawn anew before the press ends. */
  for (const [name, from, to] of CHANGES) {
    for (const flush of [true, false]) {
      const when = flush ? '' : ', before the page is drawn anew';
      const change = async () => {
        selection.set(new Set(to));
        if (flush) await settle();
      };

      test(`${name}: + that is held sends to no one${when}`, async () => {
        await open({ ids: from });
        if (from.length > 1) await press(plus());
        const el = plus();
        await hold(el, 2);
        await change();
        up(el);
        await settle();
        await pass(1000);
        expect(requests()).toEqual([]);
      });

      test(`${name}: nor the thumb, a key and a typed number${when}`, async () => {
        panel = panelOf(SLIDER);
        await open({ ids: from });
        if (from.length > 1) await press(slider(), at(150));
        const el = slider();
        await down(el, at(xOf(40)));
        await fireEvent.pointerMove(el, at(xOf(51)));
        await change();
        up(el, at(xOf(51)));
        await settle();
        expect(requests()).toEqual([]);

        await select(...from);
        if (from.length > 1) await press(slider(), at(150));
        slider().focus();
        await key(slider(), 'ArrowUp');
        await change();
        keyUp(slider(), 'ArrowUp');
        await settle();
        expect(requests()).toEqual([]);

        await select(...from);
        await type('55');
        await change();
        key(field(), 'Enter');
        await settle();
        expect(requests()).toEqual([]);
        expect(shown()).not.toBe('55');
      });
    }

    test(`${name}: a press begun before the page is drawn anew is for no one`, async () => {
      await open({ ids: from });
      if (from.length > 1) await press(plus());
      const el = plus();
      selection.set(new Set(to));
      atOnce(el, 'pointerdown');
      atOnce(el, 'pointerup');
      await settle();
      expect(requests()).toEqual([]);
      // Nor does it bring a number for the new ones.
      expect(words()).not.toBe('Not sent');
    });

    test(`${name}: nor is one that is let go before that`, async () => {
      await open({ ids: from });
      if (from.length > 1) await press(plus());
      const el = plus();
      atOnce(el, 'pointerdown');
      selection.set(new Set(to));
      atOnce(el, 'pointerup');
      await settle();
      expect(requests()).toEqual([]);
    });
  }

  test('a number that waits goes to the projectors it was pressed for, not to the new ones', async () => {
    slow = true;
    await open();
    await press(plus());
    await press(plus());
    await press(plus());
    expect(sent()).toEqual([[41, '1']]);
    await select('2');
    expect([shown(), words()]).toEqual(['20', 'Current']);
    // What is pressed for the new one waits too, and takes no one's place.
    await press(minus());
    expect(sent()).toEqual([[41, '1']]);
    await outs[0]?.answer();
    expect(sent().at(-1)).toEqual([43, '1']);
    await outs[1]?.answer();
    expect(sent()).toEqual([
      [41, '1'],
      [43, '1'],
      [19, '2'],
    ]);
  });

  test('coming back shows the number that is still on its way, and counts from it', async () => {
    slow = true;
    await open();
    await press(plus());
    await press(plus());
    await select('2');
    await select('1');
    expect([shown(), words()]).toEqual(['42', '']);
    await press(plus());
    await outs[0]?.answer();
    expect(sent()).toEqual([
      [41, '1'],
      [43, '1'],
    ]);
    await outs[1]?.answer();
    expect(shown()).toBe('43');
  });

  test('the same with several', async () => {
    slow = true;
    await open({ ids: MANY });
    await press(plus());
    await press(plus());
    await select('3');
    await select(...MANY);
    expect([shown(), words()]).toEqual(['41', '']);
    await outs[0]?.answer();
    expect([shown(), words()]).toEqual(['41', '']);
    // Done before: the number belongs to a selection, not to its projectors.
    await select('3');
    await select(...MANY);
    expect(shown()).toBe('1 to 63');
  });

  test('a projector that is gone or has another address gets nothing that waited', async () => {
    slow = true;
    await open({ ids: MANY });
    await press(plus());
    await press(plus());
    await press(plus());
    FakeSource.last.emit('projectors', [pj('1'), pj('2', '10.0.9.9'), pj('3')]);
    await outs[0]?.answer();
    expect(sent()).toEqual([
      [41, '1 2'],
      [42, '1'],
    ]);
    await press(plus());
    FakeSource.last.emit('projectors', [pj('3')]);
    await outs[1]?.answer();
    expect(requests()).toHaveLength(2);
  });

  test('another address is another projector: nothing is counted from the number of the first', async () => {
    slow = true;
    await open();
    await press(plus());
    await outs[0]?.refuse(new ApiError(409, null));
    expect([shown(), words()]).toEqual(['41', 'Not sent, now 40']);
    FakeSource.last.emit('projectors', [pj('1', '10.0.9.9'), pj('2'), pj('3')]);
    await settle();
    expect([shown(), words()]).toEqual(['40', 'Current']);
  });

  test('another project gets nothing that waited', async () => {
    slow = true;
    await open();
    await press(plus());
    await press(plus());
    FakeSource.last.emit('projectors', []);
    FakeSource.last.emit('project', { name: 'Theatre' });
    await outs[0]?.answer();
    expect(sent()).toEqual([[41, '1']]);
  });

  test('an item that was removed or edited meanwhile sends nothing more', async () => {
    for (const next of [panelOf(BRIGHTNESS), panelOf({ ...CONTRAST, entry: 'brightness' })]) {
      slow = true;
      await open();
      await press(plus());
      await press(plus());
      await edit(next);
      await outs.at(-1)?.answer();
      expect(sent()).toEqual([[41, '1']]);
      actPost.mockClear();
      outs = [];
      cleanup();
      vi.useRealTimers();
      live.disconnect();
      commandPanel.reset();
      panel = panelOf(CONTRAST, BRIGHTNESS, TWIN);
    }
  });

  test('nothing that waited goes out once the connection is back', async () => {
    slow = true;
    await open();
    await press(plus());
    await press(plus());
    await app.drop();
    await app.begin(ALL, 's2');
    await outs[0]?.answer();
    expect(sent()).toEqual([[41, '1']]);
  });
});

describe('one command at a time', () => {
  test('quick presses count on, and only the last number follows', async () => {
    slow = true;
    await open();
    for (let i = 0; i < 5; i++) await press(plus());
    expect([shown(), words()]).toEqual(['45', '']);
    expect(sent()).toEqual([[41, '1']]);
    await outs[0]?.answer();
    expect(sent()).toEqual([
      [41, '1'],
      [45, '1'],
    ]);
    await outs[1]?.answer();
    expect(requests()).toHaveLength(2);
  });

  test('two items do not wait for each other', async () => {
    slow = true;
    await open();
    await press(plus());
    await press(plus('Brightness'));
    expect(sent()).toEqual([
      [41, '1'],
      [21, '1'],
    ]);
  });

  test('two items of the same command do: the last press counts for both', async () => {
    slow = true;
    await open();
    await press(plus());
    await press(plus());
    await press(minus('Twin'));
    expect(sent()).toEqual([[41, '1']]);
    await outs[0]?.answer();
    expect(sent()).toEqual([
      [41, '1'],
      [39, '1'],
    ]);
    // The one whose number was replaced waits no more, and says so.
    expect([shown(), words()]).toEqual(['42', 'Not sent, now 40']);
    expect(words('Twin')).toBe('');
  });

  test('a row that is drawn anew sends nothing beside the one on its way', async () => {
    slow = true;
    await open();
    await press(plus());
    commandPanel.selectPage('p-2');
    await settle();
    commandPanel.selectPage('p-1');
    await settle();
    expect([shown(), words()]).toEqual(['41', '']);
    await press(plus());
    expect(sent()).toEqual([[41, '1']]);
    await outs[0]?.answer();
    expect(sent().at(-1)).toEqual([42, '1']);
  });
});

describe('what came of it', () => {
  test('one projector: confirmed, or not taken, and the next step counts from the refused number', async () => {
    slow = true;
    await open();
    await press(plus());
    const awaited: PanelValue = {
      ...known(40),
      sent: { option: null, number: 41, outcome: 'awaited' },
    };
    await app.say('1', { 'i-10': awaited });
    await outs[0]?.answer();
    expect([shown(), words()]).toEqual(['41', '']);
    await app.say('1', { 'i-10': known(41) });
    expect([shown(), words()]).toEqual(['41', 'Current']);

    await press(plus());
    const refused: PanelValue = {
      ...known(41),
      sent: { option: null, number: 42, outcome: 'notTaken' },
    };
    await app.say('1', { 'i-10': refused });
    await outs[1]?.answer();
    expect([shown(), words()]).toEqual(['42', 'Not taken, now 41']);
    await press(plus());
    expect(sent().at(-1)).toEqual([43, '1']);
  });

  const FAILS: [string, (o: Out) => Promise<void>][] = [
    ['the app refuses it', (o) => o.refuse(new ApiError(409, null))],
    ['control is locked', (o) => o.refuse(new ApiError(403, null))],
    ['the network fails', (o) => o.refuse(new Unreachable())],
    ['no projector got it', (o) => o.answer(got({ ok: 0, failed: [{ id: '1', name: 'PJ-1' }] }))],
    [
      'every projector was skipped',
      (o) => o.answer(got({ ok: 0, skipped: [{ id: '1', name: 'PJ-1' }] })),
    ],
  ];
  for (const [name, fail] of FAILS) {
    test(`${name}: the number stays, not sent, and the next press counts from it`, async () => {
      for (const ids of [['1'], MANY]) {
        slow = true;
        await open({ ids });
        if (ids.length > 1) await press(plus());
        await press(plus());
        await fail(outs[0] as Out);
        expect(shown()).toBe('41');
        expect(words()).toBe(ids.length > 1 ? 'Not sent' : 'Not sent, now 40');
        await press(plus());
        expect(sent().at(-1)).toEqual([42, ids.join(' ')]);
        await outs[1]?.answer();
        actPost.mockClear();
        outs = [];
        cleanup();
        vi.useRealTimers();
        live.disconnect();
        commandPanel.reset();
      }
    });
  }

  test('a failed number does not hold back the one that waits', async () => {
    slow = true;
    await open({ ids: MANY });
    await press(plus());
    await press(plus());
    await press(plus());
    await outs[0]?.answer(got({ ok: 0, failed: [{ id: '1', name: 'PJ-1' }] }));
    expect(sent().at(-1)).toEqual([42, '1 2']);
    expect([shown(), words()]).toEqual(['42', '']);
  });

  test('with several a number that the one of another item replaced was not sent', async () => {
    slow = true;
    await open({ ids: MANY });
    await press(plus('Twin'));
    for (let i = 0; i < 3; i++) await press(plus());
    await press(minus('Twin'));
    await outs[0]?.answer();
    expect(sent()).toEqual([
      [41, '1 2'],
      [39, '1 2'],
    ]);
    expect([shown(), words()]).toEqual(['42', 'Not sent']);
    await outs[1]?.answer();
    expect([shown('Twin'), words('Twin')]).toEqual(['39', '']);
    // Enter sends it now.
    await key(field(), 'Enter');
    expect(sent().at(-1)).toEqual([42, '1 2']);
    await outs[2]?.answer();
    expect([shown(), words()]).toEqual(['42', '']);
  });

  test('Cancel does not call a number sent that failed behind the question', async () => {
    slow = true;
    await open({ ids: MANY });
    await press(plus());
    await press(plus());
    ask('always');
    await press(plus());
    expect(asked()).not.toBeNull();
    await outs[0]?.answer(got({ ok: 0, failed: [{ id: '1', name: 'PJ-1' }] }));
    await answer(false);
    expect([shown(), words()]).toEqual(['41', 'Not sent']);
  });

  test('with several the last send counts, also of the same number', async () => {
    slow = true;
    await open({ ids: MANY });
    await press(plus());
    await press(plus());
    await outs[0]?.answer();
    expect([shown(), words()]).toEqual(['41', '']);
    await type('41');
    await key(field(), 'Enter');
    await outs[1]?.answer(got({ ok: 0, failed: [{ id: '1', name: 'PJ-1' }] }));
    expect([shown(), words()]).toEqual(['41', 'Not sent']);
    await key(field(), 'Enter');
    expect(requests()).toHaveLength(3);
    await outs[2]?.answer();
    expect([shown(), words()]).toEqual(['41', '']);
  });

  describe('after the reply that it got there nothing is said', () => {
    const sentAs = (
      value: PanelValue,
      number: number,
      outcome: 'awaited' | 'notTaken' | 'notReadable',
    ): PanelValue => ({ ...value, sent: { option: null, number, outcome } });

    test('until the app has the next word of the value', async () => {
      slow = true;
      await open();
      await press(plus());
      await press(plus());
      await outs[0]?.answer();
      await app.say('1', { 'i-10': sentAs(known(40), 41, 'awaited') });
      await app.say('1', { 'i-10': known(41) });
      await outs[1]?.answer();
      expect([shown(), words()]).toEqual(['42', '']);
      // Words of other items say nothing about it.
      await app.say('1', { 'i-10': known(41), 'i-15': known(21) });
      expect([shown(), words()]).toEqual(['42', '']);
      await app.say('1', { 'i-10': sentAs(known(41), 42, 'awaited') });
      expect([shown(), words()]).toEqual(['42', '']);
      await app.say('1', { 'i-10': sentAs(known(41), 42, 'notTaken') });
      expect([shown(), words()]).toEqual(['42', 'Not taken, now 41']);

      // Sent once more it is not refused yet.
      await key(field(), 'Enter');
      await outs[2]?.answer();
      expect([shown(), words()]).toEqual(['42', '']);
      await app.say('1', { 'i-10': sentAs(known(41), 42, 'awaited') });
      await app.say('1', { 'i-10': known(42) });
      expect([shown(), words()]).toEqual(['42', 'Current']);
    });

    test('but not for long: then the value of the projector is back', async () => {
      await open();
      await press(plus());
      await pass(900);
      expect([shown(), words()]).toEqual(['41', '']);
      await pass(100);
      expect([shown(), words()]).toEqual(['40', 'Current']);
    });

    test('a word that has something else gives way to that', async () => {
      await open();
      await press(plus());
      await app.say('1', { 'i-10': known(39) });
      expect([shown(), words()]).toEqual(['39', 'Current']);
    });

    test('nor the word before, however often it is pressed', async () => {
      await open();
      await press(plus());
      await pass(900);
      await press(plus());
      await pass(900);
      expect([shown(), words()]).toEqual(['42', '']);
    });

    for (const first of ['the reply', 'the word', 'no word'] as const) {
      test(`a value that cannot be read: sent, not readable now (${first} first)`, async () => {
        slow = true;
        await open({ has: { 'i-10': notReadable } });
        await press(plus());
        await press(plus());
        const number = Number(shown());
        const word = () => app.say('1', { 'i-10': sentAs(notReadable, number, 'notReadable') });
        if (first === 'the word') await word();
        await outs[0]?.answer();
        if (first !== 'the word') expect(words()).toBe('');
        if (first === 'the reply') await word();
        if (first === 'no word') await pass(1000);
        expect([shown(), words()]).toEqual([String(number), 'Sent, not readable now']);
        await key(field(), 'Enter');
        await settle();
        expect(requests()).toHaveLength(1);
        await app.say('1', { 'i-10': known(20) });
        expect([shown(), words()]).toEqual(['20', 'Current']);
      });
    }

    test('Cancel of the next one brings it back, and its time ends all the same', async () => {
      await open();
      await press(plus());
      ask('always');
      await press(plus());
      expect(asked()).not.toBeNull();
      await answer(false);
      expect([shown(), words()]).toEqual(['40', 'Current']);
    });
  });

  test('without a value of the projector the reply says that it was sent', async () => {
    slow = true;
    await open({ ids: ['2'] });
    app.has = null;
    await select('1');
    await app.last.fail();
    await press(plus());
    await press(plus());
    await outs[0]?.answer();
    expect([shown(), words()]).toEqual(['41', 'Sent, not readable now']);
    await key(field(), 'Enter');
    await settle();
    expect(requests()).toHaveLength(1);
    // The next one counts from it, and one that does not arrive says so.
    await press(plus());
    expect([shown(), words()]).toEqual(['42', '']);
    await outs[1]?.answer(got({ ok: 0, failed: [{ id: '1', name: 'PJ-1' }] }));
    expect([shown(), words()]).toEqual(['42', 'Not sent']);
    // The projector's word is worth more.
    await key(field(), 'Enter');
    await outs[2]?.answer();
    expect(words()).toBe('Sent, not readable now');
    await pass(2100);
    await app.last.answer(app.word('1', { 'i-10': known(39) }));
    expect([shown(), words()]).toEqual(['39', 'Current']);
  });

  test('typed before the first answer it says nothing until that is there', async () => {
    slow = true;
    await open({ ids: ['2'] });
    app.has = null;
    await select('1');
    await type('50');
    await key(field(), 'Enter');
    await outs[0]?.answer();
    expect([shown(), words()]).toEqual(['50', '']);
    await app.last.fail();
    expect([shown(), words()]).toEqual(['50', 'Sent, not readable now']);
  });
});

describe('a number never goes out long after its press', () => {
  /** 41 is on its way and 42 waits. */
  const wait = async (ids = MANY) => {
    slow = true;
    await open({ ids });
    if (ids.length > 1) await press(plus());
    await press(plus());
    await press(plus());
    expect(shown()).toBe('42');
    expect(requests()).toHaveLength(1);
  };
  /** The next press goes out right away. */
  const goesOn = async () => {
    await press(plus());
    expect(sent().map(([n]) => n)).toEqual([41, 43]);
    await outs[1]?.answer();
    expect(shown()).toBe('43');
  };

  test('a lost connection ends all of it, also a request that hangs', async () => {
    await wait();
    await app.drop();
    await app.begin(ALL, 's2');
    expect([shown(), words()]).toEqual(['42', 'Not sent']);
    await goesOn();
  });

  test('so does another connection, when the reply of the first still comes', async () => {
    await wait();
    // No time for the page between the two.
    FakeSource.last.onerror?.();
    await outs[0]?.answer();
    await app.begin(ALL, 's2');
    expect(requests()).toHaveLength(1);
    expect([shown(), words()]).toEqual(['42', 'Not sent']);
  });

  test('so does the sign-out', async () => {
    await wait();
    vi.spyOn(api, 'logout').mockResolvedValue(undefined);
    await session.logout();
    await settle();
    session.status = 'signedIn';
    session.role = 'operator';
    await commandPanel.refresh();
    app.has = { 1: { 'i-10': known(40) } };
    await app.connect(ALL, 's2');
    ask('never');
    await select('1');
    expect([shown(), words()]).toEqual(['40', 'Current']);
    await press(plus());
    expect(sent()).toEqual([
      [41, '1 2'],
      [41, '1'],
    ]);
  });

  test('a request that the network fails takes with it what waits', async () => {
    for (const ids of [['1'], MANY]) {
      await wait(ids);
      await outs[0]?.refuse(new Unreachable());
      expect(requests()).toHaveLength(1);
      expect([shown(), words()]).toEqual(['42', ids.length > 1 ? 'Not sent' : 'Not sent, now 40']);
      await goesOn();
      actPost.mockClear();
      outs = [];
      cleanup();
      vi.useRealTimers();
      live.disconnect();
      commandPanel.reset();
    }
  });

  test('a request that nobody answers ends, later than the app may need for it', async () => {
    await wait();
    await pass(19_900);
    expect(words()).toBe('');
    await pass(200);
    expect(requests()).toHaveLength(1);
    expect([shown(), words()]).toEqual(['42', 'Not sent']);
    await goesOn();
  });

  test('it waits longer for more projectors than the app sends to at once', async () => {
    const all = Array.from({ length: 101 }, (_, i) => pj(`${i + 1}`));
    slow = true;
    await open({ ids: MANY });
    FakeSource.last.emit('projectors', all);
    await select(...all.map((p) => p.id));
    for (let i = 0; i < 3; i++) await press(plus());
    await pass(39_900);
    expect(words()).toBe('');
    await pass(200);
    expect(words()).toBe('Not sent');
  });

  test('a reply that comes after a sleep starts nothing', async () => {
    await wait();
    const now = Date.now();
    vi.spyOn(Date, 'now').mockReturnValue(now + 60_000);
    await outs[0]?.answer();
    await settle();
    expect(requests()).toHaveLength(1);
    expect([shown(), words()]).toEqual(['42', 'Not sent']);
    await goesOn();
  });

  test('a yes that took long is the press', async () => {
    slow = true;
    await open({ when: 'always' });
    await press(plus());
    const now = Date.now();
    vi.spyOn(Date, 'now').mockReturnValue(now + 60_000);
    await answer(true);
    expect(sent()).toEqual([[41, '1']]);
  });

  test('another project ends what waits, also one of the same name and projectors', async () => {
    for (const ids of [['1'], MANY]) {
      await wait(ids);
      FakeSource.last.emit('project', { name: 'Hall' });
      await outs[0]?.answer();
      expect(requests()).toHaveLength(1);
      expect(shown()).toBe(ids.length > 1 ? '1 to 63' : '40');
      actPost.mockClear();
      outs = [];
      cleanup();
      vi.useRealTimers();
      live.disconnect();
      commandPanel.reset();
    }
  });

  test('that ends a press too', async () => {
    await open();
    await hold(plus(), 2);
    FakeSource.last.emit('project', { name: 'Hall' });
    await up(plus());
    await settle();
    expect(requests()).toEqual([]);
  });
});

describe('an edit that does not change the command', () => {
  const EDITS: [string, Partial<PanelItem>][] = [
    ['another name', { label: 'Level' }],
    ['the look of a slider', { show: 'slider' }],
    ['another series', { notOn: ['RZ970'] }],
    ['another group to ask by', { confirm: 'power' }],
  ];
  for (const [name, change] of EDITS) {
    test(`${name}: what waits still goes out`, async () => {
      slow = true;
      await open();
      await press(plus());
      await press(plus());
      await edit(panelOf({ ...CONTRAST, ...change }));
      await outs[0]?.answer();
      expect(sent()).toEqual([
        [41, '1'],
        [42, '1'],
      ]);
    });

    test(`${name}: a yes still counts`, async () => {
      await open({ when: 'always' });
      await press(plus());
      await edit(panelOf({ ...CONTRAST, ...change }));
      expect(asked()).not.toBeNull();
      await answer(true);
      expect(sent()).toEqual([[41, '1']]);
    });
  }

  for (const [name, change] of [
    ['another command', { entry: 'brightness' }],
    ['another range', { range: { ...CONTRAST.range, max: 50 } as PanelItem['range'] }],
    ['asks always now', { dangerous: true }],
    ['with a button now', { send: undefined }],
  ] as [string, Partial<PanelItem>][]) {
    test(`but ${name}: nothing more goes out`, async () => {
      slow = true;
      await open();
      await press(plus());
      await press(plus());
      await edit(panelOf({ ...CONTRAST, ...change }));
      await outs[0]?.answer();
      expect(sent()).toEqual([[41, '1']]);
    });
  }

  test('another name does not break a press off', async () => {
    await open();
    const el = plus();
    await hold(el, 2);
    await edit(panelOf({ ...CONTRAST, label: 'Level' }));
    expect(screen.getByRole('button', { name: 'Level: Increase' })).toBe(el);
    await up(el);
    await settle();
    expect(sent()).toEqual([[43, '1']]);
  });
});

describe('a row without a number', () => {
  test('the first press only shows one, however long it is held, and asks nothing', async () => {
    await open({ ids: MANY, when: 'always' });
    await hold(plus(), 5);
    expect([shown(), words()]).toEqual(['40', 'Not sent']);
    await up(plus());
    await settle();
    expect([shown(), words()]).toEqual(['40', 'Not sent']);
    expect(asked()).toBeNull();
    expect(requests()).toEqual([]);
    // Only shown, it is not the tab's own yet.
    expect(commandPanel.ownNumber(CONTRAST)).toBeNull();
  });

  test('without a number of the panel it is the start number', async () => {
    const range = { ...(CONTRAST.range as NonNullable<PanelItem['range']>), value: null };
    panel = panelOf({ ...CONTRAST, range });
    await open({ ids: MANY });
    await press(minus());
    expect([shown(), words()]).toEqual(['32', 'Not sent']);
    expect(commandPanel.ownNumber({ ...CONTRAST, range })).toBeNull();
    await press(minus());
    expect(sent()).toEqual([[31, '1 2']]);
  });

  test('a number that was sent and only left the field is not called unsent', async () => {
    await open({ ids: MANY });
    await press(plus());
    await press(plus());
    expect([shown(), words()]).toEqual(['41', '']);
    await type('');
    await press(plus());
    expect([shown(), words()]).toEqual(['41', '']);
    expect(requests()).toHaveLength(1);
  });

  test('a press held on an emptied field shows the number of the projector, not of the panel', async () => {
    await open({ ids: ['2'] });
    expect(shown()).toBe('20');
    await type('');
    await hold(plus(), 2);
    expect(shown()).toBe('20');
    await up(plus());
    await settle();
    expect([shown(), words()]).toEqual(['20', 'Current']);
    expect(requests()).toEqual([]);
  });

  test('a value that is not known is one too', async () => {
    await open({ has: { 'i-10': notReadable } });
    expect([shown(), words()]).toEqual(['1 to 63', 'Not readable now']);
    await press(plus());
    expect([shown(), words()]).toEqual(['40', 'Not sent']);
    expect(requests()).toEqual([]);
    await press(plus());
    expect(sent()).toEqual([[41, '1']]);
  });

  test('only shown it gives way to the projector number, whenever that comes', async () => {
    await open({ has: { 'i-10': notReadable } });
    await press(plus());
    expect([shown(), words()]).toEqual(['40', 'Not sent']);
    await app.say('1', { 'i-10': { ...notReadable, state: 'unknown' } });
    expect([shown(), words()]).toEqual(['40', 'Not sent']);
    await pass(60_000);
    await app.say('1', { 'i-10': known(12) });
    expect([shown(), words()]).toEqual(['12', 'Current']);
    await press(plus());
    expect(sent()).toEqual([[13, '1']]);
  });

  test('also when it was the number before a question that is cancelled', async () => {
    await open({ has: { 'i-10': notReadable }, when: 'always' });
    await press(plus());
    await press(plus());
    expect(asked()).not.toBeNull();
    await answer(false);
    expect([shown(), words()]).toEqual(['40', 'Not sent']);
    await press(plus());
    await app.say('1', { 'i-10': known(12) });
    // Asked about, it stays; and what it was before is over.
    expect(shown()).toBe('41');
    await answer(false);
    expect([shown(), words()]).toEqual(['12', 'Current']);
    expect(requests()).toEqual([]);
  });

  test('a typed, pressed, sent or refused number does not give way', async () => {
    slow = true;
    await open({ has: { 'i-10': notReadable } });
    await press(plus());
    await type('55');
    await app.say('1', { 'i-10': known(12) });
    expect([shown(), words()]).toEqual(['55', 'Not sent, now 12']);
    await key(field(), 'Escape');
    expect(shown()).toBe('12');

    await app.say('1', { 'i-10': notReadable });
    await press(plus());
    await down(plus());
    await app.say('1', { 'i-10': known(12) });
    expect(shown()).toBe('41');
    await up(plus());
    await settle();
    expect(sent()).toEqual([[41, '1']]);
    await app.say('1', { 'i-10': known(13) });
    expect(shown()).toBe('41');
    await outs[0]?.refuse(new ApiError(409, null));
    await app.say('1', { 'i-10': known(14) });
    expect([shown(), words()]).toEqual(['41', 'Not sent, now 14']);
  });

  test('the shown number itself, once it is sent, does not either', async () => {
    slow = true;
    await open({ has: { 'i-10': notReadable } });
    await press(plus());
    field().focus();
    await key(field(), 'Enter');
    await settle();
    expect(sent()).toEqual([[40, '1']]);
    await app.say('1', { 'i-10': known(12) });
    expect(shown()).toBe('40');
    await outs[0]?.refuse(new Unreachable());
    await app.say('1', { 'i-10': known(14) });
    expect([shown(), words()]).toEqual(['40', 'Not sent, now 14']);
  });

  test('the row says that a request was lost, without a message of the page', async () => {
    for (const [ids, has, words_] of [
      [['1'], { 'i-10': notReadable }, 'Not sent'],
      [['1'], undefined, 'Not sent, now 40'],
      [MANY, undefined, 'Not sent'],
    ] as const) {
      slow = true;
      await open({ ids: [...ids], has });
      if (shown() === '0 to 100') await press(plus());
      await press(plus());
      await outs[0]?.refuse(new Unreachable());
      expect(words()).toBe(words_);
      expect(control.toast).toBeNull();
      actPost.mockClear();
      outs = [];
      cleanup();
      vi.useRealTimers();
      live.disconnect();
      commandPanel.reset();
    }
  });

  test('a lost number whose row shows another selection by now is said by the page', async () => {
    slow = true;
    await open({ ids: MANY });
    await press(plus());
    await press(plus());
    selection.set(new Set(['1']));
    await settle();
    await outs[0]?.refuse(new Unreachable());
    expect(control.toast).toEqual({ text: 'Not sent, the app cannot be reached', ok: false });
  });

  test('Enter sends the shown number itself', async () => {
    await open({ ids: MANY });
    field().focus();
    await key(field(), 'Enter');
    expect(requests()).toEqual([]);
    await key(field(), 'ArrowUp');
    await keyUp(field(), 'ArrowUp');
    await settle();
    expect(shown()).toBe('40');
    await key(field(), 'Enter');
    await settle();
    expect(sent()).toEqual([[40, '1 2']]);
    // Sent once: Enter again does nothing.
    await key(field(), 'Enter');
    await settle();
    expect(requests()).toHaveLength(1);
  });

  test('after a send the number stays and every press sends, until the selection changes', async () => {
    await open({ ids: MANY });
    await press(plus());
    await press(plus());
    expect([shown(), words()]).toEqual(['41', '']);
    await press(plus());
    expect(sent()).toEqual([
      [41, '1 2'],
      [42, '1 2'],
    ]);
    await select('1', '3');
    expect([shown(), words()]).toEqual(['1 to 63', '']);
  });

  for (const kind of ['mouse', 'touch'] as const) {
    test(`a click on the empty line shows the number at its own place (${kind})`, async () => {
      panel = panelOf(SLIDER);
      await open({ ids: MANY, touch: kind === 'touch' });
      expect(slider().querySelector('.thumb')).toBeNull();
      await press(slider(), at(xOf(10), 210, kind));
      expect([shown(), words()]).toEqual(['40', 'Not sent']);
      // With a thumb the line does nothing.
      await press(slider(), at(xOf(10), 210, kind));
      await press(slider(), at(xOf(10), 210, kind));
      expect(shown()).toBe('40');
      expect(requests()).toEqual([]);
    });
  }

  test('a click that moved away, or was for others, shows none', async () => {
    panel = panelOf(SLIDER);
    await open({ ids: MANY });
    await down(slider(), at(150));
    await fireEvent.pointerMove(slider(), at(170));
    await fireEvent.pointerMove(slider(), at(190));
    await up(slider(), at(190));
    expect(shown()).toBe('1 to 63');
    await down(slider(), at(150));
    await select('1', '3');
    await up(slider(), at(150));
    expect(shown()).toBe('1 to 63');
  });

  for (const text of ['', '-']) {
    test(`with ${text === '' ? 'nothing' : 'an unfinished number'} in the field a press brings the number back`, async () => {
      const range = { ...(CONTRAST.range as NonNullable<PanelItem['range']>), min: -63 };
      panel = panelOf({ ...SLIDER, range }, { ...CONTRAST, range, id: 'i-20', label: 'Twin' });
      for (const ids of [['1'], MANY]) {
        await open({ ids });
        if (ids.length > 1) {
          await press(slider(), at(150));
          await press(plus('Twin'));
        }
        await type(text);
        await press(slider(), at(150));
        expect(shown()).toBe('40');
        await type(text, 'Twin');
        await press(plus('Twin'));
        expect(shown('Twin')).toBe('40');
        await type(text, 'Twin');
        await key(field('Twin'), 'ArrowUp');
        await keyUp(field('Twin'), 'ArrowUp');
        await settle();
        expect(shown('Twin')).toBe('40');
        expect(requests()).toEqual([]);
        await key(field('Twin'), 'ArrowUp');
        await keyUp(field('Twin'), 'ArrowUp');
        await settle();
        expect(sent()).toEqual([[41, ids.join(' ')]]);
        actPost.mockClear();
        cleanup();
        vi.useRealTimers();
        live.disconnect();
        commandPanel.reset();
      }
    });
  }

  test('with none selected a press does nothing', async () => {
    await open({ ids: [] });
    expect(shown()).toBe('1 to 63');
    await press(plus());
    await type('50');
    await key(field(), 'Enter');
    await settle();
    expect(shown()).toBe('1 to 63');
    expect(requests()).toEqual([]);
  });

  test('that no selected projector takes is off', async () => {
    panel = panelOf({ ...CONTRAST, notOn: ['RQ35K'] }, { ...SLIDER, id: 'i-20', label: 'Twin' });
    await open();
    expect(plus().disabled).toBe(true);
    await press(plus());
    expect(field().disabled).toBe(true);
    expect(requests()).toEqual([]);
  });
});

describe('while the first answer after a selection is awaited', () => {
  const awaited: PanelValue = { state: 'awaited', option: null, number: null, sent: null };
  /** The app has answered the request, and the projector has not. */
  const wait = (more = {}) => open({ has: {}, ...more });

  test('a press does nothing, and shows no number; the buttons look as ever', async () => {
    panel = panelOf(CONTRAST, { ...SLIDER, id: 'i-20', label: 'Twin' });
    await wait();
    expect([shown(), words()]).toEqual(['1 to 63', '']);
    expect([plus().disabled, minus().disabled]).toEqual([false, false]);
    await press(plus());
    await press(minus());
    await fireEvent.click(plus(), { detail: 0 });
    field().focus();
    await key(field(), 'ArrowUp');
    await keyUp(field(), 'ArrowUp');
    const line = screen.getByRole('slider', { name: /^Twin/ });
    for (const kind of ['mouse', 'touch'] as const) await press(line, at(150, 210, kind));
    await settle();
    expect([shown(), words()]).toEqual(['1 to 63', '']);
    expect([shown('Twin'), words('Twin')]).toEqual(['1 to 63', '']);
    expect(requests()).toEqual([]);
    expect(plus().disabled).toBe(false);
  });

  test('it is said after 1 s, and what is typed says for itself', async () => {
    panel = panelOf(CONTRAST, { ...SLIDER, id: 'i-20', label: 'Twin' });
    await wait();
    await select();
    await select('1');
    await pass(999);
    expect([words(), words('Twin')]).toEqual(['', '']);
    await pass(1);
    expect([words(), words('Twin')]).toEqual(['Reading', 'Reading']);
    await press(plus());
    expect([shown(), words(), requests().length]).toEqual(['1 to 63', 'Reading', 0]);
    await type('45');
    expect(words()).toBe('Not sent');
    await key(field(), 'Enter');
    await settle();
    expect(sent()).toEqual([[45, '1']]);
    expect(words()).toBe('');
    await app.say('1', { 'i-10': known(45) });
    expect([words(), words('Twin')]).toEqual(['Current', 'Reading']);
  });

  test('also when something else was sent to it meanwhile', async () => {
    await wait({
      has: { 'i-10': { ...awaited, sent: { option: null, number: 41, outcome: 'awaited' } } },
    });
    await press(plus());
    expect(shown()).toBe('1 to 63');
    expect(requests()).toEqual([]);
  });

  for (const [name, value, text] of [
    ['its number', known(20), '20'],
    ['that it cannot be read', notReadable, '1 to 63'],
  ] as const) {
    test(`nor when the answer comes under it: ${name}`, async () => {
      panel = panelOf(CONTRAST, { ...SLIDER, id: 'i-20', label: 'Twin' });
      const answered = () => app.say('1', { 'i-10': value, 'i-20': value });

      await wait();
      await down(plus());
      await pass(200);
      await answered();
      await pass(2000);
      expect(shown()).toBe(text);
      await up(plus());
      await fireEvent.click(plus(), { detail: 1 });
      await settle();
      expect(shown()).toBe(text);

      await app.say('1', {});
      plus().focus();
      await key(plus(), 'Enter');
      await answered();
      await key(plus(), 'Enter', { repeat: true });
      await keyUp(plus(), 'Enter');
      await app.say('1', {});
      field().focus();
      await key(field(), 'ArrowUp');
      await answered();
      await key(field(), 'ArrowUp', { repeat: true });
      await keyUp(field(), 'ArrowUp');
      await settle();
      expect(shown()).toBe(text);

      for (const kind of ['mouse', 'touch'] as const) {
        await app.say('1', {});
        const line = screen.getByRole('slider', { name: /^Twin/ });
        const x = xOf(20);
        await down(line, at(x, 210, kind));
        await answered();
        await fireEvent.pointerMove(line, at(x + 10, 210, kind));
        await fireEvent.pointerMove(line, at(x + 40, 210, kind));
        await up(line, at(x + 40, 210, kind));
        await settle();
        expect(shown('Twin')).toBe(text);
        await app.say('1', {});
        await down(line, at(x, 210, kind));
        await answered();
        await up(line, at(x, 210, kind));
        await settle();
        expect(shown('Twin')).toBe(text);
      }
      expect(requests()).toEqual([]);
      // Pressed anew it counts.
      await press(plus());
      expect(shown()).toBe(value === notReadable ? '40' : '21');
    });
  }

  test('typing works, and Enter sends the typed number', async () => {
    slow = true;
    await wait();
    await type('55');
    expect([shown(), words()]).toEqual(['55', 'Not sent']);
    await key(field(), 'Enter');
    await settle();
    expect(sent()).toEqual([[55, '1']]);
    await app.say('1', { 'i-10': known(20) });
    expect(shown()).toBe('55');
  });

  test('typed text stays when the answer comes', async () => {
    await wait();
    await type('55');
    await app.say('1', { 'i-10': known(20) });
    expect([shown(), words()]).toEqual(['55', 'Not sent, now 20']);
    await press(plus());
    expect(sent()).toEqual([[56, '1']]);
  });

  test('several selected await nothing', async () => {
    await wait({ ids: ['1', '4'] });
    await press(plus());
    expect(shown()).toBe('40');
    await press(plus());
    expect(sent()).toEqual([[41, '1 4']]);
  });

  /** The row works again: a press shows a number, the next one sends. */
  const works = async () => {
    await press(plus());
    expect(shown()).toBe('40');
    await press(plus());
    expect(sent()).toEqual([[41, '1']]);
  };
  /** Waits for a request that is not answered by itself. */
  const ask1 = async () => {
    await open({ ids: ['2'] });
    app.has = null;
    await select('1');
    await press(plus());
    expect(shown()).toBe('1 to 63');
    expect(app.last.projector).toBe('1');
  };

  describe('ends', () => {
    test('when the app says that the value cannot be read', async () => {
      await wait();
      await app.say('1', { 'i-10': notReadable });
      await works();
    });

    test('when the value is none of the item values', async () => {
      await wait();
      await app.say('1', { 'i-10': { ...notReadable, state: 'unknown' } });
      await works();
    });

    test('when the request fails, and stays ended while it is made again', async () => {
      for (const fail of [() => app.last.fail(), () => app.last.refuse(500)]) {
        await ask1();
        await fail();
        await pass(2100);
        await works();
        await fail();
        actPost.mockClear();
        cleanup();
        vi.useRealTimers();
        live.disconnect();
        commandPanel.reset();
      }
    });

    for (const status of [400, 403, 404, 409]) {
      test(`when the app refuses the request with ${status}`, async () => {
        await ask1();
        await app.last.refuse(status);
        await works();
      });
    }

    test('when the app does not have the projector', async () => {
      await ask1();
      await app.last.answer(app.word(null));
      await works();
    });

    test('5 s after a request that nobody answers', async () => {
      await ask1();
      await pass(4900);
      await press(plus());
      expect(shown()).toBe('1 to 63');
      await pass(200);
      await works();
      // An answer still counts.
      await app.last.answer(app.word('1', { 'i-10': known(20) }));
      expect(panelValues.value('i-10')).toEqual(known(20));
    });

    test('for the next projector as well, behind that request', async () => {
      await ask1();
      await pass(5100);
      await select('2');
      await press(plus());
      expect(shown()).toBe('40');
      await app.last.answer(app.word('1', {}));
      // Its own request is out by now, and its number is about to come.
      expect(app.last.projector).toBe('2');
      await app.last.answer(app.word('2', { 'i-10': known(20) }));
      expect([shown(), words()]).toEqual(['20', 'Current']);
      expect(requests()).toEqual([]);
    });

    test('a failure of the one before says nothing about the next', async () => {
      await ask1();
      await select('2');
      await app.last.fail();
      await press(plus());
      expect(shown()).toBe('1 to 63');
    });

    test('with an app that comes back and does not read values', async () => {
      await wait();
      await app.drop();
      await press(plus());
      expect(shown()).toBe('1 to 63');
      await app.begin(ALL, null);
      await pass(4900);
      await press(plus());
      expect(shown()).toBe('1 to 63');
      await pass(200);
      await works();
    });

    test('with the connection back: asked and awaited anew', async () => {
      await wait();
      await app.drop();
      app.has = { 1: { 'i-10': known(40) } };
      await app.begin(ALL, 's2');
      expect(shown()).toBe('40');
      await press(plus());
      expect(sent()).toEqual([[41, '1']]);
    });
  });
});

describe('typing', () => {
  const LEAVES: [string, () => Promise<unknown>][] = [
    ['Escape', () => key(field(), 'Escape')],
    [
      'Tab',
      async () => {
        plus().focus();
      },
    ],
    ['a click elsewhere', () => fireEvent.pointerDown(document.body)],
    ['another window', () => fireEvent.blur(field())],
  ];
  for (const [name, leave] of LEAVES) {
    test(`${name} brings the earlier number back, and nothing is kept`, async () => {
      for (const ids of [['1'], MANY]) {
        await open({ ids });
        if (ids.length > 1) await press(plus());
        await type('55');
        expect(words()).toBe(ids.length > 1 ? 'Not sent' : 'Not sent, now 40');
        await leave();
        await settle();
        expect(shown()).toBe('40');
        expect(requests()).toEqual([]);
        expect(commandPanel.ownNumber(CONTRAST)).toBeNull();
        cleanup();
        vi.useRealTimers();
        live.disconnect();
      }
    });
  }

  test('- and + count from the typed number', async () => {
    await open();
    await type('50');
    await press(plus());
    expect(sent()).toEqual([[51, '1']]);
  });

  test('so does the thumb', async () => {
    panel = panelOf(SLIDER);
    await open();
    await type('50');
    await down(slider(), at(xOf(50)));
    expect(shown()).toBe('50');
    await fireEvent.pointerMove(slider(), at(xOf(52)));
    await up(slider(), at(xOf(52)));
    await settle();
    expect(sent()).toEqual([[52, '1']]);
  });

  test('a number out of the range is held to it', async () => {
    await open();
    await type('99');
    await key(field(), 'Enter');
    await settle();
    expect(sent()).toEqual([[63, '1']]);
    await type('0');
    await press(minus());
    expect(requests()).toHaveLength(1);
  });

  test('a held Enter sends once, and after it once more does nothing', async () => {
    await open();
    await type('55');
    await key(field(), 'Enter');
    await key(field(), 'Enter', { repeat: true });
    await key(field(), 'Enter', { repeat: true });
    await keyUp(field(), 'Enter');
    await gotThrough(55);
    await key(field(), 'Enter');
    await settle();
    expect(sent()).toEqual([[55, '1']]);
  });

  test('ends a press, whose release sends nothing: the text waits for Enter', async () => {
    await open();
    field().focus();
    await key(field(), 'ArrowUp');
    await fireEvent.input(field(), { target: { value: '5' } });
    await key(field(), 'ArrowUp', { repeat: true });
    await keyUp(field(), 'ArrowUp');
    await settle();
    expect([shown(), requests()]).toEqual(['5', []]);

    await down(plus());
    await fireEvent.input(field(), { target: { value: '7' } });
    await pass(1000);
    await up(plus());
    await settle();
    expect([shown(), requests()]).toEqual(['7', []]);
    await key(field(), 'Enter');
    await settle();
    expect(sent()).toEqual([[7, '1']]);
  });
});

describe('the question', () => {
  test('Cancel brings the earlier number back, and the next press asks again', async () => {
    await open({ when: 'always' });
    await press(plus());
    expect(asked()).not.toBeNull();
    expect([shown(), words()]).toEqual(['41', 'Not sent, now 40']);
    await answer(false);
    expect([shown(), words()]).toEqual(['40', 'Current']);
    await press(plus());
    expect(asked()).not.toBeNull();
    expect(requests()).toEqual([]);
  });

  test('with several the shown number is back, with the word it had', async () => {
    await open({ ids: MANY, when: 'always' });
    await press(plus());
    await press(plus());
    await answer(false);
    expect([shown(), words()]).toEqual(['40', 'Not sent']);
    await press(plus());
    await answer(true);
    expect([shown(), words()]).toEqual(['41', '']);
    // Asked again under a new policy: this time the earlier number was sent.
    ask('twoOrMore');
    await settle();
    await press(plus());
    await answer(false);
    expect([shown(), words()]).toEqual(['41', '']);
    expect(sent()).toEqual([[41, '1 2']]);
  });

  test('nothing runs on or counts behind it', async () => {
    await open({ when: 'always' });
    await hold(plus(), 3);
    await up(plus());
    await settle();
    expect(asked()).not.toBeNull();
    await pass(1000);
    expect(shown()).toBe('44');
    await press(plus());
    await press(minus());
    field().focus();
    await key(field(), 'ArrowUp');
    await keyUp(field(), 'ArrowUp');
    expect(shown()).toBe('44');
    await answer(true);
    expect(sent()).toEqual([[44, '1']]);
  });

  test('the second half of a double click on its button is no press', async () => {
    await open({ when: 'always' });
    await press(plus());
    await pass(600);
    await fireEvent.click(within(asked() as HTMLElement).getByRole('button', { name: 'Set' }));
    await settle();
    expect(sent()).toEqual([[41, '1']]);
    await press(plus());
    expect([shown(), requests().length]).toEqual(['41', 1]);
    await pass(600);
    await press(plus());
    expect(sent().at(-1)).toEqual([42, '1']);
  });

  test('a key that is still down from the answer presses nothing', async () => {
    await open({ when: 'always' });
    plus().focus();
    await key(plus(), 'Enter');
    await keyUp(plus(), 'Enter');
    await pass(600);
    control.confirm();
    await settle();
    await pass(600);
    expect(sent()).toEqual([[41, '1']]);
    plus().focus();
    await key(plus(), 'Enter', { repeat: true });
    await key(plus(), 'Enter', { repeat: true });
    await keyUp(plus(), 'Enter');
    await settle();
    expect(requests()).toHaveLength(1);
  });

  test('goes to those it named, also when others are selected by then', async () => {
    await open({ ids: MANY, when: 'always' });
    await press(plus());
    await press(plus());
    await select('3');
    await answer(true);
    expect(sent()).toEqual([[41, '1 2']]);
    expect([shown(), words()]).toEqual(['30', 'Current']);
  });
});

describe('one yes for the selection', () => {
  const yes = async (name?: Name) => {
    await press(plus(name));
    await answer(true);
  };

  test('counts for all numbers of the group', async () => {
    await open({ when: 'always' });
    await yes();
    await press(plus('Brightness'));
    expect(asked()).toBeNull();
    expect(sent()).toEqual([
      [41, '1'],
      [21, '1'],
    ]);
  });

  test('counts for selected projectors that are out of sight, as long as they are selected', async () => {
    await open({ ids: MANY, when: 'never' });
    view.search = 'PJ-1';
    await settle();
    await press(plus());
    await press(plus());
    expect(asked()?.textContent).toContain('10.0.0.2');
    await answer(true);
    await press(plus());
    expect(asked()).toBeNull();
    // Nor does the search change whom it was given for.
    view.search = '';
    await settle();
    await press(plus());
    expect(asked()).toBeNull();
    expect(sent().at(-1)).toEqual([43, '1 2']);
    await select('1', '3');
    view.search = 'PJ-1';
    await settle();
    await press(plus());
    await press(plus());
    expect(asked()?.textContent).toContain('10.0.0.3');
  });

  test('not for others, but still for these after only looking at others', async () => {
    await open({ when: 'always' });
    await yes();
    await select('2');
    await press(plus());
    expect(asked()).not.toBeNull();
    await answer(false);
    await select('1');
    await press(plus());
    expect(asked()).toBeNull();
    // A yes for others takes its place.
    await select('2');
    await yes();
    await select('1');
    await press(plus());
    expect(asked()).not.toBeNull();
  });

  test('ends when the projector gets another address', async () => {
    await open({ when: 'always' });
    await yes();
    await press(plus());
    expect(asked()).toBeNull();
    actPost.mockClear();
    FakeSource.last.emit('projectors', [pj('1', '10.0.9.9'), pj('2'), pj('3')]);
    await settle();
    await press(plus());
    expect(asked()?.textContent).toContain('10.0.9.9');
    expect(sent()).toEqual([]);
  });

  test('ends with a change of the policy and with the sign-in', async () => {
    await open({ when: 'always' });
    await yes();
    confirmations.fromStream({ ...confirmations.value, power: 'never' });
    await press(plus());
    expect(asked()).not.toBeNull();
    await answer(true);
    control.reset();
    await press(plus());
    expect(asked()).not.toBeNull();
  });

  test('does not free the lens steps, nor they the numbers', async () => {
    await open({ when: 'always' });
    confirmations.fromStream({ ...confirmations.value, lensSteps: 'always' });
    const lens = () => control.request(act.lensStep('shiftH', true, 'normal'), (c) => c);
    await yes();
    expect(lens()).toBe(false);
    control.confirm();
    await settle();
    await pass(600);
    expect(lens()).toBe(true);
    // Each keeps its own.
    await press(plus());
    expect(asked()).toBeNull();

    await select('2');
    expect(lens()).toBe(false);
    control.confirm();
    await settle();
    await pass(600);
    await press(plus());
    expect(asked()).not.toBeNull();
  });

  test('Set asks every time, also with that yes, and gives none', async () => {
    panel = panelOf(CONTRAST, { ...BRIGHTNESS, send: undefined });
    await open({ when: 'always' });
    const set = () => within(row('Brightness')).getByRole('button', { name: 'Set' });
    for (let i = 0; i < 2; i++) {
      await fireEvent.click(set());
      expect(asked()).not.toBeNull();
      await answer(true);
    }
    await press(plus());
    expect(asked()).not.toBeNull();
    await answer(true);
    await fireEvent.click(set());
    expect(asked()).not.toBeNull();
  });

  test('a dangerous one asks every time and gives no yes', async () => {
    panel = panelOf({ ...CONTRAST, dangerous: true }, BRIGHTNESS);
    await open({ when: 'always' });
    for (let i = 0; i < 2; i++) {
      await press(plus());
      expect(asked()).not.toBeNull();
      await answer(true);
    }
    await press(plus('Brightness'));
    expect(asked()).not.toBeNull();
  });
});

describe('the end of the range', () => {
  test('the button there is off, and a key or a thumb that changes nothing sends nothing', async () => {
    panel = panelOf(SLIDER, TWIN);
    await open({ has: { 'i-10': known(63), 'i-20': known(63) } });
    expect(plus('Twin').disabled).toBe(true);
    slider().focus();
    await key(slider(), 'ArrowUp');
    await keyUp(slider(), 'ArrowUp');
    await down(slider(), at(xOf(63)));
    await fireEvent.pointerMove(slider(), at(xOf(50)));
    await fireEvent.pointerMove(slider(), at(5000));
    await up(slider(), at(5000));
    await settle();
    expect(requests()).toEqual([]);
    expect([shown(), words()]).toEqual(['63', 'Current']);
  });
});

test('a screen reader press is a whole one', async () => {
  await open();
  await fireEvent.click(plus(), { detail: 0 });
  await settle();
  expect(sent()).toEqual([[41, '1']]);
  await gotThrough(41);
  expect(field().getAttribute('aria-label')).toBe('Contrast');
});

test('Space on + sends once, without the click of the browser', async () => {
  await open();
  plus().focus();
  expect(await key(plus(), ' ')).toBe(false);
  await key(plus(), ' ', { repeat: true });
  expect(await keyUp(plus(), ' ')).toBe(false);
  await settle();
  expect(sent()).toEqual([[42, '1']]);
});

test('an arrow with Ctrl or Cmd is no step, and the lens does not hear of it', async () => {
  panel = panelOf(SLIDER);
  await open();
  slider().focus();
  await key(slider(), 'ArrowUp', { ctrlKey: true });
  await key(slider(), 'ArrowUp', { metaKey: true });
  await keyUp(slider(), 'ArrowUp');
  await settle();
  expect(shown()).toBe('40');
  expect(requests()).toEqual([]);
});

test('what is sent is this tab own number from then on', async () => {
  slow = true;
  await open();
  await down(plus());
  await pass(1000);
  expect(commandPanel.ownNumber(CONTRAST)).toBeNull();
  await up(plus());
  flushSync();
  expect(commandPanel.ownNumber(CONTRAST)).toBe(sent()[0]?.[0]);
});

describe('a sent number that another one replaced, several selected', () => {
  /** A `panelSent` of the app: [projector] took [value], the [seq]th number that got through. */
  const landed = async (value: number, seq: number, projector = '1', entry = 'contrast') => {
    FakeSource.last.emit('panelSent', { entry, projector, value, seq });
    await settle();
  };
  const reply = (seq: number, more: Partial<DispatchResult> = {}) =>
    got({ ok: 2, total: 2, seq, ...more });
  const row_ = (name?: Name) => [shown(name), words(name)];
  const GONE = ['1 to 63', ''];

  /** An empty row first shows a number, and the next press sends one more. */
  async function send41(name?: Name) {
    if (shown(name) === '1 to 63') await press(plus(name));
    const from = Number(shown(name));
    await press(plus(name));
    return from + 1;
  }

  /** Both projectors took [value], as the [seq]th number and the next one. */
  const both = async (value: number, seq: number) => {
    await landed(value, seq);
    await landed(value, seq + 1, '2');
  };
  /** The reply of a number that projector 2 missed. */
  const missed = (seq: number) => reply(seq, { ok: 1, failed: [{ id: '2', name: 'PJ-2' }] });

  /** 41 has got to both. */
  async function sent41() {
    slow = true;
    await open({ ids: MANY });
    expect(await send41()).toBe(41);
    await outs[0]?.answer(reply(2));
    await both(41, 1);
    expect(row_()).toEqual(['41', '']);
  }

  /** 41 is under way, and 42 waits behind it. */
  async function sending41And42() {
    slow = true;
    await open({ ids: MANY });
    await send41();
    await press(plus());
  }

  test('the row lets go of it, and the next press only shows a number', async () => {
    await sent41();
    await landed(50, 3);
    expect(row_()).toEqual(GONE);
    await press(plus());
    expect(words()).toBe('Not sent');
    expect(requests()).toHaveLength(1);
  });

  test('not for the same number, a projector not selected or another command', async () => {
    await sent41();
    await landed(41, 3);
    await landed(50, 4, '3');
    await landed(50, 5, '1', 'brightness');
    expect(row_()).toEqual(['41', '']);
    await landed(50, 6, '2');
    expect(row_()).toEqual(GONE);
  });

  test('its own numbers that come late do not clear the next one', async () => {
    await sending41And42();
    await outs[0]?.answer(reply(2));
    await outs[1]?.answer(reply(4));
    await both(41, 1);
    await both(42, 3);
    expect(sent()).toEqual([
      [41, '1 2'],
      [42, '1 2'],
    ]);
    expect(row_()).toEqual(['42', '']);
  });

  test('one that comes while its own is under way is judged when that is over', async () => {
    slow = true;
    await open({ ids: MANY });
    await send41();
    await both(41, 1);
    await landed(50, 3);
    expect(shown()).toBe('41');
    await outs[0]?.answer(reply(2));
    expect(row_()).toEqual(GONE);
  });

  test('one that was there before its own leaves it, also when the reply is first', async () => {
    slow = true;
    await open({ ids: MANY });
    await send41();
    await landed(50, 1);
    await outs[0]?.answer(reply(3));
    expect(row_()).toEqual(['41', '']);
    await both(41, 2);
    expect(row_()).toEqual(['41', '']);
  });

  test('its own number that one projector missed leaves the row', async () => {
    await sending41And42();
    await outs[0]?.answer(reply(2));
    await both(41, 1);
    await outs[1]?.answer(missed(3));
    await landed(42, 3);
    expect(row_()).toEqual(['42', '']);
  });

  test.each(['the events', 'the reply'])(
    'a number of another where its own was missed, %s first',
    async (first) => {
      await sending41And42();
      const events = async () => {
        await landed(60, 3, '2');
        await landed(42, 4);
      };
      await both(41, 1);
      // Before 42 goes out: the count of its reply is above this one.
      if (first === 'the events') await events();
      await outs[0]?.answer(reply(2));
      await outs[1]?.answer(missed(4));
      if (first === 'the reply') await events();
      expect(row_()).toEqual(GONE);
    },
  );

  test('a number sent in an earlier run is one of another again', async () => {
    await sent41();
    await press(plus());
    await landed(41, 3, '2');
    await landed(42, 4);
    await outs[1]?.answer(missed(4));
    expect(row_()).toEqual(GONE);
  });

  test('what a projector got before the run is not judged', async () => {
    await sent41();
    await press(plus());
    await landed(42, 3);
    await outs[1]?.answer(missed(3));
    expect(row_()).toEqual(['42', '']);
  });

  test('another item of the same command within the run is another one', async () => {
    slow = true;
    await open({ ids: MANY });
    await send41();
    await press(plus('Twin'));
    await press(minus('Twin'));
    await outs[0]?.answer(reply(2));
    await both(41, 1);
    await outs[1]?.answer(reply(4));
    await both(39, 3);
    expect(row_()).toEqual(GONE);
    expect(row_('Twin')).toEqual(['39', '']);
  });

  test('a press that is under way is not disturbed', async () => {
    await sent41();
    await down(plus());
    await landed(50, 3);
    expect(shown()).toBe('42');
    await up(plus());
    await settle();
    expect(sent().at(-1)).toEqual([42, '1 2']);
  });

  test('nor is a number that was only shown, or that got to none', async () => {
    slow = true;
    await open({ ids: MANY });
    await press(plus());
    await landed(50, 1);
    expect(row_()).toEqual(['40', 'Not sent']);
    await press(plus());
    await outs[0]?.answer(reply(1, { ok: 0 }));
    await landed(50, 2);
    expect(row_()).toEqual(['41', 'Not sent']);
  });

  test('another item of the same command replaces it too', async () => {
    await sent41();
    // The twin shows the panel's number, 40, and sends one less.
    await press(plus('Twin'));
    await press(minus('Twin'));
    expect(sent().at(-1)).toEqual([39, '1 2']);
    await outs[1]?.answer(reply(4));
    await both(39, 3);
    expect(row_()).toEqual(GONE);
    expect(row_('Twin')).toEqual(['39', '']);
  });

  test('a question that is cancelled does not bring it back', async () => {
    await sent41();
    ask('always');
    await settle();
    await press(plus());
    await landed(50, 3);
    expect(shown()).toBe('42');
    await answer(false);
    expect(row_()).toEqual(GONE);
    expect(requests()).toHaveLength(1);
  });

  test('a page that was away lets go of it', async () => {
    await sent41();
    await app.drop();
    await app.begin(ALL, 's2');
    expect(row_()).toEqual(GONE);
  });

  test('but not with an app that says nothing of the numbers', async () => {
    await open({ ids: MANY });
    await send41();
    await app.drop();
    await app.begin(ALL, 's2');
    expect(row_()).toEqual(['41', '']);
  });

  test('a row with the one selected projector own value is as it was', async () => {
    slow = true;
    await open({ has: { 'i-10': notReadable } });
    await send41();
    await outs[0]?.answer(got({ seq: 2 }));
    const before = row_();
    await landed(50, 3);
    expect(row_()).toEqual(before);
  });

  /** 41 has got to the one projector, of an item whose value cannot be asked. */
  async function sent41Unasked() {
    slow = true;
    panel = panelOf({ ...CONTRAST, hasValue: false });
    await open();
    await send41();
    await outs[0]?.answer(got({ seq: 1 }));
    await landed(41, 1);
    expect(row_()).toEqual(['41', '']);
  }

  test('with one projector a row with nothing to ask lets go as well', async () => {
    await sent41Unasked();
    await landed(50, 2);
    expect(row_()).toEqual(GONE);
  });

  test('and does after a new stream', async () => {
    await sent41Unasked();
    await app.drop();
    await app.begin(ALL, 's2');
    expect(row_()).toEqual(GONE);
  });

  /**
   * 42 is under way while the stream is lost and another one begins. Its reply
   * had reached the page already: giving the request up does not take it back.
   */
  async function away42() {
    await sent41();
    actPost.mockImplementation(
      (request) =>
        new Promise((done) => {
          const answer = (result = got()) => (done(result), settle());
          outs.push({ request, answer, refuse: () => Promise.resolve() });
        }),
    );
    await press(plus());
    await app.drop();
    await app.begin(ALL, 's2');
    expect(shown()).toBe('42');
  }

  test('one under way while there was no stream is let go once it is over', async () => {
    await away42();
    await outs[1]?.answer(reply(4));
    expect(row_()).toEqual(GONE);
    await press(plus());
    expect(words()).toBe('Not sent');
    expect(requests()).toHaveLength(2);
  });

  test('the count of an app that was started anew is not hidden by an old reply', async () => {
    await away42();
    await outs[1]?.answer(reply(90));
    const next = await send41();
    await outs[2]?.answer(reply(2));
    await both(next, 1);
    expect(row_()).toEqual([String(next), '']);
    await landed(50, 3);
    expect(row_()).toEqual(GONE);
  });

  test.each(['the old reply', 'the new reply'])(
    'one pressed after the new stream is judged as usual, %s first',
    async (first) => {
      await away42();
      await press(plus());
      expect(sent().at(-1)).toEqual([43, '1 2']);
      const old = async () => outs[1]?.answer(reply(90));
      if (first === 'the old reply') await old();
      await outs[2]?.answer(reply(2));
      await both(43, 1);
      if (first === 'the new reply') await old();
      expect(row_()).toEqual(['43', '']);
      await landed(50, 3);
      expect(row_()).toEqual(GONE);
    },
  );

  test('one that got to none while there was no stream stays as not sent', async () => {
    await away42();
    await outs[1]?.answer(reply(4, { ok: 0 }));
    expect(row_()).toEqual(['42', 'Not sent']);
  });

  test('one of an app that says nothing of the numbers stays', async () => {
    await away42();
    await outs[1]?.answer(got({ ok: 2, total: 2 }));
    expect(row_()).toEqual(['42', '']);
  });
});

describe('a press while the app is away says that nothing was sent', () => {
  const UNREACHED = { text: 'Not sent, the app cannot be reached', ok: false };
  let told: MockInstance<typeof control.notify>;
  const toasts = () => told.mock.calls.map((c) => c[0]);

  const away = async (options: Parameters<typeof open>[0] = {}) => {
    await open(options);
    await app.drop();
    told = vi.spyOn(control, 'notify');
  };
  /** Two projectors hold 40, sent from here, so the row keeps it while away. */
  const awayAt40 = async (options: Parameters<typeof open>[0] = {}) => {
    await open({ ids: MANY, ...options });
    await type('40');
    await key(field(), 'Enter');
    await settle();
    field().blur();
    actPost.mockClear();
    await app.drop();
    told = vi.spyOn(control, 'notify');
  };
  /** Once it is back nothing from before goes out. */
  const back = async () => {
    await app.begin(ALL, 's2');
    await pass(60_000);
    expect(requests()).toHaveLength(0);
  };

  test('once for each press of + and -, and the number stays', async () => {
    await awayAt40();
    await press(plus());
    expect(toasts()).toEqual([UNREACHED]);
    await press(minus());
    expect(toasts()).toEqual([UNREACHED, UNREACHED]);
    expect([shown(), words()]).toEqual(['40', '']);
    await back();
  });

  test('also on a row without a number, which stays without one', async () => {
    await away();
    await press(plus());
    expect(toasts()).toEqual([UNREACHED]);
    expect(shown()).toBe('1 to 63');
    await back();
  });

  test('once for a held button, however long', async () => {
    await awayAt40();
    await hold(plus(), 10);
    expect(shown()).toBe('40');
    await up(plus());
    await settle();
    expect(toasts()).toEqual([UNREACHED]);
    await back();
  });

  test('not for a mouse let go somewhere else', async () => {
    await away();
    await down(plus());
    await up(plus(), at(900, 900));
    await settle();
    expect(toasts()).toEqual([]);
  });

  test('not for a finger that only scrolls over the button', async () => {
    await away({ touch: true });
    await down(plus(), at(110, 210, 'touch'));
    await fireEvent.pointerMove(plus(), at(110, 260, 'touch'));
    await up(plus(), at(110, 260, 'touch'));
    await down(plus(), at(110, 210, 'touch'));
    await fireEvent.pointerCancel(plus(), at(110, 210, 'touch'));
    await settle();
    expect(toasts()).toEqual([]);
  });

  test('once for a held arrow key', async () => {
    await awayAt40();
    field().focus();
    await key(field(), 'ArrowUp');
    for (let i = 0; i < 4; i++) await key(field(), 'ArrowUp', { repeat: true });
    await keyUp(field(), 'ArrowUp');
    await settle();
    expect(toasts()).toEqual([UNREACHED]);
    expect(shown()).toBe('40');
    await back();
  });

  test('for a typed number with Enter', async () => {
    await awayAt40();
    await type('55');
    await key(field(), 'Enter');
    await settle();
    expect(toasts()).toEqual([UNREACHED]);
    expect(shown()).toBe('40');
    await back();
  });

  test('not for Enter with nothing typed', async () => {
    await awayAt40();
    field().focus();
    await key(field(), 'Enter');
    await settle();
    expect(toasts()).toEqual([]);
  });

  test('for a drag of the thumb and an arrow on the slider', async () => {
    panel = panelOf(SLIDER);
    await open({ ids: MANY });
    slider().focus();
    // The line shows a number first, then an arrow sends one.
    await press(slider(), at(xOf(40)));
    await key(slider(), 'ArrowUp');
    await keyUp(slider(), 'ArrowUp');
    await settle();
    await key(slider(), 'ArrowDown');
    await keyUp(slider(), 'ArrowDown');
    await settle();
    slider().blur();
    expect(slider().getAttribute('aria-valuenow')).toBe('40');
    actPost.mockClear();
    await app.drop();
    told = vi.spyOn(control, 'notify');
    await down(slider(), at(xOf(40)));
    await fireEvent.pointerMove(slider(), at(xOf(50)));
    await up(slider(), at(xOf(50)));
    await settle();
    expect(toasts()).toEqual([UNREACHED]);
    expect(slider().getAttribute('aria-valuenow')).toBe('40');
    slider().focus();
    await key(slider(), 'ArrowUp');
    await keyUp(slider(), 'ArrowUp');
    await settle();
    expect(toasts()).toEqual([UNREACHED, UNREACHED]);
    await back();
  });

  test('for a press under way with a changed number', async () => {
    await open();
    told = vi.spyOn(control, 'notify');
    await hold(plus(), 3);
    await app.drop();
    expect(toasts()).toEqual([UNREACHED]);
    await up(plus());
    await settle();
    expect(toasts()).toEqual([UNREACHED]);
    await back();
  });

  test('not when the app is back before the release, and nothing goes out', async () => {
    await awayAt40();
    await down(plus());
    await app.begin(ALL, 's2');
    await up(plus());
    await pass(60_000);
    expect(toasts()).toEqual([]);
    expect(requests()).toHaveLength(0);
  });

  test('not with nothing selected', async () => {
    await awayAt40();
    await select();
    await press(plus());
    expect(toasts()).toEqual([]);
  });

  test('not for a row that no selected projector takes', async () => {
    panel = panelOf({ ...CONTRAST, notOn: ['RQ35K'] });
    await away();
    expect(plus().disabled).toBe(true);
    await press(plus());
    await type('55').catch(() => {});
    expect(toasts()).toEqual([]);
  });

  /** 55 is in the field, not sent, when the connection is lost. */
  const lostWith55 = async () => {
    await open();
    await type('55');
    told = vi.spyOn(control, 'notify');
    await app.drop();
    expect(toasts()).toEqual([]);
  };
  const enter = async () => {
    await key(field(), 'Enter');
    await settle();
  };

  test('once for Enter on a number typed before the connection was lost', async () => {
    await lostWith55();
    await enter();
    expect(toasts()).toEqual([UNREACHED]);
    await enter();
    expect(toasts()).toEqual([UNREACHED]);
    await back();
  });

  test('not for that number once Escape has given it up', async () => {
    await lostWith55();
    await key(field(), 'Escape');
    field().focus();
    await enter();
    expect(toasts()).toEqual([]);
  });

  test('not for that number once the field was left', async () => {
    await lostWith55();
    field().blur();
    field().focus();
    await enter();
    expect(toasts()).toEqual([]);
  });

  test('not for that number once a click elsewhere gave it up', async () => {
    await lostWith55();
    await down(document.body);
    await enter();
    expect(toasts()).toEqual([]);
  });

  test('not for that number with the app back before the Enter', async () => {
    await lostWith55();
    await app.begin(ALL, 's2');
    await enter();
    await pass(60_000);
    expect(toasts()).toEqual([]);
    expect(requests()).toHaveLength(0);
  });

  test('not when control is locked', async () => {
    await away();
    session.role = 'viewer';
    flushSync();
    const button = screen.queryByRole('button', { name: 'Contrast: Increase' });
    if (button) await press(button);
    expect(toasts()).toEqual([]);
  });

  test('for Set of a dropdown that shows no option', async () => {
    panel = panelOf(item('i-1'));
    await away({ has: { 'i-1': notReadable } });
    const list = screen.getByRole('combobox', { name: /^Picture mode/ }) as HTMLSelectElement;
    expect(list.value).toBe('');
    await fireEvent.click(screen.getByRole('button', { name: 'Set' }));
    await settle();
    expect(toasts()).toEqual([UNREACHED]);
    await back();
  });

  test('for Set beside an empty number field', async () => {
    panel = panelOf(item('i-10'));
    await away();
    expect(shown()).toBe('1 to 63');
    await fireEvent.click(screen.getByRole('button', { name: 'Set' }));
    await settle();
    expect(toasts()).toEqual([UNREACHED]);
    await back();
  });
});
