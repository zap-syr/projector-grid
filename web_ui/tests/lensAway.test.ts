/**
 * Alignment mode with a focused projector that is offline: there is nothing
 * the lens block could move, so it is off until the projector is back.
 */
import { readFileSync } from 'node:fs';
import { resolve } from 'node:path';

import { cleanup, fireEvent, render, screen, waitFor, within } from '@testing-library/svelte';
import { flushSync } from 'svelte';
import { afterEach, beforeEach, describe, expect, type MockInstance, test, vi } from 'vitest';

import App from '../src/App.svelte';
import { api } from '../src/lib/api/client';
import type { Alignment, Config, Projector } from '../src/lib/api/types';
import AlignScreen from '../src/lib/components/alignment/AlignScreen.svelte';
import { control } from '../src/lib/state/control.svelte';
import { device } from '../src/lib/state/device.svelte';
import { live } from '../src/lib/state/live.svelte';
import { selection } from '../src/lib/state/selection.svelte';
import { session } from '../src/lib/state/session.svelte';
import { FakeSource } from './valuesApp';

const fixture = <T>(name: string): T =>
  JSON.parse(
    readFileSync(resolve(import.meta.dirname, `../../test/fixtures/api/${name}.json`), 'utf8'),
  ) as T;

const config = fixture<Config>('config');
// n2 is the focused one.
const on = fixture<Alignment>('alignment');
const projectors = fixture<Projector[]>('projectors').map((p): Projector => ({
  ...p,
  connection: 'connected',
  lensLocked: false,
}));
const offline = projectors.map((p): Projector =>
  p.id === on.focusedId ? { ...p, connection: 'offline' } : p,
);

/** What acts on the lens: the steps, the lock, Home and the calibration's Set. */
const LENS = /^(Shift|Focus|Zoom) |^Home position$|^Lock lens$|^Set$/;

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
  // jsdom has neither.
  Element.prototype.scrollIntoView = () => {};
  Element.prototype.setPointerCapture = () => {};
  post = vi.spyOn(api, 'act').mockReturnValue(new Promise(() => {}));
  vi.spyOn(api, 'config').mockResolvedValue(config);
  vi.spyOn(api, 'panel').mockResolvedValue(fixture('panel'));
});

afterEach(() => {
  cleanup();
  control.reset();
  selection.clear();
  live.projectors = [];
  live.alignment = null;
  session.role = null;
  session.status = 'loading';
  device.touch = false;
  vi.useRealTimers();
  vi.restoreAllMocks();
  vi.unstubAllGlobals();
});

const lens = () => screen.getAllByRole('button', { name: LENS }) as HTMLButtonElement[];
const off = () => lens().filter((b) => b.disabled).length;
const button = (name: string) => screen.getByRole('button', { name }) as HTMLButtonElement;
const show = (list: Projector[]) => {
  live.projectors = list;
  flushSync();
};

/** The page on a computer, in Alignment mode: the lens is the side panel. */
async function open() {
  vi.spyOn(api, 'session').mockResolvedValue({
    projectName: 'Hall',
    authenticated: true,
    role: 'operator',
    controlAllowed: true,
  });
  render(App);
  await waitFor(() => expect(FakeSource.last).toBeDefined());
  FakeSource.last.emit('snapshot', { projectName: 'Hall', projectors, groups: [] });
  FakeSource.last.emit('alignment', on);
  await waitFor(() => expect(screen.getByRole('complementary', { name: 'Lens' })).toBeTruthy());
  const panel = screen.getByRole('complementary', { name: 'Lens' });
  await fireEvent.click(within(panel).getByRole('button', { name: /Lens setup/ }));
}

describe('the side panel', () => {
  test('is off while the focused projector is offline, and on again after', async () => {
    await open();
    const all = lens().length;
    expect(all).toBeGreaterThan(20);
    expect(off()).toBe(0);

    show(offline);
    expect(off()).toBe(all);

    show(projectors);
    expect(off()).toBe(0);
  });

  test('its keys send nothing then; stepping and Exit stay', async () => {
    await open();
    show(offline);
    for (const key of ['ArrowUp', 'ArrowDown', 'ArrowLeft', 'ArrowRight']) {
      await fireEvent.keyDown(window, { key });
    }
    expect(post).not.toHaveBeenCalled();
    for (const name of ['Previous projector', 'Next projector', 'Exit alignment', 'Neighbours']) {
      expect(button(name).disabled, name).toBe(false);
    }
  });

  test('the focus stays in the block whose button goes off', async () => {
    await open();
    const far = button('Focus Far, normal');
    far.focus();
    show(offline);
    await waitFor(() =>
      expect(document.activeElement).toBe(screen.getByRole('group', { name: 'Lens' })),
    );
  });

  test('a held button stops, and stays stopped', async () => {
    await open();
    vi.useFakeTimers();
    post.mockResolvedValue({
      command: '',
      label: 'Focus',
      ok: 1,
      total: 1,
      failed: [],
      skipped: [],
      summary: '',
    });
    const far = button('Focus Far, normal');
    await fireEvent.pointerDown(far, { button: 0, pointerId: 1 });
    await vi.advanceTimersByTimeAsync(600);
    const sent = post.mock.calls.length;
    expect(sent).toBeGreaterThan(1);
    show(offline);
    // Back before the next repeat was due.
    show(projectors);
    await vi.advanceTimersByTimeAsync(1000);
    expect(post).toHaveBeenCalledTimes(sent);
    expect(far.classList.contains('hold')).toBe(false);
  });
});

describe('the Alignment screen of a phone', () => {
  test('is off while the focused projector is offline', async () => {
    device.touch = true;
    session.status = 'signedIn';
    session.role = 'operator';
    live.projectors = offline;
    live.alignment = on;
    // What the page does in this mode: the selection is the focused projector.
    selection.set(new Set([on.focusedId as string]));
    render(AlignScreen, { config, operator: true });
    flushSync();
    expect(lens().length).toBeGreaterThan(5);
    expect(off()).toBe(lens().length);
    for (const name of ['Previous projector', 'Next projector', 'Exit alignment', 'Neighbours']) {
      expect(button(name).disabled, name).toBe(false);
    }
    show(projectors);
    expect(off()).toBe(0);
  });
});
