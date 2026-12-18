import { readFileSync } from 'node:fs';
import { resolve } from 'node:path';

import { render, screen } from '@testing-library/svelte';
import { flushSync } from 'svelte';
import { afterEach, beforeEach, describe, expect, type MockInstance, test, vi } from 'vitest';

import { api } from '../src/lib/api/client';
import type { Confirmations, Config, DispatchResult, Group, Projector } from '../src/lib/api/types';
import ConfirmDialog from '../src/lib/components/shell/ConfirmDialog.svelte';
import ShortcutsDialog from '../src/lib/components/shell/ShortcutsDialog.svelte';
import { confirmations } from '../src/lib/state/confirmations.svelte';
import { control } from '../src/lib/state/control.svelte';
import { details } from '../src/lib/state/details.svelte';
import { live } from '../src/lib/state/live.svelte';
import { selection } from '../src/lib/state/selection.svelte';
import { session } from '../src/lib/state/session.svelte';
import {
  onPageKeydown,
  onPagePointerdown,
  shortcutTargets,
} from '../src/lib/state/shortcuts.svelte';

const fixture = <T>(name: string): T =>
  JSON.parse(
    readFileSync(resolve(import.meta.dirname, `../../test/fixtures/api/${name}.json`), 'utf8'),
  ) as T;

const base = fixture<Projector[]>('projectors')[1] as Projector;
const groups = fixture<Group[]>('groups');
const policy: Confirmations = fixture<Config>('config').confirmations;
const pj = (id: string, groupId: string | null): Projector => ({
  ...base,
  id,
  name: `PJ-${id}`,
  ip: `10.0.0.${id}`,
  connection: 'connected',
  lensLocked: false,
  groupId,
});

const result: DispatchResult = {
  command: '',
  label: 'x',
  ok: 1,
  total: 1,
  failed: [],
  skipped: [],
  summary: '',
};

/** Presses a key on [target] (the window by default), the way the page's one handler sees it. */
function press(init: KeyboardEventInit, target: EventTarget = document.body): KeyboardEvent {
  const e = new KeyboardEvent('keydown', { bubbles: true, cancelable: true, ...init });
  target.dispatchEvent(e);
  onPageKeydown(e);
  return e;
}

let act: MockInstance<typeof api.act>;

beforeEach(() => {
  live.projectors = [pj('1', 'g1'), pj('2', 'g2'), pj('3', 'g1'), pj('4', null)];
  live.groups = groups;
  session.role = 'operator';
  // Nothing asks: the keys reach the API at once.
  confirmations.fromStream({ ...policy, power: 'never', shutter: 'never', lensSteps: 'never' });
  act = vi.spyOn(api, 'act').mockResolvedValue(result);
});

afterEach(() => {
  control.cancel();
  selection.clear();
  details.close();
  shortcutTargets.order = [];
  document.body.innerHTML = '';
  live.projectors = [];
  live.groups = [];
  session.role = null;
  confirmations.streamClosed();
  vi.restoreAllMocks();
});

