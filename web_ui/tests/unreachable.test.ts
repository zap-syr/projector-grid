/**
 * A press while the app cannot be reached says so, and is never sent again by
 * itself. `fetch` is what fails here, so the whole way from the press to the
 * words is the real one.
 */
import { readFileSync } from 'node:fs';
import { resolve } from 'node:path';

import { cleanup, fireEvent, render, screen } from '@testing-library/svelte';
import { flushSync } from 'svelte';
import { afterEach, beforeEach, describe, expect, type Mock, test, vi } from 'vitest';

import { api, ApiError } from '../src/lib/api/client';
import type { Config, Panel, PanelItem, Projector } from '../src/lib/api/types';
import ControlPanel from '../src/lib/components/control/ControlPanel.svelte';
import Header from '../src/lib/components/shell/Header.svelte';
import Login from '../src/lib/components/shell/Login.svelte';
import Toast from '../src/lib/components/shell/Toast.svelte';
import UnlockDialog from '../src/lib/components/shell/UnlockDialog.svelte';
import { act } from '../src/lib/logic/actions';
import { panelItem } from '../src/lib/logic/panel';
import { alerts } from '../src/lib/state/alerts.svelte';
import { alignment } from '../src/lib/state/alignment.svelte';
import { commandPanel } from '../src/lib/state/commandPanel.svelte';
import { config as configState } from '../src/lib/state/config.svelte';
import { confirmations } from '../src/lib/state/confirmations.svelte';
import { control } from '../src/lib/state/control.svelte';
import { device } from '../src/lib/state/device.svelte';
import { live } from '../src/lib/state/live.svelte';
import { preview } from '../src/lib/state/preview.svelte';
import { selection } from '../src/lib/state/selection.svelte';
import { session } from '../src/lib/state/session.svelte';

const fixture = <T>(name: string): T =>
  JSON.parse(
    readFileSync(resolve(import.meta.dirname, `../../test/fixtures/api/${name}.json`), 'utf8'),
  ) as T;

const config = fixture<Config>('config');
const PANEL = fixture<Panel>('panel');
const base = fixture<Projector[]>('projectors')[1] as Projector;
const pj = (id: string): Projector => ({
  ...base,
  id,
  ip: `10.0.0.${id}`,
  connection: 'connected',
  lensLocked: false,
});

const NOT_SENT = 'Not sent, the app cannot be reached';

let fetched: Mock<typeof fetch>;
/** What no `catch` took. */
let unhandled: unknown[];
const onUnhandled = (e: unknown) => unhandled.push(e);

/** Lets every answer that is on its way arrive. */
const arrived = () => new Promise((r) => setTimeout(r, 0));
const toast = () => control.toast;
const paths = () => fetched.mock.calls.map((c) => c[0]);

beforeEach(() => {
  unhandled = [];
  process.on('unhandledRejection', onUnhandled);
  fetched = vi.fn<typeof fetch>(() => Promise.reject(new TypeError('Failed to fetch')));
  vi.stubGlobal('fetch', fetched);
  vi.stubGlobal(
    'ResizeObserver',
    class {
      observe() {}
      unobserve() {}
      disconnect() {}
    },
  );
  Element.prototype.setPointerCapture = () => {};
  session.status = 'signedIn';
  session.role = 'operator';
  session.controlAllowed = true;
  live.projectors = [pj('1'), pj('2')];
  selection.set(new Set(['1']));
  confirmations.fromStream({
    ...config.confirmations,
    power: 'never',
    lensHome: 'never',
    lensSteps: 'never',
    customCommands: 'never',
    askWhenHidden: false,
  });
  control.toast = null;
  flushSync();
});

afterEach(async () => {
  vi.useRealTimers();
  await arrived();
  process.off('unhandledRejection', onUnhandled);
  cleanup();
  control.reset();
  preview.close();
  selection.clear();
  live.projectors = [];
  session.role = null;
  session.status = 'loading';
  confirmations.streamClosed();
  device.pinPad = false;
  device.touch = false;
  vi.restoreAllMocks();
  vi.unstubAllGlobals();
  expect(unhandled).toEqual([]);
});

describe('a press says that nothing was sent', () => {
  test('a command', async () => {
    control.request(act.power(true), (code) => code);
    await arrived();
    expect(toast()).toEqual({ text: NOT_SENT, ok: false });
    expect(paths()).toEqual(['/api/actions']);
  });

  test('a press of a panel item', async () => {
    vi.spyOn(api, 'panel').mockResolvedValue(PANEL);
    await commandPanel.refresh();
    const done = vi.fn();
    control.requestPanel(panelItem(PANEL, 'i-2') as PanelItem, 'on', () => done);
    await arrived();
    expect(toast()).toEqual({ text: NOT_SENT, ok: false });
    expect(done).toHaveBeenCalledTimes(1);
  });

  test('an Alignment mode op', async () => {
    alignment.enter();
    await arrived();
    expect(toast()).toEqual({ text: NOT_SENT, ok: false });
    expect(paths()).toEqual(['/api/alignment/enter']);
  });

  test('Pre-show', async () => {
    preview.order = ['1'];
    preview.setPreShow(true);
    await arrived();
    expect(toast()).toEqual({ text: NOT_SENT, ok: false });
  });

  test('an acknowledgement', async () => {
    await alerts.acknowledge({ all: true }).catch(onUnhandled);
    expect(toast()).toEqual({ text: 'Not acknowledged, the app cannot be reached', ok: false });
  });

  test('a locked control still reads as that, with no dash', async () => {
    vi.spyOn(api, 'acknowledge').mockRejectedValue(new ApiError(403, null));
    await alerts.acknowledge({ all: true });
    expect(toast()?.text).toBe('Not acknowledged, control is locked');
    vi.spyOn(api, 'alignment').mockRejectedValue(new ApiError(403, null));
    alignment.next();
    await arrived();
    expect(toast()?.text).toBe('Not sent, control is locked');
  });
});

