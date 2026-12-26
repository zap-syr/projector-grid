/**
 * The Panel tab with one projector selected: its items show what that
 * projector has, and what the operator picks or types stays what is sent
 * whatever arrives meanwhile. The Lens setup shows the detected lens.
 */
import { readFileSync } from 'node:fs';
import { resolve } from 'node:path';

import { cleanup, fireEvent, render, screen, within } from '@testing-library/svelte';
import { flushSync } from 'svelte';
import { afterEach, beforeEach, describe, expect, type MockInstance, test, vi } from 'vitest';

import { api } from '../src/lib/api/client';
import type {
  Config,
  DispatchResult,
  Panel,
  PanelItem,
  PanelValue,
  Projector,
} from '../src/lib/api/types';
import ControlPanel from '../src/lib/components/control/ControlPanel.svelte';
import ConfirmDialog from '../src/lib/components/shell/ConfirmDialog.svelte';
import { act } from '../src/lib/logic/actions';
import { panelItem } from '../src/lib/logic/panel';
import { commandPanel } from '../src/lib/state/commandPanel.svelte';
import { confirmations } from '../src/lib/state/confirmations.svelte';
import { control } from '../src/lib/state/control.svelte';
import { details } from '../src/lib/state/details.svelte';
import { device } from '../src/lib/state/device.svelte';
import { live } from '../src/lib/state/live.svelte';
import { panelValues } from '../src/lib/state/panelValues.svelte';
import { selection } from '../src/lib/state/selection.svelte';
import { session } from '../src/lib/state/session.svelte';
import { onPageKeydown, onPagePointerdown } from '../src/lib/state/shortcuts.svelte';
import { FakeSource, known, notReadable, settle, ValuesApp } from './valuesApp';

const fixture = <T>(name: string): T =>
  JSON.parse(
    readFileSync(resolve(import.meta.dirname, `../../test/fixtures/api/${name}.json`), 'utf8'),
  ) as T;

const SAMPLE = fixture<Panel>('panel');
const DEFAULTS = fixture<Config>('config').confirmations;
const config = {
  inputs: [],
  lensCalibrations: [{ code: 'LNS:1', label: 'All' }],
  testPatterns: [],
} as unknown as Config;

const item = (id: string): PanelItem => panelItem(SAMPLE, id) as PanelItem;
/** Back color as buttons: the fixture's own buttons have no value to read. */
const COLORS: PanelItem = {
  ...item('i-4'),
  id: 'i-20',
  label: 'Back color',
  confirm: 'customCommands',
  hasValue: true,
  notOn: [],
  options: [
    { id: 'blue', label: 'Blue', notOn: [] },
    { id: 'black', label: 'Black', notOn: [] },
  ],
};
const PANEL: Panel = {
  page: 'p-1',
  series: {},
  pages: [
    {
      id: 'p-1',
      name: 'Show',
      cards: [
        {
          id: 'c-1',
          title: 'Picture',
          icon: 'image',
          collapsed: false,
          items: [item('i-1'), item('i-2'), item('i-3'), item('i-10'), item('i-11')],
        },
        { id: 'c-2', title: 'Colors', icon: 'image', collapsed: false, items: [COLORS] },
        { id: 'c-3', title: 'Lens', icon: 'lens', collapsed: true, items: [item('i-7')] },
      ],
    },
    {
      id: 'p-2',
      name: 'Setup',
      cards: [{ id: 'c-4', title: 'Save', icon: 'lens', collapsed: false, items: [item('i-5')] }],
    },
  ],
};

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
  command: 'i-1',
  label: '',
  ok: 1,
  total: 1,
  failed: [],
  skipped: [],
  summary: '',
};

let app: ValuesApp;

const select = (...ids: string[]) => {
  selection.set(new Set(ids));
  return settle();
};

/** The Panel tab open with projector 1 selected, which has [has]. */
async function open(
  has: Record<string, PanelValue> = {},
  { stream = 's1' as string | null, touch = false } = {},
) {
  device.touch = touch;
  commandPanel.setTab('panel');
  app.has = { 1: has, 2: {}, 3: {} };
  await app.connect(ALL, stream);
  render(ConfirmDialog);
  render(ControlPanel, { config, sheet: true, onclose: () => {} });
  await select('1');
  await vi.waitFor(() => expect(commandPanel.data).not.toBeNull());
  await settle();
}

let actPost: MockInstance<typeof api.act>;
const sent = () => actPost.mock.calls.map((c) => c[0]);

beforeEach(() => {
  sessionStorage.clear();
  commandPanel.reset();
  commandPanel.restore();
  app = new ValuesApp();
  vi.stubGlobal(
    'ResizeObserver',
    class {
      observe() {}
      unobserve() {}
      disconnect() {}
    },
  );
  vi.spyOn(api, 'panel').mockImplementation(() => Promise.resolve(structuredClone(PANEL)));
  actPost = vi.spyOn(api, 'act').mockResolvedValue(OK);
  session.status = 'signedIn';
  session.role = 'operator';
  confirmations.fromStream(DEFAULTS);
  control.toast = null;
});

