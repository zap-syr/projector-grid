import { describe, expect, test } from 'vitest';

import { act } from '../src/lib/logic/actions';
import {
  isMacPlatform,
  isPressableTarget,
  isTextTarget,
  type KeyContext,
  keyAction,
  type KeyCommand,
  keyCommand,
  type KeyInput,
  MAC_COMMAND,
  MAC_SHIFT,
  shortcutSections,
} from '../src/lib/logic/keys';

const key = (k: string, extra: Partial<KeyInput> = {}): KeyInput => ({
  key: k,
  code: k.length === 1 && /[a-z]/i.test(k) ? `Key${k.toUpperCase()}` : k,
  ctrlKey: false,
  metaKey: false,
  shiftKey: false,
  altKey: false,
  repeat: false,
  defaultPrevented: false,
  ...extra,
});

const WIN: KeyContext = {
  mac: false,
  operator: true,
  blocked: false,
  onControl: false,
  selected: 2,
  aligning: false,
  alignBusy: false,
  detailsOpen: false,
  map: false,
  panelFocus: false,
};
const MAC: KeyContext = { ...WIN, mac: true };

/** The primary key as the platform names it. */
const withPrimary = (c: KeyContext): Partial<KeyInput> =>
  c.mac ? { metaKey: true } : { ctrlKey: true };
/** The key that is NOT primary there. */
const withOther = (c: KeyContext): Partial<KeyInput> =>
  c.mac ? { ctrlKey: true } : { metaKey: true };

const run = (k: KeyInput, c: KeyContext = WIN) => keyCommand(k, c);

describe('platform', () => {
  test('a platform string with Mac in it is a Mac', () => {
    expect(isMacPlatform('MacIntel')).toBe(true);
    expect(isMacPlatform('macOS')).toBe(true);
    expect(isMacPlatform('Win32')).toBe(false);
    expect(isMacPlatform('Linux x86_64')).toBe(false);
    expect(isMacPlatform('')).toBe(false);
  });
});

describe.each([
  ['Windows', WIN],
  ['Mac', MAC],
])('primary keys on %s', (_name, c) => {
  const primary = (k: string, extra: Partial<KeyInput> = {}) =>
    run(key(k, { ...withPrimary(c), ...extra }), c);

  test('the primary key is the one of the platform, the other one does nothing', () => {
    expect(primary('a')).toEqual({ kind: 'selectAll' });
    expect(run(key('a', withOther(c)), c)).toBeNull();
    expect(run(key('d', withOther(c)), c)).toBeNull();
    expect(run(key('ArrowUp', withOther(c)), c)).toBeNull();
    // Both together are not primary either.
    expect(run(key('a', { ctrlKey: true, metaKey: true }), c)).toBeNull();
  });

  test('select all, deselect all, group, search, Alignment', () => {
    expect(primary('a')).toEqual({ kind: 'selectAll' });
    expect(primary('d')).toEqual({ kind: 'deselectAll' });
    expect(primary('g')).toEqual({ kind: 'selectGroup' });
    expect(primary('f')).toEqual({ kind: 'focusSearch' });
    expect(primary('l')).toEqual({ kind: 'toggleAlignment' });
  });

  test('other primary keys and Shift or Alt with them are the browser keys', () => {
    expect(primary('s')).toBeNull();
    expect(primary('1')).toBeNull();
    expect(primary('a', { shiftKey: true })).toBeNull();
    expect(primary('a', { altKey: true })).toBeNull();
  });

  test('a layout with another alphabet reaches the same keys by its physical key', () => {
    // Russian layout: the letters on the A, D and I keys.
    const [ef, ve, sha] = [0x444, 0x432, 0x448].map((n) => String.fromCodePoint(n));
    expect(primary(ef as string, { code: 'KeyA' })).toEqual({ kind: 'selectAll' });
    expect(primary(ve as string, { code: 'KeyD' })).toEqual({ kind: 'deselectAll' });
    expect(run(key(sha as string, { code: 'KeyI' }), c)).toEqual({ kind: 'shutter', open: false });
    const ze = String.fromCodePoint(0x437);
    expect(run(key(ze, { code: 'KeyP' }), c)).toEqual({ kind: 'shutterToggle' });
  });

  test('a held primary key is kept from the browser but does nothing', () => {
    for (const k of ['a', 'd', 'g', 'f', 'l']) {
      expect(primary(k, { repeat: true })).toEqual({ kind: 'ignore' });
    }
  });

  test('group needs a selection; with none the key is still kept from the browser', () => {
    expect(primary('g')).toEqual({ kind: 'selectGroup' });
    expect(run(key('g', withPrimary(c)), { ...c, selected: 0 })).toEqual({ kind: 'ignore' });
  });

  test('Alignment toggles while busy are ignored', () => {
    const busy = { ...c, aligning: true, alignBusy: true };
    expect(run(key('l', withPrimary(c)), busy)).toEqual({ kind: 'ignore' });
  });
});

