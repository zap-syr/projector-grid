/**
 * The role after a page was away: the stream says it again on every connect,
 * and the page lets go of what only an operator has.
 */
import { readFileSync } from 'node:fs';
import { resolve } from 'node:path';

import { render, screen, waitFor } from '@testing-library/svelte';
import { flushSync } from 'svelte';
import { afterEach, beforeEach, expect, type MockInstance, test, vi } from 'vitest';

import App from '../src/App.svelte';
import { api } from '../src/lib/api/client';
import type { Config, Projector, Role } from '../src/lib/api/types';
import { act } from '../src/lib/logic/actions';
import { control } from '../src/lib/state/control.svelte';
import { selection } from '../src/lib/state/selection.svelte';
import { session } from '../src/lib/state/session.svelte';
import { FakeSource } from './valuesApp';

const fixture = <T>(name: string): T =>
  JSON.parse(
    readFileSync(resolve(import.meta.dirname, `../../test/fixtures/api/${name}.json`), 'utf8'),
  ) as T;

const projectors = fixture<Projector[]>('projectors');
const config = fixture<Config>('config');

let post: MockInstance<typeof api.act>;

beforeEach(() => {
  vi.stubGlobal('EventSource', FakeSource);
  vi.stubGlobal(
    'ResizeObserver',
    class {
      observe() {}
      unobserve() {}
      disconnect() {}
    },
  );
  // jsdom has none; the toolbar brings its pressed chip into view.
  Element.prototype.scrollIntoView = () => {};
  post = vi.spyOn(api, 'act');
  vi.spyOn(api, 'config').mockResolvedValue(config);
  vi.spyOn(api, 'panel').mockResolvedValue(fixture('panel'));
});

afterEach(() => {
  control.reset();
  selection.clear();
  session.role = null;
  session.status = 'loading';
  vi.restoreAllMocks();
  vi.unstubAllGlobals();
});

/** The events of one connect, in the server's order. */
function connect(role: Role, controlAllowed = true) {
  FakeSource.last.emit('access', { role, controlAllowed });
  FakeSource.last.emit('snapshot', { projectName: 'Hall', projectors, groups: [] });
  flushSync();
}

async function open(role: Role) {
  vi.spyOn(api, 'session').mockResolvedValue({
    projectName: 'Hall',
    authenticated: true,
    role,
    controlAllowed: true,
  });
  render(App);
  await waitFor(() => expect(FakeSource.last).toBeDefined());
  connect(role);
}

/** The network goes and the browser connects again by itself. */
function reconnect(role: Role, controlAllowed = true) {
  FakeSource.last.onerror?.();
  flushSync();
  connect(role, controlAllowed);
}

test('a viewer now: the selection and an open question go with the controls', async () => {
  await open('operator');
  selection.set(new Set([(projectors[0] as Projector).id]));
  flushSync();
  control.request(act.power(true), (code) => code);
  flushSync();
  expect(control.pending).not.toBeNull();

  reconnect('viewer', false);

  expect(session.role).toBe('viewer');
  expect(selection.ids.size).toBe(0);
  expect(control.pending).toBeNull();
  expect(screen.queryByRole('button', { name: 'Unlock control' })).toBeNull();
  expect(screen.queryByRole('button', { name: 'Alignment' })).toBeNull();
  expect(post).not.toHaveBeenCalled();
});

test('unlocked while away: the operator controls are there', async () => {
  await open('viewer');
  await waitFor(() => expect(screen.getByRole('button', { name: 'Unlock control' })).toBeTruthy());

  reconnect('operator');

  expect(screen.queryByRole('button', { name: 'Unlock control' })).toBeNull();
  expect(screen.getByRole('button', { name: 'Alignment' })).toBeTruthy();
});

test('control allowed again while away: Unlock control is offered', async () => {
  await open('viewer');
  reconnect('viewer', false);
  expect(screen.queryByRole('button', { name: 'Unlock control' })).toBeNull();

  reconnect('viewer', true);

  expect(screen.getByRole('button', { name: 'Unlock control' })).toBeTruthy();
});