afterEach(async () => {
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

const list = () => screen.getByRole('combobox', { name: /^Picture mode/ }) as HTMLSelectElement;
const field = (name = /^Contrast/) => screen.getByRole('textbox', { name }) as HTMLInputElement;
const button = (name: string) => screen.getByRole('button', { name }) as HTMLButtonElement;
const itemOf = (el: Element) => el.closest('.item') as HTMLElement;
const set = (el: Element) =>
  within(itemOf(el)).getByRole('button', { name: 'Set' }) as HTMLButtonElement;
/** The words beside the name of the item that [el] is in. */
const words = (el: Element) => itemOf(el).querySelector('.fw')?.textContent.trim() ?? '';
const shown = () => list().selectedOptions[0]?.textContent;
const plus = () => button('Contrast: Increase');
const type = async (input: HTMLInputElement, value: string) => {
  input.focus();
  await fireEvent.input(input, { target: { value } });
};
const pick = async (option: string) => {
  await fireEvent.change(list(), { target: { value: option } });
};
/** [value] after [sent] went out and [outcome] came of it. */
const after = (
  value: PanelValue,
  sent: string | number,
  outcome: 'awaited' | 'notTaken' | 'notReadable',
): PanelValue => ({
  ...value,
  sent: {
    option: typeof sent === 'string' ? sent : null,
    number: typeof sent === 'number' ? sent : null,
    outcome,
  },
});

describe('what the items show', () => {
  test('what the projector has, with the words and to a screen reader', async () => {
    await open({
      'i-1': known('standard'),
      'i-2': known('on'),
      'i-10': known(41),
      'i-11': known(1.25),
      'i-20': known('black'),
    });
    expect(list().value).toBe('standard');
    expect(words(list())).toBe('Current');
    expect(list().getAttribute('aria-label')).toBe('Picture mode, current');
    expect(field().value).toBe('41');
    expect(field().getAttribute('aria-label')).toBe('Contrast, current');
    expect(field(/^HDR/).value).toBe('1.25');

    const on = button('QPD On, current value');
    expect(on.classList).toContain('mark-current');
    expect(on.title).toBe('Current value');
    expect(button('QPD Off').classList).toContain('mark-none');
    expect(button('Black, current value').classList).toContain('mark-current');
    expect(button('Blue').title).toBe('Blue');
    // The mark says which one it is: no words beside the name.
    expect(words(button('Blue'))).toBe('');
  });

  test('before the first answer: empty, the send button on, and it sends nothing', async () => {
    await open();
    expect(shown()).toBe('Select option');
    expect(field().value).toBe('');
    expect(field().placeholder).toBe('1 to 63');
    for (const el of [list(), field()]) {
      expect(words(el)).toBe('');
      expect(set(el).disabled).toBe(false);
      await fireEvent.click(set(el));
    }
    expect(sent()).toEqual([]);
    // Not even with a number that comes between the press and its click.
    await fireEvent.pointerDown(set(field()));
    await app.say('1', { 'i-10': known(40) });
    await fireEvent.click(set(field()));
    expect(sent()).toEqual([]);
  });

  test('not readable now: said, a dashed edge, and nothing to send until a pick', async () => {
    await open({
      'i-1': notReadable,
      'i-2': notReadable,
      'i-10': notReadable,
      'i-20': { ...notReadable, state: 'unknown' },
    });
    expect(shown()).toBe('Select option');
    expect(words(list())).toBe('Not readable now');
    expect(set(list()).disabled).toBe(true);
    expect(words(field())).toBe('Not readable now');
    expect(set(field()).disabled).toBe(true);
    for (const word of ['On', 'Off']) {
      const b = button(`QPD ${word}, not readable now`);
      expect(b.classList).toContain('mark-unreadable');
      expect(b.title).toBe('Not readable now');
    }
    expect(words(button('Blue, unknown value'))).toBe('Unknown value');
    expect(button('Blue, unknown value').classList).toContain('mark-unknown');

    await pick('cinema');
    expect(words(list())).toBe('Not sent');
    await fireEvent.click(set(list()));
    expect(sent()).toEqual([{ targets: ['1'], action: act.panel('i-1', 'cinema') }]);
  });

  test('an item without a value to ask for shows the pick of this tab, as ever', async () => {
    await open();
    await fireEvent.change(screen.getByRole('combobox', { name: 'Page' }), {
      target: { value: 'p-2' },
    });
    const save = screen.getByRole('combobox', { name: 'Lens memory save' }) as HTMLSelectElement;
    expect(save.value).toBe('memory-9');
    expect(words(save)).toBe('');
  });

  test('several or none selected, or an older app: as it was', async () => {
    await open({ 'i-1': known('standard'), 'i-10': known(41), 'i-2': known('on') });
    for (const ids of [['1', '2'], []]) {
      await select(...ids);
      expect(list().value).toBe('cinema');
      expect(field().value).toBe('40');
      expect(words(list())).toBe('');
      expect(button('QPD On').classList).toContain('mark-none');
    }
    cleanup();
    live.disconnect();
    panelValues.reset();
    await open({ 'i-1': known('standard'), 'i-10': known(41) }, { stream: null });
    expect(list().value).toBe('cinema');
    expect(field().value).toBe('40');
    expect(control.toast).toBeNull();
  });

  test('an option the item does not offer: shown and named, never sent', async () => {
    const panel = structuredClone(PANEL);
    const mode = panelItem(panel, 'i-1') as PanelItem;
    const offered = ['cinema', 'graphic'];
    mode.hiddenOptions = mode.options.filter((o) => !offered.includes(o.id));
    mode.options = mode.options.filter((o) => offered.includes(o.id));
    vi.spyOn(api, 'panel').mockResolvedValue(panel);
    await open({ 'i-1': known('standard') });
    expect(shown()).toBe('Standard');
    expect(words(list())).toBe('Current');
    expect(set(list()).disabled).toBe(true);

    await pick('graphic');
    expect(words(list())).toBe('Not sent, now Standard');
    expect(
      [...list().options]
        .map((o) => o.value)
        .filter(Boolean)
        .sort(),
    ).toEqual(offered);
    await fireEvent.click(set(list()));
    expect(sent()).toEqual([{ targets: ['1'], action: act.panel('i-1', 'graphic') }]);
  });

  test('nothing in the rows announces itself', async () => {
    await open({ 'i-1': known('standard') });
    expect(itemOf(list()).querySelector('[aria-live], [role="status"], [role="alert"]')).toBeNull();
    expect(itemOf(list()).querySelector('.fw')?.getAttribute('aria-hidden')).toBe('true');
  });

  test('a lost connection takes the values, with no error; the next brings them', async () => {
    await open({ 'i-1': known('standard'), 'i-10': known(41), 'i-2': known('on') });
    await pick('graphic');
    await app.drop();
    expect(field().value).toBe('');
    expect(words(field())).toBe('');
    expect(button('QPD On').classList).toContain('mark-none');
    // What was picked here is this tab's own.
    expect(list().value).toBe('graphic');
    expect(words(list())).toBe('Not sent');
    expect(control.toast).toBeNull();
    await app.begin(ALL, 's2');
    expect(field().value).toBe('41');
    expect(words(list())).toBe('Not sent, now Standard');
  });
});

describe('a first answer that takes long', () => {
  const pass = async (ms: number) => {
    await vi.advanceTimersByTimeAsync(ms);
    await settle();
  };
  /** Projector 1 is selected now, and the app knows nothing of it yet. */
  const wait = async (has: Record<string, PanelValue> = {}) => {
    vi.useFakeTimers();
    await open(has);
    await select();
    await select('1');
  };
  const all = () => [words(list()), words(field()), words(itemOf(screen.getByText('Blue')))];

  test('says so after 1 s, and the controls stay as they are', async () => {
    await wait();
    await pass(999);
    expect(all()).toEqual(['', '', '']);
    expect(button('QPD On').title).toBe('');
    await pass(1);
    expect(all()).toEqual(['Reading', 'Reading', 'Reading']);
    expect(itemOf(list()).querySelector('.fw i')).toBeNull();
    // An On / Off pair has no words beside its name.
    for (const name of ['QPD On, reading', 'QPD Off, reading', 'Blue, reading']) {
      expect(button(name).classList).not.toContain('mark-unreadable');
    }
    expect(button('QPD On, reading').title).toBe('Reading');
    expect([shown(), field().value]).toEqual(['Select option', '']);
    for (const el of [list(), field()]) {
      expect(set(el).disabled).toBe(false);
      await fireEvent.click(set(el));
    }
    expect(sent()).toEqual([]);
    expect(itemOf(list()).querySelector('[aria-live], [role="status"], [role="alert"]')).toBeNull();

    await app.say('1', { 'i-1': known('standard'), 'i-10': known(41), 'i-2': notReadable });
    expect(all()).toEqual(['Current', 'Current', 'Reading']);
    expect(button('QPD On, not readable now').classList).toContain('mark-unreadable');
    await app.say('1', { 'i-20': known('blue') });
    expect(words(itemOf(screen.getByText('Blue')))).toBe('');
  });

  test('and says nothing when it comes before, nor of a value that is asked again', async () => {
    await wait();
    await pass(900);
    await app.say('1', { 'i-1': known('standard'), 'i-10': known(41), 'i-20': known('blue') });
    app.has = null;
    await pass(4000);
    expect(all()).toEqual(['Current', 'Current', '']);
  });

  test('counts anew for every selection and every item that is shown', async () => {
    await wait();
    for (const id of ['2', '3', '1']) {
      await pass(900);
      await select(id);
      expect(all()).toEqual(['', '', '']);
    }
    await pass(1000);
    expect(all()).toEqual(['Reading', 'Reading', 'Reading']);
    for (const ids of [['1', '2'], []]) {
      await select(...ids);
      await pass(2000);
      expect(all()).toEqual(['', '', '']);
    }
  });

  test('ends with a request that fails or is not answered', async () => {
    await wait();
    app.has = null;
    await select('2');
    await pass(1000);
    expect(words(field())).toBe('Reading');
    await pass(3999);
    expect(words(field())).toBe('Reading');
    await pass(1);
    expect(all()).toEqual(['Not readable now', 'Not readable now', 'Not readable now']);
    await app.last.fail();
    expect(words(field())).toBe('Not readable now');

    await select('3');
    await app.last.fail();
    await pass(999);
    expect(words(field())).toBe('');
    await pass(1);
    expect(words(field())).toBe('Not readable now');
    app.has = { 3: { 'i-10': known(41) } };
    await pass(2000);
    expect(words(field())).toBe('Current');
  });

  test('says nothing without a connection, and counts anew with the next', async () => {
    await wait();
    await pass(1000);
    await app.drop();
    await pass(3000);
    expect(all()).toEqual(['', '', '']);
    await app.begin(ALL, 's2');
    await pass(999);
    expect(all()).toEqual(['', '', '']);
    await pass(1);
    expect(all()).toEqual(['Reading', 'Reading', 'Reading']);
  });

  test('leaves the word to what is picked and typed here', async () => {
    await wait();
    await pick('cinema');
    await type(field(), '45');
    await pass(1000);
    expect(all()).toEqual(['Not sent', 'Not sent', 'Reading']);
    await fireEvent.keyDown(field(), { key: 'Escape' });
    await settle();
    expect(words(field())).toBe('Reading');
  });
});

describe('what the page asks for', () => {
  const asked = () => app.last.items;

  test('the items with a value on the open cards, in order', async () => {
    await open();
    expect(asked()).toEqual(['i-1', 'i-2', 'i-10', 'i-11', 'i-20']);
    await fireEvent.click(button('Colors, 1 item'));
    await settle();
    expect(asked()).toEqual(['i-1', 'i-2', 'i-10', 'i-11']);
    await fireEvent.click(button('Lens, 1 item'));
    await settle();
    expect(asked()).toEqual(['i-1', 'i-2', 'i-10', 'i-11', 'i-7']);
  });

  test('the results of a search count as shown, on whatever page and card', async () => {
    await open();
    await fireEvent.click(button('Search panel'));
    await fireEvent.input(screen.getByRole('textbox', { name: 'Search all pages' }), {
      target: { value: 'projection' },
    });
    await settle();
    expect(asked()).toEqual(['i-7']);
  });

  test('nothing on a page without values, and on the Control tab', async () => {
    await open();
    await fireEvent.change(screen.getByRole('combobox', { name: 'Page' }), {
      target: { value: 'p-2' },
    });
    await settle();
    expect(app.last.projector).toBeNull();
    await fireEvent.change(screen.getByRole('combobox', { name: 'Page' }), {
      target: { value: 'p-1' },
    });
    await settle();
    expect(app.last.projector).toBe('1');
    await fireEvent.click(button('Control'));
    await settle();
    expect(app.last.projector).toBeNull();
  });

  test('the detected lens while Lens setup is open', async () => {
    app.lens = 'ET-D75LE20';
    await open();
    await fireEvent.click(button('Control'));
    await settle();
    const before = app.asked.length;
    await fireEvent.click(button('Lens setup'));
    await settle();
    expect(app.asked).toHaveLength(before + 1);
    expect(app.last).toMatchObject({ projector: '1', items: [], lens: true });
    const row = () => screen.getByText('Detected lens').nextElementSibling as HTMLElement;
    expect(row().textContent).toBe('ET-D75LE20');
    expect(row().title).toBe('ET-D75LE20');
    await select('1', '2');
    expect(row().textContent).toBe('-');
    await fireEvent.click(button('Lens setup'));
    await settle();
    expect(screen.queryByText('Detected lens')).toBeNull();
    expect(app.last.projector).toBeNull();
  });

  test('an older app has no row for the lens', async () => {
    await open({}, { stream: null });
    await fireEvent.click(button('Control'));
    await fireEvent.click(button('Lens setup'));
    expect(screen.getByRole('combobox', { name: 'Calibration' })).toBeTruthy();
    expect(screen.queryByText('Detected lens')).toBeNull();
  });
});

describe('a pick', () => {
  test('is not sent until Set, and says what the projector has', async () => {
    await open({ 'i-1': known('cinema') });
    await pick('standard');
    expect(words(list())).toBe('Not sent, now Cinema');
    expect(list().getAttribute('aria-label')).toBe('Picture mode, not sent, now Cinema');
    expect(sent()).toEqual([]);
    await app.say('1', { 'i-1': known('natural') });
    expect(list().value).toBe('standard');
    expect(words(list())).toBe('Not sent, now Natural');
    // The projector got there by another way: nothing is left to send.
    await app.say('1', { 'i-1': known('standard') });
    expect(words(list())).toBe('Current');
    await app.say('1', { 'i-1': known('user') });
    expect(list().value).toBe('user');
  });

  test('once sent: nothing said, then what came of it', async () => {
    await open({ 'i-1': known('cinema') });
    await pick('standard');
    await fireEvent.click(set(list()));
    await settle();
    expect(sent()).toEqual([{ targets: ['1'], action: act.panel('i-1', 'standard') }]);
    await app.say('1', { 'i-1': after(known('cinema'), 'standard', 'awaited') });
    expect(list().value).toBe('standard');
    expect(words(list())).toBe('');
    await app.say('1', { 'i-1': after(known('cinema'), 'standard', 'notTaken') });
    expect(words(list())).toBe('Not taken, now Cinema');
    await app.say('1', { 'i-1': after(notReadable, 'standard', 'notReadable') });
    expect(words(list())).toBe('Sent, not readable now');
    // The app let go of what was sent: the pick has had its answer.
    await app.say('1', { 'i-1': known('cinema') });
    expect(list().value).toBe('cinema');
    expect(words(list())).toBe('Current');
  });

  test('is for its projector alone, and ends when another is selected', async () => {
    await open({ 'i-1': known('cinema'), 'i-10': known(40) });
    app.has = {
      1: { 'i-1': known('cinema'), 'i-10': known(40) },
      2: { 'i-1': known('natural'), 'i-10': known(20) },
    };
    await pick('standard');
    await fireEvent.click(plus());
    expect(field().value).toBe('41');
    selection.set(new Set(['2']));
    flushSync();
    // In the very frame that shows projector 2.
    expect(shown()).toBe('Select option');
    expect(field().value).toBe('');
    await settle();
    expect(list().value).toBe('natural');
    expect(field().value).toBe('20');
    await fireEvent.click(plus());
    expect(field().value).toBe('21');
    await fireEvent.click(set(list()));
    await fireEvent.click(set(field()));
    expect(sent()).toEqual([
      { targets: ['2'], action: act.panel('i-1', 'natural') },
      { targets: ['2'], action: act.panel('i-10', { value: 21 }) },
    ]);
    await select('1');
    expect(list().value).toBe('cinema');
    expect(field().value).toBe('40');
  });

  test('goes when the panel no longer has what was picked', async () => {
    await open({ 'i-1': known('cinema'), 'i-10': known(40) });
    await pick('standard');
    await type(field(), '45');
    await fireEvent.blur(field());
    // Another project's panel: an item of the same id is something else there.
    const other = structuredClone(PANEL);
    const mode = panelItem(other, 'i-1') as PanelItem;
    mode.options = mode.options.filter((o) => o.id !== 'standard');
    vi.spyOn(api, 'panel').mockResolvedValue(other);
    FakeSource.last.emit('panel', {});
    await settle();
    expect(list().value).toBe('cinema');
    expect(words(list())).toBe('Current');
    expect(words(field())).toBe('Not sent, now 40');
  });

  test('outlives the page it was made on and a hidden browser tab', async () => {
    await open({ 'i-1': known('cinema') });
    await pick('standard');
    const visible = vi.spyOn(document, 'visibilityState', 'get').mockReturnValue('hidden');
    document.dispatchEvent(new Event('visibilitychange'));
    await settle();
    visible.mockReturnValue('visible');
    document.dispatchEvent(new Event('visibilitychange'));
    await settle();
    await fireEvent.click(button('Picture, 5 items'));
    await settle();
    await fireEvent.click(button('Picture, 5 items'));
    await settle();
    expect(words(list())).toBe('Not sent, now Cinema');
  });
});

describe('what is seen is what is sent', () => {
  test('a value that arrives while the list is open changes nothing in it', async () => {
    await open({ 'i-1': known('cinema') });
    await fireEvent.pointerDown(list(), { button: 0 });
    await app.say('1', { 'i-1': known('natural') });
    expect(list().value).toBe('cinema');
    expect(words(list())).toBe('Current');
    // The press on Set closes the list; what it sends is what is still seen.
    await fireEvent.pointerDown(set(list()));
    await fireEvent.focusOut(list());
    await app.say('1', { 'i-1': known('user') });
    expect(list().value).toBe('cinema');
    await fireEvent.pointerUp(set(list()));
    await fireEvent.click(set(list()));
    expect(sent()).toEqual([{ targets: ['1'], action: act.panel('i-1', 'cinema') }]);
  });

  test('a list that is dismissed shows what came meanwhile', async () => {
    await open({ 'i-1': known('cinema') });
    await fireEvent.keyDown(list(), { key: ' ' });
    await app.say('1', { 'i-1': known('natural') });
    expect(list().value).toBe('cinema');
    await fireEvent.keyDown(list(), { key: 'Escape' });
    expect(list().value).toBe('natural');
  });

  test('a browser that says when its list is open is asked', async () => {
    await open({ 'i-1': known('cinema') });
    cleanup();
    let isOpen = true;
    vi.stubGlobal('CSS', { supports: () => true });
    const matches = Element.prototype.matches;
    vi.spyOn(Element.prototype, 'matches').mockImplementation(function (this: Element, s) {
      return s === ':open' ? isOpen : matches.call(this, s);
    });
    render(ControlPanel, { config, sheet: true, onclose: () => {} });
    await settle();
    vi.useFakeTimers();
    // A finger: the press comes first, the list with the click.
    await fireEvent.click(list());
    await app.say('1', { 'i-1': known('natural') });
    await vi.advanceTimersByTimeAsync(5000);
    expect(list().value).toBe('cinema');
    isOpen = false;
    await vi.advanceTimersByTimeAsync(150);
    flushSync();
    expect(list().value).toBe('natural');
  });

  test('a number that arrives while one is typed changes nothing, and Set sends the typed', async () => {
    await open({ 'i-10': known(40) });
    await type(field(), '5');
    expect(words(field())).toBe('Not sent, now 40');
    await app.say('1', { 'i-10': known(50) });
    expect(field().value).toBe('5');
    expect(words(field())).toBe('Not sent, now 50');
    // Also one that is on the way to another: 5 is what the projector has now.
    await app.say('1', { 'i-10': known(5) });
    expect(words(field())).toBe('Current');
    await app.say('1', { 'i-10': known(50) });
    expect(field().value).toBe('5');
    await fireEvent.click(set(field()));
    expect(sent()).toEqual([{ targets: ['1'], action: act.panel('i-10', { value: 5 }) }]);
  });

  test('an emptied field is a pick of no number, and leaving it brings the value back', async () => {
    await open({ 'i-10': known(40) });
    await type(field(), '');
    expect(words(field())).toBe('Not sent, now 40');
    expect(set(field()).disabled).toBe(true);
    await fireEvent.blur(field());
    expect(field().value).toBe('40');
    expect(words(field())).toBe('Current');
  });

  test('a held + goes on from its own number, whatever the projector says', async () => {
    await open({ 'i-10': known(40) });
    vi.useFakeTimers();
    await fireEvent.pointerDown(plus(), { button: 0 });
    // The projector had 41 for a moment, then 20.
    await app.say('1', { 'i-10': known(41) });
    await app.say('1', { 'i-10': known(20) });
    expect(field().value).toBe('41');
    await vi.advanceTimersByTimeAsync(470);
    flushSync();
    expect(field().value).toBe('42');
    await fireEvent.pointerUp(plus());
    expect(words(field())).toBe('Not sent, now 20');
  });

  test('a held arrow key too, until it is let go', async () => {
    await open({ 'i-10': known(40) });
    field().focus();
    await fireEvent.keyDown(field(), { key: 'ArrowUp' });
    await app.say('1', { 'i-10': known(41) });
    await app.say('1', { 'i-10': known(20) });
    await fireEvent.keyDown(field(), { key: 'ArrowUp', repeat: true });
    expect(field().value).toBe('42');
    await fireEvent.keyUp(field(), { key: 'ArrowUp' });
    expect(words(field())).toBe('Not sent, now 20');
  });

  test('a number that comes between the press on Set and its release is not sent', async () => {
    await open({ 'i-10': known(40) });
    await fireEvent.pointerDown(set(field()));
    await app.say('1', { 'i-10': known(50) });
    expect(field().value).toBe('40');
    await fireEvent.pointerUp(set(field()));
    await fireEvent.click(set(field()));
    expect(sent()).toEqual([{ targets: ['1'], action: act.panel('i-10', { value: 40 }) }]);
  });

  test('a value that arrives while the question is open changes neither it nor the control', async () => {
    confirmations.fromStream({ ...DEFAULTS, customCommands: 'always' });
    await open({ 'i-1': known('cinema'), 'i-10': known(40) });
    await fireEvent.click(set(list()));
    const dialog = screen.getByRole('alertdialog');
    expect(dialog.textContent).toContain('Picture mode: Cinema');
    await app.say('1', { 'i-1': known('natural'), 'i-10': known(40) });
    expect(list().value).toBe('cinema');
    expect(dialog.textContent).toContain('Picture mode: Cinema');
    control.confirm();
    await settle();
    expect(sent()).toEqual([{ targets: ['1'], action: act.panel('i-1', 'cinema') }]);

    // Asked about and not sent: what was only shown is no pick afterwards.
    await fireEvent.click(set(field()));
    control.cancel();
    await settle();
    expect(words(field())).toBe('Current');
  });
});

test('the app takes the values back: only what was chosen here can still be sent', async () => {
  await open({ 'i-1': known('standard'), 'i-10': known(40) });
  await pick('cinema');
  expect(words(list())).toBe('Not sent, now Standard');
  // Another unit is at the projector's address, and has not answered yet.
  await app.say('1', {});
  expect(list().value).toBe('cinema');
  expect(words(list())).toBe('Not sent');
  expect(field().value).toBe('');
  expect(words(field())).toBe('');
  await fireEvent.click(set(field()));
  expect(sent()).toEqual([]);
  await app.say('1', { 'i-1': known('natural'), 'i-10': known(20) });
  expect(words(list())).toBe('Not sent, now Natural');
  expect(field().value).toBe('20');
});

describe('Escape', () => {
  test('gives up what was typed since the last Set or Enter', async () => {
    await open({ 'i-10': known(40) });
    await type(field(), '45');
    await fireEvent.keyDown(field(), { key: 'Enter' });
    await type(field(), '46');
    await fireEvent.keyDown(field(), { key: 'Escape' });
    expect(field().value).toBe('45');
    expect(words(field())).toBe('Not sent, now 40');
    await type(field(), '47');
    await app.say('1', { 'i-10': known(39) });
    await fireEvent.keyDown(field(), { key: 'Escape' });
    expect(field().value).toBe('45');
    expect(sent()).toEqual([]);
  });

  test('with nothing picked before shows what the projector has by now', async () => {
    await open({ 'i-10': known(40) });
    await type(field(), '45');
    await app.say('1', { 'i-10': known(39) });
    await fireEvent.keyDown(field(), { key: 'Escape' });
    expect(field().value).toBe('39');
    expect(words(field())).toBe('Current');
    // Nor did the tab keep it for when several are selected.
    await select('1', '2');
    expect(field().value).toBe('40');
  });

  test('does not bring back a pick that the projector has taken meanwhile', async () => {
    await open({ 'i-10': known(40) });
    await type(field(), '45');
    await fireEvent.keyDown(field(), { key: 'Enter' });
    await type(field(), '46');
    await app.say('1', { 'i-10': known(45) });
    await app.say('1', { 'i-10': known(30) });
    await fireEvent.keyDown(field(), { key: 'Escape' });
    expect(field().value).toBe('30');
  });
});

describe('another projector while the field is in use', () => {
  test('the text is not for it: its own number shows, selected, and the focus stays', async () => {
    await open({ 'i-10': known(40) });
    app.has = { 1: { 'i-10': known(40) }, 2: { 'i-10': known(20) } };
    await type(field(), '55');
    await select('2');
    expect(field().value).toBe('20');
    expect(words(field())).toBe('Current');
    expect(document.activeElement).toBe(field());
    expect([field().selectionStart, field().selectionEnd]).toEqual([0, 2]);
    await fireEvent.click(set(field()));
    expect(sent()).toEqual([{ targets: ['2'], action: act.panel('i-10', { value: 20 }) }]);
    // As when the field is left, the tab keeps it for no one in particular.
    await select('1', '2');
    expect(field().value).toBe('55');
  });

  test('a held + stops, and a key that is still down steps nothing', async () => {
    await open({ 'i-10': known(40) });
    app.has = { 1: { 'i-10': known(40) }, 2: { 'i-10': known(20) } };
    vi.useFakeTimers();
    await fireEvent.pointerDown(plus(), { button: 0 });
    await select('2');
    await vi.advanceTimersByTimeAsync(2000);
    expect(field().value).toBe('20');
    await fireEvent.pointerUp(plus());

    field().focus();
    await fireEvent.keyDown(field(), { key: 'ArrowUp' });
    await select('1');
    await fireEvent.keyDown(field(), { key: 'ArrowUp', repeat: true });
    expect(field().value).toBe('40');
    await fireEvent.keyDown(field(), { key: 'ArrowUp' });
    expect(field().value).toBe('41');
  });

  test('a number typed and not taken is kept for its projector when the card folds', async () => {
    await open({ 'i-10': known(40) });
    await type(field(), '55');
    await fireEvent.click(button('Picture, 5 items'));
    await settle();
    await fireEvent.click(button('Picture, 5 items'));
    await settle();
    expect(field().value).toBe('55');
    expect(words(field())).toBe('Not sent, now 40');
  });
});

describe('the focus when its button is switched off', () => {
  const minus = () => button('Contrast: Decrease');
  const held = () => document.activeElement as HTMLElement;

  // As App.svelte has them: what no control takes reaches the page.
  beforeEach(() => {
    window.addEventListener('keydown', onPageKeydown);
    window.addEventListener('pointerdown', onPagePointerdown, true);
  });
  afterEach(() => {
    window.removeEventListener('keydown', onPageKeydown);
    window.removeEventListener('pointerdown', onPagePointerdown, true);
    details.close();
  });

  /** The focus came to [el] by Tab. */
  const tabTo = async (el: HTMLElement) => {
    await fireEvent.keyDown(document.body, { key: 'Tab' });
    el.focus();
  };
  /** A click of the mouse that focuses [el], or a tap of a finger. */
  const press = async (el: HTMLElement) => {
    await fireEvent.pointerDown(el, { button: 0 });
    el.focus();
    await fireEvent.pointerUp(el, { button: 0 });
    // A row shows what was pressed until the click has come.
    await new Promise((r) => setTimeout(r));
  };
  const ACTING = ['Enter', ' ', 'ArrowUp', 'ArrowDown', 'ArrowLeft', 'ArrowRight'];
  /** The keys that press or move do nothing where the focus is, held or pressed anew. */
  const nothingActs = async () => {
    const at = held();
    for (const key of ACTING) {
      for (const repeat of [true, false]) await fireEvent.keyDown(at, { key, repeat });
      await fireEvent.keyUp(at, { key });
    }
    await settle();
    expect(sent()).toEqual([]);
    expect(details.id).toBeNull();
    expect(held()).toBe(at);
  };

  test('Set of a dropdown: the item keeps it, and no key acts', async () => {
    await open({ 'i-1': known('standard'), 'i-10': known(40) });
    await tabTo(set(list()));
    await app.say('1', { 'i-1': notReadable, 'i-10': known(40) });
    expect(set(list()).disabled).toBe(true);
    expect(held()).toBe(itemOf(list()));
    expect(held()).toBe(screen.getByRole('group', { name: 'Picture mode' }));
    await nothingActs();
    expect(shown()).toBe('Select option');

    // The value is back: the focus stays, and the keys still press nothing.
    await app.say('1', { 'i-1': known('cinema'), 'i-10': known(40) });
    await nothingActs();
    expect(list().value).toBe('cinema');

    // The item is no stop of its own once the focus has left it.
    list().focus();
    expect(itemOf(list()).hasAttribute('tabindex')).toBe(false);
    expect(screen.queryByRole('group', { name: 'Picture mode' })).toBeNull();
  });

  test('Set of a number row: the field takes it, and a held key does nothing there', async () => {
    await open({ 'i-10': known(40) });
    await tabTo(set(field()));
    await app.say('1', { 'i-10': notReadable });
    expect(set(field()).disabled).toBe(true);
    expect(held()).toBe(field());
    for (const key of ACTING) {
      expect(await fireEvent.keyDown(field(), { key, repeat: true }), key).toBe(false);
    }
    // A held Tab goes on.
    expect(await fireEvent.keyDown(field(), { key: 'Tab', repeat: true })).toBe(true);
    for (const key of ['Enter', ' ']) await fireEvent.keyDown(field(), { key });
    expect(field().value).toBe('');
    expect(sent()).toEqual([]);
    expect(details.id).toBeNull();
    // An arrow pressed anew is for the field.
    await fireEvent.keyDown(field(), { key: 'ArrowUp' });
    expect(field().value).toBe('32');
  });

  test('- and + when the number that comes is at the limit', async () => {
    await open({ 'i-10': known(40) });
    for (const [at, limit] of [
      [plus, 63],
      [minus, 1],
    ] as const) {
      await tabTo(at());
      await app.say('1', { 'i-10': known(limit) });
      expect(at().disabled).toBe(true);
      expect(held()).toBe(field());
      expect([field().selectionStart, field().selectionEnd]).toEqual([0, String(limit).length]);
      for (const key of ACTING) await fireEvent.keyDown(field(), { key, repeat: true });
      expect(field().value).toBe(String(limit));
    }
    expect(sent()).toEqual([]);
  });

  test('a finger or a mouse put it there: no field, and no key acts', async () => {
    const has = { 'i-1': known('standard'), 'i-10': known(62) };
    await open(has, { touch: true });
    for (const [at, comes] of [
      [() => set(field()), { 'i-10': notReadable }],
      [() => set(list()), { 'i-1': notReadable }],
      // The press itself steps to the limit.
      [plus, {}],
    ] as const) {
      // Also where the keyboard was before.
      await tabTo(at());
      await press(at());
      await app.say('1', { ...has, ...comes });
      expect(at().disabled).toBe(true);
      expect(held()).toBe(itemOf(at()));
      for (const key of ['Enter', ' ']) await fireEvent.keyDown(held(), { key });
      expect(details.id).toBeNull();
      await app.say('1', has);
    }
    expect(sent()).toEqual([]);
  });

  test('stays where it is when what has it stays on', async () => {
    await open({ 'i-1': known('standard'), 'i-10': known(40) });
    const elsewhere = button('Search panel');
    for (const at of [elsewhere, minus(), list(), button('QPD On'), set(list())]) {
      await tabTo(at);
      // + and the Set of the number row go off, and the marks of others change.
      await app.say('1', { 'i-1': known('cinema'), 'i-2': known('on'), 'i-10': known(63) });
      expect(held()).toBe(at);
      await app.say('1', { 'i-1': known('standard'), 'i-10': notReadable });
      if (at === set(list())) continue;
      expect(held()).toBe(at);
    }
    held().blur();
    await app.say('1', { 'i-1': notReadable, 'i-10': known(63) });
    expect(held()).toBe(document.body);
  });

  test('the item keeps it while another window is in front', async () => {
    await open({ 'i-1': known('standard') });
    await tabTo(set(list()));
    await app.say('1', { 'i-1': notReadable });
    // The window loses the focus: the element hears it, and still has it.
    await fireEvent.focusOut(held());
    expect(held()).toBe(itemOf(list()));
    expect(held().getAttribute('tabindex')).toBe('-1');
  });

  test('what a question asks about keeps its button on, and the focus on it', async () => {
    confirmations.fromStream({ ...DEFAULTS, customCommands: 'always' });
    await open({ 'i-1': known('standard') });
    await tabTo(set(list()));
    await fireEvent.click(set(list()));
    await app.say('1', { 'i-1': notReadable });
    control.cancel();
    await settle();
    expect(set(list()).disabled).toBe(false);
    expect(held()).toBe(set(list()));
  });

  test('another selection that takes the whole item off', async () => {
    vi.mocked(api.panel).mockImplementation(() => {
      const panel: Panel = { ...structuredClone(PANEL), series: { 3: 'ODD' } };
      for (const it of panel.pages[0]?.cards.flatMap((c) => c.items) ?? []) {
        it.notOn = ['ODD'];
        for (const o of it.options) o.notOn = ['ODD'];
      }
      return Promise.resolve(panel);
    });
    await open({ 'i-1': known('standard'), 'i-10': known(40) });
    for (const at of [
      () => list(),
      () => field(),
      () => plus(),
      () => button('QPD On'),
      () => button('Blue'),
    ]) {
      await select('1');
      await tabTo(at());
      await select('3');
      expect((at() as HTMLButtonElement).matches(':disabled')).toBe(true);
      expect(held()).toBe(itemOf(at()));
      await nothingActs();
    }
  });
});

test('the page never tells the app about a pick', async () => {
  await open({ 'i-1': known('cinema'), 'i-10': known(40) });
  const before = app.asked.length;
  await pick('standard');
  await type(field(), '45');
  await fireEvent.blur(field());
  await settle();
  expect(sent()).toEqual([]);
  expect(app.asked).toHaveLength(before);
  expect(FakeSource.last.readyState).toBe(1);
});