describe('keys on the page', () => {
  test('I and O send the shutter to the selection and are kept from the browser', () => {
    selection.set(new Set(['1', '2']));
    expect(press({ key: 'i' }).defaultPrevented).toBe(true);
    expect(act).toHaveBeenLastCalledWith({
      targets: ['1', '2'],
      action: { shutter: 'open' },
    });
    press({ key: 'o' });
    expect(act).toHaveBeenLastCalledWith({
      targets: ['1', '2'],
      action: { shutter: 'close' },
    });
  });

  test('the arrows send the lens step at the speed of the modifier', () => {
    selection.set(new Set(['1']));
    press({ key: 'ArrowUp' });
    expect(act).toHaveBeenLastCalledWith({
      targets: ['1'],
      action: { lens: 'shiftV', dir: '+', speed: 'normal' },
    });
    press({ key: 'ArrowLeft', shiftKey: true });
    expect(act).toHaveBeenLastCalledWith({
      targets: ['1'],
      action: { lens: 'shiftH', dir: '-', speed: 'fast' },
    });
  });

  test('nothing goes out for a viewer or with no selection', () => {
    press({ key: 'i' });
    selection.set(new Set(['1']));
    session.role = 'viewer';
    press({ key: 'i' });
    expect(act).not.toHaveBeenCalled();
  });

  test('the confirmation settings apply exactly as for the buttons', () => {
    confirmations.fromStream({ ...policy, shutter: 'always' });
    render(ConfirmDialog);
    selection.set(new Set(['1']));
    press({ key: 'o' });
    flushSync();
    expect(act).not.toHaveBeenCalled();
    expect(control.pending?.confirmation.question).toBe('Close the shutter?');
    // The question is a modal dialog: a held key does not reach behind it.
    press({ key: 'o', repeat: true });
    press({ key: 'i' });
    expect(control.pending?.confirmation.question).toBe('Close the shutter?');
    expect(act).not.toHaveBeenCalled();
  });

  test('Primary+A selects every shown row, Primary+D clears', () => {
    press({ key: 'a', ctrlKey: true });
    expect([...selection.ids].sort()).toEqual(['1', '2', '3', '4']);
    press({ key: 'd', ctrlKey: true });
    expect(selection.ids.size).toBe(0);
  });

  test('Primary+G selects the whole group of the first selected projector in the list order', () => {
    // The list shows 2 before 1: the group of 2 wins, not that of the API's first.
    shortcutTargets.order = ['4', '2', '1', '3'];
    selection.set(new Set(['1', '2']));
    press({ key: 'g', ctrlKey: true });
    expect([...selection.ids]).toEqual(['2']);
    shortcutTargets.order = ['1', '2', '3', '4'];
    selection.set(new Set(['3']));
    press({ key: 'g', ctrlKey: true });
    expect([...selection.ids].sort()).toEqual(['1', '3']);
  });

  test('Primary+G on a projector without a group, or with nothing selected, selects nothing more', () => {
    selection.set(new Set(['4']));
    const e = press({ key: 'g', ctrlKey: true });
    expect([...selection.ids]).toEqual(['4']);
    expect(e.defaultPrevented).toBe(true);
    selection.clear();
    press({ key: 'g', ctrlKey: true });
    expect(selection.ids.size).toBe(0);
  });

  test('Space opens the details of the one selected projector and a second press closes them', () => {
    selection.set(new Set(['2']));
    shortcutTargets.order = ['1', '2', '3', '4'];
    press({ key: ' ' });
    expect(details.id).toBe('2');
    expect(details.order).toEqual(['1', '2', '3', '4']);
    press({ key: ' ' });
    expect(details.id).toBeNull();
    selection.set(new Set(['1', '2']));
    press({ key: ' ' });
    expect(details.id).toBeNull();
  });

  test('Primary+F focuses the search field and selects its text', () => {
    const input = document.createElement('input');
    input.type = 'search';
    input.value = 'abc';
    document.body.append(input);
    shortcutTargets.search = input;
    const e = press({ key: 'f', ctrlKey: true });
    expect(e.defaultPrevented).toBe(true);
    expect(document.activeElement).toBe(input);
    expect(input.selectionStart).toBe(0);
    expect(input.selectionEnd).toBe(3);
    shortcutTargets.search = null;
  });

  test('Esc clears the selection, and a key already handled is left alone', () => {
    selection.set(new Set(['1']));
    const handled = new KeyboardEvent('keydown', { key: 'Escape', cancelable: true });
    handled.preventDefault();
    onPageKeydown(handled);
    expect(selection.ids.size).toBe(1);
    press({ key: 'Escape' });
    expect(selection.ids.size).toBe(0);
  });
});

