import { readFileSync } from 'node:fs';
import { resolve } from 'node:path';

import { fireEvent, render, screen } from '@testing-library/svelte';
import { flushSync } from 'svelte';
import { afterEach, beforeEach, describe, expect, type MockInstance, test, vi } from 'vitest';

import { api } from '../src/lib/api/client';
import type { Config, DispatchResult, Projector } from '../src/lib/api/types';
import HoldButton from '../src/lib/components/control/HoldButton.svelte';
import ConfirmDialog from '../src/lib/components/shell/ConfirmDialog.svelte';
import { act } from '../src/lib/logic/actions';
import { PressGuard } from '../src/lib/logic/pressGuard';
import { confirmations } from '../src/lib/state/confirmations.svelte';
import { control } from '../src/lib/state/control.svelte';
import { live } from '../src/lib/state/live.svelte';
import { selection } from '../src/lib/state/selection.svelte';

const fixture = <T>(name: string): T =>
  JSON.parse(
    readFileSync(resolve(import.meta.dirname, `../../test/fixtures/api/${name}.json`), 'utf8'),
  ) as T;

const base = fixture<Projector[]>('projectors')[1] as Projector;
const pj = (id: string): Projector => ({
  ...base,
  id,
  name: `PJ-${id}`,
  ip: `10.0.0.${id}`,
  connection: 'connected',
  lensLocked: false,
});
const result: DispatchResult = {
  command: 'VXX:LNSI2=+00100',
  label: 'Lens Shift H',
  ok: 1,
  total: 1,
  failed: [],
  skipped: [],
  summary: '',
};
const label = (c: string) => c;
const select = (...ids: string[]) => selection.set(new Set(ids));

beforeEach(() => {
  live.projectors = ['1', '2', '3', '4', '5', '6'].map(pj);
  confirmations.fromStream({
    ...fixture<Config>('config').confirmations,
    lensSteps: 'always',
  });
});

afterEach(() => {
  control.cancel();
  selection.clear();
  live.projectors = [];
  confirmations.streamClosed();
  vi.useRealTimers();
  vi.restoreAllMocks();
});

describe('the opening press does not press the dialog', () => {
  test('the second click of a double click does nothing', () => {
    const guard = new PressGuard();
    guard.open(1000);
    expect(guard.blocks(2, 1300)).toBe(true);
    expect(guard.blocks(1, 1499)).toBe(true);
    expect(guard.blocks(1, 1500)).toBe(false);
  });

  test('a held Enter or Space does not press the button that took the focus', () => {
    vi.useFakeTimers();
    const guard = new PressGuard();
    guard.keydown('Enter');
    guard.open(0);
    // Past the double-click interval, the key repeats still click with detail 0.
    expect(guard.blocks(0, 2000)).toBe(true);
    expect(guard.blocks(1, 2000)).toBe(false);

    // Space clicks on release: the click comes before the guard lets go.
    guard.keyup('Enter');
    expect(guard.blocks(0, 2000)).toBe(true);
    vi.runAllTimers();
    expect(guard.blocks(0, 2000)).toBe(false);
  });

  test('a key that was not held at opening blocks nothing', () => {
    const guard = new PressGuard();
    guard.keydown('KeyA');
    guard.open(0);
    expect(guard.blocks(0, 2000)).toBe(false);
  });

  test('a click on the dialog right after it opened does nothing; a later one answers', async () => {
    const sent = vi.spyOn(api, 'act').mockResolvedValue(result);
    render(ConfirmDialog);
    select('1', '2');
    control.request(act.power(false), label);
    flushSync();

    await fireEvent.click(screen.getByRole('button', { name: 'Standby' }));
    await fireEvent.click(screen.getByRole('button', { name: 'Cancel' }));
    expect(control.pending).not.toBeNull();
    expect(sent).not.toHaveBeenCalled();

    await new Promise((r) => setTimeout(r, 520));
    await fireEvent.click(screen.getByRole('button', { name: 'Standby' }));
    expect(control.pending).toBeNull();
    expect(sent).toHaveBeenCalledTimes(1);
  });

  test('Escape cancels, and its repeats stay away from the page behind', async () => {
    render(ConfirmDialog);
    select('1', '2');
    control.request(act.power(false), label);
    flushSync();

    // dispatchEvent answers false when a handler called preventDefault.
    expect(await fireEvent.keyDown(window, { key: 'Escape', code: 'Escape' })).toBe(false);
    expect(control.pending).toBeNull();
    expect(await fireEvent.keyDown(window, { key: 'Escape', code: 'Escape', repeat: true })).toBe(
      false,
    );
    await fireEvent.keyUp(window, { key: 'Escape', code: 'Escape' });
    // A new Escape press is the page's again.
    expect(await fireEvent.keyDown(window, { key: 'Escape', code: 'Escape' })).toBe(true);
  });
});

