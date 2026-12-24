/**
 * A value item that the app shows as a slider. The slider only picks the
 * number, as - and + do: nothing goes out and nothing is asked before Set.
 */
import { readFileSync } from 'node:fs';
import { resolve } from 'node:path';

import { cleanup, fireEvent, render, screen, within } from '@testing-library/svelte';
import { afterEach, beforeEach, describe, expect, type MockInstance, test, vi } from 'vitest';

import { api } from '../src/lib/api/client';
import type {
  Config,
  DispatchResult,
  Panel,
  PanelItem,
  PanelPage,
  PanelRange,
  PanelValue,
  Projector,
} from '../src/lib/api/types';
import ControlPanel from '../src/lib/components/control/ControlPanel.svelte';
import ConfirmDialog from '../src/lib/components/shell/ConfirmDialog.svelte';
import { act } from '../src/lib/logic/actions';
import { panelItem, showsAsSlider } from '../src/lib/logic/panel';
import { panelItemFace, readingNow } from '../src/lib/logic/panelFace';
import { fractionOf, numberAt } from '../src/lib/logic/panelValue';
import { commandPanel } from '../src/lib/state/commandPanel.svelte';
import { confirmations } from '../src/lib/state/confirmations.svelte';
import { control } from '../src/lib/state/control.svelte';
import { device } from '../src/lib/state/device.svelte';
import { live } from '../src/lib/state/live.svelte';
import { panelValues } from '../src/lib/state/panelValues.svelte';
import { selection } from '../src/lib/state/selection.svelte';
import { session } from '../src/lib/state/session.svelte';
import { onPageKeydown, onPagePointerdown } from '../src/lib/state/shortcuts.svelte';
import { known, notReadable, settle, ValuesApp } from './valuesApp';

const fixture = <T>(name: string): T =>
  JSON.parse(
    readFileSync(resolve(import.meta.dirname, `../../test/fixtures/api/${name}.json`), 'utf8'),
  ) as T;

const SAMPLE = fixture<Panel>('panel');
const DEFAULTS = fixture<Config>('config').confirmations;
const config = { inputs: [], lensCalibrations: [], testPatterns: [] } as unknown as Config;

const item = (id: string): PanelItem => panelItem(SAMPLE, id) as PanelItem;
const CONTRAST: PanelItem = { ...item('i-10'), show: 'slider' };
const GAMMA: PanelItem = { ...item('i-11'), show: 'slider' };
const BALANCE: PanelItem = {
  ...CONTRAST,
  id: 'i-16',
  label: 'Audio balance',
  range: { min: -16, max: 16, step: 1, decimals: 0, start: 0, value: null },
};
const panelOf = (...items: PanelItem[]): Panel => ({
  page: 'p-1',
  series: { 1: 'RQ35K', 2: 'RQ35K', 3: 'RZ970' },
  pages: [
    {
      id: 'p-1',
      name: 'Show',
      cards: [
        { id: 'c-1', title: 'Picture', icon: 'image', collapsed: false, items },
        { id: 'c-2', title: 'Other', icon: 'image', collapsed: false, items: [item('i-3')] },
      ],
    },
  ],
});

const base = fixture<Projector[]>('projectors')[1] as Projector;
const pj = (id: string): Projector => ({
  ...base,
  id,
  name: `PJ-${id}`,
  ip: `10.0.0.${id}`,
  connection: 'connected',
  lensLocked: false,
});
const ALL = [pj('1'), pj('2'), pj('3')];
const OK: DispatchResult = {
  command: 'i-10',
  label: '',
  ok: 1,
  total: 1,
  failed: [],
  skipped: [],
  summary: '',
};

let app: ValuesApp;
/** What `GET /api/panel` answers. */
let panel: Panel;
let actPost: MockInstance<typeof api.act>;
let fetched: ReturnType<typeof vi.fn>;
const sent = () => actPost.mock.calls.map((c) => c[0]);

const select = (...ids: string[]) => {
  selection.set(new Set(ids));
  return settle();
};

