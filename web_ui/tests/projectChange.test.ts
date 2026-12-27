/**
 * What goes with a project when the app opens or starts another one: the
 * selection, an open question and the approvals. A copy made with Save As keeps
 * the projector ids, so nothing else would tell them apart.
 */
import { readFileSync } from 'node:fs';
import { resolve } from 'node:path';

import { cleanup, fireEvent, render, screen } from '@testing-library/svelte';
import { flushSync } from 'svelte';
import { afterEach, beforeEach, expect, type MockInstance, test, vi } from 'vitest';

import { api } from '../src/lib/api/client';
import type {
  Config,
  Confirmations,
  DispatchResult,
  Panel,
  PanelItem,
  Projector,
} from '../src/lib/api/types';
import MapView from '../src/lib/components/map/MapView.svelte';
import { act } from '../src/lib/logic/actions';
import { panelItem } from '../src/lib/logic/panel';
import { confirmations } from '../src/lib/state/confirmations.svelte';
import { control } from '../src/lib/state/control.svelte';
import { details } from '../src/lib/state/details.svelte';
import { live } from '../src/lib/state/live.svelte';
import { preview } from '../src/lib/state/preview.svelte';
import { selection } from '../src/lib/state/selection.svelte';
import { session } from '../src/lib/state/session.svelte';
import { FakeSource } from './valuesApp';

const fixture = <T>(name: string): T =>
  JSON.parse(
    readFileSync(resolve(import.meta.dirname, `../../test/fixtures/api/${name}.json`), 'utf8'),
  ) as T;

const policy: Confirmations = fixture<Config>('config').confirmations;
const base = fixture<Projector[]>('projectors')[1] as Projector;
const pj = (id: string, connection: Projector['connection'] = 'connected'): Projector => ({
  ...base,
  id,
  ip: `10.0.0.${id}`,
  connection,
  lensLocked: false,
});
const ALL = [pj('1'), pj('2')];

const result: DispatchResult = {
  command: '',
  label: 'x',
  ok: 1,
  total: 1,
  failed: [],
  skipped: [],
  summary: '',
};

let post: MockInstance<typeof api.act>;
/** The app's number of the project on screen; it only goes up. */
let generation = 0;

const snapshot = (projectors = ALL) =>
  FakeSource.last.emit('snapshot', { projectName: 'Hall', generation, projectors, groups: [] });
const project = (name = 'Hall') => FakeSource.last.emit('project', { name, generation });
const projectors = (list: Projector[]) => FakeSource.last.emit('projectors', list);
const select = (...ids: string[]) => {
  selection.set(new Set(ids));
  flushSync();
};
const ids = () => [...selection.ids];
const label = (code: string) => code;

beforeEach(() => {
  vi.stubGlobal('EventSource', FakeSource);
  session.role = 'operator';
  confirmations.fromStream({ ...policy, power: 'always', lensSteps: 'always' });
  post = vi.spyOn(api, 'act').mockResolvedValue(result);
  live.connect();
});

afterEach(() => {
  cleanup();
  details.close();
  preview.close();
  control.reset();
  selection.clear();
  live.disconnect();
  live.projectors = [];
  session.role = null;
  confirmations.streamClosed();
  vi.restoreAllMocks();
  vi.unstubAllGlobals();
});

// First in the file: the page has not been told a number before.
test('the first number the app says clears nothing', () => {
  live.projectors = ALL;
  select('1');
  generation++;
  snapshot();
  expect(ids()).toEqual(['1']);
});

test('another project takes the selection, also of a projector that answers later', () => {
  snapshot();
  select('1');
  projectors([pj('1', 'offline'), pj('2')]);
  generation++;
  project('Copy');
  projectors(ALL);
  expect(ids()).toEqual([]);
  expect(selection.anchor).toBeNull();
});

test('a late list of the new project keeps what was selected since the change', () => {
  snapshot();
  select('1');
  generation++;
  project('Copy');
  select('2');
  projectors([pj('1'), pj('2'), pj('3')]);
  expect(ids()).toEqual(['2']);
});

