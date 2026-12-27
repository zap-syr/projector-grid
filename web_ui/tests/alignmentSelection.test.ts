import { readFileSync } from 'node:fs';
import { resolve } from 'node:path';

import { render } from '@testing-library/svelte';
import { flushSync } from 'svelte';
import { afterEach, beforeEach, expect, test, vi } from 'vitest';

import App from '../src/App.svelte';
import type { Alignment, Config, Projector } from '../src/lib/api/types';
import { live } from '../src/lib/state/live.svelte';
import { selection } from '../src/lib/state/selection.svelte';
import { session } from '../src/lib/state/session.svelte';
import { FakeSource } from './valuesApp';

const fixture = <T>(name: string): T =>
  JSON.parse(
    readFileSync(resolve(import.meta.dirname, `../../test/fixtures/api/${name}.json`), 'utf8'),
  ) as T;

const config = fixture<Config>('config');
const base = fixture<Projector[]>('projectors')[1] as Projector;
const pj = (id: string, connection: Projector['connection'] = 'connected'): Projector => ({
  ...base,
  id,
  ip: `10.0.0.${id.slice(1)}`,
  connection,
});
const on: Alignment = {
  ...fixture<Alignment>('alignment'),
  focusedId: 'b2',
  roles: { b1: 'shown', b2: 'focused' },
};

beforeEach(() => {
  vi.stubGlobal('EventSource', FakeSource);
  // jsdom has no layout; the table only asks to be told about sizes.
  vi.stubGlobal(
    'ResizeObserver',
    class {
      observe() {}
      unobserve() {}
      disconnect() {}
    },
  );
  Element.prototype.scrollIntoView = () => {};
  vi.stubGlobal(
    'fetch',
    vi.fn(async (url: string) =>
      String(url).includes('api/config')
        ? Response.json(config)
        : Response.json({
            projectName: 'Hall',
            authenticated: true,
            role: 'operator',
            controlAllowed: true,
          }),
    ),
  );
});

afterEach(() => {
  selection.clear();
  live.projectors = [];
  live.alignment = null;
  session.role = null;
  session.status = 'loading';
  vi.unstubAllGlobals();
});

/** The signed-in page of an operator, with the app in Alignment mode. */
async function open(focused: Projector['connection']): Promise<void> {
  const before = FakeSource.last;
  render(App);
  await vi.waitFor(() => expect(FakeSource.last).not.toBe(before));
  FakeSource.last.emit('snapshot', {
    projectName: 'Hall',
    projectors: [pj('b1'), pj('b2', focused), pj('b3')],
    groups: [],
  });
  FakeSource.last.emit('alignment', on);
}

const ids = () => [...selection.ids];
const say = (connection: Projector['connection']) =>
  FakeSource.last.emit('projector', pj('b2', connection));

test('the focused projector going offline leaves the page quiet and selects it again later', async () => {
  await open('connected');
  expect(ids()).toEqual(['b2']);

  say('offline');
  expect(ids()).toEqual([]);

  say('connected');
  expect(ids()).toEqual(['b2']);
});

test('a page that opens on an offline focused projector selects it when it is back', async () => {
  await open('offline');
  expect(ids()).toEqual([]);

  say('connected');
  expect(ids()).toEqual(['b2']);
});

test('another selection snaps back while the focused projector is offline', async () => {
  await open('offline');
  selection.set(new Set(['b1']));
  flushSync();
  expect(ids()).toEqual([]);

  say('connected');
  expect(ids()).toEqual(['b2']);
});

test('a page back after a project change does not select by the old mode', async () => {
  await open('connected');
  const reconnect = (generation: number) =>
    FakeSource.last.emit('snapshot', {
      projectName: 'Hall',
      generation,
      projectors: [pj('b1'), pj('b2'), pj('b3')],
      groups: [],
    });
  reconnect(1);
  expect(ids()).toEqual(['b2']);

  // A copy of the project, opened while the page was away; the mode has ended.
  // What the app says of the mode follows the snapshot.
  reconnect(2);
  FakeSource.last.emit('alignment', fixture<Alignment>('alignment-off'));
  expect(ids()).toEqual([]);
});

test('the focus moving to another projector selects that one', async () => {
  await open('offline');
  FakeSource.last.emit('alignment', {
    ...on,
    focusedId: 'b3',
    roles: { b2: 'shown', b3: 'focused' },
  });
  expect(ids()).toEqual(['b3']);
});
