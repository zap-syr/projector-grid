import { readFileSync } from 'node:fs';
import { resolve } from 'node:path';

import { render, screen } from '@testing-library/svelte';
import { flushSync } from 'svelte';
import { afterEach, beforeEach, describe, expect, type MockInstance, test, vi } from 'vitest';

import { api } from '../src/lib/api/client';
import type { Confirmations, Config, DispatchResult, Group, Projector } from '../src/lib/api/types';
import ControlPanel from '../src/lib/components/control/ControlPanel.svelte';
import CardList from '../src/lib/components/phone/CardList.svelte';
import ConfirmDialog from '../src/lib/components/shell/ConfirmDialog.svelte';
import ShortcutsDialog from '../src/lib/components/shell/ShortcutsDialog.svelte';
import { commandPanel } from '../src/lib/state/commandPanel.svelte';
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
import type { StoredLayout } from '../src/lib/state/tableLayout.svelte';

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
  test('O and I send the shutter to the selection and are kept from the browser', () => {
    selection.set(new Set(['1', '2']));
    expect(press({ key: 'o' }).defaultPrevented).toBe(true);
    expect(act).toHaveBeenLastCalledWith({
      targets: ['1', '2'],
      action: { shutter: 'open' },
    });
    press({ key: 'i' });
    expect(act).toHaveBeenLastCalledWith({
      targets: ['1', '2'],
      action: { shutter: 'close' },
    });
  });

  test('P sends one toggle for the selection, open and closed alike, however long it is held', () => {
    live.projectors = [
      { ...pj('1', null), shutter: 'open' },
      { ...pj('2', null), shutter: 'closed' },
    ];
    selection.set(new Set(['1', '2']));
    expect(press({ key: 'p' }).defaultPrevented).toBe(true);
    expect(press({ key: 'p', repeat: true }).defaultPrevented).toBe(true);
    press({ key: 'p', repeat: true });
    expect(act.mock.calls).toEqual([[{ targets: ['1', '2'], action: { shutter: 'toggle' } }]]);
  });

  test('P asks by the choice for the shutter, and the question says what happens', () => {
    confirmations.fromStream({ ...policy, shutter: 'twoOrMore' });
    render(ConfirmDialog);
    selection.set(new Set(['1', '2']));
    press({ key: 'p' });
    flushSync();
    expect(act).not.toHaveBeenCalled();
    const dialog = screen.getByRole('alertdialog');
    expect(dialog.querySelector('h4')?.textContent).toBe('Toggle the shutter on 2 projectors?');
    expect(screen.getByText('Open shutters close, closed ones open.')).toBeTruthy();
    expect(screen.getByRole('button', { name: 'Toggle shutter' }).className).toContain('danger');
    control.confirm();
    expect(act.mock.calls).toEqual([[{ targets: ['1', '2'], action: { shutter: 'toggle' } }]]);

    // One projector does not ask.
    flushSync();
    selection.set(new Set(['1']));
    press({ key: 'p' });
    expect(act).toHaveBeenLastCalledWith({ targets: ['1'], action: { shutter: 'toggle' } });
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
    press({ key: 'i' });
    flushSync();
    expect(act).not.toHaveBeenCalled();
    expect(control.pending?.confirmation.question).toBe('Close the shutter?');
    // The question is a modal dialog: a held key does not reach behind it.
    press({ key: 'i', repeat: true });
    press({ key: 'o' });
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

describe('the arrows and the focus on the control panel', () => {
  const ARROWS = ['ArrowUp', 'ArrowDown', 'ArrowLeft', 'ArrowRight'];
  const SPEEDS: KeyboardEventInit[] = [{}, { shiftKey: true }, { ctrlKey: true }];

  beforeEach(() => {
    selection.set(new Set(['1']));
  });

  afterEach(() => {
    live.alignment = null;
    commandPanel.reset();
  });

  const panel = () =>
    render(ControlPanel, { config: fixture<Config>('config'), onclose: () => {} });
  const button = (name: string) => screen.getByRole('button', { name });

  /** Tab moving the focus to [el]: the key goes down where the focus still is. */
  function tabTo(el: HTMLElement) {
    press({ key: 'Tab' }, document.activeElement ?? document.body);
    el.focus();
  }

  /** A mouse press on [el]; [takesFocus] is false where the button keeps the focus where it was. */
  function mousePress(el: Element, takesFocus = true) {
    const e = new Event('pointerdown', { bubbles: true }) as PointerEvent;
    Object.defineProperty(e, 'target', { value: el });
    onPagePointerdown(e);
    if (takesFocus) (el.closest('button') as HTMLElement).focus();
  }

  /** Every arrow at every speed; the lens steps sent and the keys kept from the browser. */
  function pressArrows(target: EventTarget) {
    act.mockClear();
    let prevented = 0;
    for (const speed of SPEEDS) {
      for (const key of ARROWS) {
        if (press({ key, ...speed }, target).defaultPrevented) prevented++;
      }
    }
    return { sent: act.mock.calls.length, prevented };
  }
  const NONE = { sent: 0, prevented: 0 };
  const ALL = { sent: 12, prevented: 12 };

  test.each(['Open', 'Control', 'Panel', 'Home position', 'Shift up, slow', 'Lens setup'])(
    'keyboard focus on %s: the arrows send nothing and are left to the browser',
    (name) => {
      panel();
      const el = name === 'Lens setup' ? button('Lens setup') : button(name);
      tabTo(el);
      expect(document.activeElement).toBe(el);
      expect(pressArrows(el)).toEqual(NONE);
    },
  );

  test('after a mouse click on the same button the arrows step the lens, again and again', () => {
    panel();
    const open = button('Open');
    mousePress(open.querySelector('svg') as Element);
    expect(document.activeElement).toBe(open);
    expect(pressArrows(open)).toEqual(ALL);
    expect(pressArrows(open)).toEqual(ALL);
  });

  test('Tab after a click takes the arrows away, a click after Tab gives them back', () => {
    panel();
    const open = button('Open');
    mousePress(open);
    tabTo(button('Close'));
    tabTo(open);
    expect(pressArrows(open)).toEqual(NONE);
    mousePress(open);
    expect(pressArrows(open)).toEqual(ALL);
  });

  test('a press that leaves the focus on the Tabbed button keeps the arrows off the lens', () => {
    panel();
    const open = button('Open');
    tabTo(open);
    mousePress(button('Shift up, slow'), false);
    expect(document.activeElement).toBe(open);
    expect(pressArrows(open)).toEqual(NONE);
  });

  test('a clicked button still steps after its question was answered by another click', () => {
    panel();
    const open = button('Open');
    mousePress(open);
    const answer = document.createElement('button');
    document.body.append(answer);
    mousePress(answer);
    open.focus();
    expect(pressArrows(open)).toEqual(ALL);
  });

  test('keyboard focus on the body or in the list: the arrows step the lens', () => {
    panel();
    press({ key: 'Tab' });
    expect(pressArrows(document.body)).toEqual(ALL);
    const row = document.createElement('button');
    document.body.append(row);
    tabTo(row);
    expect(pressArrows(row)).toEqual(ALL);
  });

  /** O, I, P and a held I; the shutter actions sent and the keys kept from the browser. */
  function pressShutter(target: EventTarget) {
    act.mockClear();
    let prevented = 0;
    for (const init of [{ key: 'o' }, { key: 'i' }, { key: 'p' }, { key: 'i', repeat: true }]) {
      if (press(init, target).defaultPrevented) prevented++;
    }
    return { sent: act.mock.calls.length, prevented };
  }
  /** The held key is kept from the browser but sends nothing. */
  const SHUTTER = { sent: 3, prevented: 4 };

  test.each(['Open', 'Control', 'Panel'])(
    'keyboard focus on %s: O, I and P send nothing and are left to the browser',
    (name) => {
      panel();
      const el = button(name);
      tabTo(el);
      expect(pressShutter(el)).toEqual(NONE);
    },
  );

  test.each(['Open', 'Control', 'Panel'])('after a mouse click on %s: O, I and P send', (name) => {
    panel();
    const el = button(name);
    mousePress(el);
    expect(pressShutter(el)).toEqual(SHUTTER);
  });

  test('keyboard focus on the body or in the list: I and O send', () => {
    panel();
    press({ key: 'Tab' });
    expect(pressShutter(document.body)).toEqual(SHUTTER);
    const row = document.createElement('button');
    document.body.append(row);
    tabTo(row);
    expect(pressShutter(row)).toEqual(SHUTTER);
  });

  test('the Alignment lens keeps the arrows on its buttons', () => {
    live.alignment = { active: true, busy: false } as typeof live.alignment;
    panel();
    const home = button('Home position');
    tabTo(home);
    expect(pressArrows(home)).toEqual(ALL);
  });

  // A row or tile press cancels the browser's own focus change, so `mousePress` leaves the focus to
  // the page's handler here.
  describe('after Tab to a panel button, a press on the list', () => {
    /** The panel with the keyboard focus on *Open*, beside a list of rows or Map tiles. */
    function tabbedBesideList() {
      panel();
      document.body.insertAdjacentHTML(
        'beforeend',
        `<div data-list-area>
          <table><tbody><tr><td id="row">PJ</td></tr></tbody></table>
          <div id="background"></div>
          <button id="tile" data-id="1">tile</button>
          <button id="box" role="checkbox">select</button>
          <button id="details">details</button>
        </div>`,
      );
      const open = button('Open');
      tabTo(open);
      expect(pressArrows(open)).toEqual(NONE);
      return open;
    }
    const el = (id: string) => document.getElementById(id) as HTMLElement;

    /** Nothing is left focused for Enter to press, and the arrows are the lens's again. */
    function expectKeysBack() {
      expect(document.activeElement).toBe(document.body);
      expect(pressArrows(document.body)).toEqual(ALL);
    }

    test.each([
      ['a table row', 'row'],
      ['a Map tile', 'tile'],
      ['the Map background', 'background'],
    ])('on %s hands the keys back', (_name, id) => {
      tabbedBesideList();
      mousePress(el(id), false);
      expectKeysBack();
    });

    test('on a Map tile that has the focus from Tab takes the focus off it', () => {
      tabbedBesideList();
      tabTo(el('tile'));
      mousePress(el('tile'), false);
      expectKeysBack();
    });

    test('on a phone card hands the keys back, and the card takes no focus from it', () => {
      tabbedBesideList();
      const list = render(CardList, {
        config: fixture<Config>('config'),
        layout: { groupBy: false, collapsed: [] } as unknown as StoredLayout,
        operator: true,
      });
      const card = list.container.querySelector('button.main') as HTMLElement;
      mousePress(card.querySelector('.ip') as Element, false);
      const down = new MouseEvent('mousedown', { bubbles: true, cancelable: true });
      card.dispatchEvent(down);
      expect(down.defaultPrevented).toBe(true);
      expectKeysBack();
    });

    test.each([
      ['a checkbox', 'box'],
      ['a button', 'details'],
    ])('on %s in the list leaves the focus to the browser', (_name, id) => {
      const open = tabbedBesideList();
      mousePress(el(id), false);
      expect(document.activeElement).toBe(open);
    });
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

  test('a press on a row blurs the search, and the next O sends the shutter', () => {
    expect(document.activeElement).toBe(search);
    down(row);
    expect(document.activeElement).not.toBe(search);
    press({ key: 'o' }, document.body);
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
