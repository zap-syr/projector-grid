/**
 * What the page asks of the app for the panel's current values, when, and what
 * it takes for the truth of what it is told.
 */
import { readFileSync } from 'node:fs';
import { resolve } from 'node:path';

import { flushSync } from 'svelte';
import { afterEach, beforeEach, describe, expect, test, vi } from 'vitest';

import type { Projector } from '../src/lib/api/types';
import { live } from '../src/lib/state/live.svelte';
import { panelValues } from '../src/lib/state/panelValues.svelte';
import { selection } from '../src/lib/state/selection.svelte';
import { session } from '../src/lib/state/session.svelte';
import { FakeSource, known, settle, ValuesApp } from './valuesApp';

const base = (
  JSON.parse(
    readFileSync(resolve(import.meta.dirname, '../../test/fixtures/api/projectors.json'), 'utf8'),
  ) as Projector[]
)[1] as Projector;
const pj = (id: string): Projector => ({ ...base, id, connection: 'connected' });
const ALL = [pj('1'), pj('2'), pj('3')];

let app: ValuesApp;
let hide: () => void;
let visible: 'visible' | 'hidden';

/** The panel shows [items], in place of what it showed. */
const showItems = (...items: string[]) => {
  hide();
  hide = panelValues.show({ items, lens: false });
  return settle();
};

const select = (...ids: string[]) => {
  selection.set(new Set(ids));
  return settle();
};

const setVisible = (state: typeof visible) => {
  visible = state;
  document.dispatchEvent(new Event('visibilitychange'));
  return settle();
};

/** What left the page, as `projector: items`. */
const requests = () => app.asked.map((a) => `${a.projector}: ${a.items.join(' ')}`.trim());

beforeEach(async () => {
  vi.useFakeTimers();
  vi.spyOn(document, 'visibilityState', 'get').mockImplementation(() => visible);
  await setVisible('visible');
  app = new ValuesApp();
  hide = () => {};
  session.status = 'signedIn';
  session.role = 'operator';
  await showItems('i-1', 'i-10');
  await app.connect(ALL);
});

afterEach(async () => {
  hide();
  selection.clear();
  live.disconnect();
  panelValues.reset();
  live.projectors = [];
  await settle();
  vi.restoreAllMocks();
  vi.unstubAllGlobals();
  vi.useRealTimers();
});

describe('what is asked, and when', () => {
  test('nothing with none or several selected, all in sight for one, at once', async () => {
    expect(app.asked).toEqual([]);
    await select('1', '2');
    expect(app.asked).toEqual([]);
    await select('1');
    expect(app.last).toMatchObject({
      stream: 's1',
      projector: '1',
      items: ['i-1', 'i-10'],
      lens: false,
    });
    expect(app.asked).toHaveLength(1);
  });

  test('the detected lens alone, and with items; an item in two places once', async () => {
    await showItems();
    await select('1');
    expect(app.asked).toEqual([]);
    const hideLens = panelValues.show({ items: [], lens: true });
    await settle();
    expect(app.last).toMatchObject({ projector: '1', items: [], lens: true });
    await app.last.answer({ ...app.word('1'), lens: 'ET-D75LE20' });
    expect(panelValues.lens).toBe('ET-D75LE20');

    const hideMore = panelValues.show({ items: ['i-2', 'i-1', 'i-2'], lens: false });
    await settle();
    expect(app.last).toMatchObject({ items: ['i-2', 'i-1'], lens: true });
    hideLens();
    hideMore();
  });

  test('a part that is drawn anew within one change asks nothing', async () => {
    app.has = {};
    await select('1');
    await showItems('i-1', 'i-10');
    expect(app.asked).toHaveLength(1);
  });

  test('a telemetry tick asks nothing', async () => {
    app.has = {};
    await select('1');
    FakeSource.last.emit('projector', { ...pj('1'), intakeTemp: '41 C' });
    FakeSource.last.emit('projectors', ALL);
    await settle();
    expect(app.asked).toHaveLength(1);
  });

  const ways: [string, () => Promise<unknown>][] = [
    ['nothing is selected', () => select()],
    ['several are selected', () => select('1', '2')],
    ['nothing is in sight', () => showItems()],
    ['the page is hidden', () => setVisible('hidden')],
  ];
  for (const [name, change] of ways) {
    test(`the app is told, once, when ${name}`, async () => {
      app.has = { 1: { 'i-10': known(40) } };
      await select('1');
      expect(panelValues.value('i-10')).toEqual(known(40));
      await change();
      expect(requests()).toEqual(['1: i-1 i-10', 'null:']);
      expect(app.last.lens).toBe(false);
      expect(panelValues.value('i-10')).toBeUndefined();
      await vi.advanceTimersByTimeAsync(300_000);
      expect(app.asked).toHaveLength(2);
    });
  }

  test('a page that is visible again asks again, and shows nothing until the answer', async () => {
    app.has = { 1: { 'i-10': known(40) } };
    await select('1');
    await setVisible('hidden');
    app.has = null;
    await setVisible('visible');
    expect(requests()).toEqual(['1: i-1 i-10', 'null:', '1: i-1 i-10']);
    expect(panelValues.value('i-10')).toBeUndefined();
    await app.last.answer(app.word('1', { 'i-10': known(44) }));
    expect(panelValues.value('i-10')).toEqual(known(44));
  });

  test('hidden and visible again before the request could leave: asked again', async () => {
    app.has = { 1: { 'i-10': known(40) } };
    await select('1');
    visible = 'hidden';
    document.dispatchEvent(new Event('visibilitychange'));
    flushSync();
    await setVisible('visible');
    expect(app.asked.length).toBeGreaterThan(1);
    expect(app.last.projector).toBe('1');
    expect(panelValues.value('i-10')).toEqual(known(40));
  });

  test('a viewer asks nothing, and a lock ends it without a word', async () => {
    app.has = { 1: { 'i-10': known(40) } };
    await select('1');
    FakeSource.last.emit('access', { role: 'viewer', controlAllowed: true });
    await settle();
    expect(app.asked).toHaveLength(1);
    expect(panelValues.projector).toBeNull();
    expect(panelValues.value('i-10')).toBeUndefined();

    FakeSource.last.emit('access', { role: 'operator', controlAllowed: true });
    await settle();
    expect(requests()).toEqual(['1: i-1 i-10', '1: i-1 i-10']);
    expect(panelValues.value('i-10')).toEqual(known(40));
  });
});

