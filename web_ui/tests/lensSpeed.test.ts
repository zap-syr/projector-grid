import { cleanup, fireEvent, render, screen } from '@testing-library/svelte';
import { afterEach, beforeEach, describe, expect, test, vi } from 'vitest';

import type { Config } from '../src/lib/api/types';
import ControlPanel from '../src/lib/components/control/ControlPanel.svelte';
import { device } from '../src/lib/state/device.svelte';

const KEY = 'pg.lensSpeed.v1';

beforeEach(() => {
  sessionStorage.clear();
  vi.resetModules();
});

afterEach(() => {
  cleanup();
  device.touch = false;
});

describe('lens speed store', () => {
  const load = async () => (await import('../src/lib/state/lensSpeed.svelte')).lensSpeed;

  test('defaults to normal', async () => {
    expect((await load()).value).toBe('normal');
  });

  test('keeps the chosen speed in sessionStorage', async () => {
    (await load()).set('fast');
    expect(sessionStorage.getItem(KEY)).toBe('fast');
    expect((await load()).value).toBe('fast');
    vi.resetModules();
    expect((await load()).value).toBe('fast');
  });

  test('ignores an unknown stored value', async () => {
    sessionStorage.setItem(KEY, 'warp');
    expect((await load()).value).toBe('normal');
  });
});

describe('touch lens speed in the control panel', () => {
  const config = {
    inputs: [],
    lensCalibrations: [],
    lensTypes: [],
    testPatterns: [],
  } as unknown as Config;
  const open = () => {
    device.touch = true;
    render(ControlPanel, { config, sheet: true, onclose: () => {} });
  };
  const pressed = (name: string) =>
    screen.getByRole('button', { name }).getAttribute('aria-pressed');

  test('the touch lens speed survives closing and reopening the control panel', async () => {
    open();
    expect(pressed('Normal')).toBe('true');
    await fireEvent.click(screen.getByRole('button', { name: 'Fast' }));
    expect(pressed('Fast')).toBe('true');
    cleanup();
    open();
    expect(pressed('Fast')).toBe('true');
    expect(pressed('Normal')).toBe('false');
  });
});