/** The app's panel is edited, and the page told. */
const edit = async (next: Panel) => {
  panel = next;
  await commandPanel.refresh();
  await settle();
};

async function open(
  has: Record<string, PanelValue> = { 'i-10': known(40) },
  { touch = false, ids = ['1'] } = {},
) {
  device.touch = touch;
  commandPanel.setTab('panel');
  app.has = { 1: has, 2: { 'i-10': known(20) }, 3: {} };
  await app.connect(ALL);
  render(ConfirmDialog);
  render(ControlPanel, { config, sheet: true, onclose: () => {} });
  await select(...ids);
  await vi.waitFor(() => expect(commandPanel.data).not.toBeNull());
  await settle();
}

/** The line runs from x 100 and is 2 px a step of Contrast wide. */
const LEFT = 100;
const WIDTH = 124;
const xOf = (n: number, range = CONTRAST.range) =>
  LEFT + fractionOf(range as NonNullable<PanelItem['range']>, n) * WIDTH;

beforeEach(() => {
  sessionStorage.clear();
  commandPanel.reset();
  commandPanel.restore();
  panel = panelOf(CONTRAST, GAMMA, BALANCE);
  app = new ValuesApp();
  vi.stubGlobal(
    'ResizeObserver',
    class {
      observe() {}
      unobserve() {}
      disconnect() {}
    },
  );
  fetched = vi.fn(() => Promise.reject(new TypeError('no network')));
  vi.stubGlobal('fetch', fetched);
  vi.spyOn(Element.prototype, 'getBoundingClientRect').mockImplementation(
    () => new DOMRect(LEFT, 200, WIDTH, 36),
  );
  vi.spyOn(api, 'panel').mockImplementation(() => Promise.resolve(structuredClone(panel)));
  actPost = vi.spyOn(api, 'act').mockResolvedValue(OK);
  session.status = 'signedIn';
  session.role = 'operator';
  confirmations.fromStream(DEFAULTS);
  control.toast = null;
  window.addEventListener('keydown', onPageKeydown);
  window.addEventListener('pointerdown', onPagePointerdown);
});

afterEach(async () => {
  window.removeEventListener('keydown', onPageKeydown);
  window.removeEventListener('pointerdown', onPagePointerdown);
  cleanup();
  control.cancel();
  selection.clear();
  live.disconnect();
  panelValues.reset();
  live.projectors = [];
  device.touch = false;
  await settle();
  vi.useRealTimers();
  vi.restoreAllMocks();
  vi.unstubAllGlobals();
});

const slider = (name = /^Contrast/) => screen.getByRole('slider', { name });
const field = (name = /^Contrast/) => screen.getByRole('textbox', { name }) as HTMLInputElement;
const row = (name = /^Contrast/) => field(name).closest('.item') as HTMLElement;
const set = (name = /^Contrast/) =>
  within(row(name)).getByRole('button', { name: 'Set' }) as HTMLButtonElement;
const words = () => row().querySelector('.fw')?.textContent.trim() ?? '';
const thumb = (name = /^Contrast/) => slider(name).querySelector('.thumb');
const tick = (name = /^Contrast/) => slider(name).querySelector<HTMLElement>('.now');
const bubble = () => slider().querySelector('.bubble');
/** The thumb: `filled`, `hollow` or `none`. */
const look = (name = /^Contrast/) => {
  const t = thumb(name);
  return t === null ? 'none' : t.classList.contains('open') ? 'hollow' : 'filled';
};
const asked = () => screen.queryByRole('alertdialog');

/** Nothing went out, and nothing was asked. */
const quiet = () => {
  expect(sent()).toEqual([]);
  expect(fetched).not.toHaveBeenCalled();
  expect(asked()).toBeNull();
};

type Kind = 'mouse' | 'touch' | 'pen';
const at = (x: number, y = 218, pointerType: Kind = 'mouse', pointerId = 1) => ({
  clientX: x,
  clientY: y,
  pointerType,
  pointerId,
  button: 0,
});
const down = (x: number, kind: Kind = 'mouse', y = 218) =>
  fireEvent.pointerDown(slider(), at(x, y, kind));