describe('where a key does not act', () => {
  beforeEach(() => selection.set(new Set(['1'])));

  test('in a text field', () => {
    const input = document.createElement('input');
    document.body.append(input);
    input.focus();
    press({ key: 'i' }, input);
    expect(act).not.toHaveBeenCalled();
  });

  test('on a focused button Space is the button own key', () => {
    const button = document.createElement('button');
    document.body.append(button);
    button.focus();
    press({ key: ' ' }, button);
    expect(details.id).toBeNull();
  });

  test.each([
    ['a modal dialog', '<div role="dialog" aria-modal="true"></div>'],
    ['a menu', '<div role="menu"></div>'],
    ['a listbox', '<div role="listbox"></div>'],
    ['the columns popover', '<div role="dialog" data-blocks-keys></div>'],
  ])('while %s is open', (_name, html) => {
    document.body.innerHTML = html;
    press({ key: 'i' });
    press({ key: 'ArrowUp' });
    press({ key: 'a', ctrlKey: true });
    expect(act).not.toHaveBeenCalled();
    expect(selection.ids.size).toBe(1);
  });

  test('a popover that is not modal does not block (the Map details)', () => {
    document.body.innerHTML = '<div role="dialog" aria-label="Projector 10.0.0.1"></div>';
    press({ key: 'i' });
    expect(act).toHaveBeenCalledTimes(1);
  });
});

describe('a click on the list hands the keys back from the search field', () => {
  let search: HTMLInputElement;
  let row: HTMLElement;
  let tile: HTMLElement;
  let other: HTMLInputElement;

  beforeEach(() => {
    document.body.innerHTML = `
      <input id="search" type="search">
      <input id="other" type="text">
      <div data-list-area>
        <table><tbody><tr><td id="row">PJ</td></tr></tbody></table>
        <button id="tile" data-id="1">tile</button>
        <button id="btn">details</button>
      </div>
      <div role="dialog"><input id="dlg" type="text"></div>`;
    search = document.getElementById('search') as HTMLInputElement;
    other = document.getElementById('other') as HTMLInputElement;
    row = document.getElementById('row') as HTMLElement;
    tile = document.getElementById('tile') as HTMLElement;
    search.focus();
    selection.set(new Set(['1']));
  });

  const down = (t: Element) => {
    const e = new Event('pointerdown', { bubbles: true }) as PointerEvent;
    Object.defineProperty(e, 'target', { value: t });
    onPagePointerdown(e);
  };

  test('a press on a row blurs the search, and the next I sends the shutter', () => {
    expect(document.activeElement).toBe(search);
    down(row);
    expect(document.activeElement).not.toBe(search);
    press({ key: 'i' }, document.body);
    expect(act).toHaveBeenLastCalledWith({ targets: ['1'], action: { shutter: 'open' } });
  });

  test('a press on a Map tile, which keeps no focus itself, blurs it too', () => {
    down(tile);
    expect(document.activeElement).not.toBe(search);
  });

  test('Space after a row click with the search focused toggles the details', () => {
    down(row);
    press({ key: ' ' }, document.body);
    expect(details.id).toBe('1');
  });

  test('a press on the search itself, another field, a button or a dialog keeps the focus', () => {
    down(search);
    expect(document.activeElement).toBe(search);
    down(other);
    expect(document.activeElement).toBe(search);
    down(document.getElementById('btn') as Element);
    expect(document.activeElement).toBe(search);
    down(document.getElementById('dlg') as Element);
    expect(document.activeElement).toBe(search);
  });
});

describe('the shortcuts dialog', () => {
  test('lists the web keys and closes with Esc', () => {
    const onclose = vi.fn();
    render(ShortcutsDialog, { onclose });
    expect(screen.getByRole('dialog', { name: 'Keyboard shortcuts' })).toBeTruthy();
    for (const title of ['Selection', 'Projector control', 'Lens shift', 'Alignment', 'Map']) {
      expect(screen.getByText(title)).toBeTruthy();
    }
    expect(screen.getByText('Open the shutter')).toBeTruthy();
    // The dialog is modal: the page's keys stay quiet behind it.
    selection.set(new Set(['1']));
    press({ key: 'i' });
    expect(act).not.toHaveBeenCalled();
    window.dispatchEvent(new KeyboardEvent('keydown', { key: 'Escape', cancelable: true }));
    expect(onclose).toHaveBeenCalledTimes(1);
  });
});