describe('the header', () => {
  const open = () => {
    render(Header, { operator: true });
    render(Toast);
  };
  const menuItem = async (name: string) => {
    await fireEvent.click(screen.getByRole('button', { name: /Operator/ }));
    await fireEvent.click(screen.getByRole('menuitem', { name }));
    await arrived();
    flushSync();
  };

  test('Refresh says so and stops spinning', async () => {
    open();
    const refresh = screen.getByRole('button', { name: 'Refresh status' });
    await fireEvent.click(refresh);
    await arrived();
    flushSync();
    expect(screen.getByRole('status').textContent).toContain(
      'Not refreshed, the app cannot be reached',
    );
    expect((refresh as HTMLButtonElement).disabled).toBe(false);
    expect(refresh.classList.contains('spin')).toBe(false);
    expect(refresh.classList.contains('done')).toBe(false);
  });

  test('Lock control says so, and the page stays an operator', async () => {
    open();
    await menuItem('Lock control');
    expect(screen.getByRole('status').textContent).toContain(NOT_SENT);
    expect(session.role).toBe('operator');
  });

  test('a failed Sign out does not end the session', async () => {
    open();
    await menuItem('Sign out');
    expect(screen.getByRole('status').textContent).toContain(
      'Not signed out, the app cannot be reached',
    );
    expect(session.status).toBe('signedIn');
    expect(session.role).toBe('operator');
  });
});

describe('a PIN form', () => {
  const line = () => screen.getByRole('alert').textContent;
  const type = async (label: string, pin: string) => {
    const field = screen.getByLabelText(label);
    await fireEvent.input(field, { target: { value: pin } });
    await fireEvent.submit(field.closest('form') as HTMLFormElement);
    await arrived();
    flushSync();
  };

  test('sign-in shows it and can be used again', async () => {
    session.status = 'signedOut';
    render(Login);
    await type('PIN', '1234');
    expect(line()).toBe('The app cannot be reached');
    await type('PIN', '1234');
    expect(paths()).toEqual(['/api/login', '/api/login']);
  });

  test('Unlock control the same', async () => {
    session.role = 'viewer';
    const onclose = vi.fn();
    render(UnlockDialog, { onclose });
    await type('Operator PIN', '9876');
    expect(line()).toBe('The app cannot be reached');
    await type('Operator PIN', '9876');
    expect(paths()).toEqual(['/api/unlock', '/api/unlock']);
    expect(onclose).not.toHaveBeenCalled();
    expect(session.role).toBe('viewer');
  });
});

describe('reads', () => {
  test('the start of the page and an ended session fail quietly', async () => {
    session.status = 'loading';
    await session.refresh().catch(onUnhandled);
    expect(session.status).toBe('loading');
    session.status = 'signedIn';
    await session.ended().catch(onUnhandled);
    expect(session.status).toBe('signedIn');
    expect(session.notice).toBeNull();
  });

  test('so do the config and the panel', async () => {
    await configState.load().catch(onUnhandled);
    await commandPanel.refresh()?.catch(onUnhandled);
  });

  test('a fault of the page is not taken for a lost network', async () => {
    fetched.mockImplementation(() => Promise.resolve(new Response('not json')));
    await expect(session.refresh()).rejects.toThrow(SyntaxError);
  });
});

describe('a held lens button', () => {
  const open = () => {
    render(ControlPanel, { config, onclose: () => {} });
    render(Toast);
    vi.useFakeTimers({ toFake: ['setTimeout', 'clearTimeout', 'setInterval', 'clearInterval'] });
    return screen.getByRole('button', { name: 'Focus Far, normal' });
  };
  const pass = async (ms: number) => {
    await vi.advanceTimersByTimeAsync(ms);
    flushSync();
  };

  test('stops at the first step that did not arrive, with one message', async () => {
    const far = open();
    await fireEvent.pointerDown(far, { button: 0, pointerId: 1 });
    await pass(0);
    const shown = screen.getByRole('status');
    await pass(2000);
    expect(paths()).toEqual(['/api/actions']);
    expect(far.classList.contains('hold')).toBe(false);
    expect(screen.getAllByRole('status').filter((e) => e.className.includes('toast'))).toEqual([
      shown,
    ]);
  });

  test('a new press tries again', async () => {
    const far = open();
    for (const id of [1, 2]) {
      await fireEvent.pointerDown(far, { button: 0, pointerId: id });
      await pass(500);
      await fireEvent.pointerUp(far, { pointerId: id });
    }
    expect(paths()).toEqual(['/api/actions', '/api/actions']);
  });
});