const move = (x: number, kind: Kind = 'mouse', y = 218) =>
  fireEvent.pointerMove(slider(), at(x, y, kind));
const up = (x: number, kind: Kind = 'mouse', y = 218) =>
  fireEvent.pointerUp(slider(), at(x, y, kind));

/** A drag of the thumb from 40 to [to], still held. */
async function dragTo(to: number, kind: Kind = 'mouse', from = 40) {
  await down(xOf(from), kind);
  if (kind !== 'mouse') {
    // The way that tells a drag from a scroll does not count.
    await move(xOf(from) + 10, kind);
    await move(xOf(to) + 10, kind);
  } else {
    await move(xOf(to), kind);
  }
}

const key = (name: string, more = {}) => fireEvent.keyDown(slider(), { key: name, ...more });

describe('only Set sends', () => {
  const picks: [string, () => Promise<unknown>, number][] = [
    [
      'a drag with the mouse',
      async () => {
        await dragTo(51);
        await up(xOf(51));
      },
      51,
    ],
    [
      'a drag with a finger',
      async () => {
        await dragTo(51, 'touch');
        await up(xOf(51) + 10, 'touch');
      },
      51,
    ],
    [
      'a mouse press on the line',
      async () => {
        await down(xOf(10));
        await up(xOf(10));
        await fireEvent.click(slider());
      },
      10,
    ],
    [
      'the arrow keys',
      async () => {
        slider().focus();
        await key('ArrowRight');
        await key('ArrowRight', { repeat: true });
        await fireEvent.keyUp(slider(), { key: 'ArrowRight' });
      },
      42,
    ],
  ];

  for (const [name, pick, number] of picks) {
    for (const ids of [['1'], ['1', '2'], ['1', '2', '3']]) {
      for (const rule of ['twoOrMore', 'always'] as const) {
        test(`${name}, ${ids.length} selected, asking ${rule}`, async () => {
          confirmations.fromStream({ ...DEFAULTS, customCommands: rule });
          await open(undefined, { ids });
          expect(field().value).toBe('40');
          await pick();
          slider().blur();
          await settle();
          expect(field().value).toBe(String(number));
          expect(slider().getAttribute('aria-valuenow')).toBe(String(number));
          quiet();
        });
      }
    }
  }

  test('Set sends the number shown, once', async () => {
    await open();
    await dragTo(51);
    await up(xOf(51));
    await fireEvent.pointerDown(set());
    await fireEvent.click(set());
    expect(sent()).toEqual([{ targets: ['1'], action: act.panel('i-10', { value: 51 }) }]);
  });

  test('the question comes after Set, and Cancel leaves the number unsent', async () => {
    confirmations.fromStream({ ...DEFAULTS, customCommands: 'always' });
    await open();
    await dragTo(51);
    await up(xOf(51));
    quiet();
    await fireEvent.click(set());
    expect(asked()?.textContent).toContain('Contrast: 51');
    control.cancel();
    await settle();
    expect(sent()).toEqual([]);
    expect(field().value).toBe('51');
    expect(words()).toBe('Not sent, now 40');
    expect(look()).toBe('hollow');
  });

  test('the same with several selected, where the number is this tab own', async () => {
    await open(undefined, { ids: ['1', '2'] });
    await dragTo(51);
    await up(xOf(51));
    await fireEvent.click(set());
    expect(asked()?.textContent).toContain('Contrast: 51');
    control.cancel();
    await settle();
    expect(sent()).toEqual([]);
    expect(field().value).toBe('51');
    await fireEvent.click(set());
    control.confirm();
    await settle();
    expect(sent()).toEqual([{ targets: ['1', '2'], action: act.panel('i-10', { value: 51 }) }]);
  });
});