describe('shutter', () => {
  test('O opens, I closes and P toggles, for the selection', () => {
    expect(run(key('o'))).toEqual({ kind: 'shutter', open: true });
    expect(run(key('i'))).toEqual({ kind: 'shutter', open: false });
    expect(run(key('p'))).toEqual({ kind: 'shutterToggle' });
    expect(run(key('I', { shiftKey: true }))).toBeNull();
    expect(run(key('P', { shiftKey: true }))).toBeNull();
  });

  test('through the same Action as the shutter buttons, so their confirmations apply', () => {
    expect(keyAction({ kind: 'shutter', open: true })).toEqual(act.shutter(true));
    expect(keyAction({ kind: 'shutter', open: false })).toEqual(act.shutter(false));
    expect(keyAction({ kind: 'shutterToggle' })).toEqual({ shutter: 'toggle' });
    expect(keyAction({ kind: 'selectAll' })).toBeNull();
  });

  test('nothing selected: nothing to send', () => {
    expect(run(key('i'), { ...WIN, selected: 0 })).toBeNull();
    expect(run(key('p'), { ...WIN, selected: 0 })).toBeNull();
  });

  test('a held key does not repeat', () => {
    expect(run(key('i', { repeat: true }))).toEqual({ kind: 'ignore' });
    expect(run(key('o', { repeat: true }))).toEqual({ kind: 'ignore' });
    expect(run(key('p', { repeat: true }))).toEqual({ kind: 'ignore' });
  });

  test('a modifier key is not the shutter key', () => {
    expect(run(key('i', { altKey: true }))).toBeNull();
    expect(run(key('o', { ctrlKey: true }))).toBeNull();
    expect(run(key('p', { ctrlKey: true }))).toBeNull();
  });

  test('every shutter key in the shortcut list does what its row says', () => {
    const rows = shortcutSections(false)
      .flatMap((s) => s.rows)
      .filter((r) => r.text.includes('the shutter'));
    const does = rows.map((r) => [
      r.text,
      r.keys.length,
      keyAction(run(key((r.keys[0] as string).toLowerCase())) as KeyCommand),
    ]);
    expect(does).toEqual([
      ['Open the shutter', 1, { shutter: 'open' }],
      ['Close the shutter', 1, { shutter: 'close' }],
      ['Toggle the shutter', 1, { shutter: 'toggle' }],
    ]);
  });
});