test('the list of the new project may come before the change is said', () => {
  snapshot();
  select('1');
  generation++;
  projectors([pj('1'), pj('2'), pj('3')]);
  project('Copy');
  expect(ids()).toEqual([]);
});

test('an open question is closed unsent', () => {
  snapshot();
  select('1');
  control.request(act.power(true), label);
  expect(control.pending).not.toBeNull();
  generation++;
  project('Copy');
  expect(control.pending).toBeNull();
  control.confirm();
  expect(post).not.toHaveBeenCalled();
});

test('a control held by an open question is let go', () => {
  const item = panelItem(fixture<Panel>('panel'), 'i-1') as PanelItem;
  const done = vi.fn();
  snapshot();
  select('1');
  control.requestPanel({ ...item, dangerous: true }, undefined, () => done);
  expect(control.pending).not.toBeNull();
  generation++;
  project('Copy');
  expect(done).toHaveBeenCalledTimes(1);
  expect(post).not.toHaveBeenCalled();
});

test('Save As keeps the selection and the question', () => {
  snapshot();
  select('1');
  control.request(act.power(true), label);
  project('Hall 2');
  expect(session.projectName).toBe('Hall 2');
  expect(ids()).toEqual(['1']);
  expect(control.pending).not.toBeNull();
});

test('a page that was away clears by the number in the snapshot', () => {
  snapshot();
  select('1');
  control.request(act.power(true), label);
  snapshot();
  expect(ids()).toEqual(['1']);
  expect(control.pending).not.toBeNull();
  generation++;
  snapshot();
  expect(ids()).toEqual([]);
  expect(control.pending).toBeNull();
  expect(post).not.toHaveBeenCalled();
});

/** The details and the Remote Preview of projector 1, open. */
function openViews() {
  snapshot();
  details.toggle('1', ['1', '2']);
  const stream = FakeSource.last;
  preview.open(['1', '2'], '1');
  const closed = vi.spyOn(FakeSource.last, 'close');
  // The helpers go on talking to the page's own stream.
  FakeSource.last = stream;
  return closed;
}

const another: [string, () => void][] = [
  ['the change is said', () => project('Copy')],
  ['a page that was away hears of it', () => snapshot()],
];
for (const [name, change] of another) {
  test(`the details and the Remote Preview close, the feed with them: ${name}`, () => {
    const closed = openViews();
    generation++;
    change();
    expect(details.id).toBeNull();
    expect(preview.id).toBeNull();
    expect(closed).toHaveBeenCalledTimes(1);
  });
}

test('Save As keeps the details and the Remote Preview', () => {
  const closed = openViews();
  project('Hall 2');
  snapshot();
  expect(details.id).toBe('1');
  expect(preview.id).toBe('1');
  expect(closed).not.toHaveBeenCalled();
});

test('a tile’s details on the Map close as well', async () => {
  vi.stubGlobal(
    'ResizeObserver',
    class {
      observe() {}
      unobserve() {}
      disconnect() {}
    },
  );
  const { container } = render(MapView, { config: fixture<Config>('config'), operator: false });
  snapshot();
  await fireEvent.click(container.querySelector('[data-id="1"]') as Element);
  const popover = () => screen.queryByLabelText('Projector 10.0.0.1', { selector: '.pop' });
  expect(popover()).not.toBeNull();
  project('Hall 2');
  expect(popover()).not.toBeNull();
  generation++;
  project('Copy');
  expect(popover()).toBeNull();
});

test('an app that says no number changes nothing', () => {
  snapshot();
  select('1');
  FakeSource.last.emit('project', { name: 'Other' });
  FakeSource.last.emit('snapshot', { projectName: 'Other', projectors: ALL, groups: [] });
  expect(ids()).toEqual(['1']);
});

test('an approval of the old project is asked for again', () => {
  const step = () => control.request(act.lensStep('zoom', true, 'slow'), label);
  snapshot();
  select('1');
  step();
  control.confirm();
  expect(step()).toBe(true);
  expect(control.pending).toBeNull();
  generation++;
  project('Copy');
  select('1');
  post.mockClear();
  expect(step()).toBe(false);
  expect(control.pending).not.toBeNull();
  expect(post).not.toHaveBeenCalled();
});