describe('the look', () => {
  test('is the app decision: anything but slider is a number', async () => {
    expect(showsAsSlider(CONTRAST)).toBe(true);
    for (const show of ['number', null, undefined, 'dial', 'buttons']) {
      expect(showsAsSlider({ ...CONTRAST, show } as PanelItem)).toBe(false);
    }
    panel = panelOf({ ...CONTRAST, show: 'dial' } as unknown as PanelItem);
    await open();
    expect(screen.queryByRole('slider')).toBeNull();
    expect(screen.getByRole('button', { name: 'Contrast: Increase' })).toBeTruthy();
  });

  test('a slider has no - and +', async () => {
    await open();
    expect(screen.queryByRole('button', { name: 'Contrast: Increase' })).toBeNull();
    expect(row().querySelector('.row')?.classList).toContain('slid');
  });

  test('filled for what the projector has, hollow with a tick for another number', async () => {
    await open();
    expect(look()).toBe('filled');
    expect(tick()).toBeNull();
    await dragTo(51);
    expect(look()).toBe('hollow');
    expect(words()).toBe('Not sent, now 40');
    expect(parseFloat(tick()?.style.left ?? '')).toBeCloseTo((39 / 62) * 100);
    await move(xOf(40));
    expect([look(), words(), tick()]).toEqual(['filled', 'Current', null]);
    await up(xOf(40));
    expect(look()).toBe('filled');
  });

  test('hollow without a tick for none and for several selected', async () => {
    await open(undefined, { ids: [] });
    expect([look(), tick()]).toEqual(['hollow', null]);
    await select('1', '2');
    expect([look(), tick()]).toEqual(['hollow', null]);
  });

  test('no thumb without a number, and the range is said', async () => {
    await open({ 'i-10': notReadable });
    expect(look()).toBe('none');
    expect(slider().getAttribute('aria-valuenow')).toBeNull();
    expect(slider().getAttribute('aria-valuetext')).toBe('1 to 63');
    expect(slider().getAttribute('aria-label')).toBe('Contrast, not readable now');
  });

  test('the thumb goes with what is typed', async () => {
    await open();
    await fireEvent.input(field(), { target: { value: '20' } });
    expect(slider().getAttribute('aria-valuenow')).toBe('20');
    await fireEvent.input(field(), { target: { value: '' } });
    expect(look()).toBe('none');
  });

  test('the fill starts at zero where the range has one inside', async () => {
    const fill = () => {
      const { left, width } = (slider(/^Audio/).querySelector('.fill') as HTMLElement).style;
      return [parseFloat(left), parseFloat(width)];
    };
    await open({ 'i-16': known(-4) });
    expect(fill()).toEqual([37.5, 12.5]);
    await app.say('1', { 'i-16': known(4) });
    expect(fill()).toEqual([50, 12.5]);
  });

  test('a projector that does not take the item: off, and nothing moves it', async () => {
    panel = panelOf({ ...CONTRAST, notOn: ['RQ35K'] });
    await open();
    expect(slider().getAttribute('aria-disabled')).toBe('true');
    expect(slider().tabIndex).toBe(-1);
    await dragTo(51);
    await up(xOf(51));
    await key('ArrowRight');
    expect(field().value).toBe('40');
    quiet();
  });

  test('a screen reader hears the name, the state and the number', async () => {
    await open({ 'i-10': known(40), 'i-11': known(1.25) });
    const s = slider();
    expect(s.getAttribute('aria-label')).toBe('Contrast, current');
    expect(s.getAttribute('aria-valuemin')).toBe('1');
    expect(s.getAttribute('aria-valuemax')).toBe('63');
    expect(slider(/^HDR/).getAttribute('aria-valuetext')).toBe('1.25');
  });
});