describe('one request at a time', () => {
  test('only the newest wish follows the one that is out', async () => {
    await select('1');
    await select('2');
    await showItems('i-7');
    await select('3');
    await showItems('i-4');
    expect(requests()).toEqual(['1: i-1 i-10']);
    await app.last.answer(app.word('1', { 'i-1': known('cinema') }));
    expect(requests()).toEqual(['1: i-1 i-10', '3: i-4']);
    await app.last.answer(app.word('3'));
    expect(app.asked).toHaveLength(2);
  });

  test('back at the projector that is being asked about: its answer counts', async () => {
    await select('1');
    await select('2');
    await select('1');
    await app.asked[0]?.answer(app.word('1', { 'i-1': known('cinema') }));
    expect(panelValues.value('i-1')).toEqual(known('cinema'));
    expect(requests().includes('2: i-1 i-10')).toBe(false);
  });

  test('the wish that ended while its request was out is taken back', async () => {
    await select('1');
    await select();
    expect(app.asked).toHaveLength(1);
    await app.last.answer(app.word('1'));
    expect(requests()).toEqual(['1: i-1 i-10', 'null:']);
  });
});

describe('what is taken for the truth', () => {
  test('another projector, whatever its revision, is dropped', async () => {
    await select('1');
    await select('2');
    await app.say('1', { 'i-1': known('cinema') }, 90);
    await app.asked[0]?.answer(app.word('1', { 'i-1': known('cinema') }));
    expect(panelValues.value('i-1')).toBeUndefined();
    // Nor does its revision count against the one that is selected.
    app.revision = 4;
    await app.last.answer(app.word('2', { 'i-1': known('standard') }));
    expect(panelValues.value('i-1')).toEqual(known('standard'));
  });

  test('the lower of two revisions is dropped: an answer that was overtaken', async () => {
    await select('1');
    const early = app.word('1', { 'i-10': known(40) });
    await app.say('1', { 'i-10': known(41) });
    await app.last.answer(early);
    expect(panelValues.value('i-10')).toEqual(known(41));
  });

  test('an event replaces all that was known', async () => {
    app.has = { 1: { 'i-1': known('cinema'), 'i-10': known(40) } };
    await select('1');
    await app.say('1', { 'i-10': known(41) });
    expect(panelValues.value('i-10')).toEqual(known(41));
    expect(panelValues.value('i-1')).toBeUndefined();
  });

  test('a new stream counts from the start: a restarted app is believed', async () => {
    app.has = { 1: { 'i-10': known(40) } };
    app.revision = 500;
    await select('1');
    app.has = { 1: { 'i-10': known(12) } };
    app.revision = 0;
    await app.drop();
    await app.begin(ALL, 's2');
    expect(app.last).toMatchObject({ stream: 's2', projector: '1' });
    expect(panelValues.value('i-10')).toEqual(known(12));
  });
});