describe.each([
  ['Windows', WIN],
  ['Mac', MAC],
])('lens shift on %s', (_name, c) => {
  const arrow = (k: string, extra: Partial<KeyInput> = {}) =>
    keyAction(run(key(k, extra), c) as KeyCommand);

  // The app's keys (`projector_workspace.dart`) and the commands the Web API turns the
  // Action into (`lensStepCommand`, `VXX:LNSI<axis>=+00<speed>0<dir>`; axis shiftH 2, shiftV 3):
  //   Up    shiftV +  normal VXX:LNSI3=+00100   Shift fast +00200   primary slow +00000
  //   Down  shiftV -  normal VXX:LNSI3=+00101   Shift fast +00201   primary slow +00001
  //   Left  shiftH -  normal VXX:LNSI2=+00101   Shift fast +00201   primary slow +00001
  //   Right shiftH +  normal VXX:LNSI2=+00100   Shift fast +00200   primary slow +00000
  test('plain arrows are the normal speed', () => {
    expect(arrow('ArrowUp')).toEqual(act.lensStep('shiftV', true, 'normal')); // LNSI3=+00100
    expect(arrow('ArrowDown')).toEqual(act.lensStep('shiftV', false, 'normal')); // LNSI3=+00101
    expect(arrow('ArrowLeft')).toEqual(act.lensStep('shiftH', false, 'normal')); // LNSI2=+00101
    expect(arrow('ArrowRight')).toEqual(act.lensStep('shiftH', true, 'normal')); // LNSI2=+00100
  });

  test('Shift is the fast speed', () => {
    const s = { shiftKey: true };
    expect(arrow('ArrowUp', s)).toEqual(act.lensStep('shiftV', true, 'fast')); // LNSI3=+00200
    expect(arrow('ArrowDown', s)).toEqual(act.lensStep('shiftV', false, 'fast')); // LNSI3=+00201
    expect(arrow('ArrowLeft', s)).toEqual(act.lensStep('shiftH', false, 'fast')); // LNSI2=+00201
    expect(arrow('ArrowRight', s)).toEqual(act.lensStep('shiftH', true, 'fast')); // LNSI2=+00200
  });

  test('the primary key is the slow speed', () => {
    const p = withPrimary(c);
    expect(arrow('ArrowUp', p)).toEqual(act.lensStep('shiftV', true, 'slow')); // LNSI3=+00000
    expect(arrow('ArrowDown', p)).toEqual(act.lensStep('shiftV', false, 'slow')); // LNSI3=+00001
    expect(arrow('ArrowLeft', p)).toEqual(act.lensStep('shiftH', false, 'slow')); // LNSI2=+00001
    expect(arrow('ArrowRight', p)).toEqual(act.lensStep('shiftH', true, 'slow')); // LNSI2=+00000
  });

  test('a held arrow steps again', () => {
    expect(run(key('ArrowUp', { repeat: true }), c)).toEqual({
      kind: 'lens',
      axis: 'shiftV',
      plus: true,
      speed: 'normal',
    });
    expect(run(key('ArrowLeft', { repeat: true, ...withPrimary(c) }), c)).toMatchObject({
      speed: 'slow',
    });
  });

  test('keyboard focus on the control panel: no step at any speed, the browser keeps the key', () => {
    const focused = { ...c, panelFocus: true };
    for (const k of ['ArrowUp', 'ArrowDown', 'ArrowLeft', 'ArrowRight']) {
      for (const extra of [{}, { shiftKey: true }, withPrimary(c), { repeat: true }]) {
        expect(run(key(k, extra), focused)).toBeNull();
      }
    }
  });

  test('keyboard focus on the control panel: no shutter either, and a held key is not taken', () => {
    const focused = { ...c, panelFocus: true };
    // The I key of a Russian layout.
    const sha = String.fromCodePoint(0x448);
    for (const k of [key('i'), key('o'), key('p'), key(sha, { code: 'KeyI' })]) {
      expect(run(k, focused)).toBeNull();
      expect(run({ ...k, repeat: true }, focused)).toBeNull();
    }
  });

  test('keyboard focus on the control panel leaves the other keys as they were', () => {
    const focused = { ...c, panelFocus: true };
    expect(run(key('Escape'), focused)).toEqual({ kind: 'clearSelection' });
    expect(run(key('a', withPrimary(c)), focused)).toEqual({ kind: 'selectAll' });
  });

  test('nothing selected: the arrows scroll the page as before', () => {
    expect(run(key('ArrowUp'), { ...c, selected: 0 })).toBeNull();
  });

  test('Shift together with the primary key is not bound', () => {
    expect(run(key('ArrowUp', { shiftKey: true, ...withPrimary(c) }), c)).toBeNull();
  });
});