describe('a mouse', () => {
  test('takes the thumb off its middle without a change', async () => {
    await open();
    await down(xOf(40) + 5);
    expect(field().value).toBe('40');
    await move(xOf(41) + 5);
    expect(field().value).toBe('41');
    await up(xOf(41) + 5);
  });

  test('past the ends stays on the range', async () => {
    await open();
    await dragTo(51);
    await move(-500);
    expect(field().value).toBe('1');
    await move(5000);
    expect(field().value).toBe('63');
  });

  test('another button does nothing', async () => {
    await open();
    await fireEvent.pointerDown(slider(), { ...at(xOf(10)), button: 2 });
    await up(xOf(10));
    expect(field().value).toBe('40');
  });

  test('has no bubble; the slider has the focus and the field was left', async () => {
    await open();
    field().focus();
    await fireEvent.input(field(), { target: { value: '20' } });
    await dragTo(51, 'mouse', 20);
    expect(bubble()).toBeNull();
    expect(document.activeElement).toBe(slider());
    await up(xOf(51));
    // Only the drag is given up: what was typed was taken with the press.
    await key('Escape');
    expect(field().value).toBe('20');
  });

  test('takes the focus from the field of another item, whose number is taken', async () => {
    panel = panelOf(CONTRAST, item('i-15'));
    await open({ 'i-10': known(40), 'i-15': known(32) });
    field(/^Brightness/).focus();
    await fireEvent.input(field(/^Brightness/), { target: { value: '20' } });
    await dragTo(51);
    // What a browser does with a press after the pointer event: it is refused.
    expect(await fireEvent.mouseDown(slider())).toBe(false);
    expect(document.activeElement).toBe(slider());
    await key('Escape');
    expect([field().value, field(/^Brightness/).value]).toEqual(['40', '20']);
  });

  test('the wheel is the panel', async () => {
    await open();
    const wheel = new WheelEvent('wheel', { deltaY: 100, bubbles: true, cancelable: true });
    slider().dispatchEvent(wheel);
    await settle();
    expect(wheel.defaultPrevented).toBe(false);
    expect(field().value).toBe('40');
  });
});

describe('a finger', () => {
  test('drags the thumb from where it is, under a bubble', async () => {
    await open(undefined, { touch: true });
    await down(xOf(40) + 15, 'touch');
    expect(bubble()).toBeNull();
    await move(xOf(40) + 25, 'touch');
    expect(field().value).toBe('40');
    expect(bubble()?.textContent).toBe('40');
    await move(xOf(51) + 25, 'touch');
    expect(field().value).toBe('51');
    expect(bubble()?.textContent).toBe('51');
    await up(xOf(51) + 25, 'touch');
    expect(bubble()).toBeNull();
    expect(words()).toBe('Not sent, now 40');
  });

  test('a pen is one too', async () => {
    await open();
    await down(xOf(10), 'pen');
    await up(xOf(10), 'pen');
    expect(field().value).toBe('40');
  });

  test('on the line beside the thumb does nothing', async () => {
    await open(undefined, { touch: true });
    await down(xOf(10), 'touch');
    await move(xOf(30), 'touch');
    await up(xOf(30), 'touch');
    await fireEvent.click(slider());
    expect(field().value).toBe('40');
    expect(document.activeElement).not.toBe(slider());
  });

  test('that goes up or down from the thumb is a scroll', async () => {
    await open(undefined, { touch: true });
    await down(xOf(40), 'touch');
    await move(xOf(40) + 4, 'touch', 240);
    await move(xOf(60), 'touch', 260);
    await fireEvent.pointerCancel(slider(), at(xOf(60), 260, 'touch'));
    expect([field().value, look()]).toEqual(['40', 'filled']);
  });

  test('nor does it drag where there is nothing to scroll, wherever it drifts', async () => {
    await open(undefined, { touch: true });
    await down(xOf(40), 'touch');
    await move(xOf(40) + 4, 'touch', 240);
    await move(xOf(60), 'touch', 260);
    await up(xOf(60), 'touch', 260);
    expect([field().value, look()]).toEqual(['40', 'filled']);
  });

  test('that waits on the thumb is not replaced by a second one', async () => {
    await open(undefined, { touch: true });
    await down(xOf(40), 'touch');
    await fireEvent.pointerDown(slider(), at(xOf(40), 218, 'touch', 2));
    await move(xOf(40) + 10, 'touch');
    await move(xOf(45) + 10, 'touch');
    expect(field().value).toBe('45');
  });

  test('a tap on the thumb changes nothing', async () => {
    await open(undefined, { touch: true });
    await down(xOf(40) + 15, 'touch');
    await up(xOf(40) + 15, 'touch');
    expect(field().value).toBe('40');
  });

  test('a tap places a thumb that is not there, a scroll does not', async () => {
    await open({ 'i-10': notReadable }, { touch: true });
    await down(xOf(10), 'touch');
    await move(xOf(10), 'touch', 240);
    await up(xOf(10), 'touch', 240);
    expect(look()).toBe('none');
    await down(xOf(10), 'touch');
    await up(xOf(10), 'touch');
    expect([field().value, look()]).toEqual(['10', 'hollow']);
    quiet();
  });

  test('a second one does not take the number over', async () => {
    await open(undefined, { touch: true });
    await dragTo(51, 'touch');
    await fireEvent.pointerDown(slider(), at(xOf(51), 218, 'touch', 2));
    await fireEvent.pointerMove(slider(), at(xOf(5), 218, 'touch', 2));
    await fireEvent.pointerUp(slider(), at(xOf(5), 218, 'touch', 2));
    expect(field().value).toBe('51');
    await move(xOf(45) + 10, 'touch');
    expect(field().value).toBe('45');
  });
});