describe('the values are kept up', () => {
  test('asked again well before the time the app gave', async () => {
    app.has = {};
    await select('1');
    await vi.advanceTimersByTimeAsync(29_000);
    expect(app.asked).toHaveLength(1);
    await vi.advanceTimersByTimeAsync(1_500);
    expect(requests()).toEqual(['1: i-1 i-10', '1: i-1 i-10']);
    await vi.advanceTimersByTimeAsync(30_000);
    expect(app.asked).toHaveLength(3);
  });

  test('by the time the app gave, not by a time of its own', async () => {
    app.has = {};
    await select('1');
    FakeSource.last.emit('stream', { id: 's2', renewWithin: 10 });
    await settle();
    const before = app.asked.length;
    await vi.advanceTimersByTimeAsync(5_000);
    expect(app.asked).toHaveLength(before + 1);
  });

  test('the app let go of it while it still shows: asked again, once', async () => {
    app.has = { 1: { 'i-10': known(40) } };
    await select('1');
    await app.say(null);
    expect(app.asked).toHaveLength(2);
    expect(panelValues.value('i-10')).toEqual(known(40));
  });

  test('a projector that was removed is asked for once more, and never again', async () => {
    app.has = { 1: { 'i-10': known(40) } };
    await select('1');
    app.has = null;
    await app.say(null);
    expect(app.asked).toHaveLength(2);
    await app.last.answer(app.word(null));
    await app.say(null);
    await vi.advanceTimersByTimeAsync(300_000);
    expect(app.asked).toHaveLength(2);
    expect(panelValues.value('i-10')).toBeUndefined();
  });

  test('a request that did not get through is made again, and nothing shows meanwhile', async () => {
    app.has = { 1: { 'i-10': known(40) } };
    await select('1');
    app.has = null;
    await vi.advanceTimersByTimeAsync(31_000);
    await app.last.fail();
    expect(app.asked).toHaveLength(2);
    expect(panelValues.value('i-10')).toBeUndefined();
    await vi.advanceTimersByTimeAsync(2_000);
    expect(app.asked).toHaveLength(3);
    await app.last.answer(app.word('1', { 'i-10': known(41) }));
    expect(panelValues.value('i-10')).toEqual(known(41));
  });
});

describe('the connection', () => {
  test('the values go with it, and nothing is asked until the next stream', async () => {
    app.has = { 1: { 'i-10': known(40) } };
    await select('1');
    await app.drop();
    expect(panelValues.value('i-10')).toBeUndefined();
    // The item stays one that shows a projector's value, not this tab's own.
    expect(panelValues.projector).toBe('1');
    await select('2');
    await app.drop();
    await vi.advanceTimersByTimeAsync(60_000);
    expect(app.asked).toHaveLength(1);
    await app.begin(ALL, 's2');
    expect(app.asked).toHaveLength(2);
    expect(app.last).toMatchObject({ stream: 's2', projector: '2' });
  });

  test('a request that is out when it is lost holds nothing up', async () => {
    await select('1');
    const lost = app.last;
    await app.drop();
    expect(lost.signal.aborted).toBe(true);
    await app.begin(ALL, 's2');
    expect(app.last).toMatchObject({ stream: 's2', projector: '1' });
    await lost.answer(app.word('1', { 'i-10': known(7) }));
    expect(panelValues.value('i-10')).toBeUndefined();
  });

  test('409: nothing more on this stream, the next one is asked', async () => {
    await select('1');
    await app.last.refuse(409);
    await select('2');
    await vi.advanceTimersByTimeAsync(300_000);
    expect(app.asked).toHaveLength(1);
    expect(panelValues.projector).toBe('2');
    await app.begin(ALL, 's2');
    expect(app.last).toMatchObject({ stream: 's2', projector: '2' });
  });

  for (const status of [403, 404]) {
    test(`${status}: as without values, until control changes`, async () => {
      await select('1');
      await app.last.refuse(status);
      expect(panelValues.projector).toBeNull();
      await select('2');
      await vi.advanceTimersByTimeAsync(300_000);
      expect(app.asked).toHaveLength(1);

      FakeSource.last.emit('access', { role: 'operator', controlAllowed: true });
      await settle();
      expect(app.asked).toHaveLength(2);
      await app.last.refuse(status);
      expect(app.asked).toHaveLength(2);
      await app.begin(ALL, 's2');
      expect(app.last).toMatchObject({ stream: 's2', projector: '2' });
    });
  }
});

describe('an app that does not read values', () => {
  beforeEach(async () => {
    live.disconnect();
    panelValues.reset();
    await app.connect(ALL, null);
  });

  test('is never asked, and the page is as without them', async () => {
    await select('1');
    await vi.advanceTimersByTimeAsync(300_000);
    expect(app.asked).toEqual([]);
    expect(panelValues.projector).toBeNull();
    expect(panelValues.offered).toBe(false);
  });

  test('in place of one that did, while the page stays open', async () => {
    await app.begin(ALL, 's1');
    app.has = {};
    await select('1');
    expect(panelValues.projector).toBe('1');
    await app.drop();
    await app.begin(ALL, null);
    await vi.advanceTimersByTimeAsync(6_000);
    expect(panelValues.offered).toBe(false);
    expect(panelValues.projector).toBeNull();
    expect(app.asked).toHaveLength(1);
  });
});

test('signing out forgets what the app could do', async () => {
  app.has = { 1: { 'i-10': known(40) } };
  await select('1');
  const { api } = await import('../src/lib/api/client');
  vi.spyOn(api, 'logout').mockResolvedValue(undefined as never);
  await session.logout();
  await settle();
  expect(panelValues.offered).toBe(false);
  expect(panelValues.value('i-10')).toBeUndefined();
  expect(app.asked).toHaveLength(1);
});