describe('Space', () => {
  test('opens or closes the details of exactly one selected projector', () => {
    expect(run(key(' '), { ...WIN, selected: 1 })).toEqual({ kind: 'details' });
    expect(run(key(' '), { ...WIN, selected: 0 })).toBeNull();
    expect(run(key(' '), { ...WIN, selected: 2 })).toBeNull();
  });

  test('a held Space acts once', () => {
    expect(run(key(' ', { repeat: true }), { ...WIN, selected: 1 })).toEqual({ kind: 'ignore' });
  });

  test('on a button or box Space presses that, and in Alignment there are no details', () => {
    expect(run(key(' '), { ...WIN, selected: 1, onControl: true })).toBeNull();
    expect(run(key(' '), { ...WIN, selected: 1, aligning: true })).toBeNull();
  });
});

describe('Esc order', () => {
  test('the details close first (their own handler), nothing else acts', () => {
    expect(run(key('Escape'), { ...WIN, detailsOpen: true })).toBeNull();
  });

  test('an open menu took the key already', () => {
    expect(run(key('Escape', { defaultPrevented: true }))).toBeNull();
  });

  test('then Alignment exits, with the selection left alone', () => {
    expect(run(key('Escape'), { ...WIN, aligning: true })).toEqual({ kind: 'exitAlignment' });
    expect(run(key('Escape'), { ...WIN, aligning: true, alignBusy: true })).toBeNull();
  });

  test('then the selection clears', () => {
    expect(run(key('Escape'))).toEqual({ kind: 'clearSelection' });
    expect(run(key('Escape'), { ...WIN, selected: 0 })).toBeNull();
  });

  test('a held Esc that exited Alignment does not go on to clear the selection', () => {
    expect(run(key('Escape', { repeat: true }), { ...WIN, aligning: true })).toEqual({
      kind: 'ignore',
    });
    expect(run(key('Escape', { repeat: true }))).toEqual({ kind: 'ignore' });
  });
});

describe('Alignment keys', () => {
  const on = { ...WIN, aligning: true };

  test('step, Show All and Neighbours, only while Alignment is on', () => {
    expect(run(key(','), on)).toEqual({ kind: 'alignStep', by: -1 });
    expect(run(key('<', { shiftKey: true }), on)).toEqual({ kind: 'alignStep', by: -1 });
    expect(run(key('.'), on)).toEqual({ kind: 'alignStep', by: 1 });
    expect(run(key('>', { shiftKey: true }), on)).toEqual({ kind: 'alignStep', by: 1 });
    expect(run(key('a'), on)).toEqual({ kind: 'alignToggle', op: 'showAll' });
    expect(run(key('n'), on)).toEqual({ kind: 'alignToggle', op: 'neighbours' });
    expect(run(key(','))).toBeNull();
    expect(run(key('n'))).toBeNull();
  });

  test('toggles do not repeat, the step does', () => {
    expect(run(key('a', { repeat: true }), on)).toEqual({ kind: 'ignore' });
    expect(run(key('.', { repeat: true }), on)).toEqual({ kind: 'alignStep', by: 1 });
  });

  test('not while the mode is changing', () => {
    expect(run(key('.'), { ...on, alignBusy: true })).toBeNull();
  });

  test('the shutter and lens keys still work in Alignment', () => {
    expect(run(key('i'), on)).toEqual({ kind: 'shutter', open: false });
    expect(run(key('p'), on)).toEqual({ kind: 'shutterToggle' });
    expect(run(key('ArrowUp'), on)).toMatchObject({ kind: 'lens' });
  });
});