describe('a drag that breaks off', () => {
  const ways: [string, () => Promise<unknown>][] = [
    ['the pointer is taken away', () => fireEvent.pointerCancel(slider(), at(xOf(51), 218))],
    ['the capture is lost', () => fireEvent.lostPointerCapture(slider(), at(xOf(51), 218))],
    [
      'another window comes to the front',
      async () => {
        // The browser takes the focus from the control first; it is still the active one.
        await fireEvent.blur(slider());
        await fireEvent.blur(window);
      },
    ],
    ['Escape', () => key('Escape')],
  ];
  for (const [name, breakOff] of ways) {
    test(`${name}: the number is what it was, and the pointer does no more`, async () => {
      await open();
      await dragTo(51);
      expect(field().value).toBe('51');
      await breakOff();
      expect([field().value, words(), look()]).toEqual(['40', 'Current', 'filled']);
      await move(xOf(20));
      await up(xOf(20));
      expect([field().value, words()]).toEqual(['40', 'Current']);
      quiet();
    });

    test(`${name}, with several selected: this tab own number is back`, async () => {
      await open(undefined, { ids: ['1', '2'] });
      await dragTo(51);
      await breakOff();
      await up(xOf(51));
      expect(field().value).toBe('40');
      expect(commandPanel.ownNumber(CONTRAST)).toBeNull();
    });
  }

  test('leaves the number that was picked before', async () => {
    await open();
    await dragTo(51);
    await up(xOf(51));
    await dragTo(20, 'mouse', 51);
    await key('Escape');
    expect([field().value, words()]).toEqual(['51', 'Not sent, now 40']);
    expect(document.activeElement).toBe(slider());
    // Held, it gives up no more; pressed again, the whole edit.
    await key('Escape', { repeat: true });
    expect(field().value).toBe('51');
    await up(xOf(20));
    await key('Escape');
    expect([field().value, words()]).toEqual(['40', 'Current']);
  });
});

