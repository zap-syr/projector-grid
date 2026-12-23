/**
 * One press of a sending button on the Control tab is one send: a browser
 * clicks again with every repeat of a held Enter or Space unless the key is
 * cancelled. jsdom never turns a key into a click, so the tests read the
 * cancel; the lens step buttons handle their keys themselves.
 */
import { readFileSync } from 'node:fs';
import { resolve } from 'node:path';

import { cleanup, fireEvent, render, screen } from '@testing-library/svelte';
import { flushSync } from 'svelte';
import { afterEach, describe, expect, test, vi } from 'vitest';

import { api } from '../src/lib/api/client';
import type { Config, DispatchResult, Projector } from '../src/lib/api/types';
import ControlPanel from '../src/lib/components/control/ControlPanel.svelte';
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

const config = fixture<Config>('config');
const base = fixture<Projector[]>('projectors')[1] as Projector;

const OK: DispatchResult = {
  command: 'PON',
  label: 'Power On',
  ok: 1,
  total: 1,
  failed: [],
  skipped: [],
  summary: '',
};

const STEP = /^(Shift|Focus|Zoom) /;

/** The buttons of the tab that open, switch or close something and send nothing. */
const SENDS_NOTHING = [
  'Hide control panel',
  'Details of 10.0.0.1',
  'Control',
  'Panel',
  'Slow',
  'Normal',
  'Fast',
  'Lens setup',
  'More patterns',
];

function open(screenKind: 'desktop' | 'tablet' | 'phone') {
  device.touch = screenKind !== 'desktop';
  device.phone = screenKind === 'phone';
  session.status = 'signedIn';
  session.role = 'operator';
  live.projectors = [
    { ...base, id: '1', ip: '10.0.0.1', connection: 'connected', lensLocked: false },
  ];
  selection.set(new Set(['1']));
  // Nothing asks, so every click of a sending button goes out.
  confirmations.fromStream({
    ...config.confirmations,
    power: 'never',
    shutter: 'never',
    lensHome: 'never',
    lensSteps: 'never',
    testPattern: 'never',
    input: 'never',
    askWhenHidden: false,
  });
  const actPost = vi.spyOn(api, 'act').mockResolvedValue(OK);
  // Not as a sheet: its header button would share the name of the shutter's Close.
  render(ControlPanel, { config, onclose: () => {} });
  return actPost;
}

const nameOf = (b: HTMLElement) => b.getAttribute('aria-label') ?? b.textContent?.trim() ?? '';

describe('a held Enter or Space on the Control tab', () => {
  afterEach(() => {
    cleanup();
    control.cancel();
    control.toast = null;
    device.touch = false;
    device.phone = false;
    selection.clear();
    live.projectors = [];
    vi.restoreAllMocks();
  });

  // Power, Shutter and OSD, the lock and Home, the dropdown rows' Set and Show,
  // and the test pattern buttons; the phone draws the patterns as tiles.
  test.each([
    ['desktop', 16],
    ['tablet', 16],
    ['phone', 23],
  ] as const)('sends once on every sending button (%s)', async (kind, count) => {
    const actPost = open(kind);
    await fireEvent.click(screen.getByRole('button', { name: 'Lens setup' }));
    flushSync();
    const sends = screen
      .getAllByRole('button')
      .filter((b) => !STEP.test(nameOf(b)) && !SENDS_NOTHING.includes(nameOf(b)));
    expect(sends.map(nameOf), sends.map(nameOf).join(' | ')).toHaveLength(count);

    for (const button of sends) {
      const name = nameOf(button);
      for (const key of ['Enter', ' ']) {
        // The first press clicks; its repeats must not.
        expect(await fireEvent.keyDown(button, { key }), name).toBe(true);
        expect(await fireEvent.keyDown(button, { key, repeat: true }), name).toBe(false);
      }
      // A held Tab goes on moving the focus.
      expect(await fireEvent.keyDown(button, { key: 'Tab', repeat: true }), name).toBe(true);
      actPost.mockClear();
      await fireEvent.click(button);
      expect(actPost, name).toHaveBeenCalledTimes(1);
    }
  });

  test.each(['desktop', 'tablet'] as const)(
    'leaves the lens steps as they were: a held key steps once (%s)',
    async (kind) => {
      const actPost = open(kind);
      const steps = screen.getAllByRole('button').filter((b) => STEP.test(nameOf(b)));
      expect(steps).toHaveLength(kind === 'desktop' ? 24 : 8);
      for (const button of steps) {
        for (const key of ['Enter', ' ']) {
          actPost.mockClear();
          expect(await fireEvent.keyDown(button, { key }), nameOf(button)).toBe(true);
          // Not cancelled: the button ignores the repeat by itself.
          expect(await fireEvent.keyDown(button, { key, repeat: true }), nameOf(button)).toBe(true);
          expect(actPost, nameOf(button)).toHaveBeenCalledTimes(1);
        }
      }
    },
  );
});