describe('key tracking survives a lost keyup (window blur)', () => {
  test('a stale held Enter does not block the keyboard on a later dialog', () => {
    const guard = new PressGuard();
    guard.keydown('Enter');
    // Alt-Tab: the keyup never reaches the page.
    window.dispatchEvent(new Event('blur'));
    guard.open(0);
    expect(guard.blocks(0, 1000)).toBe(false);
    guard.dispose();
  });

  test('a stale held Space, seen at opening, is forgotten by a blur too', () => {
    const guard = new PressGuard();
    guard.keydown('Space');
    guard.open(0);
    expect(guard.blocks(0, 1000)).toBe(true);
    window.dispatchEvent(new Event('blur'));
    expect(guard.blocks(0, 1000)).toBe(false);
    guard.dispose();
  });

  test('Escape consumed by the dialog does not swallow a later Escape after a blur', async () => {
    render(ConfirmDialog);
    select('1', '2');
    control.request(act.power(false), label);
    flushSync();
    await fireEvent.keyDown(window, { key: 'Escape', code: 'Escape' });
    expect(control.pending).toBeNull();
    window.dispatchEvent(new Event('blur'));
    expect(await fireEvent.keyDown(window, { key: 'Escape', code: 'Escape' })).toBe(true);
  });
});

describe('a held lens button', () => {
  let sent: MockInstance<typeof api.act>;
  const step = () => control.request(act.lensStep('shiftH', true, 'normal'), label);
  const hold = () => {
    const { container } = render(HoldButton, {
      label: 'Shift right',
      onstep: step,
      children: (() => {}) as never,
    });
    return container.querySelector('button') as HTMLButtonElement;
  };

  beforeEach(() => {
    vi.useFakeTimers();
    HTMLElement.prototype.setPointerCapture = vi.fn();
    sent = vi.spyOn(api, 'act').mockResolvedValue(result);
  });

  test('hold repeats while the dialog is open send nothing, and no burst follows Move lens', () => {
    select('4', '5');
    const button = hold();
    fireEvent.pointerDown(button);
    expect(control.pending).not.toBeNull();

    vi.advanceTimersByTime(2000);
    expect(sent).not.toHaveBeenCalled();

    control.confirm();
    expect(sent).toHaveBeenCalledTimes(1);
    vi.advanceTimersByTime(2000);
    expect(sent).toHaveBeenCalledTimes(1);

    // A new hold repeats as usual: the press, then one step per 250 ms.
    fireEvent.pointerDown(button);
    vi.advanceTimersByTime(500);
    fireEvent.pointerUp(button);
    expect(sent).toHaveBeenCalledTimes(4);
    vi.advanceTimersByTime(2000);
    expect(sent).toHaveBeenCalledTimes(4);
  });

  test('the mouse press that opens the dialog leaves the focus on Move lens', async () => {
    vi.useRealTimers();
    // A set no earlier test armed.
    select('1', '6');
    render(ConfirmDialog);
    const button = hold();
    await fireEvent.pointerDown(button);
    flushSync();
    expect(document.activeElement).toBe(screen.getByRole('button', { name: 'Move lens' }));

    // The browser's mousedown would move the focus to the lens button: it must be refused.
    expect(await fireEvent.mouseDown(button)).toBe(false);
    expect(document.activeElement).toBe(screen.getByRole('button', { name: 'Move lens' }));
    // And the scrim does not drop it either; Enter then answers the dialog.
    const overlay = document.querySelector('.overlay') as HTMLElement;
    expect(await fireEvent.mouseDown(overlay)).toBe(false);
    expect(document.activeElement).toBe(screen.getByRole('button', { name: 'Move lens' }));
    await new Promise((r) => setTimeout(r, 520));
    await fireEvent.click(document.activeElement as HTMLElement);
    expect(control.pending).toBeNull();
    expect(sent).toHaveBeenCalledTimes(1);
  });

  test('a touch hold behaves the same', () => {
    select('6', '3');
    const button = hold();
    fireEvent.pointerDown(button, { pointerType: 'touch' });
    vi.advanceTimersByTime(1000);
    fireEvent.pointerUp(button, { pointerType: 'touch' });
    expect(sent).not.toHaveBeenCalled();
    expect(control.pending).not.toBeNull();
  });
});