describe('what comes from the app during a drag', () => {
  test('a new value does not move the thumb, also before the first change', async () => {
    await open();
    await down(xOf(40));
    await app.say('1', { 'i-10': known(20) });
    expect(field().value).toBe('40');
    await move(xOf(51));
    await app.say('1', { 'i-10': known(30) });
    expect([field().value, words()]).toEqual(['51', 'Not sent, now 30']);
    await up(xOf(51));
    expect(field().value).toBe('51');
  });

  test('a thumb that was only held shows the new value once let go', async () => {
    await open();
    await down(xOf(40));
    await app.say('1', { 'i-10': known(20) });
    await up(xOf(40));
    expect([field().value, words()]).toEqual(['20', 'Current']);
  });

  test('a new number of the app does not either', async () => {
    await open(undefined, { ids: [] });
    await dragTo(51);
    const range = { ...(CONTRAST.range as PanelRange), value: 12 };
    await edit(panelOf({ ...CONTRAST, range }));
    expect(field().value).toBe('51');
    await move(xOf(52));
    await up(xOf(52));
    expect(field().value).toBe('52');
  });

  test('another projector is not changed by the pointer that is still down', async () => {
    for (const kind of ['mouse', 'touch'] as const) {
      await open();
      await dragTo(51, kind);
      await select('2');
      expect([field().value, words()]).toEqual(['20', 'Current']);
      await move(xOf(60), kind);
      await up(xOf(60), kind);
      expect([field().value, words()]).toEqual(['20', 'Current']);
      // As with a typed number, the tab keeps it for no one in particular.
      await select('1', '2');
      expect(field().value).toBe('51');
      cleanup();
      live.disconnect();
      commandPanel.reset();
      quiet();
    }
  });

  test('several, or none, selected during it: the number goes to this tab, once', async () => {
    for (const ids of [['1', '2'], []]) {
      await open();
      await dragTo(51);
      await select(...ids);
      expect([field().value, look()]).toEqual(['51', 'hollow']);
      await move(xOf(60));
      await up(xOf(60));
      expect(field().value).toBe('51');
      cleanup();
      live.disconnect();
      commandPanel.reset();
      quiet();
    }
  });

  test('nor by a finger that had not moved yet', async () => {
    await open(undefined, { touch: true });
    await down(xOf(40), 'touch');
    await select('2');
    await move(xOf(40) + 10, 'touch');
    await move(xOf(60), 'touch');
    await up(xOf(60), 'touch');
    expect([field().value, words()]).toEqual(['20', 'Current']);
  });

  /** The slider that the pointer went down on, wherever it is by now. */
  const later = async (el: Element) => {
    await fireEvent.pointerMove(el, at(xOf(60)));
    await fireEvent.pointerUp(el, at(xOf(60)));
    await settle();
  };

  test('the item is removed: no error, and no other item is touched', async () => {
    await open({ 'i-10': known(40), 'i-15': known(32) });
    await dragTo(51);
    const el = slider();
    await edit(panelOf({ ...item('i-15'), show: 'slider' }));
    await later(el);
    expect(screen.queryByRole('slider', { name: /^Contrast/ })).toBeNull();
    expect(field(/^Brightness/).value).toBe('32');
    expect(slider(/^Brightness/).getAttribute('aria-label')).toBe('Brightness, current');
    await select('1', '2');
    expect(field(/^Brightness/).value).toBe('32');
    quiet();
  });

  test('the item moves to another card: its number goes with it', async () => {
    await open();
    await dragTo(51);
    const el = slider();
    const from = panelOf(GAMMA);
    const [page] = from.pages as [PanelPage];
    const cards = page.cards.map((c) => (c.id === 'c-2' ? { ...c, items: [CONTRAST] } : c));
    await edit({ ...from, pages: [{ ...page, cards }] });
    await later(el);
    expect([field().value, words()]).toEqual(['51', 'Not sent, now 40']);
    expect(field(/^HDR/).value).toBe('');
    quiet();
  });

  test('the item becomes a Number: what was picked is kept', async () => {
    await open();
    await dragTo(51);
    const el = slider();
    await edit(panelOf({ ...CONTRAST, show: null }));
    await later(el);
    expect(screen.queryByRole('slider')).toBeNull();
    expect([field().value, words()]).toEqual(['51', 'Not sent, now 40']);
    await fireEvent.click(screen.getByRole('button', { name: 'Contrast: Increase' }));
    expect(field().value).toBe('52');
    quiet();
  });

  test('the item is switched off: what was picked is kept, the pointer does no more', async () => {
    await open();
    await dragTo(51);
    await edit(panelOf({ ...CONTRAST, notOn: ['RQ35K'] }));
    await move(xOf(60));
    await up(xOf(60));
    expect(field().value).toBe('51');
    quiet();
  });
});