describe('Map focus', () => {
  const map = { ...WIN, map: true };

  test('F focuses the selected tiles, Shift+F the whole wall', () => {
    expect(run(key('f'), map)).toEqual({ kind: 'mapFocus', all: false });
    expect(run(key('F', { shiftKey: true }), map)).toEqual({ kind: 'mapFocus', all: true });
  });

  test('with nothing selected F focuses all', () => {
    expect(run(key('f'), { ...map, selected: 0 })).toEqual({ kind: 'mapFocus', all: true });
  });

  test('only in the Map, and a held key acts once', () => {
    expect(run(key('f'))).toBeNull();
    expect(run(key('F', { shiftKey: true }))).toBeNull();
    expect(run(key('f', { repeat: true }), map)).toEqual({ kind: 'ignore' });
  });
});

describe('who gets keys', () => {
  test('a viewer, a locked page or control switched off has none', () => {
    const viewer = { ...WIN, operator: false };
    for (const k of [
      key('i'),
      key('ArrowUp'),
      key(' '),
      key('Escape'),
      key('a', { ctrlKey: true }),
      key('l', { ctrlKey: true }),
      key('f', { ctrlKey: true }),
    ]) {
      expect(run(k, { ...viewer, selected: 1 })).toBeNull();
    }
  });

  test('a text field, a dialog, a menu or a question blocks every key', () => {
    const blocked = { ...WIN, blocked: true, selected: 1, map: true, aligning: true };
    for (const k of [
      key('i'),
      key('o'),
      key('f'),
      key(' '),
      key('ArrowUp'),
      key('Escape'),
      key('a', { ctrlKey: true }),
      key('g', { ctrlKey: true }),
      key('.'),
    ]) {
      expect(run(k, blocked)).toBeNull();
    }
  });

  test('a key an input method is composing is left alone', () => {
    expect(run(key('i', { isComposing: true }))).toBeNull();
  });
});

describe('what blocks', () => {
  test('text fields, selects and editable elements take keys; boxes and buttons do not', () => {
    const el = (html: string) => {
      const host = document.createElement('div');
      host.innerHTML = html;
      return host.firstElementChild as HTMLElement;
    };
    expect(isTextTarget(el('<input type="search">'))).toBe(true);
    expect(isTextTarget(el('<input>'))).toBe(true);
    expect(isTextTarget(el('<textarea></textarea>'))).toBe(true);
    expect(isTextTarget(el('<select><option>a</option></select>'))).toBe(true);
    expect(isTextTarget(el('<input type="checkbox">'))).toBe(false);
    expect(isTextTarget(el('<button>x</button>'))).toBe(false);
    expect(isTextTarget(null)).toBe(false);
    expect(isPressableTarget(el('<button>x</button>'))).toBe(true);
    expect(isPressableTarget(el('<input type="checkbox">'))).toBe(true);
    expect(isPressableTarget(el('<div role="button">x</div>'))).toBe(true);
    expect(isPressableTarget(el('<div>x</div>'))).toBe(false);
  });
});

describe('shortcut list', () => {
  test('lists the page keys under the app section names, with the primary key by platform', () => {
    const win = shortcutSections(false);
    expect(win.map((s) => s.title)).toEqual([
      'Selection',
      'Projector control',
      'Lens shift',
      'Alignment',
      'Map',
    ]);
    expect(win[0]?.rows[0]?.keys).toEqual(['Ctrl', 'A']);
    expect(shortcutSections(true)[0]?.rows[0]?.keys).toEqual([MAC_COMMAND, 'A']);
  });

  test('plain ASCII apart from the Mac key symbols', () => {
    const text = JSON.stringify([shortcutSections(false), shortcutSections(true)]);
    const rest = text.replaceAll(MAC_COMMAND, '').replaceAll(MAC_SHIFT, '');
    // eslint-disable-next-line no-control-regex -- the rule is "nothing outside ASCII"
    expect(/[^\x00-\x7F]/.test(rest)).toBe(false);
  });
});