describe('the keyboard', () => {
  test('all four arrows step, and none reaches the lens', async () => {
    await open();
    // A press put the focus there: the arrows would be the page's.
    await down(xOf(40));
    await up(xOf(40));
    for (const [name, value] of [
      ['ArrowRight', '41'],
      ['ArrowUp', '42'],
      ['ArrowLeft', '41'],
      ['ArrowDown', '40'],
    ] as const) {
      await key(name);
      await fireEvent.keyUp(slider(), { key: name });
      expect(field().value).toBe(value);
    }
    await key('ArrowUp', { shiftKey: true });
    await key('ArrowUp', { ctrlKey: true });
    quiet();
  });

  test('a held key is taken once, when it is let go', async () => {
    await open();
    slider().focus();
    const keep = vi.spyOn(commandPanel, 'keepNumber');
    await key('ArrowRight');
    await key('ArrowRight', { repeat: true });
    await key('ArrowRight', { repeat: true });
    expect(field().value).toBe('43');
    expect(keep).not.toHaveBeenCalled();
    await fireEvent.keyUp(slider(), { key: 'ArrowRight' });
    expect(keep).toHaveBeenCalledTimes(1);
  });

  test('a drag is taken once too', async () => {
    await open();
    const keep = vi.spyOn(commandPanel, 'keepNumber');
    await dragTo(45);
    await move(xOf(48));
    await move(xOf(51));
    expect(keep).not.toHaveBeenCalled();
    await up(xOf(51));
    expect(keep).toHaveBeenCalledTimes(1);
  });

  test('a key still down when another projector is selected steps nothing', async () => {
    await open();
    slider().focus();
    await key('ArrowRight');
    await select('2');
    await key('ArrowRight', { repeat: true });
    expect(field().value).toBe('20');
  });

  test('Enter and Space do nothing, and the page does not hear of them', async () => {
    await open();
    slider().focus();
    for (const name of ['Enter', ' ']) {
      expect(await key(name)).toBe(false);
    }
    expect(field().value).toBe('40');
    quiet();
  });

  test('Escape gives the edit up and leaves what is around open', async () => {
    await open();
    const closed = vi.fn();
    window.addEventListener('keydown', closed);
    slider().focus();
    await key('ArrowRight');
    closed.mockClear();
    await key('Escape');
    expect([field().value, words()]).toEqual(['40', 'Current']);
    expect(document.activeElement).not.toBe(slider());
    expect(closed).not.toHaveBeenCalled();
    window.removeEventListener('keydown', closed);
  });

  test('without a number the first step is the start', async () => {
    await open({ 'i-10': notReadable });
    slider().focus();
    await key('ArrowRight');
    expect([field().value, look()]).toEqual(['32', 'hollow']);
  });
});

describe('the numbers along the line', () => {
  const range = (min: number, max: number, decimals = 0) => ({
    min,
    max,
    decimals,
    step: 10 ** -decimals,
    start: min,
    value: null,
  });

  test('every number of a range is where it stands', () => {
    for (const r of [range(1, 63), range(0, 255), range(-16, 16), range(1, 1.62, 2)]) {
      const scale = 10 ** r.decimals;
      for (let i = Math.round(r.min * scale); i <= Math.round(r.max * scale); i++) {
        expect(numberAt(r, fractionOf(r, i / scale))).toBe(i / scale);
      }
    }
  });

  test('past the ends is the end', () => {
    expect(numberAt(range(-16, 16), -3)).toBe(-16);
    expect(numberAt(range(-16, 16), 3)).toBe(16);
  });
});

test('the tick is the "now" of the words', () => {
  const now = (value: PanelValue, pick: number | null) =>
    readingNow(panelItemFace(CONTRAST, value, pick), value);
  const after = (number: number, outcome: 'awaited' | 'notTaken'): PanelValue => ({
    ...known(40),
    sent: { option: null, number, outcome },
  });
  expect(now(known(40), 51)).toBe(40);
  expect(now(known(40), 40)).toBeNull();
  expect(now(known(40), null)).toBeNull();
  expect(now(after(51, 'notTaken'), 51)).toBe(40);
  expect(now(after(51, 'awaited'), 51)).toBeNull();
  expect(now(after(51, 'awaited'), 20)).toBeNull();
  expect(now(notReadable, 51)).toBeNull();
});
